import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drup/di/providers.dart';
import 'package:drup/features/auth/provider/auth_notifier.dart';
import 'package:drup/features/chat/model/chat.dart';
import 'package:drup/features/chat/repository/chat_repository.dart';
import 'package:drup/features/chat/service/chat_database.dart';
import 'package:drup/features/chat/service/chat_media_store.dart';
import 'package:drup/features/chat/service/chat_outbox.dart';
import 'package:drup/features/chat/service/chat_push.dart';
import 'package:drup/network/socket_client.dart';
import 'package:drup/network/socket_events.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

/// What a chat screen needs from the chat layer (drupapp spec 0012). The app
/// uses [ChatSync]; widget tests use an in memory fake.
abstract class ChatSource {
  /// The signed in person's user id, in either mode.
  String get viewerId;

  /// The phone's copy of a chat, updated whenever it is read again.
  Stream<ChatInfo?> watchChat(String chatId);

  /// Saved messages in server order, then waiting ones in the order written
  /// (AC-10, AC-11).
  Stream<List<ChatMessage>> watchMessages(String chatId);

  /// Keep a chat the server just described, such as one the Chat button
  /// opened.
  Future<void> saveChat(ChatInfo chat);

  /// Read the chat again from the server. Returns plain words on failure.
  Future<String?> refreshChat(String chatId);

  /// Fetch the messages the phone is missing (AC-12). True once the chat is
  /// complete on the phone.
  Future<bool> catchUp(String chatId);

  /// Fetch messages before the oldest one the phone has. False once there
  /// are no more.
  Future<bool> loadOlder(String chatId);

  /// Write a text message: it shows at once with a clock icon (AC-9).
  /// Every send takes an optional [replyTo], the quote of the message it
  /// answers (AC-22). In a group, [mentions] are the members named with @
  /// (AC-35).
  Future<void> sendText(
    String chatId,
    String text, {
    ChatReplyTo? replyTo,
    List<String> mentions = const [],
  });

  /// Write a photo (already shrunk on this phone) with an optional caption:
  /// it shows at once with a progress ring while it uploads (AC-14, AC-18).
  Future<void> sendPhoto(
    String chatId, {
    required String path,
    String caption = '',
    int? width,
    int? height,
    ChatReplyTo? replyTo,
  });

  /// Write a location pin (AC-17).
  Future<void> sendLocation(
    String chatId,
    ChatLocation location, {
    ChatReplyTo? replyTo,
  });

  /// Write a voice note recorded on this phone (AC-15): it shows at once and
  /// uploads like a photo.
  Future<void> sendVoice(
    String chatId, {
    required String path,
    required int durationMs,
    List<double> waveform = const [],
    ChatReplyTo? replyTo,
  });

  /// Write a video (already shrunk on this phone, with its preview image)
  /// and an optional caption: it shows at once and uploads like a photo
  /// (AC-16, AC-18).
  Future<void> sendVideo(
    String chatId, {
    required String path,
    String? thumbPath,
    String caption = '',
    int? durationMs,
    int? width,
    int? height,
    ChatReplyTo? replyTo,
  });

  /// Pick [emoji] on a saved message, or take it off when it is already
  /// this person's reaction (AC-23). It shows at once; plain words come back
  /// when the server refuses, and the reaction goes back to what it was.
  Future<String?> react(String chatId, ChatMessage message, String emoji);

  /// How far a waiting photo's, voice note's or video's upload has got, from
  /// 0 to 1; null when it isn't uploading (AC-14).
  ValueListenable<double?> uploadProgress(String clientId);

  /// The message's file on this phone, downloading it the first time
  /// (AC-19). Null when it can't be had right now.
  Future<File?> mediaFile(ChatMessage message);

  /// A video's preview image on this phone, downloading it the first time
  /// (AC-16). Null when there is none or it can't be had right now.
  Future<File?> mediaThumb(ChatMessage message);

  /// How far the download of a message's file has got, from 0 to 1; null
  /// when nothing is downloading.
  ValueListenable<double?> downloadProgress(ChatMessage message);

  /// Try a refused message again (AC-11).
  Future<void> retry(String clientId);

  /// Delete a refused message from this phone (AC-11).
  Future<void> discard(String clientId);

  /// A chat screen opened or closed; open chats catch up when the socket
  /// reconnects or the app comes back (AC-12).
  void opened(String chatId);
  void closed(String chatId);

  /// Others in [chatId] typing or recording (AC-21).
  Stream<ChatTyping> typingIn(String chatId);

  /// Tell the others this person is typing, recording or idle (AC-21).
  void sendTyping(String chatId, String state);

  /// The person has seen every message up to [upTo] (AC-20).
  Future<void> markRead(String chatId, String upTo);

  /// Mute or unmute the chat's pushes (AC-27). Plain words on failure.
  Future<String?> setMuted(String chatId, bool muted);
}

/// Keeps the phone's chats in step with drup-api while someone is signed in
/// (drupapp spec 0012): saves `chat:message` events, catches up open chats
/// when the socket reconnects or the app comes back, reads a chat again on
/// `chat:updated`, and runs the outbox.
class ChatSync implements ChatSource {
  ChatSync({
    required ChatDatabase db,
    required ChatRepository repository,
    required SocketClient socket,
    required this.viewerId,
    Stream<bool>? online,
    Future<void> Function(String chatId)? onSeen,
    Future<List<({String chatId, String clientId, String text})>> Function()?
    pendingReplies,
    Future<void> Function(DateTime cutoff)? pruneNotifications,
    ChatMediaStore? media,
    DateTime Function()? clock,
    @visibleForTesting Duration cleanupEvery = ChatSync.cleanupEvery,
  }) : _pruneNotifications = pruneNotifications,
       _media = media,
       _clock = clock ?? DateTime.now,
       _cleanupEvery = cleanupEvery,
       _db = db,
       _repository = repository,
       _socket = socket,
       _onlineChanges = online,
       _onSeen = onSeen,
       _pendingReplies = pendingReplies {
    _outbox = ChatOutbox(
      store: _DatabaseOutboxStore(db, onSaved: _savedFromOutbox),
      ownerId: viewerId,
      send: _sendItem,
    );
  }

