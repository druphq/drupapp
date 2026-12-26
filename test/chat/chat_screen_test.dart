import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:drup/data/api/api_service.dart';
import 'package:drup/features/chat/model/chat.dart';
import 'package:drup/features/chat/repository/chat_repository.dart';
import 'package:drup/features/chat/provider/chat_sync.dart';
import 'package:drup/features/chat/service/voice_player.dart';
import 'package:drup/features/chat/service/voice_recorder.dart';
import 'package:drup/features/chat/ui/chat_screen.dart';
import 'package:drup/features/chat/ui/widgets/chat_group_avatars.dart';
import 'package:drup/theme/app_theme.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// The chat screen (drupapp spec 0012): bubbles in order with date
/// separators (AC-32), a clock on a waiting message (AC-9), "Not sent. Tap
/// to retry." with Retry and Delete (AC-11), the composer while sending is
/// open and the closed bar after (AC-31), and plain words on errors (AC-41).
void main() {
  final today = DateTime.now();
  final yesterday = today.subtract(const Duration(days: 1));

  ChatInfo chat({
    bool sendOpen = true,
    DateTime? closesAt,
    DateTime? expiresAt,
  }) => ChatInfo(
    id: 'c1',
    kind: 'direct',
    rideId: 'r1',
    members: const [
      ChatMember(userId: 'me', firstName: 'Ada', role: 'rider'),
      ChatMember(userId: 'd1', firstName: 'Tunde', role: 'driver'),
    ],
    sendOpen: sendOpen,
    closesAt: closesAt,
    expiresAt: expiresAt,
  );

  ChatMessage message(
    String id, {
    String sender = 'd1',
    DateTime? at,
    ChatMessageStatus status = ChatMessageStatus.sent,
    String? error,
  }) => ChatMessage(
    id: status == ChatMessageStatus.sent ? id : null,
    clientId: 'client-$id',
    chatId: 'c1',
    senderId: sender,
    kind: 'text',
    text: 'text $id',
    createdAt: at ?? today,
    status: status,
    error: error,
  );

  Widget host(_FakeSource source, {ChatRepository? repo}) => ProviderScope(
    overrides: [
      chatSourceProvider.overrideWithValue(source),
      if (repo != null) chatRepositoryProvider.overrideWithValue(repo),
      voiceRecorderProvider.overrideWithValue(_SilentRecorder()),
      voicePlayerProvider.overrideWithValue(_SilentPlayer()),
    ],
    child: MaterialApp(
      theme: AppTheme.light,
      home: const ChatScreen(chatId: 'c1'),
    ),
  );

  testWidgets('shows the other person, date separators and messages', (
    tester,
  ) async {
    final source = _FakeSource(
      chat: chat(),
      messages: [
        message('a1', at: yesterday),
        message('a2', sender: 'me'),
      ],
    );
    await tester.pumpWidget(host(source));
    await tester.pump();

    expect(find.text('Tunde'), findsOneWidget);
    expect(find.text('Driver'), findsOneWidget);
    expect(find.text('Yesterday'), findsOneWidget);
    expect(find.text('Today'), findsOneWidget);
    expect(find.text('text a1'), findsOneWidget);
    expect(find.text('text a2'), findsOneWidget);
    // With nothing typed, the mic stands where Send goes (AC-15).
    expect(
      find.bySemanticsLabel(RegExp('^Record a voice note')),
      findsOneWidget,
    );
    expect(find.byTooltip('Send'), findsNothing);
    expect(source.openedCount, 1);
  });

  testWidgets('a waiting message shows a clock, a saved one a tick', (
    tester,
  ) async {
    final source = _FakeSource(
      chat: chat(),
      messages: [
        message('a1', sender: 'me'),
        message('a2', sender: 'me', status: ChatMessageStatus.waiting),
      ],
    );
    await tester.pumpWidget(host(source));
    await tester.pump();

    expect(find.byIcon(Icons.done), findsOneWidget);
    expect(find.byIcon(Icons.schedule), findsOneWidget);
  });

  testWidgets('Send writes the text and clears the box', (tester) async {
    final source = _FakeSource(chat: chat());
    await tester.pumpWidget(host(source));
    await tester.pump();

    await tester.enterText(find.byType(TextField), '  On my way  ');
    await tester.pump();
    await tester.tap(find.byTooltip('Send'));
    await tester.pump();

    expect(source.sent, ['On my way']);
    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.controller!.text, isEmpty);
  });

  testWidgets('a refused message offers Retry and Delete', (tester) async {
    final source = _FakeSource(
      chat: chat(),
      messages: [
        message(
          'a1',
          sender: 'me',
          status: ChatMessageStatus.failed,
          error: 'This chat has closed.',
        ),
      ],
    );
    await tester.pumpWidget(host(source));
    await tester.pump();

    expect(find.text('Not sent. Tap to retry.'), findsOneWidget);
    await tester.tap(find.text('Not sent. Tap to retry.'));
    await tester.pumpAndSettle();
    expect(find.text('This chat has closed.'), findsOneWidget);
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(source.retried, ['client-a1']);

    await tester.tap(find.text('Not sent. Tap to retry.'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(source.discarded, ['client-a1']);
  });

  testWidgets('a closed chat shows the closed bar instead of the composer', (
    tester,
  ) async {
    final source = _FakeSource(
      chat: chat(sendOpen: false, expiresAt: DateTime(today.year, 1, 24, 12)),
    );
    await tester.pumpWidget(host(source));
    await tester.pump();

    expect(
      find.text('This chat is closed. You can read it until 24 Jan.'),
      findsOneWidget,
    );
    expect(find.byType(TextField), findsNothing);
  });

  testWidgets('the composer swaps to the closed bar when closesAt passes', (
    tester,
  ) async {
    final source = _FakeSource(
      chat: chat(closesAt: DateTime.now().add(const Duration(seconds: 30))),
    );
    await tester.pumpWidget(host(source));
    await tester.pump();
    expect(find.byType(TextField), findsOneWidget);

    // The server says closed when the screen reads the chat again.
    source.refreshed = chat(sendOpen: false);

    await tester.pump(const Duration(seconds: 31));
    await tester.pump();

    expect(find.byType(TextField), findsNothing);
    expect(find.textContaining('This chat is closed.'), findsOneWidget);
  });

  testWidgets('a chat that cannot be read shows plain words and Try again', (
    tester,
  ) async {
    final source = _FakeSource(chat: null)
      ..refreshError = "You can't chat on this ride.";
    await tester.pumpWidget(host(source));
    await tester.pump();
    await tester.pump();

    expect(find.text("You can't chat on this ride."), findsOneWidget);
    source.refreshError = null;
    source.refreshed = chat();
    await tester.tap(find.text('Try again'));
    await tester.pump();
    await tester.pump();

    expect(find.text('Tunde'), findsOneWidget);
  });

  testWidgets('an empty chat invites a first message', (tester) async {
    final source = _FakeSource(chat: chat());
    await tester.pumpWidget(host(source));
    await tester.pump();
    expect(find.text('Say hello to Tunde.'), findsOneWidget);
  });

  testWidgets('your messages show two ticks once delivered, blue once read', (
    tester,
  ) async {
    final info = chat().copyWith(
      members: [
        const ChatMember(userId: 'me', firstName: 'Ada', role: 'rider'),
        const ChatMember(
          userId: 'd1',
          firstName: 'Tunde',
          role: 'driver',
          deliveredUpTo: 'a2',
          readUpTo: 'a1',
        ),
      ],
    );
    final source = _FakeSource(
      chat: info,
      messages: [
        message('a1', sender: 'me'),
        message('a2', sender: 'me'),
      ],
    );
    await tester.pumpWidget(host(source));
    await tester.pump();

    Finder tick(String label) =>
        find.byWidgetPredicate((w) => w is Icon && w.semanticLabel == label);
    expect(tick('Read'), findsOneWidget);
    expect(tick('Delivered'), findsOneWidget);
  });

  testWidgets('"typing…" shows in the header and clears after 5 seconds', (
    tester,
  ) async {
    final source = _FakeSource(chat: chat());
    await tester.pumpWidget(host(source));
    await tester.pump();

    source.typing.add(
      const ChatTyping(
        chatId: 'c1',
        userId: 'd1',
        firstName: 'Tunde',
        state: 'typing',
      ),
    );
    await tester.pump();
    expect(find.text('typing…'), findsOneWidget);
    expect(find.text('Driver'), findsNothing);

    await tester.pump(const Duration(seconds: 6));
    expect(find.text('typing…'), findsNothing);
    expect(find.text('Driver'), findsOneWidget);
  });

  testWidgets('writing sends "typing" and sending sends "idle"', (
    tester,
  ) async {
    final source = _FakeSource(chat: chat());
    await tester.pumpWidget(host(source));
    await tester.pump();

    await tester.enterText(find.byType(TextField), 'On');
    await tester.enterText(find.byType(TextField), 'On my');
    await tester.tap(find.byTooltip('Send'));
    await tester.pump();

    expect(source.typingSent, ['typing', 'idle']);
  });

  testWidgets("messages from others on screen are reported read", (
    tester,
  ) async {
    final source = _FakeSource(
      chat: chat(),
      messages: [
        message('a1'),
        message('a2'),
        message('a3', sender: 'me'),
      ],
    );
    await tester.pumpWidget(host(source));
    await tester.pump();
    expect(source.readUpTo.last, 'a2');
  });

  testWidgets('Mute and Unmute sit in the menu and say what happened', (
    tester,
  ) async {
    final source = _FakeSource(chat: chat());
    await tester.pumpWidget(host(source));
    await tester.pump();

    await tester.tap(find.byTooltip('More'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Mute'));
    await tester.pumpAndSettle();
    expect(source.muted, [true]);
    expect(
      find.text('Chat muted. You won’t get notifications from it.'),
      findsOneWidget,
    );

    source.muteError = "Chat isn't available right now.";
    await tester.tap(find.byTooltip('More'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Unmute'));
    await tester.pumpAndSettle();
    expect(find.text("Chat isn't available right now."), findsOneWidget);
  });

  group('replies, reactions and quick replies (slice 7)', () {
    ChatInfo driverChat({bool sendOpen = true}) => ChatInfo(
      id: 'c1',
      kind: 'direct',
      rideId: 'r1',
      members: const [
        ChatMember(userId: 'me', firstName: 'Tunde', role: 'driver'),
        ChatMember(userId: 'r1', firstName: 'Ada', role: 'rider'),
      ],
      sendOpen: sendOpen,
    );

    testWidgets('a long press offers the six reactions, Reply and Copy, and '
        'a reaction goes to the server', (tester) async {
      final source = _FakeSource(chat: chat(), messages: [message('a1')]);
      await tester.pumpWidget(host(source));
      await tester.pumpAndSettle();

      await tester.longPress(find.text('text a1'));
      await tester.pumpAndSettle();
      for (final emoji in chatReactions) {
        expect(find.text(emoji), findsOneWidget);
      }
      expect(find.text('Reply'), findsOneWidget);
      expect(find.text('Copy'), findsOneWidget);

      await tester.tap(find.text('🙏'));
      await tester.pumpAndSettle();
      expect(source.reactions, [('a1', '🙏')]);
    });

    testWidgets('a refused reaction says why', (tester) async {
      final source = _FakeSource(chat: chat(), messages: [message('a1')])
        ..reactError = 'This chat has closed.';
      await tester.pumpWidget(host(source));
      await tester.pumpAndSettle();

      await tester.longPress(find.text('text a1'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('👍'));
      await tester.pumpAndSettle();

      expect(find.text('This chat has closed.'), findsOneWidget);
    });

    testWidgets('once sending has closed, a long press only offers Copy', (
      tester,
    ) async {
      final source = _FakeSource(
        chat: chat(sendOpen: false),
        messages: [message('a1')],
      );
      await tester.pumpWidget(host(source));
      await tester.pumpAndSettle();

      await tester.longPress(find.text('text a1'));
      await tester.pumpAndSettle();

      expect(find.text('Copy'), findsOneWidget);
      expect(find.text('Reply'), findsNothing);
      expect(find.text('👍'), findsNothing);
    });

    testWidgets('Report shows on someone else\'s message, even once the '
        'chat has closed, and never on your own (slice 10)', (tester) async {
      final source = _FakeSource(
        chat: chat(sendOpen: false),
        messages: [
          message('a1'),
          message('a2', sender: 'me'),
        ],
      );
      await tester.pumpWidget(host(source));
      await tester.pumpAndSettle();

      await tester.longPress(find.text('text a1'));
      await tester.pumpAndSettle();
      expect(find.text('Report'), findsOneWidget);
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();

      await tester.longPress(find.text('text a2'));
      await tester.pumpAndSettle();
      expect(find.text('Report'), findsNothing);
    });

    testWidgets('reporting sends the reason and note, then thanks you '
        '(slice 10)', (tester) async {
      final repo = _ReportRepo();
      final source = _FakeSource(chat: chat(), messages: [message('a1')]);
      await tester.pumpWidget(host(source, repo: repo));
      await tester.pumpAndSettle();

      await tester.longPress(find.text('text a1'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Report'));
      await tester.pumpAndSettle();

      expect(find.text('Report this message'), findsOneWidget);
      // Nothing to send until a reason is picked.
      final send = find.widgetWithText(FilledButton, 'Send report');
      expect(tester.widget<FilledButton>(send).onPressed, isNull);

      await tester.tap(find.text('Scam or fraud'));
      await tester.enterText(find.byType(TextField).last, '  Wanted cash  ');
      await tester.pump();
      await tester.tap(send);
      await tester.pumpAndSettle();

      expect(repo.reports, [('c1', 'a1', 'scam', 'Wanted cash')]);
      expect(find.text('Report this message'), findsNothing);
      expect(find.text('Thanks. Our team will look into it.'), findsOneWidget);
    });

    testWidgets('a refused report says why in the sheet and stays open '
        '(slice 10)', (tester) async {
      final repo = _ReportRepo()
        ..error = "You've already reported this message.";
      final source = _FakeSource(chat: chat(), messages: [message('a1')]);
      await tester.pumpWidget(host(source, repo: repo));
      await tester.pumpAndSettle();

      await tester.longPress(find.text('text a1'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Report'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Harassment or threats'));
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Send report'));
      await tester.pumpAndSettle();

      expect(
        find.text("You've already reported this message."),
        findsOneWidget,
      );
      expect(find.text('Report this message'), findsOneWidget);
      expect(repo.reports.single.$4, isNull);

      // Picking again clears the old words.
      await tester.tap(find.text('Something else'));
      await tester.pump();
      expect(find.text("You've already reported this message."), findsNothing);
    });

    testWidgets('a waiting message has no menu', (tester) async {
      final source = _FakeSource(
        chat: chat(),
        messages: [
          message('w1', sender: 'me', status: ChatMessageStatus.waiting),
        ],
      );
      await tester.pumpWidget(host(source));
      await tester.pumpAndSettle();

      await tester.longPress(find.text('text w1'));
      await tester.pumpAndSettle();

      expect(find.text('Reply'), findsNothing);
    });

    testWidgets('swiping a message right quotes it above the composer; the '
        'send carries the quote and the bar goes', (tester) async {
      final source = _FakeSource(chat: chat(), messages: [message('a1')]);
      await tester.pumpWidget(host(source));
      await tester.pumpAndSettle();

      await tester.drag(find.text('text a1'), const Offset(120, 0));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Cancel reply'), findsOneWidget);
      expect(find.text('Tunde'), findsWidgets);

      await tester.enterText(find.byType(TextField), 'By gate 4');
      await tester.pump();
      await tester.tap(find.byTooltip('Send'));
      await tester.pumpAndSettle();

      expect(source.sent, ['By gate 4']);
      expect(source.replies.single?.messageId, 'a1');
      expect(find.byTooltip('Cancel reply'), findsNothing);
    });

    testWidgets('a short swipe does nothing, and the close button drops the '
        'quote', (tester) async {
      final source = _FakeSource(chat: chat(), messages: [message('a1')]);
      await tester.pumpWidget(host(source));
      await tester.pumpAndSettle();

      await tester.drag(find.text('text a1'), const Offset(30, 0));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Cancel reply'), findsNothing);

      await tester.longPress(find.text('text a1'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Reply'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Cancel reply'), findsOneWidget);

      await tester.tap(find.byTooltip('Cancel reply'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'hi');
      await tester.pump();
      await tester.tap(find.byTooltip('Send'));
      await tester.pumpAndSettle();
      expect(source.replies.single, isNull);
    });

    testWidgets('a reply shows its quote, "You" for your own message, and '
        'reactions with a count under the bubble', (tester) async {
      final reply = ChatMessage(
        id: 'a2',
        clientId: 'client-a2',
        chatId: 'c1',
        senderId: 'd1',
        kind: 'text',
        text: 'On it',
        createdAt: today,
        replyTo: const ChatReplyTo(
          messageId: 'a1',
          senderId: 'me',
          senderName: 'Ada',
          kind: 'text',
          text: 'Gate 4 please',
        ),
        reactions: const [
          ChatReaction(userId: 'me', emoji: '👍'),
          ChatReaction(userId: 'd1', emoji: '👍'),
        ],
      );
      final source = _FakeSource(
        chat: chat(),
        messages: [
          message('a1', sender: 'me'),
          reply,
        ],
      );
      await tester.pumpWidget(host(source));
      await tester.pumpAndSettle();

      expect(find.text('You'), findsOneWidget);
      expect(find.text('Gate 4 please'), findsOneWidget);
      expect(find.text('👍'), findsOneWidget);
      expect(find.text('2'), findsOneWidget);
    });

    testWidgets('in driver mode the chips show over an empty box and send '
        'their text; typing hides them', (tester) async {
      final source = _FakeSource(chat: driverChat(), messages: [message('a1')]);
      await tester.pumpWidget(host(source));
      await tester.pumpAndSettle();

      expect(find.text("I'm here"), findsOneWidget);
      expect(find.text('Where exactly are you?'), findsOneWidget);
      await tester.tap(find.text('On my way'));
      await tester.pumpAndSettle();
      expect(source.sent, ['On my way']);

      await tester.enterText(find.byType(TextField), 'h');
      await tester.pump();
      expect(find.text("I'm here"), findsNothing);
    });

    testWidgets('riders see no chips, and neither does a closed chat', (
      tester,
    ) async {
      final source = _FakeSource(chat: chat(), messages: [message('a1')]);
      await tester.pumpWidget(host(source));
      await tester.pumpAndSettle();
      expect(find.text("I'm here"), findsNothing);

      final closed = _FakeSource(
        chat: driverChat(sendOpen: false),
        messages: [message('a1')],
      );
      await tester.pumpWidget(host(closed));
      await tester.pumpAndSettle();
      expect(find.text("I'm here"), findsNothing);
    });
  });

  group('group chat (drupapp spec 0012, slice 8)', () {
    final at = DateTime.now();
    ChatInfo groupChat({bool sendOpen = true}) => ChatInfo(
      id: 'c1',
      kind: 'group',
      rideId: 'host1',
      title: 'Shared ride',
      members: [
        const ChatMember(userId: 'me', firstName: 'Ada', role: 'rider'),
        const ChatMember(userId: 'b1', firstName: 'Bola', role: 'rider'),
        const ChatMember(userId: 'c2', firstName: 'Chi', role: 'rider'),
        ChatMember(userId: 'k1', firstName: 'Kemi', role: 'rider', leftAt: at),
      ],
      sendOpen: sendOpen,
    );
    ChatMessage said(
      String id,
      String sender,
      String text, {
      List<String> mentions = const [],
      String kind = 'text',
    }) => ChatMessage(
      id: id,
      clientId: 'client-$id',
      chatId: 'c1',
      senderId: kind == 'system' ? null : sender,
      kind: kind,
      text: text,
      createdAt: at,
      mentions: mentions,
    );

    testWidgets(
      'the header shows Shared ride and the riders still on the trip',
      (tester) async {
        await tester.pumpWidget(host(_FakeSource(chat: groupChat())));
        await tester.pump();

        expect(find.text('Shared ride'), findsOneWidget);
        expect(find.text('You, Bola, Chi'), findsOneWidget);
        // The driver's one to one Call icon never shows in a group.
        expect(find.byTooltip('Call Bola'), findsNothing);
      },
    );

    testWidgets("a sender's first name sits above the first of their bubbles", (
      tester,
    ) async {
      final source = _FakeSource(
        chat: groupChat(),
        messages: [
          said('m0', '', 'Riders on this trip can chat here.', kind: 'system'),
          said('m1', 'b1', 'Hi all'),
          said('m2', 'b1', 'Door 3'),
          said('m3', 'me', 'Coming'),
          said('m4', 'c2', 'Same'),
        ],
      );
      await tester.pumpWidget(host(source));
      await tester.pump();

      expect(find.text('Riders on this trip can chat here.'), findsOneWidget);
      expect(find.text('Bola'), findsOneWidget);
      expect(find.text('Chi'), findsOneWidget);
      // Never your own name.
      expect(find.text('Ada'), findsNothing);
    });

    testWidgets('two riders with the same first name get their own colours '
        'and faces', (tester) async {
      final twins = ChatInfo(
        id: 'c1',
        kind: 'group',
        rideId: 'host1',
        title: 'Shared ride',
        members: const [
          ChatMember(userId: 'me', firstName: 'Dan', role: 'rider'),
          ChatMember(userId: 'a1', firstName: 'Ada', role: 'rider'),
          ChatMember(userId: 'a2', firstName: 'Ada', role: 'rider'),
        ],
        sendOpen: true,
      );
      final source = _FakeSource(
        chat: twins,
        messages: [
          said('m1', 'a1', 'Door 3'),
          said('m2', 'a1', 'Red cap'),
          said('m3', 'a2', 'Gate 2'),
        ],
      );
      await tester.pumpWidget(host(source));
      await tester.pump();

      final names = tester
          .widgetList<Text>(find.text('Ada'))
          .map((t) => t.style?.color)
          .toList();
      expect(names, hasLength(2));
      expect(names[0], isNot(names[1]));
      // A face beside the first bubble of each run, none for the second.
      expect(find.byType(ChatMemberFace), findsNWidgets(2 + 2));
      // The header names them in the same colours.
      final header = tester.widget<Text>(find.text('You, Ada, Ada'));
      final spans = (header.textSpan! as TextSpan).children!
          .whereType<TextSpan>()
          .where((t) => t.text == 'Ada')
          .map((t) => t.style?.color)
          .toList();
      // The list is built bottom up, so compare without order.
      expect(spans, unorderedEquals(names));
    });

    testWidgets('Members lists every rider, you, and who left the trip', (
      tester,
    ) async {
      await tester.pumpWidget(host(_FakeSource(chat: groupChat())));
      await tester.pump();

      await tester.tap(find.byTooltip('More'));
      await tester.pumpAndSettle();
      expect(find.text('Mute'), findsOneWidget);
      await tester.tap(find.text('Members'));
      await tester.pumpAndSettle();

      expect(find.text('Ada (You)'), findsOneWidget);
      expect(find.text('Bola'), findsWidgets);
      expect(find.text('Left the trip'), findsOneWidget);
      expect(find.text('Rider'), findsNWidgets(3));
    });

    testWidgets('@ lists the current members and a pick is sent as a mention', (
      tester,
    ) async {
      final source = _FakeSource(chat: groupChat());
      await tester.pumpWidget(host(source));
      await tester.pump();

      await tester.enterText(find.byType(TextField), 'Hi @b');
      await tester.pump();
      expect(find.byKey(const ValueKey('mention-b1')), findsOneWidget);
      // Not the person typing, and not a rider who left.
      expect(find.byKey(const ValueKey('mention-me')), findsNothing);
      expect(find.byKey(const ValueKey('mention-k1')), findsNothing);

      await tester.tap(find.byKey(const ValueKey('mention-b1')));
      await tester.pump();
      final field = tester.widget<TextField>(find.byType(TextField));
      expect(field.controller!.text, 'Hi @Bola ');
      expect(find.byKey(const ValueKey('mention-b1')), findsNothing);

      await tester.enterText(find.byType(TextField), 'Hi @Bola where are you');
      await tester.pump();
      await tester.tap(find.byTooltip('Send'));
      await tester.pump();

      expect(source.sent, ['Hi @Bola where are you']);
      expect(source.sentMentions, [
        ['b1'],
      ]);
    });

    testWidgets('the box keeps its keyboard while the @ list opens and '
        'closes', (tester) async {
      await tester.pumpWidget(host(_FakeSource(chat: groupChat())));
      await tester.pump();

      await tester.showKeyboard(find.byType(TextField));
      final before = tester.state(find.byType(EditableText));
      tester.testTextInput.enterText('Hi @');
      await tester.pump();
      expect(find.byKey(const ValueKey('mention-b1')), findsOneWidget);
      expect(tester.state(find.byType(EditableText)), same(before));
      expect(tester.testTextInput.isVisible, isTrue);

      // Typing on goes into the same box.
      tester.testTextInput.enterText('Hi @B');
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('mention-b1')));
      await tester.pump();
      expect(tester.state(find.byType(EditableText)), same(before));
      tester.testTextInput.enterText('Hi @Bola see you');
      await tester.pump();
      final field = tester.widget<TextField>(find.byType(TextField));
      expect(field.controller!.text, 'Hi @Bola see you');
    });

    testWidgets('a name deleted before sending is not mentioned', (
      tester,
    ) async {
      final source = _FakeSource(chat: groupChat());
      await tester.pumpWidget(host(source));
      await tester.pump();

      await tester.enterText(find.byType(TextField), '@C');
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('mention-c2')));
      await tester.pump();
      await tester.enterText(find.byType(TextField), 'never mind');
      await tester.pump();
      await tester.tap(find.byTooltip('Send'));
      await tester.pump();

      expect(source.sentMentions, [<String>[]]);
    });

    testWidgets('a one to one chat never opens the @ list', (tester) async {
      final source = _FakeSource(chat: chat());
      await tester.pumpWidget(host(source));
      await tester.pump();

      await tester.enterText(find.byType(TextField), '@T');
      await tester.pump();
      expect(find.byKey(const ValueKey('mention-d1')), findsNothing);
    });
  });
}

class _FakeSource implements ChatSource {
  _FakeSource({ChatInfo? chat, List<ChatMessage> messages = const []})
    : _latestChat = chat,
      _latestMessages = messages;

  final _chat = StreamController<ChatInfo?>.broadcast();
  final _messages = StreamController<List<ChatMessage>>.broadcast();
  ChatInfo? _latestChat;
  final List<ChatMessage> _latestMessages;

  /// What [refreshChat] puts in place, if anything.
  ChatInfo? refreshed;
  String? refreshError;
  final sent = <String>[];
  final retried = <String>[];
  final discarded = <String>[];
  int openedCount = 0;

  @override
  String get viewerId => 'me';

  @override
  Stream<ChatInfo?> watchChat(String chatId) async* {
    yield _latestChat;
    yield* _chat.stream;
  }

  @override
  Stream<List<ChatMessage>> watchMessages(String chatId) async* {
    yield _latestMessages;
    yield* _messages.stream;
  }

  @override
  Future<void> saveChat(ChatInfo chat) async {
    _latestChat = chat;
    _chat.add(chat);
  }

  @override
  Future<String?> refreshChat(String chatId) async {
    if (refreshError != null) return refreshError;
    final next = refreshed;
    if (next != null) await saveChat(next);
    return null;
  }

  @override
  Future<bool> catchUp(String chatId) async => true;

  @override
  Future<bool> loadOlder(String chatId) async => false;

  /// The quote each send carried, in order (AC-22).
  final replies = <ChatReplyTo?>[];
  final sentMentions = <List<String>>[];

  @override
  Future<void> sendText(
    String chatId,
    String text, {
    ChatReplyTo? replyTo,
    List<String> mentions = const [],
  }) async {
    sent.add(text);
    replies.add(replyTo);
    sentMentions.add(mentions);
  }

  final reactions = <(String?, String)>[];
  String? reactError;

  @override
  Future<String?> react(
    String chatId,
    ChatMessage message,
    String emoji,
  ) async {
    reactions.add((message.id, emoji));
    return reactError;
  }

  final photos = <({String path, String caption})>[];
  final pins = <ChatLocation>[];

  @override
  Future<void> sendPhoto(
    String chatId, {
    required String path,
    String caption = '',
    int? width,
    int? height,
    ChatReplyTo? replyTo,
  }) async => photos.add((path: path, caption: caption));

  @override
  Future<void> sendLocation(
    String chatId,
    ChatLocation location, {
    ChatReplyTo? replyTo,
  }) async => pins.add(location);

  final voices = <({String path, int durationMs})>[];

  @override
  Future<void> sendVoice(
    String chatId, {
    required String path,
    required int durationMs,
    List<double> waveform = const [],
    ChatReplyTo? replyTo,
  }) async => voices.add((path: path, durationMs: durationMs));

  final progress = <String, ValueNotifier<double?>>{};

  final videos = <({String path, String? thumbPath, String caption})>[];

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
  }) async => videos.add((path: path, thumbPath: thumbPath, caption: caption));

  /// The preview image each video message shows; null means none.
  File? thumbFile;

  @override
  Future<File?> mediaThumb(ChatMessage message) async => thumbFile;

  @override
  ValueListenable<double?> downloadProgress(ChatMessage message) =>
      ValueNotifier<double?>(null);

  @override
  ValueListenable<double?> uploadProgress(String clientId) =>
      progress.putIfAbsent(clientId, () => ValueNotifier<double?>(null));

  /// The file each photo message shows; null means it didn't load.
  File? photoFile;

  @override
  Future<File?> mediaFile(ChatMessage message) async => photoFile;

  @override
  Future<void> retry(String clientId) async => retried.add(clientId);

  @override
  Future<void> discard(String clientId) async => discarded.add(clientId);

  @override
  void opened(String chatId) => openedCount++;

  @override
  void closed(String chatId) {}

  final typing = StreamController<ChatTyping>.broadcast();
  final typingSent = <String>[];
  final readUpTo = <String>[];
  final muted = <bool>[];
  String? muteError;

  @override
  Stream<ChatTyping> typingIn(String chatId) => typing.stream;

  @override
  void sendTyping(String chatId, String state) => typingSent.add(state);

  @override
  Future<void> markRead(String chatId, String upTo) async => readUpTo.add(upTo);

  @override
  Future<String?> setMuted(String chatId, bool value) async {
    muted.add(value);
    if (muteError != null) return muteError;
    await saveChat(_latestChat!.copyWith(muted: value));
    return null;
  }
}

/// A microphone that never records; these tests don't hold the mic.
class _SilentRecorder implements VoiceRecorder {
  @override
  Stream<double> get levels => const Stream.empty();

  @override
  Future<bool> start(String path) async => false;

  @override
  Future<String?> stop() async => null;

  @override
  Future<void> cancel() async {}

  @override
  Future<void> dispose() async {}
}

class _SilentPlayer implements VoicePlayer {
  final _playback = ValueNotifier(const VoicePlayback());

  @override
  ValueListenable<VoicePlayback> get playback => _playback;

  @override
  Future<bool> toggle(String key, String path) async => true;

  @override
  Future<void> cycleSpeed() async {}

  @override
  Future<void> pause() async {}

  @override
  void dispose() {}
}

class _ReportRepo extends ChatRepository {
  _ReportRepo() : super(apiService: ApiService.withDio(Dio()));

  String? error;
  final reports = <(String, String, String, String?)>[];

  @override
  Future<ApiResponse<void>> reportMessage(
    String chatId,
    String messageId, {
    required String reason,
    String? note,
  }) async {
    reports.add((chatId, messageId, reason, note));
    final words = error;
    return words == null
        ? ApiResponse.success()
        : ApiResponse.failure(message: words, statusCode: 409);
  }
}
