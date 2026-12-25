import 'dart:async';

import 'package:dio/dio.dart';
import 'package:drup/data/api/api_service.dart';
import 'package:drup/features/app_config/app_config_repository.dart';
import 'package:drup/features/auth/provider/auth_notifier.dart';
import 'package:drup/features/chat/model/chat.dart';
import 'package:drup/features/chat/provider/chat_sync.dart';
import 'package:drup/features/chat/repository/chat_repository.dart';
import 'package:drup/features/chat/ui/chats_menu_item.dart';
import 'package:drup/features/chat/ui/chats_screen.dart';
import 'package:drup/features/passenger/model/user.dart';
import 'package:drup/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

/// The Chats screen and the Chats menu item (drupapp spec 0012, AC-28):
/// placeholder rows, the empty and error states in plain words, rows with
/// their preview, ticks, unread count, muted icon and "Chat closed" tag,
/// paging, a change reading the list again, and the switch (AC-1).
void main() {
  late _FakeRepo repo;
  late _SavedChats saved;
  late StreamController<void> changes;

  setUp(() {
    repo = _FakeRepo();
    saved = _SavedChats();
    changes = StreamController<void>.broadcast();
  });

  tearDown(() => changes.close());

  final now = DateTime.now();

  ChatInfo chat(
    String id, {
    String title = 'Tunde',
    String? text = 'On my way',
    String sender = 'driver',
    int unread = 0,
    bool muted = false,
    bool sendOpen = true,
  }) => ChatInfo(
    id: id,
    kind: 'direct',
    rideId: 'r-$id',
    title: title,
    members: [
      ChatMember(userId: 'me', role: 'rider', joinedAt: DateTime(2026)),
      ChatMember(
        userId: 'driver',
        firstName: title,
        role: 'driver',
        joinedAt: DateTime(2026),
      ),
    ],
    sendOpen: sendOpen,
    muted: muted,
    unreadCount: unread,
    lastMessage: text == null
        ? null
        : ChatLastMessage(
            id: 'm-$id',
            kind: 'text',
            text: text,
            senderId: sender,
          ),
    lastMessageAt: now,
  );

  Widget host({Future<bool> Function()? enabled, String? role}) {
    final router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (context, state) => const ChatsScreen()),
        GoRoute(
          path: '/chat',
          builder: (context, state) =>
              Text('chat ${state.uri.queryParameters['chatId']}'),
        ),
      ],
    );
    return ProviderScope(
      overrides: [
        chatEnabledProvider.overrideWith(
          (ref) => (enabled ?? () async => true)(),
        ),
        chatRepositoryProvider.overrideWithValue(repo),
        chatSourceProvider.overrideWithValue(saved),
        chatChangesProvider.overrideWithValue(changes.stream),
        currentUserProvider.overrideWithValue(
          User(
            id: 'me',
            activeRole: role,
            createdAt: DateTime(2026),
            updatedAt: DateTime(2026),
          ),
        ),
      ],
      child: MaterialApp.router(theme: AppTheme.light, routerConfig: router),
    );
  }

  testWidgets('shows placeholder rows while the first page loads', (
    tester,
  ) async {
    final page = Completer<ChatListPage?>();
    repo.pages = [page.future];
    await tester.pumpWidget(host());
    await tester.pump();
    expect(find.bySemanticsLabel('Loading your chats'), findsOneWidget);
    page.complete(const ChatListPage([], null));
    await tester.pumpAndSettle();
  });

  testWidgets('empty says where chats come from', (tester) async {
    repo.pages = [Future.value(const ChatListPage([], null))];
    await tester.pumpWidget(host());
    await tester.pumpAndSettle();
    expect(
      find.text('No chats yet. Chats with your driver show up here.'),
      findsOneWidget,
    );
  });

  testWidgets('empty in driver mode talks about riders', (tester) async {
    repo.pages = [Future.value(const ChatListPage([], null))];
    await tester.pumpWidget(host(role: 'driver'));
    await tester.pumpAndSettle();
    expect(
      find.text('No chats yet. Chats with your riders show up here.'),
      findsOneWidget,
    );
  });

  testWidgets('a failed load says so in plain words, and Try again reloads', (
    tester,
  ) async {
    repo.pages = [
      Future.value(null),
      Future.value(ChatListPage([chat('c1')], null)),
    ];
    await tester.pumpWidget(host());
    await tester.pumpAndSettle();
    expect(
      find.text(
        "We couldn't load your chats. Check your connection and try again.",
      ),
      findsOneWidget,
    );

    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(find.text('Tunde'), findsOneWidget);
  });

  testWidgets('a row shows the preview, unread count, muted icon and closed '
      'tag, and ticks only on your own last message', (tester) async {
    repo.pages = [
      Future.value(
        ChatListPage([
          chat('c1', unread: 120, muted: true, sendOpen: false),
          chat('c2', title: 'Kemi', text: 'Thanks', sender: 'me'),
        ], null),
      ),
    ];
    await tester.pumpWidget(host());
    await tester.pumpAndSettle();

    expect(find.text('On my way'), findsOneWidget);
    expect(find.text('99+'), findsOneWidget);
    expect(find.byIcon(Icons.notifications_off_outlined), findsOneWidget);
    expect(find.text('Chat closed'), findsOneWidget);
    // One grey tick on your own message the other person hasn't had yet.
    expect(find.byIcon(Icons.done), findsOneWidget);
    // Each row is a 48 px or taller target.
    for (final row in tester.widgetList<ChatRow>(find.byType(ChatRow))) {
      expect(
        tester.getSize(find.byWidget(row)).height,
        greaterThanOrEqualTo(48),
      );
    }
  });

  testWidgets('a tap keeps the chat on the phone and opens it', (tester) async {
    repo.pages = [
      Future.value(ChatListPage([chat('c1')], null)),
    ];
    await tester.pumpWidget(host());
    await tester.pumpAndSettle();

    await tester.tap(find.text('Tunde'));
    await tester.pumpAndSettle();
    expect(saved.chats.single.id, 'c1');
    expect(find.text('chat c1'), findsOneWidget);
  });

  testWidgets('loads the next page near the end, and a change reads the list '
      'again', (tester) async {
    repo.pages = [
      Future.value(
        ChatListPage([for (var i = 0; i < 20; i++) chat('c$i')], 'next'),
      ),
      Future.value(ChatListPage([chat('c20', title: 'Bola')], null)),
      Future.value(ChatListPage([chat('c99', title: 'Ada')], null)),
    ];
    await tester.pumpWidget(host());
    await tester.pumpAndSettle();

    await tester.drag(find.byType(ListView), const Offset(0, -3000));
    await tester.pumpAndSettle();
    expect(repo.befores, contains('next'));
    expect(find.text('Bola'), findsOneWidget);

    // A change lays the new first page over what is loaded: the older
    // chats someone scrolled to stay, and so does their place.
    changes.add(null);
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    expect(find.text('Bola', skipOffstage: false), findsOneWidget);
    await tester.drag(find.byType(ListView), const Offset(0, 5000));
    await tester.pumpAndSettle();
    expect(find.text('Ada'), findsOneWidget);
  });

  testWidgets('with chat switched off, says so instead of the list', (
    tester,
  ) async {
    await tester.pumpWidget(host(enabled: () async => false));
    await tester.pumpAndSettle();
    expect(find.text("Chat isn't available right now."), findsOneWidget);
    expect(repo.befores, isEmpty);
  });

  group('the Chats menu item', () {
    Widget menu({required Future<bool> Function() enabled}) => ProviderScope(
      overrides: [
        chatEnabledProvider.overrideWith((ref) => enabled()),
        chatRepositoryProvider.overrideWithValue(repo),
        chatChangesProvider.overrideWithValue(changes.stream),
      ],
      child: MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(body: ChatsMenuItem(onTap: () {})),
      ),
    );

    testWidgets('is hidden unless the switch is on', (tester) async {
      await tester.pumpWidget(menu(enabled: () async => false));
      await tester.pump();
      expect(find.text('Chats'), findsNothing);
    });

    testWidgets('shows the unread total, 99+ above 99, and reads it again on '
        'a change', (tester) async {
      repo.totals = [4, 150];
      await tester.pumpWidget(menu(enabled: () async => true));
      await tester.pumpAndSettle();
      expect(find.text('Chats'), findsOneWidget);
      expect(find.text('4'), findsOneWidget);

      changes.add(null);
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();
      expect(find.text('99+'), findsOneWidget);
    });
  });
}

class _FakeRepo extends ChatRepository {
  _FakeRepo() : super(apiService: ApiService.withDio(Dio()));

  List<Future<ChatListPage?>> pages = [];
  final befores = <String?>[];
  List<int> totals = [0];

  @override
  Future<ChatListPage?> list({String? before, int limit = 20}) {
    befores.add(before);
    if (pages.isEmpty) return Future.value(const ChatListPage([], null));
    return pages.removeAt(0);
  }

  @override
  Future<int?> unreadTotal() async =>
      totals.length > 1 ? totals.removeAt(0) : totals.single;
}

class _SavedChats implements ChatSource {
  final chats = <ChatInfo>[];

  @override
  String get viewerId => 'me';

  @override
  Future<void> saveChat(ChatInfo chat) async => chats.add(chat);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
