import 'dart:async';

import 'package:dio/dio.dart';
import 'package:drup/data/api/api_service.dart';
import 'package:drup/features/app_config/app_config_repository.dart';
import 'package:drup/features/calls/model/call.dart';
import 'package:drup/features/chat/model/chat.dart';
import 'package:drup/features/chat/provider/chat_sync.dart';
import 'package:drup/features/chat/repository/chat_repository.dart';
import 'package:drup/features/chat/ui/widgets/chat_button.dart';
import 'package:drup/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

/// The Chat button (drupapp spec 0012): hidden while the chat switch loads,
/// fails or is off (AC-1), shown while the pair may chat (AC-4) or a chat
/// already exists, which then opens read only, with an unread badge, at least
/// 48 px (AC-29), and opening the chat or saying why not in plain words
/// (AC-41).
void main() {
  const live = CallingWindow(open: true);
  const closed = CallingWindow(open: false);
  const opened = ChatInfo(
    id: 'c1',
    kind: 'direct',
    rideId: 'r1',
    sendOpen: true,
  );

  late _FakeRepo repo;
  late _SavedChats saved;

  setUp(() {
    repo = _FakeRepo();
    saved = _SavedChats();
  });

  Widget host({
    required Future<bool> Function() chat,
    CallingWindow calling = live,
  }) {
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (context, state) => Scaffold(
            body: Center(
              child: ChatButton(
                rideId: 'r1',
                calling: calling,
                otherPerson: 'your driver',
              ),
            ),
          ),
        ),
        GoRoute(
          path: '/chat',
          builder: (context, state) =>
              Text('chat ${state.uri.queryParameters['chatId']}'),
        ),
      ],
    );
    return ProviderScope(
      overrides: [
        chatEnabledProvider.overrideWith((ref) => chat()),
        chatRepositoryProvider.overrideWithValue(repo),
        chatSourceProvider.overrideWithValue(saved),
        chatChangesProvider.overrideWithValue(const Stream.empty()),
      ],
      child: MaterialApp.router(theme: AppTheme.light, routerConfig: router),
    );
  }

  testWidgets('shows with the switch on and the window open', (tester) async {
    await tester.pumpWidget(host(chat: () async => true));
    await tester.pump();

    expect(find.text('Chat'), findsOneWidget);
    final size = tester.getSize(find.byType(OutlinedButton));
    expect(size.height, greaterThanOrEqualTo(48));
    expect(size.width, greaterThanOrEqualTo(48));
  });

  testWidgets('hidden while the switch loads', (tester) async {
    final pending = Completer<bool>();
    await tester.pumpWidget(host(chat: () => pending.future));
    await tester.pump();
    expect(find.text('Chat'), findsNothing);
    pending.complete(true);
  });

  testWidgets('hidden when the switch is off or cannot be read', (
    tester,
  ) async {
    await tester.pumpWidget(host(chat: () async => false));
    await tester.pump();
    expect(find.text('Chat'), findsNothing);

    await tester.pumpWidget(host(chat: () async => throw Exception('down')));
    await tester.pump();
    expect(find.text('Chat'), findsNothing);
  });

  testWidgets('hidden when the pair may not chat', (tester) async {
    await tester.pumpWidget(host(chat: () async => true, calling: closed));
    await tester.pump();
    expect(find.text('Chat'), findsNothing);
  });

  testWidgets('after the window, an existing chat still shows and opens '
      'read only without asking for a new one', (tester) async {
    const older = ChatInfo(id: 'old', kind: 'direct', rideId: 'r1');
    const newer = ChatInfo(id: 'new', kind: 'direct', rideId: 'r1');
    repo.rideChats = [newer, older];
    await tester.pumpWidget(host(chat: () async => true, calling: closed));
    await tester.pump();
    await tester.pump();

    expect(find.text('Chat'), findsOneWidget);
    await tester.tap(find.text('Chat'));
    await tester.pumpAndSettle();

    // The newest chat on the ride, straight from the list: no open request.
    expect(repo.openedRides, isEmpty);
    expect(saved.chats, [newer]);
    expect(find.text('chat new'), findsOneWidget);
  });

  testWidgets('shows the unread count, 99+ above 99', (tester) async {
    repo.rideChats = [
      const ChatInfo(id: 'c1', kind: 'direct', rideId: 'r1', unreadCount: 3),
    ];
    await tester.pumpWidget(host(chat: () async => true));
    await tester.pump();
    await tester.pump();
    expect(find.text('3'), findsOneWidget);
    expect(
      find.bySemanticsLabel('Chat with your driver, 3 unread messages'),
      findsOneWidget,
    );

    repo.rideChats = [
      const ChatInfo(id: 'c1', kind: 'direct', rideId: 'r1', unreadCount: 100),
    ];
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(host(chat: () async => true));
    await tester.pump();
    await tester.pump();
    expect(find.text('99+'), findsOneWidget);
  });

  testWidgets('a tap opens the chat and keeps it on the phone', (tester) async {
    repo.reply = ApiResponse.success(data: opened);
    await tester.pumpWidget(host(chat: () async => true));
    await tester.pump();

    await tester.tap(find.text('Chat'));
    await tester.pumpAndSettle();

    expect(repo.openedRides, ['r1']);
    expect(saved.chats, [opened]);
    expect(find.text('chat c1'), findsOneWidget);
  });

  testWidgets("a refusal shows the server's plain words", (tester) async {
    repo.reply = ApiResponse.failure(
      message: 'You can chat once a driver accepts your ride.',
      statusCode: 400,
    );
    await tester.pumpWidget(host(chat: () async => true));
    await tester.pump();

    await tester.tap(find.text('Chat'));
    await tester.pump();
    await tester.pump();

    expect(
      find.text('You can chat once a driver accepts your ride.'),
      findsOneWidget,
    );
    expect(saved.chats, isEmpty);
  });
}

class _FakeRepo extends ChatRepository {
  _FakeRepo() : super(apiService: ApiService.withDio(Dio()));

  ApiResponse<ChatInfo> reply = ApiResponse.failure(message: chatErrorFallback);
  final openedRides = <String>[];
  List<ChatInfo> rideChats = const [];

  @override
  Future<List<ChatInfo>?> forRides(List<String> rideIds) async => rideChats;

  @override
  Future<ApiResponse<ChatInfo>> openRideChat(String rideId) async {
    openedRides.add(rideId);
    return reply;
  }
}

class _SavedChats implements ChatSource {
  final chats = <ChatInfo>[];

  @override
  Future<void> saveChat(ChatInfo chat) async => chats.add(chat);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