  /// The phone's chat files; null in tests that don't need them.
  final ChatMediaStore? _media;

  /// Upload progress of each waiting photo, by client id (AC-14).
  final _progress = <String, ValueNotifier<double?>>{};

  /// A media token is good for an hour; one older than this is uploaded
  /// again rather than risk the send refusing it (AC-18).
  static const _tokenFresh = Duration(minutes: 50);

  @override
  ValueListenable<double?> uploadProgress(String clientId) =>
      _progress.putIfAbsent(clientId, () => ValueNotifier<double?>(null));

  @override
  Future<File?> mediaFile(ChatMessage message) async =>
      await _media?.fetch(message);

  @override
  Future<File?> mediaThumb(ChatMessage message) async =>
      await _media?.fetchThumb(message);

  @override
  ValueListenable<double?> downloadProgress(ChatMessage message) =>
      _media?.downloadProgress(message) ?? ValueNotifier<double?>(null);

  static Map<String, dynamic> _extra(String? json) {
    if (json == null || json.isEmpty) return {};
    try {
      final decoded = jsonDecode(json);
      return decoded is Map ? Map<String, dynamic>.from(decoded) : {};
    } catch (_) {
      return {};
    }
  }

  /// Send one waiting message by its kind (AC-9, AC-14, AC-17, AC-18).
  Future<ChatSendResult> _sendItem(OutboxItem item) async {
    switch (item.kind) {
      case 'photo':
      case 'voice':
      case 'video':
        return _sendMediaItem(item);
      case 'location':
        final location = ChatLocation.fromJson(_extra(item.extra));
        if (location == null) {
          return const ChatSendRefused(chatErrorFallback);
        }
        return _repository.send(
          item.chatId,
          clientId: item.clientId,
          kind: 'location',
          location: location,
          replyTo: _replyId(item.extra),
        );
      default:
        return _repository.sendText(
          item.chatId,
          clientId: item.clientId,
          text: item.body,
          replyTo: _replyId(item.extra),
          mentions: chatIdList(_extra(item.extra)['mentions']),
        );
    }
  }

  /// A photo, voice note or video uploads first, unless it has a fresh token
  /// from an earlier try; the token is kept so a failed send never uploads
  /// it twice (AC-18).
  Future<ChatSendResult> _sendMediaItem(OutboxItem item) async {
    final voice = item.kind == 'voice';
    final video = item.kind == 'video';
    final extra = _extra(item.extra);
    var token = extra['mediaToken'] as String?;
    final tokenAt = DateTime.tryParse(extra['tokenAt']?.toString() ?? '');
    final fresh =
        token != null &&
        tokenAt != null &&
        _clock().toUtc().difference(tokenAt) < _tokenFresh;
    if (!fresh) {
      final path = extra['path'] as String?;
      final file = path == null ? null : File(path);
      if (file == null || !await file.exists()) {
        return ChatSendRefused(switch (item.kind) {
          'voice' =>
            "We couldn't find that voice note. Please record it again.",
          'video' => "We couldn't find that video. Please choose it again.",
          _ => "We couldn't find that photo. Please choose it again.",
        });
      }
      final progress = _progress.putIfAbsent(
        item.clientId,
        () => ValueNotifier<double?>(null),
      )..value = 0;
      void onProgress(double p) {
        if (!_disposed) progress.value = p;
      }

      final thumbPath = extra['thumbPath'] as String?;
      final thumb = thumbPath == null ? null : File(thumbPath);
      final uploaded = voice
          ? await _repository.uploadVoice(
              item.chatId,
              file: file,
              durationMs: (extra['durationMs'] as num?)?.toInt() ?? 0,
              waveform: chatWaveform(extra['waveform']),
              onProgress: onProgress,
            )
          : video
          ? await _repository.uploadVideo(
              item.chatId,
              file: file,
              // A lost preview never blocks the video: it sends without one.
              thumb: thumb != null && await thumb.exists() ? thumb : null,
              durationMs: (extra['durationMs'] as num?)?.toInt(),
              width: (extra['width'] as num?)?.toInt(),
              height: (extra['height'] as num?)?.toInt(),
              onProgress: onProgress,
            )
          : await _repository.uploadPhoto(
              item.chatId,
              file: file,
              width: extra['width'] as int?,
              height: extra['height'] as int?,
              onProgress: onProgress,
            );
      if (!_disposed) progress.value = null;
      switch (uploaded) {
        case ChatUploadRefused(:final message):
          return ChatSendRefused(message);
        case ChatUploadRetryLater():
          return const ChatSendRetryLater();
        case ChatUploaded(:final mediaToken):
          token = mediaToken;
          await _db.setOutboxExtra(
            item.clientId,
            jsonEncode({
              ...extra,
              'mediaToken': mediaToken,
              'tokenAt': _clock().toUtc().toIso8601String(),
            }),
          );
      }
    }
    return _repository.send(
      item.chatId,
      clientId: item.clientId,
      kind: item.kind,
      text: voice ? null : item.body,
      mediaToken: token,
      replyTo: _replyId(item.extra),
    );
  }

  /// The id of the message a waiting one replies to (AC-22).
  static String? _replyId(String? extra) =>
      ChatReplyTo.fromJson(_extra(extra)['replyTo'])?.messageId;

