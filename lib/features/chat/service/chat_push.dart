import 'dart:convert';
import 'dart:ui' show DartPluginRegistrant;

import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

/// Chat pushes and their notifications (drupapp spec 0012, AC-26).
///
/// This code also runs in the push isolate and the notification action
/// isolate, with none of the app's state. It never opens the chat database
/// and never refreshes the login: it uses the stored access token as it is,
/// and SharedPreferences for the last lines of each chat and for replies that
/// still have to go out.

/// The push type the server sends for a new message.
const chatPushType = 'chat_message';

/// The Android channel for chat notifications ("Messages").
const chatChannelId = 'drup_chat';

/// Inline Reply on a chat notification.
const chatReplyActionId = 'chat_reply';

/// Mark as read on a chat notification.
const chatReadActionId = 'chat_read';

/// What a chat notification shows when a reply could not go out.
const chatReplyLaterText = 'Open Drup to send your reply';

/// Lines kept per chat for its notification.
const chatPushMaxLines = 8;

const _linesPrefix = 'chat_push_lines_';
const _pendingKey = 'chat_pending_replies';

/// One notification per chat, with the same id in every isolate and after a
/// restart: from the chat id's last 7 hex digits, so it fits 32 bits.
int chatNotificationId(String chatId) {
  final tail = chatId.length > 7 ? chatId.substring(chatId.length - 7) : chatId;
  final parsed = int.tryParse(tail, radix: 16);
  if (parsed != null) return parsed;
  var folded = 0;
  for (final unit in chatId.codeUnits) {
    folded = (folded * 31 + unit) & 0x0FFFFFFF;
  }
  return folded;
}

/// The text a push shows for a message (AC-26).
String chatPushPreview(Map<String, dynamic> data) {
  final preview = data['preview']?.toString().trim() ?? '';
  return preview.isEmpty ? 'New message' : preview;
}

/// One line of a chat notification.
class ChatPushLine {
  const ChatPushLine({
    required this.messageId,
    required this.sender,
    required this.text,
    required this.sentAt,
    this.mine = false,
  });

  final String messageId;

  /// The sender's first name; ignored when [mine].
  final String sender;
  final String text;
  final DateTime sentAt;

  /// Written by this person (a reply from the notification).
  final bool mine;

  Map<String, dynamic> toJson() => {
    'messageId': messageId,
    'sender': sender,
    'text': text,
    'sentAt': sentAt.toUtc().toIso8601String(),
    'mine': mine,
  };

  static ChatPushLine? fromJson(Object? json) {
    if (json is! Map) return null;
    final id = json['messageId']?.toString() ?? '';
    if (id.isEmpty) return null;
    return ChatPushLine(
      messageId: id,
      sender: json['sender']?.toString() ?? '',
      text: json['text']?.toString() ?? '',
      sentAt:
          DateTime.tryParse(json['sentAt']?.toString() ?? '')?.toLocal() ??
          DateTime.now(),
      mine: json['mine'] == true,
    );
  }
}

/// A reply written in a notification that did not reach the server: the app
/// sends it, with the same [clientId], next time it opens (AC-26).
class PendingChatReply {
  const PendingChatReply({
    required this.chatId,
    required this.clientId,
    required this.text,
  });

  final String chatId;
  final String clientId;
  final String text;

  Map<String, dynamic> toJson() => {
    'chatId': chatId,
    'clientId': clientId,
    'text': text,
  };

  static PendingChatReply? fromJson(Object? json) {
    if (json is! Map) return null;
    final chatId = json['chatId']?.toString() ?? '';
    final clientId = json['clientId']?.toString() ?? '';
    final text = json['text']?.toString() ?? '';
    if (chatId.isEmpty || clientId.isEmpty || text.isEmpty) return null;
    return PendingChatReply(chatId: chatId, clientId: clientId, text: text);
  }
}

/// The notification lines and waiting replies, in SharedPreferences. Every
/// read reloads first, because another isolate may have written since.
class ChatPushStore {
  ChatPushStore(this._prefs);

  final SharedPreferences _prefs;

