import 'dart:async';

import 'package:dio/dio.dart';
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:drup/data/api/api_service.dart';
import 'package:drup/features/chat/model/chat.dart';
import 'package:drup/features/chat/model/quick_replies.dart';
import 'package:drup/features/chat/provider/chat_sync.dart';
import 'package:drup/features/chat/repository/chat_repository.dart';
import 'package:drup/features/chat/service/chat_database.dart';
import 'package:drup/network/socket_client.dart';
import 'package:drup/network/socket_events.dart';
import 'package:flutter_test/flutter_test.dart';

/// Replies and reactions on the phone (drupapp spec 0012, slice 7): the
/// quote a reply carries (AC-22), reactions kept in step from every page,
/// `chat:reaction` and the newest page on open (AC-23), and the driver's
/// one tap replies (AC-24).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  group('the model', () {
    test('the six reactions match the server, ❤️ included', () {
      expect(chatReactions, hasLength(6));
      expect(chatReactions[1], '\u2764\uFE0F');
    });

    test('reactions from JSON keep one per person and only the six', () {
      final reactions = chatReactionsFrom([
        {'userId': 'a', 'emoji': '👍'},
        {'userId': 'a', 'emoji': '❤️'},
        {'userId': 'b', 'emoji': '🔥'},
        {'userId': 'c', 'emoji': '❤️'},
        'nonsense',
      ]);
      expect(reactions, const [
        ChatReaction(userId: 'a', emoji: '👍'),
        ChatReaction(userId: 'c', emoji: '❤️'),
      ]);
      expect(
        chatReactionCounts([
          ...reactions,
          const ChatReaction(userId: 'd', emoji: '👍'),
        ]),
        [(emoji: '👍', count: 2), (emoji: '❤️', count: 1)],
      );
    });

    test('a message reads its quote and reactions from the server', () {
      final message = ChatMessage.fromJson({
        'id': 'm2',
        'chatId': 'c1',
        'senderId': 'd1',
        'kind': 'text',
        'text': 'By gate 4',
        'createdAt': '2026-12-26T10:00:00.000Z',
        'replyTo': {
          'messageId': 'm1',
          'senderId': 'me',
          'senderName': 'Ada',
          'kind': 'text',
          'text': 'call me on •••',
        },
        'reactions': [
          {'userId': 'me', 'emoji': '👍'},
        ],
      });
      expect(message.replyTo?.messageId, 'm1');
      expect(message.replyTo?.text, 'call me on •••');
      expect(message.reactionOf('me'), '👍');
      expect(message.reactionOf('d1'), isNull);
    });

    test('only a saved message that is not a notice can be quoted', () {
      final at = DateTime(2026, 12, 26);
      ChatMessage m(String kind, {String? id = 'm1', String? text}) =>
          ChatMessage(
            id: id,
            clientId: 'x',
            chatId: 'c1',
            senderId: kind == 'system' ? null : 'd1',
            kind: kind,
            text: text,
            createdAt: at,
          );
      expect(ChatReplyTo.of(m('text', id: null, text: 'hi')), isNull);
      expect(ChatReplyTo.of(m('system', text: 'Ada joined')), isNull);
      expect(ChatReplyTo.of(m('voice'))?.text, isNull);
      final long = ChatReplyTo.of(m('text', text: '😀' * 250));
      expect(long?.text?.runes.length, 200);
    });

    test('the driver chips are the four from the spec', () {
      expect(chatQuickReplies, [
        "I'm here",
        'On my way',
        'Running 5 minutes late',
        'Where exactly are you?',
      ]);
    });
  });

  group('the sync layer', () {
    late ChatDatabase db;
    late _Repo repo;
    late ChatSync sync;

    setUp(() {
      db = ChatDatabase(NativeDatabase.memory());
      repo = _Repo();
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

    Map<String, dynamic> wire(
      String id, {
      List<Map<String, dynamic>> reactions = const [],
    }) => {
      'id': id,
      'senderId': 'd1',
      'kind': 'text',
      'text': 'message $id',
      'clientId': 'client-$id',
      'createdAt': '2026-12-26T10:00:00.000Z',
      'reactions': reactions,
    };

    Future<ChatMessage> held(String id) async =>
        (await sync.watchMessages('c1').first).firstWhere((m) => m.id == id);

    test('every page read overwrites the reactions of messages held, '
        'clearing them too', () async {
      await sync.saveMessages([
        ChatMessage.fromJson({
          'chatId': 'c1',
          ...wire(
            'a1',
            reactions: [
              {'userId': 'd1', 'emoji': '😂'},
            ],
          ),
        }),
      ]);
      expect((await held('a1')).reactions, hasLength(1));

      await sync.saveMessages([
        ChatMessage.fromJson({
          'chatId': 'c1',
          ...wire(
            'a1',
            reactions: [
              {'userId': 'me', 'emoji': '🙏'},
            ],
          ),
        }),
      ]);
      expect((await held('a1')).reactions, const [
        ChatReaction(userId: 'me', emoji: '🙏'),
      ]);

      await sync.saveMessages([
        ChatMessage.fromJson({'chatId': 'c1', ...wire('a1')}),
      ]);
      expect((await held('a1')).reactions, isEmpty);
    });

    test('chat:reaction updates a message held and ignores one that is '
        'not', () async {
      await sync.saveMessages([
        ChatMessage.fromJson({'chatId': 'c1', ...wire('a1')}),
      ]);

      await sync.handleEvent(
        const ChatSocketEvent(SocketEvents.chatReaction, {
          'chatId': 'c1',
          'messageId': 'a1',
          'reactions': [
            {'userId': 'd1', 'emoji': '👍'},
          ],
        }),
      );
      await sync.handleEvent(
        const ChatSocketEvent(SocketEvents.chatReaction, {
          'chatId': 'c1',
          'messageId': 'zz',
          'reactions': [
            {'userId': 'd1', 'emoji': '👍'},
          ],
        }),
      );

      final messages = await sync.watchMessages('c1').first;
      expect(messages.map((m) => m.id), ['a1']);
      expect(messages.single.reactionOf('d1'), '👍');
    });

    test('a reaction shows at once, keeps the server answer, and picking '
        'the same one again takes it off', () async {
      await sync.saveMessages([
        ChatMessage.fromJson({'chatId': 'c1', ...wire('a1')}),
      ]);
      final gate = Completer<void>();
      repo.reactionGate = gate.future;

      final first = sync.react('c1', await held('a1'), '👍');
      await pumpEventQueue();
      expect((await held('a1')).reactionOf('me'), '👍');
      gate.complete();
      expect(await first, isNull);
      expect(repo.reactions.last, ('a1', '👍'));

      repo.reactionGate = null;
      expect(await sync.react('c1', await held('a1'), '👍'), isNull);
      expect(repo.reactions.last, ('a1', null));
      expect((await held('a1')).reactionOf('me'), isNull);
    });

    test('a refused reaction goes back and says why in plain words', () async {
      await sync.saveMessages([
        ChatMessage.fromJson({
          'chatId': 'c1',
          ...wire(
            'a1',
            reactions: [
              {'userId': 'me', 'emoji': '😮'},
            ],
          ),
        }),
      ]);
      repo.reactionRefusal = 'This chat has closed.';

      final error = await sync.react('c1', await held('a1'), '❤️');

      expect(error, 'This chat has closed.');
      expect((await held('a1')).reactionOf('me'), '😮');
    });

    test('a reply waits with its quote and sends its id', () async {
      const quote = ChatReplyTo(
        messageId: 'a1',
        senderId: 'd1',
        senderName: 'Tunde',
        kind: 'text',
        text: 'Where exactly are you?',
      );

      final gate = Completer<void>();
      repo.sendGate = gate.future;
      await sync.sendText('c1', 'By gate 4', replyTo: quote);
      final waiting = (await sync.watchMessages('c1').first).single;
      expect(waiting.status, ChatMessageStatus.waiting);
      expect(waiting.replyTo, quote);
      gate.complete();

      await sync.sendLocation(
        'c1',
        const ChatLocation(lat: 6.5, lng: 3.3, label: 'Gate 4'),
        replyTo: quote,
      );
      await pumpEventQueue();
      expect(repo.sent.map((s) => s.replyTo), ['a1', 'a1']);
      expect(repo.sent.last.kind, 'location');
    });

    test('a saved reply keeps its quote on the phone', () async {
      await sync.saveMessages([
        ChatMessage.fromJson({
          'chatId': 'c1',
          ...wire('a2'),
          'replyTo': {
            'messageId': 'a1',
            'senderId': 'me',
            'senderName': 'Ada',
            'kind': 'voice',
            'text': null,
          },
        }),
      ]);
      final quote = (await held('a2')).replyTo;
      expect(quote?.kind, 'voice');
      expect(quote?.senderId, 'me');
    });

    test('opening a chat the phone has read before reads the newest page '
        'again, without moving the sync cursor', () async {
      await sync.saveMessages([
        ChatMessage.fromJson({'chatId': 'c1', ...wire('a1')}),
      ]);
      await db.advanceSyncedUpTo('c1', 'a1');
      repo.pages = [
        [
          wire(
            'a1',
            reactions: [
              {'userId': 'd1', 'emoji': '🙏'},
            ],
          ),
        ],
      ];

      sync.opened('c1');
      await pumpEventQueue();

      expect(repo.calls, [(after: null, before: null)]);
      expect((await held('a1')).reactionOf('d1'), '🙏');
      expect(await db.syncedUpTo('c1'), 'a1');
    });

    test('opening a chat the phone has never read leaves the newest page to '
        'its first catch up', () async {
      sync.opened('c1');
      await pumpEventQueue();
      expect(repo.calls, isEmpty);
    });
  });
}

class _Repo extends ChatRepository {
  _Repo() : super(apiService: ApiService.withDio(Dio()));

  List<List<Map<String, dynamic>>> pages = [];
  final calls = <({String? after, String? before})>[];
  final sent = <({String kind, String? replyTo})>[];
  final reactions = <(String, String?)>[];
  Future<void>? reactionGate;
  String? reactionRefusal;
  Future<void>? sendGate;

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
  Future<ApiResponse<ChatInfo>> chat(String chatId) async =>
      ApiResponse.failure(message: chatErrorFallback);

  @override
  Future<bool> markDelivered(String chatId, String upTo) async => true;

  @override
  Future<ChatSendResult> send(
    String chatId, {
    required String clientId,
    required String kind,
    String? text,
    String? mediaToken,
    ChatLocation? location,
    String? replyTo,
    List<String> mentions = const [],
  }) async {
    sent.add((kind: kind, replyTo: replyTo));
    await sendGate;
    return ChatSendSaved(
      ChatMessage(
        id: 'saved${sent.length}',
        clientId: clientId,
        chatId: chatId,
        senderId: 'me',
        kind: kind,
        text: text,
        createdAt: DateTime.utc(2026, 12, 26),
      ),
    );
  }

  @override
  Future<ApiResponse<List<ChatReaction>>> setReaction(
    String chatId,
    String messageId,
    String? emoji,
  ) async {
    reactions.add((messageId, emoji));
    await reactionGate;
    final refusal = reactionRefusal;
    if (refusal != null) return ApiResponse.failure(message: refusal);
    return ApiResponse.success(
      data: [if (emoji != null) ChatReaction(userId: 'me', emoji: emoji)],
    );
  }
}