  /// A waiting message's extra JSON with its quote beside the rest; null
  /// when there is neither.
  static String? _withReply(Map<String, dynamic>? extra, ChatReplyTo? reply) {
    if (extra == null && reply == null) return null;
    return jsonEncode({...?extra, 'replyTo': ?reply?.toJson()});
  }

  /// The server saved a message this phone wrote: a photo's, voice note's or
  /// video's waiting files become the saved message's cached copies, then it
  /// is kept like a live one.
  Future<void> _savedFromOutbox(String clientId, ChatMessage message) async {
    final id = message.id;
    if (_mediaKinds.contains(message.kind) && id != null) {
      await _media?.adopt(
        clientId: clientId,
        messageId: id,
        format: message.media?.format,
      );
    }
    _progress.remove(clientId)?.dispose();
    await _arrived(message);
  }

  final ChatDatabase _db;
  final ChatRepository _repository;
  final SocketClient _socket;
  final Stream<bool>? _onlineChanges;
  late final ChatOutbox _outbox;

  /// Clears a chat's notification once it is opened or read (AC-26).
  final Future<void> Function(String chatId)? _onSeen;

  /// Replies written in a notification that still have to go out (AC-26).
  final Future<List<({String chatId, String clientId, String text})>>
  Function()?
  _pendingReplies;

  final _typing = StreamController<ChatTyping>.broadcast();
  final _changes = StreamController<void>.broadcast();
  final DateTime Function() _clock;
  final Duration _cleanupEvery;

  /// Drops notification lines past 30 days, for chats the phone may never
  /// have opened (AC-7).
  final Future<void> Function(DateTime cutoff)? _pruneNotifications;
  Timer? _cleanup;
  bool _disposed = false;

  /// How long the phone keeps a message, judged by the server's time (AC-7).
  static const retention = Duration(days: 30);

  /// How often the 30 day cleanup runs while the app is open (AC-7).
  static const cleanupEvery = Duration(hours: 24);

  /// Fires when the Chats list, unread counts or chat buttons may have
  /// changed: any message (yours too, from any of your phones), anyone in a
  /// chat getting or reading messages (counts and list ticks), a chat
  /// whose window changed, or the connection or app coming back (AC-28,
  /// AC-29). The menu badge, the Chats list and the Chat buttons read again.
  Stream<void> get changes => _changes.stream;

  void _changed() {
    if (!_disposed) _changes.add(null);
  }

  /// Per chat, the newest message from others to report delivered or read,
  /// and the newest the server confirmed (AC-20). A report that fails stays
  /// wanted and goes again when the connection or the app comes back.
  final _deliveredWanted = <String, String>{};
  final _deliveredSent = <String, String>{};
  final _readWanted = <String, String>{};
  final _readSent = <String, String>{};
  final _reporting = <String>{};

  @override
  final String viewerId;

  static const _pageSize = 50;

  /// Catching up a chat that has been away a long time stops after this
  /// many pages; the next catch up carries on from there.
  static const _maxCatchUpPages = 20;

  final _open = <String, int>{};
  final _catchUps = <String, Future<bool>>{};

  /// Chats caught up since the socket last connected: a message arriving
  /// for one of them carries on an unbroken run, so the sync cursor may move
  /// to it. Emptied whenever the connection changes.
  final _caughtUp = <String>{};
  int _connection = 0;
  final _subscriptions = <StreamSubscription<Object?>>[];
  AppLifecycleListener? _lifecycle;
  bool _started = false;

  void start() {
    if (_started) return;
    _started = true;
    _subscriptions.add(_socket.onChatEvent.listen(handleEvent));
    _subscriptions.add(_socket.onConnectionChange.listen(connectionChanged));
    final online = _onlineChanges;
    if (online != null) {
      _subscriptions.add(online.listen(_outbox.setOnline));
    }
    _lifecycle = AppLifecycleListener(onResume: _comeBack);
    // The 30 day rule, when the app starts and every 24 hours (AC-7).
    unawaited(cleanUp());
    _cleanup = Timer.periodic(_cleanupEvery, (_) => unawaited(cleanUp()));
    // Replies from notifications join the outbox, then anything waiting from
    // before the app closed sends now.
    unawaited(
      _takePendingReplies().whenComplete(() => _outbox.kick(fresh: true)),
    );
  }

  Future<void> _takePendingReplies() async {
    try {
      final replies = await _pendingReplies?.call() ?? const [];
      for (final reply in replies) {
        if (await _db.outboxRow(reply.clientId) != null) continue;
        await _db.enqueue(
          clientId: reply.clientId,
          chatId: reply.chatId,
          ownerId: viewerId,
          body: reply.text,
          writtenAt: DateTime.now().toUtc(),
        );
      }
    } catch (e) {
      debugPrint('ChatSync: replies from notifications: $e');
    }
  }

  /// Delete messages the server sent more than 30 days ago and chats past
  /// their `expiresAt`, with their notification lines (AC-7).
  @visibleForTesting
  Future<void> cleanUp() async {
    if (_disposed) return;
    try {
      final now = _clock().toUtc();
      final cutoff = now.subtract(retention);
      final gone = await _db.deleteExpired(now: now, cutoff: cutoff);
      for (final chatId in gone) {
        unawaited(_onSeen?.call(chatId));
      }
      await _pruneNotifications?.call(cutoff);
      final media = _media;
      if (media != null && !_disposed) {
        final owners = await _db.fileOwners();
        await media.prune(
          messageIds: owners.messageIds,
          clientIds: owners.clientIds,
        );
      }
    } catch (e) {
      debugPrint('ChatSync: cleanup: $e');
    }
  }