  static Future<ChatPushStore> open() async =>
      ChatPushStore(await SharedPreferences.getInstance());

  Future<List<ChatPushLine>> lines(String chatId) async {
    await _prefs.reload();
    final raw = _prefs.getString('$_linesPrefix$chatId');
    if (raw == null) return const [];
    try {
      return [
        for (final item in jsonDecode(raw) as List)
          ?ChatPushLine.fromJson(item),
      ];
    } catch (_) {
      return const [];
    }
  }

  /// Adds [line] unless its message is already there; keeps the last 8.
  Future<List<ChatPushLine>> add(String chatId, ChatPushLine line) async {
    final current = await lines(chatId);
    if (current.any((l) => l.messageId == line.messageId)) return current;
    final next = [...current, line];
    final kept = next.length > chatPushMaxLines
        ? next.sublist(next.length - chatPushMaxLines)
        : next;
    await _prefs.setString(
      '$_linesPrefix$chatId',
      jsonEncode([for (final l in kept) l.toJson()]),
    );
    return kept;
  }

  Future<void> clear(String chatId) async {
    await _prefs.reload();
    await _prefs.remove('$_linesPrefix$chatId');
  }

  /// The 30 day rule for notification lines (AC-7): lines sent before
  /// [cutoff] go, even for a chat never opened in the app. Returns the chats
  /// left with no lines, so their notifications can go too.
  Future<List<String>> prune(DateTime cutoff) async {
    await _prefs.reload();
    final emptied = <String>[];
    for (final key in _prefs.getKeys().toList()) {
      if (!key.startsWith(_linesPrefix)) continue;
      final chatId = key.substring(_linesPrefix.length);
      final current = await lines(chatId);
      final kept = [
        for (final l in current)
          if (!l.sentAt.isBefore(cutoff)) l,
      ];
      if (kept.length == current.length && kept.isNotEmpty) continue;
      if (kept.isEmpty) {
        await _prefs.remove(key);
        emptied.add(chatId);
      } else {
        await _prefs.setString(
          key,
          jsonEncode([for (final l in kept) l.toJson()]),
        );
      }
    }
    return emptied;
  }

  /// Signing out: every chat's lines and every waiting reply go (AC-7).
  /// Returns the chats that had lines, so their notifications can go too.
  Future<List<String>> clearAll() async {
    await _prefs.reload();
    final chatIds = [
      for (final key in _prefs.getKeys())
        if (key.startsWith(_linesPrefix)) key.substring(_linesPrefix.length),
    ];
    for (final chatId in chatIds) {
      await _prefs.remove('$_linesPrefix$chatId');
    }
    await _prefs.remove(_pendingKey);
    return chatIds;
  }

  Future<void> addPending(PendingChatReply reply) async {
    await _prefs.reload();
    final current = _prefs.getStringList(_pendingKey) ?? const [];
    await _prefs.setStringList(_pendingKey, [
      ...current,
      jsonEncode(reply.toJson()),
    ]);
  }

  /// The waiting replies, removed from the store.
  Future<List<PendingChatReply>> takePending() async {
    await _prefs.reload();
    final raw = _prefs.getStringList(_pendingKey) ?? const [];
    if (raw.isEmpty) return const [];
    await _prefs.remove(_pendingKey);
    return [
      for (final item in raw)
        ?(() {
          try {
            return PendingChatReply.fromJson(jsonDecode(item));
          } catch (_) {
            return null;
          }
        })(),
    ];
  }
}

/// What a chat notification shows.
class ChatNotificationContent {
  const ChatNotificationContent({
    required this.chatId,
    required this.title,
    required this.isGroup,
    required this.lines,
    required this.payload,
    this.silent = false,
  });

  final String chatId;
  final String title;
  final bool isGroup;
  final List<ChatPushLine> lines;
  final String payload;

  /// An update (a reply went out): no sound or vibration.
  final bool silent;
}

/// Shows or removes a chat notification; the plugin in the app, a fake in
/// tests.
abstract class ChatNotificationShower {
  Future<void> show(ChatNotificationContent content);
  Future<void> cancel(String chatId);
}

