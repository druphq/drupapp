import 'dart:async';

import 'package:drup/features/app_config/app_config_repository.dart';
import 'package:drup/features/call_log/model/call_log_entry.dart';
import 'package:drup/features/call_log/provider/call_log_notifier.dart';
import 'package:drup/features/call_log/repository/call_log_repository.dart';
import 'package:drup/features/call_log/ui/call_log_screen.dart';
import 'package:drup/features/calls/model/call.dart';
import 'package:drup/features/calls/model/group_call.dart';
import 'package:drup/features/calls/repository/calls_repository.dart';
import 'package:drup/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// The Calls screen (drupapp spec 0010, AC-18 to AC-21).
void main() {
  final now = DateTime.now();

  CallLogEntry direct({
    String id = 'c1',
    String outcome = 'answered',
    bool made = true,
    int? duration = 130,
    CallingWindow calling = const CallingWindow(open: true),
  }) => CallLogEntry(
    id: id,
    isGroup: false,
    made: made,
    outcome: outcome,
    at: now,
    durationSeconds: duration,
    rideId: 'ride-1',
    calleeId: 'u-dan',
    peer: const CallPeer(
      userId: 'u-dan',
      firstName: 'Dan',
      roleLabel: 'Your driver',
    ),
    calling: calling,
  );

  CallLogEntry group({String outcome = 'missed', bool canJoin = false}) =>
      CallLogEntry(
        id: 'g1',
        isGroup: true,
        made: false,
        outcome: outcome,
        at: now.subtract(const Duration(days: 1)),
        rideId: 'ride-1',
        members: const [
          GroupRider(userId: 'u-ada', firstName: 'Ada'),
          GroupRider(userId: 'u-chi', firstName: 'Chi'),
        ],
        canJoin: canJoin,
      );

  Widget host(_FakeLog log, {bool switches = true}) => ProviderScope(
    overrides: [
      callLogRepositoryProvider.overrideWithValue(log),
      callsRepositoryProvider.overrideWithValue(_FakeCalls()),
      audioCallsEnabledProvider.overrideWith((ref) async => switches),
      groupCallsEnabledProvider.overrideWith((ref) async => switches),
      missedCallCountProvider.overrideWith(
        (ref) => MissedCallCountNotifier(
          repository: log,
          events: const Stream.empty(),
          changes: const Stream.empty(),
        ),
      ),
    ],
    child: MaterialApp(theme: AppTheme.light, home: const CallLogScreen()),
  );

  testWidgets(
    'shows placeholder rows, then each call in plain words (AC-19, AC-21)',
    (tester) async {
      final log = _FakeLog();
      final reply = Completer<CallLogPage?>();
      log.allReply = reply.future;
      await tester.pumpWidget(host(log));
      await tester.pump();

      expect(find.bySemanticsLabel('Loading your calls'), findsOneWidget);

      reply.complete(CallLogPage([direct(), group()], null));
      await tester.pumpAndSettle();

      expect(find.text('Dan · Your driver'), findsOneWidget);
      expect(find.textContaining('Answered · 02:10 · Today'), findsOneWidget);
      expect(find.text('Shared ride call · Ada, Chi'), findsOneWidget);
      expect(find.textContaining('Missed · Yesterday'), findsOneWidget);
      // Opening the screen marks every missed call seen (AC-18)
      expect(log.seen, 1);
    },
  );

  testWidgets(
    'Call back shows while calling is open and the switch is on; Calling closed otherwise (AC-20)',
    (tester) async {
      final log = _FakeLog()
        ..allReply = Future.value(
          CallLogPage([
            direct(),
            direct(id: 'c2', calling: CallingWindow.closed),
          ], null),
        );
      await tester.pumpWidget(host(log));
      await tester.pumpAndSettle();
      expect(find.text('Call back'), findsOneWidget);
      expect(find.text('Calling closed'), findsOneWidget);

      await tester.pumpWidget(Container());
      final off = _FakeLog()
        ..allReply = Future.value(CallLogPage([direct()], null));
      await tester.pumpWidget(host(off, switches: false));
      await tester.pumpAndSettle();
      expect(find.text('Call back'), findsNothing);
      expect(find.text('Calling closed'), findsOneWidget);
    },
  );

  testWidgets('a live group call this rider is not in offers Join (AC-19)', (
    tester,
  ) async {
    final log = _FakeLog()
      ..allReply = Future.value(
        CallLogPage([group(outcome: 'in_progress', canJoin: true)], null),
      );
    await tester.pumpWidget(host(log));
    await tester.pumpAndSettle();
    expect(find.textContaining('In progress'), findsOneWidget);
    expect(find.text('Join'), findsOneWidget);
  });

  testWidgets('empty tabs and a failed load say so in plain words (AC-21)', (
    tester,
  ) async {
    final log = _FakeLog()
      ..allReply = Future.value(null)
      ..missedReply = Future.value(const CallLogPage([], null));
    await tester.pumpWidget(host(log));
    await tester.pumpAndSettle();

    expect(
      find.text("We couldn't load your calls. Pull down to try again."),
      findsOneWidget,
    );
    log.allReply = Future.value(const CallLogPage([], null));
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(
      find.text('No calls yet. Your in app calls show here for 90 days.'),
      findsOneWidget,
    );

    await tester.tap(find.text('Missed'));
    await tester.pumpAndSettle();
    expect(find.text('No missed calls.'), findsOneWidget);
  });

  testWidgets('loads the next 20 near the end of the list (AC-19)', (
    tester,
  ) async {
    final log = _FakeLog()
      ..allReply = Future.value(
        CallLogPage([for (var i = 0; i < 20; i++) direct(id: 'c$i')], 'c19'),
      );
    await tester.pumpWidget(host(log));
    await tester.pumpAndSettle();
    log.allReply = Future.value(CallLogPage([direct(id: 'c20')], null));

    await tester.fling(
      find.byType(ListView).first,
      const Offset(0, -3000),
      3000,
    );
    await tester.pumpAndSettle();

    expect(log.befores, contains('c19'));
  });
}

class _FakeLog implements CallLogRepository {
  Future<CallLogPage?> allReply = Future.value(const CallLogPage([], null));
  Future<CallLogPage?> missedReply = Future.value(const CallLogPage([], null));
  int seen = 0;
  final befores = <String>[];

  @override
  Future<CallLogPage?> page({bool missed = false, String? before}) {
    if (before != null) befores.add(before);
    return missed ? missedReply : allReply;
  }

  @override
  Future<int> missedCount() async => 0;

  @override
  Future<void> markAllSeen() async => seen++;
}

class _FakeCalls implements CallsRepository {
  @override
  void missedChanged() {}

  @override
  Stream<void> get missedChanges => const Stream.empty();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