  /// The socket connected or dropped: messages may have been missed in
  /// between, so no chat counts as caught up any more.
  @visibleForTesting
  void connectionChanged(bool connected) {
    _connection++;
    _caughtUp.clear();
    if (connected) _comeBack();
  }

  /// The connection or the app came back: send what waits and catch up the
  /// open chats (AC-11, AC-12). `onConnect` and `onReconnect` both fire, so
  /// catch ups already running are shared, not repeated.
  void _comeBack() {
    _changed();
    // Replies written in a notification meanwhile join the outbox first.
    unawaited(
      _takePendingReplies().whenComplete(() => _outbox.kick(fresh: true)),
    );
    for (final chatId in {..._deliveredWanted.keys, ..._readWanted.keys}) {
      unawaited(_flushPosition(chatId, read: true));
      unawaited(_flushPosition(chatId, read: false));
    }
    for (final chatId in _open.keys.toList()) {
      unawaited(catchUp(chatId));
      unawaited(refreshChat(chatId));
      unawaited(_readNewest(chatId));
    }
  }

  /// Read the newest page again so reactions changed while this phone was
  /// away show (AC-23): catch up only asks for messages after the newest
  /// one the phone has. It never moves the sync cursor. A chat with no
  /// cursor yet is skipped, since its first catch up reads this same page.
  Future<void> _readNewest(String chatId) async {
    try {
      if (_disposed || await _db.syncedUpTo(chatId) == null) return;
      final response = await _repository.messages(chatId, limit: _pageSize);
      final messages = response.data;
      if (!response.success || messages == null) return;
      await saveMessages(messages);
    } catch (e) {
      debugPrint('ChatSync: newest page: $e');
    }
  }

  /// A `chat:message` is saved (ignored when the phone has it, merged into
  /// its waiting copy when this phone wrote it); a `chat:updated` reads the
  /// chat again (AC-10, AC-31).
  @visibleForTesting
  Future<void> handleEvent(ChatSocketEvent event) async {
    final chatId = event.chatId;
    if (chatId == null) return;
    try {
      switch (event.type) {
        case SocketEvents.chatMessage:
          final message = event.data['message'];
          if (message is! Map) return;
          final arrived = ChatMessage.fromJson({
            'chatId': chatId,
            ...Map<String, dynamic>.from(message),
          });
          // Any message moves its chat up the list and changes its preview;
          // one from someone else also changes the unread counts.
          _changed();
          await _arrived(arrived);
        case SocketEvents.chatUpdated:
          _changed();
          if (_open.containsKey(chatId) || await _db.chat(chatId) != null) {
            await refreshChat(chatId);
          }
        case SocketEvents.chatReceipt:
          // This person read on one of their phones (their counts went
          // down), or someone else did (the ticks on the list moved on).
          _changed();
          await _applyReceipt(chatId, event.data);
        case SocketEvents.chatTyping:
          final typing = ChatTyping.fromJson(event.data);
          if (typing != null && typing.userId != viewerId) _typing.add(typing);
        case SocketEvents.chatReaction:
          // A reaction moves nothing in the list and counts as nothing
          // unread (AC-23), so no change is announced.
          final messageId = event.data['messageId']?.toString();
          if (messageId == null || _disposed) return;
          await _db.setReactions(
            messageId,
            _reactionsJson(chatReactionsFrom(event.data['reactions'])),
          );
      }
    } catch (e) {
      debugPrint('ChatSync: ${event.type}: $e');
    }
  }

  /// Move the sync cursor, unless signed out: a cursor left after the wipe
  /// would make the next catch up skip the messages the wipe removed.
  Future<void> _advance(String chatId, String messageId) async {
    if (_disposed) return;
    await _db.advanceSyncedUpTo(chatId, messageId);
  }

  /// A message that arrived on its own: live from the socket, or this
  /// phone's own send once saved. It is kept at once. The sync cursor moves
  /// to it only when the chat is caught up; otherwise a catch up runs from
  /// where the phone left off, so nothing missed before it is skipped.
  Future<void> _arrived(ChatMessage message) async {
    final id = message.id;
    if (id == null || id.isEmpty) return;
    final chatId = message.chatId;
    await saveMessages([message]);
    if (_caughtUp.contains(chatId)) {
      await _advance(chatId, id);
    } else {
      unawaited(catchUp(chatId));
    }
  }

  /// Another member's positions moved (AC-20). Ignored for a chat the phone
  /// doesn't have, or a message it doesn't have yet: the next read of the
  /// chat brings the positions.
  Future<void> _applyReceipt(String chatId, Map<String, dynamic> data) async {
    final userId = data['userId']?.toString();
    final delivered = data['deliveredUpTo']?.toString();
    final read = data['readUpTo']?.toString();
    if (userId == null) return;
    final row = await _db.chat(chatId);
    if (row == null) return;
    final newest = [?delivered, ?read]..sort();
    if (newest.isEmpty || !await _db.hasMessage(newest.last)) return;
    final chat = ChatInfo.fromJson(
      Map<String, dynamic>.from(jsonDecode(row.json) as Map),
    );
    await saveChat(
      chat.copyWith(
        members: [
          for (final m in chat.members)
            m.userId == userId
                ? m.withPositions(deliveredUpTo: delivered, readUpTo: read)
                : m,
        ],
      ),
    );
  }

  /// Tell the server this phone has the newest message from someone else
  /// in each chat touched (AC-20). Best effort.
  void _reportDelivered(List<ChatMessage> messages) {
    final newest = <String, String>{};
    for (final m in messages) {
      final id = m.id;
      if (id == null || m.senderId == null || m.senderId == viewerId) continue;
      final current = newest[m.chatId];
      if (current == null || id.compareTo(current) > 0) newest[m.chatId] = id;
    }
    newest.forEach((chatId, id) {
      if (!_isLater(id, _deliveredWanted[chatId])) return;
      _deliveredWanted[chatId] = id;
      unawaited(_flushPosition(chatId, read: false));
    });
  }