/// The answer to one HTTP request made without the app: the status code, or
/// null when it never reached the server or there was no login to use.
typedef ChatHttp =
    Future<({int? status, Map<String, dynamic>? body})> Function(
      String path,
      Map<String, dynamic> body,
    );

/// Handles chat pushes and notification actions in any isolate.
class ChatPushHandler {
  ChatPushHandler({
    required ChatPushStore store,
    required ChatNotificationShower shower,
    required ChatHttp post,
  }) : _store = store,
       _shower = shower,
       _post = post;

  final ChatPushStore _store;
  final ChatNotificationShower _shower;
  final ChatHttp _post;

  /// The handler the push and action isolates use.
  static Future<ChatPushHandler> standard() async => ChatPushHandler(
    store: await ChatPushStore.open(),
    shower: PluginChatNotifications(),
    post: postWithStoredToken,
  );

  /// A new message push: keep its line, show the chat's notification and,
  /// when [reportDelivered], tell the server this phone has it (AC-20,
  /// AC-26). Never throws.
  Future<void> onPush(
    Map<String, dynamic> data, {
    bool reportDelivered = true,
  }) async {
    try {
      final chatId = data['chatId']?.toString() ?? '';
      final messageId = data['messageId']?.toString() ?? '';
      if (chatId.isEmpty || messageId.isEmpty) return;
      final title = _title(data);
      final lines = await _store.add(
        chatId,
        ChatPushLine(
          messageId: messageId,
          sender: data['senderName']?.toString() ?? title,
          text: chatPushPreview(data),
          sentAt:
              DateTime.tryParse(data['sentAt']?.toString() ?? '')?.toLocal() ??
              DateTime.now(),
        ),
      );
      await _shower.show(
        ChatNotificationContent(
          chatId: chatId,
          title: title,
          isGroup: data['isGroup']?.toString() == 'true',
          lines: lines,
          payload: _payload(data, messageId),
        ),
      );
      if (reportDelivered) {
        await _post('/chats/$chatId/delivered', {'upTo': messageId});
      }
    } catch (e) {
      debugPrint('Chat push failed: $e');
    }
  }

  /// Reply from the notification (AC-26): sent at once with a new
  /// `clientId` and the stored login. If that fails, the reply waits for the
  /// app, and the notification says to open Drup. Never throws.
  Future<void> onReply(Map<String, dynamic> payload, String? input) async {
    try {
      final chatId = payload['chatId']?.toString() ?? '';
      final text = input?.trim() ?? '';
      if (chatId.isEmpty || text.isEmpty) return;
      final clientId = const Uuid().v4();
      final answer = await _post('/chats/$chatId/messages', {
        'clientId': clientId,
        'kind': 'text',
        'text': text,
      });
      final status = answer.status;
      final sent = status == 200 || status == 201;
      final List<ChatPushLine> lines;
      if (sent) {
        lines = await _store.add(
          chatId,
          ChatPushLine(
            messageId: 'reply-$clientId',
            sender: '',
            text: text,
            sentAt: DateTime.now(),
            mine: true,
          ),
        );
      } else {
        // A refusal (chat closed) would only be refused again: keep the
        // reply for the app only when it may still go out.
        final refused = status == 403 || status == 422;
        if (!refused) {
          await _store.addPending(
            PendingChatReply(chatId: chatId, clientId: clientId, text: text),
          );
        }
        lines = await _store.add(
          chatId,
          ChatPushLine(
            messageId: 'later-$clientId',
            sender: 'Drup',
            text: refused
                ? _refusedWords(answer.body) ?? 'This chat has closed.'
                : chatReplyLaterText,
            sentAt: DateTime.now(),
          ),
        );
      }
      // Posting it again stops Android's reply spinner.
      await _shower.show(
        ChatNotificationContent(
          chatId: chatId,
          title: payload['chatTitle']?.toString() ?? 'Drup',
          isGroup: payload['isGroup']?.toString() == 'true',
          lines: lines,
          payload: jsonEncode(payload),
          silent: true,
        ),
      );
    } catch (e) {
      debugPrint('Chat reply from the notification failed: $e');
    }
  }

