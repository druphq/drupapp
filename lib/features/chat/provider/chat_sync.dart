import 'dart:async';
import 'dart:convert';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drup/di/providers.dart';
import 'package:drup/features/auth/provider/auth_notifier.dart';
import 'package:drup/features/chat/model/chat.dart';
import 'package:drup/features/chat/repository/chat_repository.dart';
import 'package:drup/features/chat/service/chat_database.dart';
import 'package:drup/features/chat/service/chat_outbox.dart';
import 'package:drup/network/socket_client.dart';
import 'package:drup/network/socket_events.dart';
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

  /// Fetch messages after the newest one the phone has (AC-12).
  Future<void> catchUp(String chatId);

  /// Fetch messages before the oldest one the phone has. False once there
  /// are no more.
  Future<bool> loadOlder(String chatId);

  /// Write a text message: it shows at once with a clock icon (AC-9).
  Future<void> sendText(String chatId, String text);

  /// Try a refused message again (AC-11).
  Future<void> retry(String clientId);

  /// Delete a refused message from this phone (AC-11).
  Future<void> discard(String clientId);

  /// A chat screen opened or closed; open chats catch up when the socket
  /// reconnects or the app comes back (AC-12).
  void opened(String chatId);
  void closed(String chatId);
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
  }) : _db = db,
       _repository = repository,
       _socket = socket,
       _onlineChanges = online {
    _outbox = ChatOutbox(
      store: _DatabaseOutboxStore(db),
      ownerId: viewerId,
      send: (item) => _repository.sendText(
        item.chatId,
        clientId: item.clientId,
        text: item.body,
      ),
    );
  }

  final ChatDatabase _db;
  final ChatRepository _repository;
  final SocketClient _socket;
  final Stream<bool>? _onlineChanges;
  late final ChatOutbox _outbox;

  @override
  final String viewerId;

  static const _pageSize = 50;

  /// Catching up a chat that has been away a long time stops after this
  /// many pages; the next catch up carries on from there.
  static const _maxCatchUpPages = 20;

  final _open = <String, int>{};
  final _catchUps = <String, Future<void>>{};
  final _subscriptions = <StreamSubscription<Object?>>[];
  AppLifecycleListener? _lifecycle;
  bool _started = false;

  void start() {
    if (_started) return;
    _started = true;
    _subscriptions.add(_socket.onChatEvent.listen(handleEvent));
    _subscriptions.add(
      _socket.onConnectionChange.listen((connected) {
        if (connected) _comeBack();
      }),
    );
    final online = _onlineChanges;
    if (online != null) {
      _subscriptions.add(online.listen(_outbox.setOnline));
    }
    _lifecycle = AppLifecycleListener(onResume: _comeBack);
    // Anything left waiting from before the app closed sends now.
    _outbox.kick(fresh: true);
  }

  /// The connection or the app came back: send what waits and catch up the
  /// open chats (AC-11, AC-12). `onConnect` and `onReconnect` both fire, so
  /// catch ups already running are shared, not repeated.
  void _comeBack() {
    _outbox.kick(fresh: true);
    for (final chatId in _open.keys.toList()) {
      unawaited(catchUp(chatId));
      unawaited(refreshChat(chatId));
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
          await saveMessages([
            ChatMessage.fromJson({
              'chatId': chatId,
              ...Map<String, dynamic>.from(message),
            }),
          ]);
        case SocketEvents.chatUpdated:
          if (_open.containsKey(chatId) || await _db.chat(chatId) != null) {
            await refreshChat(chatId);
          }
      }
    } catch (e) {
      debugPrint('ChatSync: ${event.type}: $e');
    }
  }

  @override
  Future<void> saveChat(ChatInfo chat) =>
      _db.saveChat(chat.id, jsonEncode(chat.toJson()));

  /// Keep server messages, ignoring any the phone already has (AC-10).
  Future<void> saveMessages(List<ChatMessage> messages) => _db.saveMessages([
    for (final m in messages)
      if (m.id != null && m.id!.isNotEmpty) _row(m),
  ]);

  static MessageRowsCompanion _row(ChatMessage m) =>
      MessageRowsCompanion.insert(
        id: m.id!,
        chatId: m.chatId,
        senderId: Value(m.senderId),
        kind: m.kind,
        body: Value(m.text),
        clientId: Value(m.clientId),
        createdAt: m.createdAt.toUtc(),
      );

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
  Future<void> catchUp(String chatId) =>
      _catchUps[chatId] ??= _catchUp(chatId).whenComplete(() {
        // A block body: returning the removed future would wait on itself.
        _catchUps.remove(chatId);
      });

  Future<void> _catchUp(String chatId) async {
    var after = await _db.newestMessageId(chatId);
    if (after == null) {
      // Nothing on the phone yet: the newest page, and earlier ones load as
      // the person scrolls up.
      final response = await _repository.messages(chatId, limit: _pageSize);
      if (response.success) await saveMessages(response.data ?? const []);
      return;
    }
    for (var page = 0; page < _maxCatchUpPages; page++) {
      final response = await _repository.messages(
        chatId,
        after: after,
        limit: _pageSize,
      );
      final messages = response.data;
      if (!response.success || messages == null) return;
      await saveMessages(messages);
      if (messages.length < _pageSize) return;
      after = messages.last.id;
      if (after == null) return;
    }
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
  Future<void> sendText(String chatId, String text) async {
    final body = text.trim();
    if (body.isEmpty) return;
    await _db.enqueue(
      clientId: const Uuid().v4(),
      chatId: chatId,
      ownerId: viewerId,
      body: body.length > chatTextMaxLength
          ? body.substring(0, chatTextMaxLength)
          : body,
      writtenAt: DateTime.now().toUtc(),
    );
    _outbox.kick();
  }

  @override
  Future<void> retry(String clientId) async {
    await _db.markWaiting(clientId);
    _outbox.kick(fresh: true);
  }

  @override
  Future<void> discard(String clientId) => _db.removeFromOutbox(clientId);

  @override
  void opened(String chatId) => _open[chatId] = (_open[chatId] ?? 0) + 1;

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
    _outbox.dispose();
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
    for (final m in sorted)
      ChatMessage(
        id: m.id,
        clientId: m.clientId,
        chatId: m.chatId,
        senderId: m.senderId,
        kind: m.kind,
        text: m.body,
        createdAt: m.createdAt.toLocal(),
      ),
    for (final o in queued)
      if (!savedClientIds.contains(o.clientId))
        ChatMessage(
          clientId: o.clientId,
          chatId: o.chatId,
          senderId: o.ownerId,
          kind: o.kind,
          text: o.body,
          createdAt: o.writtenAt.toLocal(),
          status: o.failed
              ? ChatMessageStatus.failed
              : ChatMessageStatus.waiting,
          error: o.error,
        ),
  ];
}

class _DatabaseOutboxStore implements OutboxStore {
  _DatabaseOutboxStore(this._db);

  final ChatDatabase _db;

  @override
  Future<List<OutboxItem>> waiting(String ownerId) async => [
    for (final row in await _db.waiting(ownerId))
      (clientId: row.clientId, chatId: row.chatId, body: row.body),
  ];

  @override
  Future<void> saved(String clientId, ChatMessage message) async {
    if (message.id != null && message.id!.isNotEmpty) {
      await _db.saveMessages([ChatSync._row(message)]);
    }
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
  )..start();
  ref.onDispose(sync.dispose);
  return sync;
});

/// What chat screens read; overridden with a fake in widget tests.
final chatSourceProvider = Provider<ChatSource?>(
  (ref) => ref.watch(chatSyncProvider),
);