  @override
  Future<void> markRead(String chatId, String upTo) async {
    if (!_isLater(upTo, _readWanted[chatId])) return;
    _readWanted[chatId] = upTo;
    unawaited(_onSeen?.call(chatId));
    await _flushPosition(chatId, read: true);
  }

  static bool _isLater(String id, String? than) =>
      than == null || id.compareTo(than) > 0;

  /// Send the wanted position unless the server already has it (read
  /// covers delivered). Recorded as sent only once the server takes it.
  Future<void> _flushPosition(String chatId, {required bool read}) async {
    final wanted = (read ? _readWanted : _deliveredWanted)[chatId];
    if (wanted == null) return;
    final covered = [
      _readSent[chatId],
      if (!read) _deliveredSent[chatId],
    ].any((sent) => sent != null && sent.compareTo(wanted) >= 0);
    if (covered) return;
    final key = '${read ? 'read' : 'delivered'}:$chatId';
    if (!_reporting.add(key)) return;
    var ok = false;
    try {
      ok = read
          ? await _repository.markRead(chatId, wanted)
          : await _repository.markDelivered(chatId, wanted);
      if (ok) {
        final sent = read ? _readSent : _deliveredSent;
        if (_isLater(wanted, sent[chatId])) sent[chatId] = wanted;
        if (read) _changed();
      }
    } finally {
      _reporting.remove(key);
    }
    // A newer position came in while this one was on its way.
    final now = (read ? _readWanted : _deliveredWanted)[chatId];
    if (ok && now != null && now != wanted) {
      await _flushPosition(chatId, read: read);
    }
  }

  @override
  Stream<ChatTyping> typingIn(String chatId) =>
      _typing.stream.where((t) => t.chatId == chatId);

  @override
  void sendTyping(String chatId, String state) =>
      _socket.emit(SocketEvents.chatTyping, {'chatId': chatId, 'state': state});

  @override
  Future<String?> setMuted(String chatId, bool muted) async {
    final response = await _repository.setMuted(chatId, muted);
    if (!response.success) return response.message ?? chatErrorFallback;
    final row = await _db.chat(chatId);
    if (row != null) {
      final chat = ChatInfo.fromJson(
        Map<String, dynamic>.from(jsonDecode(row.json) as Map),
      );
      await saveChat(chat.copyWith(muted: response.data ?? muted));
    }
    return null;
  }

  @override
  Future<void> saveChat(ChatInfo chat) async {
    // After sign out nothing is written back over the wipe.
    if (_disposed) return;
    await _db.saveChat(chat.id, jsonEncode(chat.toJson()));
  }

  /// Keep server messages, ignoring any the phone already has (AC-10), and
  /// report the newest from others delivered (AC-20).
  Future<void> saveMessages(List<ChatMessage> messages) async {
    if (_disposed) return;
    await _db.saveMessages([
      for (final m in messages)
        if (m.id != null && m.id!.isNotEmpty) _row(m),
    ]);
    _reportDelivered(messages);
  }

  static MessageRowsCompanion _row(ChatMessage m) =>
      MessageRowsCompanion.insert(
        id: m.id!,
        chatId: m.chatId,
        senderId: Value(m.senderId),
        kind: m.kind,
        body: Value(m.text),
        clientId: Value(m.clientId),
        extra: Value(m.extraJson == null ? null : jsonEncode(m.extraJson)),
        // The server's reactions overwrite the phone's each time (AC-23).
        reactions: Value(_reactionsJson(m.reactions)),
        createdAt: m.createdAt.toUtc(),
      );

  static String? _reactionsJson(List<ChatReaction> reactions) =>
      reactions.isEmpty
      ? null
      : jsonEncode([for (final r in reactions) r.toJson()]);

  /// Per message, the newest reaction tap: only its answer is kept, so two
  /// quick taps end on the second (AC-23).
  final _reactionTaps = <String, int>{};

  /// Per message, reaction requests in the order tapped.
  final _reactionQueue = <String, Future<void>>{};

  @override
  Future<String?> react(
    String chatId,
    ChatMessage message,
    String emoji,
  ) async {
    final id = message.id;
    if (id == null || _disposed) return chatErrorFallback;
    final stored = await _db.reactionsOf(id);
    final before = stored == null
        ? message.reactions
        : chatReactionsFrom(_decodeList(stored));
    String? mine;
    for (final r in before) {
      if (r.userId == viewerId) mine = r.emoji;
    }
    final next = mine == emoji ? null : emoji;
    await _db.setReactions(
      id,
      _reactionsJson([
        for (final r in before)
          if (r.userId != viewerId) r,
        if (next != null) ChatReaction(userId: viewerId, emoji: next),
      ]),
    );
    final tap = (_reactionTaps[id] ?? 0) + 1;
    _reactionTaps[id] = tap;
    final answer = Completer<String?>();
    final run = (_reactionQueue[id] ?? Future<void>.value()).then((_) async {
      final response = await _repository.setReaction(chatId, id, next);
      final latest = _reactionTaps[id] == tap;
      final reactions = response.data;
      if (!response.success || reactions == null) {
        if (latest && !_disposed) {
          await _db.setReactions(id, _reactionsJson(before));
        }
        answer.complete(response.message ?? chatErrorFallback);
        return;
      }
      if (latest && !_disposed) {
        await _db.setReactions(id, _reactionsJson(reactions));
      }
      answer.complete(null);
    });
    final queued = run.catchError((Object e) {
      debugPrint('ChatSync: react: $e');
      if (!answer.isCompleted) answer.complete(chatErrorFallback);
    });
    _reactionQueue[id] = queued;
    unawaited(
      queued.whenComplete(() {
        if (identical(_reactionQueue[id], queued)) {
          _reactionQueue.remove(id);
          _reactionTaps.remove(id);
        }
      }),
    );
    return answer.future;
  }