  /// Mark as read from the notification (AC-20, AC-26). Never throws.
  Future<void> onMarkRead(Map<String, dynamic> payload) async {
    try {
      final chatId = payload['chatId']?.toString() ?? '';
      if (chatId.isEmpty) return;
      final lines = await _store.lines(chatId);
      final upTo = [
        for (final l in lines)
          if (!l.mine &&
              !l.messageId.startsWith('later-') &&
              !l.messageId.startsWith('reply-'))
            l.messageId,
      ];
      final last = upTo.isEmpty ? payload['messageId']?.toString() : upTo.last;
      await _store.clear(chatId);
      await _shower.cancel(chatId);
      if (last != null && last.isNotEmpty) {
        await _post('/chats/$chatId/read', {'upTo': last});
      }
    } catch (e) {
      debugPrint('Chat mark as read from the notification failed: $e');
    }
  }

  /// Lines past 30 days go, and a notification left with none goes too
  /// (AC-7).
  Future<void> prune(DateTime cutoff) async {
    try {
      for (final chatId in await _store.prune(cutoff)) {
        await _shower.cancel(chatId);
      }
    } catch (e) {
      debugPrint('Pruning chat notification lines failed: $e');
    }
  }

  /// Signing out: every chat notification, line and waiting reply goes.
  Future<void> clearAll() async {
    try {
      for (final chatId in await _store.clearAll()) {
        await _shower.cancel(chatId);
      }
    } catch (e) {
      debugPrint('Clearing chat notifications failed: $e');
    }
  }

  /// The chat was opened or read in the app: its notification and lines go.
  Future<void> clear(String chatId) async {
    try {
      await _store.clear(chatId);
      await _shower.cancel(chatId);
    } catch (e) {
      debugPrint('Clearing the chat notification failed: $e');
    }
  }

  String _title(Map<String, dynamic> data) {
    final title = data['chatTitle']?.toString().trim() ?? '';
    return title.isEmpty ? 'Drup' : title;
  }

  String _payload(Map<String, dynamic> data, String messageId) => jsonEncode({
    'type': chatPushType,
    'chatId': data['chatId'],
    'messageId': messageId,
    'chatTitle': _title(data),
    'isGroup': data['isGroup']?.toString() == 'true',
  });

  static String? _refusedWords(Map<String, dynamic>? body) {
    final message = body?['message']?.toString().trim() ?? '';
    if (message.isEmpty || message.length > 160 || message.contains('_')) {
      return null;
    }
    return message;
  }
}

/// One POST with the stored access token, without a refresh (the refresh
/// lock lives in the app's isolate). No token reads as 401. Never throws.
Future<({int? status, Map<String, dynamic>? body})> postWithStoredToken(
  String path,
  Map<String, dynamic> body, {
  Dio? dio,
}) async {
  try {
    if (!dotenv.isInitialized) await dotenv.load(fileName: '.env');
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload(); // the app may have refreshed the token
    final token = prefs.getString('access_token');
    final baseUrl = dotenv.env['API_BASE_URL'] ?? '';
    if (token == null || token.isEmpty) return (status: 401, body: null);
    if (baseUrl.isEmpty) return (status: null, body: null);
    final client =
        dio ??
        Dio(
          BaseOptions(
            baseUrl: baseUrl,
            connectTimeout: const Duration(seconds: 10),
            receiveTimeout: const Duration(seconds: 10),
            validateStatus: (_) => true,
          ),
        );
    final response = await client.post<dynamic>(
      path,
      data: body,
      options: Options(headers: {'Authorization': 'Bearer $token'}),
    );
    final data = response.data;
    return (
      status: response.statusCode,
      body: data is Map ? Map<String, dynamic>.from(data) : null,
    );
  } catch (e) {
    debugPrint('Chat request $path without the app failed: $e');
    return (status: null, body: null);
  }
}

/// Android's "Messages" channel for chats.
const chatChannel = AndroidNotificationChannel(
  chatChannelId,
  'Messages',
  description: 'Chat messages from your driver or riders.',
  importance: Importance.high,
);

