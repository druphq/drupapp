import 'dart:convert';

import 'package:drup/core/notifications/push_notifications.dart';
import 'package:drup/features/chat/service/chat_push.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Chat pushes and notification actions (drupapp spec 0012, AC-20, AC-26):
/// the last 8 lines per chat, the delivered report, Reply with the stored
/// login (waiting for the app when it can't go out), and Mark as read.
void main() {
  late ChatPushStore store;
  late _FakeShower shower;
  late List<({String path, Map<String, dynamic> body})> posts;
  late int? status;
  late ChatPushHandler handler;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    store = await ChatPushStore.open();
    shower = _FakeShower();
    posts = [];
    status = 200;
    handler = ChatPushHandler(
      store: store,
      shower: shower,
      post: (path, body) async {
        posts.add((path: path, body: body));
        return (
          status: status,
          body: status == 403
              ? <String, dynamic>{'message': 'This chat has closed.'}
              : null,
        );
      },
    );
  });

  Map<String, dynamic> push(String messageId, {String preview = 'hello'}) => {
    'type': 'chat_message',
    'chatId': '6b2e9a72d4849c0074f8e6d4',
    'messageId': messageId,
    'kind': 'text',
    'chatTitle': 'Tunde',
    'isGroup': 'false',
    'senderName': 'Tunde',
    'preview': preview,
    'sentAt': '2026-12-25T10:00:00.000Z',
  };
  const chatId = '6b2e9a72d4849c0074f8e6d4';

  test('a push shows the chat with its lines and reports delivered', () async {
    await handler.onPush(push('m1', preview: 'At gate 2?'));

    final shown = shower.shown.single;
    expect(shown.chatId, chatId);
    expect(shown.title, 'Tunde');
    expect(shown.isGroup, isFalse);
    expect(shown.silent, isFalse);
    expect(shown.lines.single.text, 'At gate 2?');
    expect(shown.lines.single.sender, 'Tunde');
    expect(jsonDecode(shown.payload), containsPair('messageId', 'm1'));
    expect(posts.single.path, '/chats/$chatId/delivered');
    expect(posts.single.body, {'upTo': 'm1'});
  });

  test(
    'the same message twice is one line; only the last 8 are kept',
    () async {
      await handler.onPush(push('m1'));
      await handler.onPush(push('m1'));
      expect(await store.lines(chatId), hasLength(1));

      for (var i = 2; i <= 10; i++) {
        await handler.onPush(push('m${i.toString().padLeft(2, '0')}'));
      }
      final lines = await store.lines(chatId);
      expect(lines, hasLength(chatPushMaxLines));
      expect(lines.last.messageId, 'm10');
    },
  );

  test(
    'Reply sends with a new clientId and shows the reply, quietly',
    () async {
      await handler.onPush(push('m1'));
      posts.clear();

      await handler.onReply(
        jsonDecode(shower.shown.last.payload),
        '  Coming  ',
      );

      final sent = posts.single;
      expect(sent.path, '/chats/$chatId/messages');
      expect(sent.body['kind'], 'text');
      expect(sent.body['text'], 'Coming');
      expect(sent.body['clientId'], isA<String>());
      final shown = shower.shown.last;
      expect(shown.silent, isTrue);
      expect(shown.lines.last.mine, isTrue);
      expect(shown.lines.last.text, 'Coming');
      expect(await store.takePending(), isEmpty);
    },
  );

  test('an expired login keeps the reply for the app and says so', () async {
    await handler.onPush(push('m1'));
    status = 401;

    await handler.onReply(jsonDecode(shower.shown.last.payload), 'Coming');

    expect(shower.shown.last.lines.last.text, chatReplyLaterText);
    final pending = await store.takePending();
    expect(pending.single.text, 'Coming');
    expect(pending.single.chatId, chatId);
    expect(pending.single.clientId, posts.last.body['clientId']);
    expect(await store.takePending(), isEmpty);
  });

  test('no connection also keeps the reply for the app', () async {
    status = null;
    await handler.onReply({'chatId': chatId, 'chatTitle': 'Tunde'}, 'Coming');
    expect(await store.takePending(), hasLength(1));
  });

  test("a closed chat's refusal shows its words and keeps nothing", () async {
    status = 403;
    await handler.onReply({'chatId': chatId, 'chatTitle': 'Tunde'}, 'Coming');
    expect(shower.shown.last.lines.last.text, 'This chat has closed.');
    expect(await store.takePending(), isEmpty);
  });

  test('Mark as read reads up to the last message and clears it', () async {
    await handler.onPush(push('m1'));
    await handler.onPush(push('m2'));
    posts.clear();

    await handler.onMarkRead(jsonDecode(shower.shown.last.payload));

    expect(posts.single.path, '/chats/$chatId/read');
    expect(posts.single.body, {'upTo': 'm2'});
    expect(shower.cancelled, [chatId]);
    expect(await store.lines(chatId), isEmpty);
  });

  test('a chat has one notification id in every isolate, inside 32 bits', () {
    expect(chatNotificationId(chatId), chatNotificationId(chatId));
    expect(chatNotificationId(chatId), lessThan(1 << 28));
    expect(
      chatNotificationId(chatId),
      isNot(chatNotificationId('6b2e9a72d4849c0074f8e6d5')),
    );
  });

  test('tapping a chat notification opens that chat', () {
    expect(
      routeFor({'type': 'chat_message', 'chatId': chatId}),
      '/chat?chatId=$chatId',
    );
  });

  test('lines past 30 days go, even for a chat never opened, and an emptied '
      'notification goes too (AC-7)', () async {
    ChatPushLine line(String id, DateTime sentAt) =>
        ChatPushLine(messageId: id, sender: 'Tunde', text: id, sentAt: sentAt);
    final cutoff = DateTime.utc(2026, 11, 25);
    await store.add('old', line('o1', DateTime.utc(2026, 11, 20)));
    await store.add('mixed', line('m1', DateTime.utc(2026, 11, 20)));
    await store.add('mixed', line('m2', DateTime.utc(2026, 12, 20)));

    await handler.prune(cutoff);

    expect(await store.lines('old'), isEmpty);
    expect((await store.lines('mixed')).map((l) => l.messageId), ['m2']);
    expect(shower.cancelled, ['old']);
  });

  test(
    'signing out clears every line, waiting reply and notification',
    () async {
      await store.add(
        'c1',
        ChatPushLine(
          messageId: 'a',
          sender: 'Tunde',
          text: 'hi',
          sentAt: DateTime.utc(2026, 12, 25),
        ),
      );
      await store.addPending(
        const PendingChatReply(chatId: 'c1', clientId: 'r1', text: 'ok'),
      );

      await handler.clearAll();

      expect(await store.lines('c1'), isEmpty);
      expect(await store.takePending(), isEmpty);
      expect(shower.cancelled, ['c1']);
    },
  );
}

class _FakeShower implements ChatNotificationShower {
  final shown = <ChatNotificationContent>[];
  final cancelled = <String>[];

  @override
  Future<void> show(ChatNotificationContent content) async =>
      shown.add(content);

  @override
  Future<void> cancel(String chatId) async => cancelled.add(chatId);
}