  static Object? _decodeList(String json) {
    try {
      return jsonDecode(json);
    } catch (_) {
      return null;
    }
  }

  @override
  Stream<ChatInfo?> watchChat(String chatId) =>
      _db.watchChat(chatId).map((row) {
        if (row == null) return null;
        try {
          return ChatInfo.fromJson(
            Map<String, dynamic>.from(jsonDecode(row.json) as Map),
          );
        } catch (e) {
          debugPrint('ChatSync: reading chat $chatId: $e');
          return null;
        }
      });

  @override
  Stream<List<ChatMessage>> watchMessages(String chatId) {
    List<MessageRow>? saved;
    List<OutboxRow>? waiting;
    late final StreamController<List<ChatMessage>> controller;
    StreamSubscription<List<MessageRow>>? savedSub;
    StreamSubscription<List<OutboxRow>>? waitingSub;

    void emit() {
      final s = saved;
      final w = waiting;
      if (s == null || w == null) return;
      controller.add(mergeMessages(s, w, viewerId));
    }

    controller = StreamController<List<ChatMessage>>(
      onListen: () {
        savedSub = _db.watchMessages(chatId).listen((rows) {
          saved = rows;
          emit();
        }, onError: controller.addError);
        waitingSub = _db.watchOutbox(chatId).listen((rows) {
          waiting = rows;
          emit();
        }, onError: controller.addError);
      },
      onCancel: () async {
        await savedSub?.cancel();
        await waitingSub?.cancel();
      },
    );
    return controller.stream;
  }

  @override
  Future<String?> refreshChat(String chatId) async {
    final response = await _repository.chat(chatId);
    final chat = response.data;
    if (!response.success || chat == null) {
      return response.message ?? chatErrorFallback;
    }
    await saveChat(chat);
    return null;
  }

  @override
  Future<bool> catchUp(String chatId) =>
      _catchUps[chatId] ??= _catchUp(chatId).whenComplete(() {
        // A block body: returning the removed future would wait on itself.
        _catchUps.remove(chatId);
      });

  /// Pages after the sync cursor until a short page (AC-12), moving the
  /// cursor with each page. A chat with no cursor yet gets its newest page;
  /// earlier ones load as the person scrolls up.
  Future<bool> _catchUp(String chatId) async {
    final connection = _connection;
    void done() {
      // Only if the socket stayed up the whole time.
      if (connection == _connection) _caughtUp.add(chatId);
    }

    var after = await _db.syncedUpTo(chatId);
    if (after == null) {
      final response = await _repository.messages(chatId, limit: _pageSize);
      final messages = response.data;
      if (!response.success || messages == null) return false;
      await saveMessages(messages);
      final ids = [
        for (final m in messages)
          if (m.id != null) m.id!,
      ]..sort();
      if (ids.isNotEmpty) await _advance(chatId, ids.last);
      done();
      return true;
    }
    for (var page = 0; page < _maxCatchUpPages; page++) {
      final response = await _repository.messages(
        chatId,
        after: after,
        limit: _pageSize,
      );
      final messages = response.data;
      if (!response.success || messages == null) return false;
      await saveMessages(messages);
      final last = messages.isEmpty ? null : messages.last.id;
      if (last != null) await _advance(chatId, last);
      if (messages.length < _pageSize || last == null) {
        done();
        return true;
      }
      after = last;
    }
    // Still more after the page cap: the next catch up carries on.
    return false;
  }

  @override
  Future<bool> loadOlder(String chatId) async {
    final before = await _db.oldestMessageId(chatId);
    if (before == null) return false;
    final response = await _repository.messages(
      chatId,
      before: before,
      limit: _pageSize,
    );
    final messages = response.data;
    if (!response.success || messages == null) return true;
    await saveMessages(messages);
    return messages.length >= _pageSize;
  }

  @override
  Future<void> sendText(
    String chatId,
    String text, {
    ChatReplyTo? replyTo,
    List<String> mentions = const [],
  }) async {
    final body = text.trim();
    if (body.isEmpty) return;
    await _db.enqueue(
      clientId: const Uuid().v4(),
      chatId: chatId,
      ownerId: viewerId,
      body: body.length > chatTextMaxLength
          ? body.substring(0, chatTextMaxLength)
          : body,
      extra: _withReply(
        mentions.isEmpty ? null : {'mentions': mentions},
        replyTo,
      ),
      writtenAt: DateTime.now().toUtc(),
    );
    _outbox.kick();
  }

  @override
  Future<void> sendPhoto(
    String chatId, {
    required String path,
    String caption = '',
    int? width,
    int? height,
    ChatReplyTo? replyTo,
  }) async {
    final clientId = const Uuid().v4();
    final kept = await _media?.keepOutboxPhoto(clientId, path) ?? path;
    final words = caption.trim();
    await _db.enqueue(
      clientId: clientId,
      chatId: chatId,
      ownerId: viewerId,
      kind: 'photo',
      body: words.length > chatCaptionMaxLength
          ? words.substring(0, chatCaptionMaxLength)
          : words,
      extra: _withReply({
        'path': kept,
        'width': width,
        'height': height,
      }, replyTo),
      writtenAt: DateTime.now().toUtc(),
    );
    _outbox.kick();
  }

  @override
  Future<void> sendLocation(
    String chatId,
    ChatLocation location, {
    ChatReplyTo? replyTo,
  }) async {
    await _db.enqueue(
      clientId: const Uuid().v4(),
      chatId: chatId,
      ownerId: viewerId,
      kind: 'location',
      body: '',
      extra: _withReply(location.toJson(), replyTo),
      writtenAt: DateTime.now().toUtc(),
    );
    _outbox.kick();
  }