/// Shows chat notifications through flutter_local_notifications: one
/// MessagingStyle notification per chat with Reply and Mark as read.
class PluginChatNotifications implements ChatNotificationShower {
  PluginChatNotifications([FlutterLocalNotificationsPlugin? plugin])
    : _plugin = plugin ?? FlutterLocalNotificationsPlugin();

  final FlutterLocalNotificationsPlugin _plugin;
  static bool _ready = false;

  /// In the push isolate the plugin starts here; the app starts it in
  /// `PushNotifications.init` with the same callbacks.
  Future<void> _ensureReady() async {
    if (_ready) return;
    await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/launcher_icon'),
        iOS: DarwinInitializationSettings(
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
        ),
      ),
      onDidReceiveBackgroundNotificationResponse:
          chatNotificationResponseInBackground,
    );
    await _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >()
        ?.createNotificationChannel(chatChannel);
    _ready = true;
  }

  /// The app's own start already set the plugin up.
  static void markReady() => _ready = true;

  @override
  Future<void> show(ChatNotificationContent content) async {
    await _ensureReady();
    const me = Person(name: 'You', key: 'me');
    final style = MessagingStyleInformation(
      me,
      conversationTitle: content.isGroup ? content.title : null,
      groupConversation: content.isGroup,
      messages: [
        for (final line in content.lines)
          Message(
            line.text,
            line.sentAt,
            line.mine ? null : Person(name: line.sender, key: line.sender),
          ),
      ],
    );
    await _plugin.show(
      id: chatNotificationId(content.chatId),
      title: content.title,
      body: content.lines.isEmpty ? null : content.lines.last.text,
      payload: content.payload,
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          chatChannel.id,
          chatChannel.name,
          channelDescription: chatChannel.description,
          importance: chatChannel.importance,
          priority: Priority.high,
          category: AndroidNotificationCategory.message,
          styleInformation: style,
          silent: content.silent,
          actions: const [
            AndroidNotificationAction(
              chatReplyActionId,
              'Reply',
              inputs: [AndroidNotificationActionInput(label: 'Reply')],
              showsUserInterface: false,
            ),
            AndroidNotificationAction(
              chatReadActionId,
              'Mark as read',
              showsUserInterface: false,
              cancelNotification: true,
            ),
          ],
        ),
        iOS: const DarwinNotificationDetails(
          presentAlert: true,
          presentSound: true,
          presentBanner: true,
        ),
      ),
    );
  }

  @override
  Future<void> cancel(String chatId) async {
    try {
      await _plugin.cancel(id: chatNotificationId(chatId));
    } catch (_) {}
  }
}

/// Decodes a notification payload; empty when there is none.
Map<String, dynamic> chatPayload(String? payload) {
  if (payload == null || payload.isEmpty) return const {};
  try {
    return Map<String, dynamic>.from(jsonDecode(payload) as Map);
  } catch (_) {
    return const {};
  }
}

/// Reply or Mark as read chosen on a chat notification, in whichever isolate
/// runs it. True when it was a chat action.
Future<bool> handleChatNotificationAction(NotificationResponse response) async {
  final payload = chatPayload(response.payload);
  if (payload['type'] != chatPushType) return false;
  final action = response.actionId;
  if (action != chatReplyActionId && action != chatReadActionId) return false;
  final handler = await ChatPushHandler.standard();
  if (action == chatReplyActionId) {
    await handler.onReply(payload, response.input);
  } else {
    await handler.onMarkRead(payload);
  }
  return true;
}

/// The plugin calls this for Reply and Mark as read when the app is closed
/// or in the background (AC-26).
@pragma('vm:entry-point')
Future<void> chatNotificationResponseInBackground(
  NotificationResponse response,
) async {
  WidgetsFlutterBinding.ensureInitialized();
  DartPluginRegistrant.ensureInitialized();
  await handleChatNotificationAction(response);
}

/// A chat push reached the push isolate (app closed or in the background).
Future<void> handleChatPushInBackground(Map<String, dynamic> data) async {
  if (data['type'] != chatPushType) return;
  await (await ChatPushHandler.standard()).onPush(data);
}
