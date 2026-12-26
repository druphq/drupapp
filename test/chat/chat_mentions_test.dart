import 'package:drup/features/chat/model/chat.dart';
import 'package:drup/features/chat/ui/widgets/chat_group_avatars.dart';
import 'package:drup/features/chat/ui/widgets/chat_mentions.dart';
import 'package:drup/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Mentions in a group chat (drupapp spec 0012, AC-35): finding the `@word`
/// being typed, listing members, keeping only names still in the text, the
/// highlight drawn from `mentions`, and mentions kept on the phone.
void main() {
  group('chatMentionQuery', () {
    test('finds @ at the start or after a space, up to the cursor', () {
      expect(chatMentionQuery('@', 1), (start: 0, end: 1, query: ''));
      expect(chatMentionQuery('Hi @Bo', 6), (start: 3, end: 6, query: 'Bo'));
      expect(chatMentionQuery('Hi @Bo there', 6), (
        start: 3,
        end: 6,
        query: 'Bo',
      ));
    });

    test('ignores an email, a finished word and a cursor elsewhere', () {
      expect(chatMentionQuery('ada@mail', 8), isNull);
      expect(chatMentionQuery('@Bola ', 6), isNull);
      expect(chatMentionQuery('Hi @Bo', 2), isNull);
      expect(chatMentionQuery('Hi', 9), isNull);
    });
  });

  test('lists members whose first name starts with the query, any case, '
      'never the person typing', () {
    const members = [
      ChatMember(userId: 'me', firstName: 'Bisi', role: 'rider'),
      ChatMember(userId: 'b1', firstName: 'Bola', role: 'rider'),
      ChatMember(userId: 'c1', firstName: 'Chi', role: 'rider'),
    ];
    expect(chatMentionMatches(members, 'b', 'me').map((m) => m.userId), ['b1']);
    expect(chatMentionMatches(members, '', 'me'), hasLength(2));
  });

  test('keeps only picked names still written in the text', () {
    final picked = {'b1': 'Bola', 'c1': 'Chi'};
    expect(chatMentionsStillIn('Hi @Bola and Chi', picked), ['b1']);
    expect(chatMentionsStillIn('hello', picked), isEmpty);
  });

  test('highlights only the names the message mentions', () {
    const bold = TextStyle(fontWeight: FontWeight.w700);
    final spans = chatMentionSpans('@Bola meet @Chi and @Bob', [
      'Bola',
      'Chi',
    ], highlight: bold).cast<TextSpan>();
    expect(spans.map((s) => s.text).join(), '@Bola meet @Chi and @Bob');
    expect(
      [
        for (final s in spans)
          if (s.style == bold) s.text,
      ],
      ['@Bola', '@Chi'],
    );
    expect(chatMentionSpans('plain', const [], highlight: bold), hasLength(1));
  });

  test('a message reads its mentions and keeps them beside it', () {
    final message = ChatMessage.fromJson({
      'id': 'm1',
      'chatId': 'c1',
      'senderId': 'a1',
      'kind': 'text',
      'text': '@Bola hi',
      'mentions': ['b1', '', null],
      'createdAt': '2026-12-26T10:00:00Z',
    });
    expect(message.mentions, ['b1']);
    expect(message.extraJson, {
      'mentions': ['b1'],
    });
    expect(message.withReactions(const []).mentions, ['b1']);
  });

  test('a group chat knows its current members', () {
    final chat = ChatInfo(
      id: 'c1',
      kind: 'group',
      rideId: 'h1',
      members: [
        const ChatMember(userId: 'a1', role: 'rider'),
        ChatMember(userId: 'k1', role: 'rider', leftAt: DateTime(2026)),
      ],
    );
    expect(chat.isGroup, isTrue);
    expect(chat.currentMembers.map((m) => m.userId), ['a1']);
    expect(chat.memberById('k1')?.leftAt, isNotNull);
    expect(chat.memberById('x'), isNull);
  });

  testWidgets('stacked photos fill the box and leave the back one visible', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: const Center(
          child: ChatGroupAvatars(
            size: 40,
            members: [
              ChatMember(userId: 'a1', firstName: 'Ada', role: 'rider'),
              ChatMember(userId: 'b1', firstName: 'Bola', role: 'rider'),
            ],
          ),
        ),
      ),
    );
    final box = tester.getRect(find.byType(ChatGroupAvatars));
    final faces = find.byType(CircleAvatar);
    expect(faces, findsNWidgets(2));
    final back = tester.getRect(faces.at(0));
    final front = tester.getRect(find.byKey(const ValueKey('front-face')));
    expect(back.size, const Size(28, 28));
    expect(front.size, const Size(28, 28));
    expect(back.topLeft, box.topLeft);
    expect(front.bottomRight, box.bottomRight);
    // The back photo's centre is outside the front photo's circle.
    expect((back.center - front.center).distance, greaterThan(front.width / 2));
    expect(find.text('A'), findsOneWidget);
    expect(find.text('B'), findsOneWidget);
  });
}