  @override
  Future<void> sendVoice(
    String chatId, {
    required String path,
    required int durationMs,
    List<double> waveform = const [],
    ChatReplyTo? replyTo,
  }) async {
    final clientId = const Uuid().v4();
    final kept =
        await _media?.keepOutboxFile(clientId, path, 'm4a', move: true) ?? path;
    await _db.enqueue(
      clientId: clientId,
      chatId: chatId,
      ownerId: viewerId,
      kind: 'voice',
      body: '',
      extra: _withReply({
        'path': kept,
        'durationMs': durationMs,
        'waveform': waveform,
      }, replyTo),
      writtenAt: DateTime.now().toUtc(),
    );
    _outbox.kick();
  }

  @override
  Future<void> sendVideo(
    String chatId, {
    required String path,
    String? thumbPath,
    String caption = '',
    int? durationMs,
    int? width,
    int? height,
    ChatReplyTo? replyTo,
  }) async {
    final clientId = const Uuid().v4();
    // Both files were made by this app (the shrunk copy and its preview), so
    // they move rather than copy.
    final kept =
        await _media?.keepOutboxFile(clientId, path, 'mp4', move: true) ?? path;
    final keptThumb = thumbPath == null
        ? null
        : await _media?.keepOutboxThumb(clientId, thumbPath) ?? thumbPath;
    final words = caption.trim();
    await _db.enqueue(
      clientId: clientId,
      chatId: chatId,
      ownerId: viewerId,
      kind: 'video',
      body: words.length > chatCaptionMaxLength
          ? words.substring(0, chatCaptionMaxLength)
          : words,
      extra: _withReply({
        'path': kept,
        'thumbPath': keptThumb,
        'durationMs': durationMs,
        'width': width,
        'height': height,
      }, replyTo),
      writtenAt: DateTime.now().toUtc(),
    );
    _outbox.kick();
  }

  @override
  Future<void> retry(String clientId) async {
    // A refused photo, voice note or video uploads again: its token may be
    // what was refused.
    final row = await _db.outboxRow(clientId);
    if (row != null && _mediaKinds.contains(row.kind)) {
      final extra = _extra(row.extra)
        ..remove('mediaToken')
        ..remove('tokenAt');
      await _db.setOutboxExtra(clientId, jsonEncode(extra));
    }
    await _db.markWaiting(clientId);
    _outbox.kick(fresh: true);
  }

  @override
  Future<void> discard(String clientId) async {
    await _db.removeFromOutbox(clientId);
    await _media?.removeOutbox(clientId);
    _progress.remove(clientId)?.dispose();
  }

  @override
  void opened(String chatId) {
    final first = !_open.containsKey(chatId);
    _open[chatId] = (_open[chatId] ?? 0) + 1;
    unawaited(_onSeen?.call(chatId));
    if (first) unawaited(_readNewest(chatId));
  }

  @override
  void closed(String chatId) {
    final count = (_open[chatId] ?? 1) - 1;
    if (count <= 0) {
      _open.remove(chatId);
    } else {
      _open[chatId] = count;
    }
  }

  void dispose() {
    _disposed = true;
    _cleanup?.cancel();
    _outbox.dispose();
    for (final p in _progress.values) {
      p.dispose();
    }
    _progress.clear();
    unawaited(_typing.close());
    unawaited(_changes.close());
    _lifecycle?.dispose();
    for (final sub in _subscriptions) {
      unawaited(sub.cancel());
    }
    _subscriptions.clear();
  }
}

/// Saved messages in server id order (ObjectIds sort as text in time order),
/// then the ones still waiting, in the order written, at the bottom (AC-10,
/// AC-11). A waiting copy the server already saved is left out.
@visibleForTesting
List<ChatMessage> mergeMessages(
  List<MessageRow> saved,
  List<OutboxRow> waiting,
  String viewerId,
) {
  final sorted = [...saved]..sort((a, b) => a.id.compareTo(b.id));
  final savedClientIds = {
    for (final m in sorted)
      if (m.clientId != null) m.clientId!,
  };
  final queued = [...waiting]..sort((a, b) => a.seq.compareTo(b.seq));
  return [
    for (final m in sorted) _savedMessage(m),
    for (final o in queued)
      if (!savedClientIds.contains(o.clientId))
        ChatMessage(
          clientId: o.clientId,
          chatId: o.chatId,
          senderId: o.ownerId,
          kind: o.kind,
          text: o.body,
          media: switch (o.kind) {
            'photo' => _waitingPhoto(o.extra),
            'voice' => _waitingVoice(o.extra),
            'video' => _waitingVideo(o.extra),
            _ => null,
          },
          location: o.kind == 'location'
              ? ChatLocation.fromJson(ChatSync._extra(o.extra))
              : null,
          createdAt: o.writtenAt.toLocal(),
          status: o.failed
              ? ChatMessageStatus.failed
              : ChatMessageStatus.waiting,
          error: o.error,
          replyTo: ChatReplyTo.fromJson(ChatSync._extra(o.extra)['replyTo']),
          mentions: chatIdList(ChatSync._extra(o.extra)['mentions']),
        ),
  ];
}

class _DatabaseOutboxStore implements OutboxStore {
  _DatabaseOutboxStore(this._db, {required this.onSaved});

  final ChatDatabase _db;

  /// Keeps the saved message the way a live one is kept.
  final Future<void> Function(String clientId, ChatMessage message) onSaved;

