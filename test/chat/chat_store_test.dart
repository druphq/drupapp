import 'package:dio/dio.dart';
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:drup/data/api/api_service.dart';
import 'package:drup/features/chat/model/chat.dart';
import 'package:drup/features/chat/provider/chat_sync.dart';
import 'package:drup/features/chat/repository/chat_repository.dart';
import 'package:drup/features/chat/service/chat_database.dart';
import 'package:drup/network/socket_client.dart';
import 'package:flutter_test/flutter_test.dart';

/// The phone's chat store (drupapp spec 0012): no message twice (AC-10), a
/// waiting message merges into the saved one by `clientId` (AC-9), saved
/// messages in server id order with waiting ones at the bottom (AC-10,
/// AC-11), and catch up after the newest message (AC-12).
void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late ChatDatabase db;
  late _FakeRepo repo;
  late ChatSync sync;

  setUp(() {
    db = ChatDatabase(NativeDatabase.memory());
    repo = _FakeRepo();
    sync = ChatSync(
      db: db,
      repository: repo,
      socket: SocketClient.instance,
      viewerId: 'me',
    );
  });

  tearDown(() async {
    sync.dispose();
    await db.close();
  });

  Map<String, dynamic> wire(String id, {String? clientId, String? sender}) => {
    'id': id,
    'senderId': sender ?? 'driver',
    'kind': 'text',
    'text': 'message $id',
    'clientId': ?clientId,
    'createdAt': '2026-12-25T10:00:00.000Z',
  };

  ChatSocketEvent messageEvent(Map<String, dynamic> message) =>
      ChatSocketEvent('chat:message', {'chatId': 'c1', 'message': message});

  test('the same message twice is kept once', () async {
    await sync.handleEvent(messageEvent(wire('a1')));
    await sync.handleEvent(messageEvent(wire('a1')));

    final messages = await sync.watchMessages('c1').first;
    expect(messages.map((m) => m.id), ['a1']);
  });

  test(
    'a waiting message becomes the saved one when its echo arrives',
    () async {
      await sync.sendText('c1', 'hello');
      final waiting = await sync.watchMessages('c1').first;
      expect(waiting.single.status, ChatMessageStatus.waiting);
      final clientId = waiting.single.clientId!;

      // The socket echo can beat the POST's own answer.
      await sync.handleEvent(
        messageEvent(wire('b1', clientId: clientId, sender: 'me')),
      );

      final messages = await sync.watchMessages('c1').first;
      expect(messages, hasLength(1));
      expect(messages.single.id, 'b1');
      expect(messages.single.status, ChatMessageStatus.sent);
      expect(await db.outboxRow(clientId), isNull);
    },
  );

  test(
    'saved messages follow server ids, waiting ones stay at the bottom',
    () async {
      await sync.handleEvent(messageEvent(wire('a3')));
      await sync.sendText('c1', 'written offline');
      await sync.handleEvent(messageEvent(wire('a1')));
      // Arrives after the waiting message was written, but sorts above it.
      await sync.handleEvent(messageEvent(wire('a5')));

      final messages = await sync.watchMessages('c1').first;
      expect(messages.map((m) => m.id), ['a1', 'a3', 'a5', null]);
      expect(messages.last.text, 'written offline');
    },
  );

  test('messages longer than 2000 characters are cut to 2000', () async {
    await sync.sendText('c1', 'x' * 2100);
    final messages = await sync.watchMessages('c1').first;
    expect(messages.single.text, hasLength(chatTextMaxLength));
  });

  test('an empty phone asks for the newest page without a cursor', () async {
    repo.pages = [
      [wire('a2'), wire('a1')],
    ];
    await sync.catchUp('c1');

    expect(repo.calls, [(after: null, before: null)]);
    final messages = await sync.watchMessages('c1').first;
    expect(messages.map((m) => m.id), ['a1', 'a2']);
  });

  test('catch up pages after the newest message until a short page', () async {
    await sync.handleEvent(messageEvent(wire('a00')));
    repo.pages = [
      [for (var i = 1; i <= 50; i++) wire('b${i.toString().padLeft(2, '0')}')],
      [wire('c1'), wire('c2')],
    ];

    await sync.catchUp('c1');

    expect(repo.calls, [
      (after: 'a00', before: null),
      (after: 'b50', before: null),
    ]);
    final messages = await sync.watchMessages('c1').first;
    expect(messages, hasLength(53));
  });

  test('two catch ups at once share one request', () async {
    repo.pages = [
      [wire('a1')],
    ];
    await Future.wait([sync.catchUp('c1'), sync.catchUp('c1')]);
    expect(repo.calls, hasLength(1));
  });

  test('chat:updated reads a known chat again', () async {
    await sync.saveChat(
      const ChatInfo(id: 'c1', kind: 'direct', rideId: 'r1', sendOpen: true),
    );
    repo.chatReply = const ChatInfo(
      id: 'c1',
      kind: 'direct',
      rideId: 'r1',
      sendOpen: false,
    );

    await sync.handleEvent(
      const ChatSocketEvent('chat:updated', {'chatId': 'c1'}),
    );

    final chat = await sync.watchChat('c1').first;
    expect(chat?.sendOpen, isFalse);
  });

  test('chat:updated for an unknown chat reads nothing', () async {
    await sync.handleEvent(
      const ChatSocketEvent('chat:updated', {'chatId': 'zz'}),
    );
    expect(repo.chatReads, 0);
  });

  test('a refused message can be retried or deleted', () async {
    await sync.sendText('c1', 'hello');
    final clientId = (await sync.watchMessages('c1').first).single.clientId!;
    await db.markFailed(clientId, 'This chat has closed.');

    var messages = await sync.watchMessages('c1').first;
    expect(messages.single.status, ChatMessageStatus.failed);
    expect(messages.single.error, 'This chat has closed.');

    await sync.retry(clientId);
    messages = await sync.watchMessages('c1').first;
    expect(messages.single.status, ChatMessageStatus.waiting);

    await sync.discard(clientId);
    expect(await sync.watchMessages('c1').first, isEmpty);
  });
}

class _FakeRepo extends ChatRepository {
  _FakeRepo() : super(apiService: ApiService.withDio(Dio()));

  List<List<Map<String, dynamic>>> pages = [];
  final calls = <({String? after, String? before})>[];
  ChatInfo? chatReply;
  int chatReads = 0;

  @override
  Future<ApiResponse<List<ChatMessage>>> messages(
    String chatId, {
    String? after,
    String? before,
    int limit = 50,
  }) async {
    calls.add((after: after, before: before));
    final page = pages.isEmpty ? <Map<String, dynamic>>[] : pages.removeAt(0);
    return ApiResponse.success(
      data: [
        for (final m in page) ChatMessage.fromJson({'chatId': chatId, ...m}),
      ],
    );
  }

  @override
  Future<ApiResponse<ChatInfo>> chat(String chatId) async {
    chatReads++;
    final reply = chatReply;
    return reply == null
        ? ApiResponse.failure(message: chatErrorFallback)
        : ApiResponse.success(data: reply);
  }

  /// Sends never get an answer here, so messages stay waiting.
  @override
  Future<ChatSendResult> sendText(
    String chatId, {
    required String clientId,
    required String text,
  }) async => const ChatSendRetryLater();
}
