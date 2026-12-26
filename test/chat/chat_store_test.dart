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
  TestWidgetsFlutterBinding.ensureInitialized();
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late ChatDatabase db;
  late _FakeRepo repo;
  late ChatSync sync;
  late List<String> seen;
  late List<({String chatId, String clientId, String text})> pending;

  setUp(() {
    db = ChatDatabase(NativeDatabase.memory());
    repo = _FakeRepo();
    seen = [];
    pending = [];
    sync = ChatSync(
      db: db,
      repository: repo,
      socket: SocketClient.instance,
      viewerId: 'me',
      onSeen: (chatId) async => seen.add(chatId),
      pendingReplies: () async => pending,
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

  test('catch up pages after the cursor until a short page', () async {
    repo.pages = [
      [wire('a00')],
    ];
    await sync.catchUp('c1');
    repo.pages = [
      [for (var i = 1; i <= 50; i++) wire('b${i.toString().padLeft(2, '0')}')],
      [wire('c1'), wire('c2')],
    ];

    await sync.catchUp('c1');

    expect(repo.calls.skip(1), [
      (after: 'a00', before: null),
      (after: 'b50', before: null),
    ]);
    final messages = await sync.watchMessages('c1').first;
    expect(messages, hasLength(53));
  });

  test('a live message never hides messages missed before it', () async {
    repo.pages = [
      [wire('a1')],
    ];
    await sync.catchUp('c1');
    // The socket dropped: the driver sent a2 and a3 meanwhile, then a4
    // arrives live once it is back.
    sync.connectionChanged(false);
    repo.pages = [
      [wire('a2'), wire('a3'), wire('a4')],
    ];

    await sync.handleEvent(messageEvent(wire('a4')));
    await sync.catchUp('c1');

    expect(repo.calls.last, (after: 'a1', before: null));
    final messages = await sync.watchMessages('c1').first;
    expect(messages.map((m) => m.id), ['a1', 'a2', 'a3', 'a4']);
  });

  test('a failed catch up leaves the cursor where it was', () async {
    repo.pages = [
      [wire('a1')],
    ];
    await sync.catchUp('c1');
    sync.connectionChanged(false);
    repo.fail = true;

    await sync.handleEvent(messageEvent(wire('a4')));
    expect(await sync.catchUp('c1'), isFalse);

    repo.fail = false;
    repo.pages = [
      [wire('a2'), wire('a3'), wire('a4')],
    ];
    expect(await sync.catchUp('c1'), isTrue);
    expect(repo.calls.last, (after: 'a1', before: null));
    final messages = await sync.watchMessages('c1').first;
    expect(messages.map((m) => m.id), ['a1', 'a2', 'a3', 'a4']);
  });

  test('while caught up, a live message moves the cursor on', () async {
    repo.pages = [
      [wire('a1')],
    ];
    await sync.catchUp('c1');
    await sync.handleEvent(messageEvent(wire('a2')));
    repo.pages = [
      [wire('a3')],
    ];

    await sync.catchUp('c1');

    expect(repo.calls.last, (after: 'a2', before: null));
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

  group('slice 2', () {
    Map<String, dynamic> receipt(String? delivered, String? read) => {
      'chatId': 'c1',
      'userId': 'driver',
      'deliveredUpTo': delivered,
      'readUpTo': read,
    };

    test('a receipt moves the member forward when the phone has it', () async {
      await sync.saveChat(_chat());
      await sync.handleEvent(messageEvent(wire('a1', sender: 'me')));
      await sync.handleEvent(
        ChatSocketEvent('chat:receipt', receipt('a1', 'a1')),
      );

      final driver = (await sync.watchChat('c1').first)!.otherMember('me')!;
      expect(driver.deliveredUpTo, 'a1');
      expect(driver.readUpTo, 'a1');
    });

    test('a receipt for a message the phone lacks is ignored', () async {
      await sync.saveChat(_chat());
      await sync.handleEvent(
        ChatSocketEvent('chat:receipt', receipt('zz', null)),
      );
      final driver = (await sync.watchChat('c1').first)!.otherMember('me')!;
      expect(driver.deliveredUpTo, isNull);
    });

    test('the newest message from others is reported delivered once', () async {
      await sync.handleEvent(messageEvent(wire('a1')));
      await sync.handleEvent(messageEvent(wire('a2')));
      await sync.handleEvent(messageEvent(wire('a2')));
      await sync.handleEvent(messageEvent(wire('a3', sender: 'me')));
      // An older one arriving late reports nothing new.
      await sync.handleEvent(messageEvent(wire('a0')));

      expect(repo.delivered, [('c1', 'a1'), ('c1', 'a2')]);
    });

    test(
      'read is sent once per position and clears the notification',
      () async {
        await sync.markRead('c1', 'a2');
        await sync.markRead('c1', 'a2');
        await sync.markRead('c1', 'a1');
        expect(repo.read, [('c1', 'a2')]);
        expect(seen, ['c1']);

        // Read covers delivered: an older delivered report is skipped.
        await sync.handleEvent(messageEvent(wire('a2')));
        expect(repo.delivered, isEmpty);
      },
    );

    test(
      'a report that failed goes again when the connection is back',
      () async {
        repo.positionsTaken = false;
        await sync.markRead('c1', 'a2');
        await sync.markRead('c1', 'a2');
        expect(repo.read, [('c1', 'a2')]);

        repo.positionsTaken = true;
        sync.connectionChanged(true);
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(repo.read, [('c1', 'a2'), ('c1', 'a2')]);

        // Now the server has it: nothing more.
        sync.connectionChanged(true);
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(repo.read, hasLength(2));
      },
    );

    test(
      'a reply written while the app was away joins on coming back',
      () async {
        sync.start();
        await Future<void>.delayed(const Duration(milliseconds: 20));
        pending = [(chatId: 'c1', clientId: 'reply-2', text: 'Coming')];

        sync.connectionChanged(true);
        await Future<void>.delayed(const Duration(milliseconds: 50));

        final messages = await sync.watchMessages('c1').first;
        expect(messages.map((m) => m.clientId), contains('reply-2'));
      },
    );

    test('opening a chat clears its notification', () {
      sync.opened('c1');
      expect(seen, ['c1']);
    });

    test(
      "others' typing reaches the chat; the phone's own is ignored",
      () async {
        final typing = <String>[];
        final sub = sync.typingIn('c1').listen((t) => typing.add(t.state));
        await sync.handleEvent(
          const ChatSocketEvent('chat:typing', {
            'chatId': 'c1',
            'userId': 'driver',
            'firstName': 'Tunde',
            'state': 'typing',
          }),
        );
        await sync.handleEvent(
          const ChatSocketEvent('chat:typing', {
            'chatId': 'c1',
            'userId': 'me',
            'state': 'typing',
          }),
        );
        await sync.handleEvent(
          const ChatSocketEvent('chat:typing', {
            'chatId': 'other',
            'userId': 'driver',
            'state': 'typing',
          }),
        );
        await Future<void>.delayed(Duration.zero);
        expect(typing, ['typing']);
        await sub.cancel();
      },
    );

    test('mute updates the phone copy, or says why not', () async {
      await sync.saveChat(_chat());
      expect(await sync.setMuted('c1', true), isNull);
      expect((await sync.watchChat('c1').first)!.muted, isTrue);

      repo.muteRefused = true;
      expect(
        await sync.setMuted('c1', false),
        "Chat isn't available right now.",
      );
      expect((await sync.watchChat('c1').first)!.muted, isTrue);
    });

    test(
      'replies written in a notification join the outbox on start',
      () async {
        pending = [(chatId: 'c1', clientId: 'reply-1', text: 'Coming')];
        sync.start();
        await Future<void>.delayed(const Duration(milliseconds: 50));

        final messages = await sync.watchMessages('c1').first;
        expect(messages.single.clientId, 'reply-1');
        expect(messages.single.text, 'Coming');
        expect(messages.single.status, ChatMessageStatus.waiting);
      },
    );
  });

  group('slice 3', () {
    ChatMessage message(String id, DateTime createdAt, {String chat = 'c1'}) =>
        ChatMessage(
          id: id,
          clientId: null,
          chatId: chat,
          senderId: 'driver',
          kind: 'text',
          text: 'message $id',
          createdAt: createdAt,
        );

    test('changes fire for any message, yours included (it moves the Chats '
        'list), this person reading on any phone, and a chat update', () async {
      var count = 0;
      final sub = sync.changes.listen((_) => count++);

      await sync.handleEvent(messageEvent(wire('a1')));
      await Future<void>.delayed(Duration.zero);
      expect(count, 1);

      // Your own message, from this phone or another, moves the list too.
      await sync.handleEvent(messageEvent(wire('a2', sender: 'me')));
      await Future<void>.delayed(Duration.zero);
      expect(count, 2);

      await sync.handleEvent(
        ChatSocketEvent('chat:receipt', {
          'chatId': 'c1',
          'userId': 'me',
          'readUpTo': 'a1',
        }),
      );
      await sync.handleEvent(
        ChatSocketEvent('chat:receipt', {
          'chatId': 'c1',
          'userId': 'driver',
          'readUpTo': 'a2',
        }),
      );
      await Future<void>.delayed(Duration.zero);
      // Yours lowers your counts; theirs moves the ticks on the list.
      expect(count, 4);

      await sync.handleEvent(ChatSocketEvent('chat:updated', {'chatId': 'c1'}));
      await Future<void>.delayed(Duration.zero);
      expect(count, 5);

      // Reading here counts too, once the server takes it.
      await sync.markRead('c1', 'a2');
      await Future<void>.delayed(Duration.zero);
      expect(count, 6);
      await sub.cancel();
    });

    test('cleanup deletes messages over 30 days old by the server time, and '
        'chats past expiresAt with everything of theirs (AC-7)', () async {
      final now = DateTime.now().toUtc();
      await sync.saveChat(
        ChatInfo(
          id: 'old',
          kind: 'direct',
          rideId: 'r1',
          expiresAt: now.subtract(const Duration(minutes: 1)),
        ),
      );
      await sync.saveChat(
        ChatInfo(
          id: 'c1',
          kind: 'direct',
          rideId: 'r2',
          expiresAt: now.add(const Duration(days: 3)),
        ),
      );
      await sync.saveMessages([
        message('a1', now.subtract(const Duration(days: 31))),
        message('a2', now.subtract(const Duration(days: 29))),
        message('b1', now.subtract(const Duration(days: 2)), chat: 'old'),
      ]);
      await db.advanceSyncedUpTo('old', 'b1');
      await db.enqueue(
        clientId: 'w1',
        chatId: 'old',
        ownerId: 'me',
        body: 'still waiting',
        writtenAt: now,
      );

      await sync.cleanUp();

      expect((await sync.watchMessages('c1').first).map((m) => m.id), ['a2']);
      expect(await sync.watchMessages('old').first, isEmpty);
      expect(await db.chat('old'), isNull);
      expect(await db.chat('c1'), isNotNull);
      expect(await db.syncedUpTo('old'), isNull);
      // Its notification lines go too.
      expect(seen, contains('old'));
    });

    test('cleanup runs when the app starts and again on its timer, every '
        '24 hours in the app', () async {
      expect(ChatSync.cleanupEvery, const Duration(hours: 24));
      var clock = DateTime.now().toUtc();
      final timed = ChatSync(
        db: db,
        repository: repo,
        socket: SocketClient.instance,
        viewerId: 'me',
        clock: () => clock,
        cleanupEvery: const Duration(milliseconds: 50),
      );
      addTearDown(timed.dispose);
      await timed.saveMessages([
        message('a1', clock.subtract(const Duration(days: 31))),
        message('a2', clock.subtract(const Duration(days: 29, hours: 23))),
      ]);
      Future<List<String?>> ids() async => [
        for (final m in await timed.watchMessages('c1').first) m.id,
      ];

      timed.start();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(await ids(), ['a2']);

      // A day later, the next run takes the one that has now passed 30 days.
      clock = clock.add(const Duration(days: 1));
      await Future<void>.delayed(const Duration(milliseconds: 120));
      expect(await ids(), isEmpty);
    });

    test('the wipe empties every table, and a disposed sync writes nothing '
        'back', () async {
      await sync.saveChat(
        const ChatInfo(id: 'c1', kind: 'direct', rideId: 'r'),
      );
      await sync.handleEvent(messageEvent(wire('a1')));
      await sync.sendText('c1', 'waiting');

      sync.dispose();
      await db.wipe();
      await sync.handleEvent(messageEvent(wire('a2')));
      await sync.saveChat(
        const ChatInfo(id: 'c2', kind: 'direct', rideId: 'r'),
      );

      expect(await db.chat('c1'), isNull);
      expect(await db.chat('c2'), isNull);
      expect(await db.select(db.messageRows).get(), isEmpty);
      expect(await db.select(db.outboxRows).get(), isEmpty);
      expect(await db.syncedUpTo('c1'), isNull);
    });
  });
}

ChatInfo _chat() => ChatInfo(
  id: 'c1',
  kind: 'direct',
  rideId: 'r1',
  sendOpen: true,
  members: [
    ChatMember(userId: 'me', role: 'rider', joinedAt: DateTime(2026)),
    ChatMember(userId: 'driver', role: 'driver', joinedAt: DateTime(2026)),
  ],
);

class _FakeRepo extends ChatRepository {
  _FakeRepo() : super(apiService: ApiService.withDio(Dio()));

  List<List<Map<String, dynamic>>> pages = [];
  final calls = <({String? after, String? before})>[];
  ChatInfo? chatReply;
  int chatReads = 0;
  bool fail = false;

  @override
  Future<ApiResponse<List<ChatMessage>>> messages(
    String chatId, {
    String? after,
    String? before,
    int limit = 50,
  }) async {
    calls.add((after: after, before: before));
    if (fail) return ApiResponse.failure(message: chatErrorFallback);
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

  final delivered = <(String, String)>[];
  final read = <(String, String)>[];
  bool muteRefused = false;

  /// Whether position reports reach the server.
  bool positionsTaken = true;

  @override
  Future<bool> markDelivered(String chatId, String upTo) async {
    delivered.add((chatId, upTo));
    return positionsTaken;
  }

  @override
  Future<bool> markRead(String chatId, String upTo) async {
    read.add((chatId, upTo));
    return positionsTaken;
  }

  @override
  Future<ApiResponse<bool>> setMuted(String chatId, bool muted) async =>
      muteRefused
      ? ApiResponse.failure(message: "Chat isn't available right now.")
      : ApiResponse.success(data: muted);

  /// Sends never get an answer here, so messages stay waiting.
  @override
  Future<ChatSendResult> sendText(
    String chatId, {
    required String clientId,
    required String text,
    String? replyTo,
    List<String> mentions = const [],
  }) async => const ChatSendRetryLater();
}