  @override
  Future<List<OutboxItem>> waiting(String ownerId) async => [
    for (final row in await _db.waiting(ownerId))
      (
        clientId: row.clientId,
        chatId: row.chatId,
        body: row.body,
        kind: row.kind,
        extra: row.extra,
      ),
  ];

  @override
  Future<void> saved(String clientId, ChatMessage message) async {
    await onSaved(clientId, message);
    await _db.removeFromOutbox(clientId);
  }

  @override
  Future<void> failed(String clientId, String error) =>
      _db.markFailed(clientId, error);
}

/// The phone's chat database, opened once someone signs in. Push background
/// code never reads it (drupapp spec 0012).
final chatDatabaseProvider = Provider<ChatDatabase>((ref) {
  final db = ChatDatabase();
  ref.onDispose(db.close);
  return db;
});

/// The phone's chat files (drupapp spec 0012, AC-19).
final chatMediaStoreProvider = Provider<ChatMediaStore>((ref) {
  final repository = ref.watch(chatRepositoryProvider);
  return ChatMediaStore(freshLinks: repository.mediaLinks);
});

/// The chat layer while someone is signed in; null when signed out. Watched
/// from the app root so live messages are saved from the start.
final chatSyncProvider = Provider<ChatSync?>((ref) {
  final userId = ref.watch(currentUserProvider.select((u) => u?.id));
  if (userId == null || userId.isEmpty) return null;
  final sync = ChatSync(
    db: ref.watch(chatDatabaseProvider),
    repository: ref.watch(chatRepositoryProvider),
    socket: ref.watch(socketClientProvider),
    viewerId: userId,
    online: Connectivity().onConnectivityChanged.map(
      (results) => results.any((r) => r != ConnectivityResult.none),
    ),
    onSeen: (chatId) async => (await ChatPushHandler.standard()).clear(chatId),
    pruneNotifications: (cutoff) async =>
        (await ChatPushHandler.standard()).prune(cutoff),
    media: ref.watch(chatMediaStoreProvider),
    pendingReplies: () async => [
      for (final r in await (await ChatPushStore.open()).takePending())
        (chatId: r.chatId, clientId: r.clientId, text: r.text),
    ],
  )..start();
  ref.onDispose(sync.dispose);
  return sync;
});

/// What chat screens read; overridden with a fake in widget tests.
final chatSourceProvider = Provider<ChatSource?>(
  (ref) => ref.watch(chatSyncProvider),
);

/// When unread counts and Chat buttons should read again ([ChatSync.changes]).
/// Null while signed out, so they read nothing then: signing out rebuilds
/// them, and a read with no session only gets a 401. Overridden in widget
/// tests.
final chatChangesProvider = Provider<Stream<void>?>(
  (ref) => ref.watch(chatSyncProvider)?.changes,
);

/// Signing out wipes every chat, message, notification line, waiting reply
/// and chat notification from the phone (drupapp spec 0012, AC-7). Called
/// after the signed in person is cleared, so [ChatSync] is already disposed
/// and writes nothing back.
final chatWipeProvider = Provider<Future<void> Function()>((ref) {
  return () async {
    // Reading it now rebuilds it for the signed out state, which disposes the
    // old one first, so a catch up still on its way writes nothing back.
    ref.read(chatSyncProvider);
    try {
      await ref.read(chatDatabaseProvider).wipe();
    } catch (e) {
      debugPrint('Wiping chats failed: $e');
    }
    await ref.read(chatMediaStoreProvider).wipe();
    try {
      await (await ChatPushHandler.standard()).clearAll();
    } catch (e) {
      debugPrint('Clearing chat notifications failed: $e');
    }
  };
});

ChatMessage _savedMessage(MessageRow m) {
  final extra = ChatSync._extra(m.extra);
  return ChatMessage(
    id: m.id,
    clientId: m.clientId,
    chatId: m.chatId,
    senderId: m.senderId,
    kind: m.kind,
    text: m.body,
    media: ChatMedia.fromJson(extra['media']),
    location: ChatLocation.fromJson(extra['location']),
    createdAt: m.createdAt.toLocal(),
    replyTo: ChatReplyTo.fromJson(extra['replyTo']),
    mentions: chatIdList(extra['mentions']),
    reactions: m.reactions == null
        ? const []
        : chatReactionsFrom(ChatSync._decodeList(m.reactions!)),
  );
}

/// The kinds that carry a file, uploaded before their message (AC-18).
const _mediaKinds = {'photo', 'voice', 'video'};

/// A waiting video, shown by its preview image on this phone.
ChatMedia? _waitingVideo(String? extraJson) {
  final extra = ChatSync._extra(extraJson);
  final path = extra['path'] as String?;
  if (path == null) return null;
  return ChatMedia(
    localPath: path,
    thumbPath: extra['thumbPath'] as String?,
    format: 'mp4',
    durationMs: (extra['durationMs'] as num?)?.toInt(),
    width: (extra['width'] as num?)?.toInt(),
    height: (extra['height'] as num?)?.toInt(),
  );
}

/// A waiting voice note, played from its file on this phone.
ChatMedia? _waitingVoice(String? extraJson) {
  final extra = ChatSync._extra(extraJson);
  final path = extra['path'] as String?;
  if (path == null) return null;
  return ChatMedia(
    localPath: path,
    format: 'm4a',
    durationMs: (extra['durationMs'] as num?)?.toInt(),
    waveform: chatWaveform(extra['waveform']),
  );
}

/// A waiting photo, shown from its file on this phone.
ChatMedia? _waitingPhoto(String? extraJson) {
  final extra = ChatSync._extra(extraJson);
  final path = extra['path'] as String?;
  if (path == null) return null;
  return ChatMedia(
    localPath: path,
    format: 'jpg',
    width: extra['width'] as int?,
    height: extra['height'] as int?,
  );
}
