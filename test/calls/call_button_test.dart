import 'dart:async';

import 'package:drup/di/notifiers.dart';
import 'package:drup/features/app_config/app_config_repository.dart';
import 'package:drup/features/calls/model/call.dart';
import 'package:drup/features/calls/provider/missed_calls_notifier.dart';
import 'package:drup/features/calls/repository/calls_repository.dart';
import 'package:drup/features/calls/ui/widgets/call_button.dart';
import 'package:drup/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// Spec 0009, AC-1 and AC-3: the in app Call button shows only when the admin
/// switch says yes and the ride's calling window is open. It stays hidden
/// while the switch loads, when it can't be read, and when it is off.
/// AC-12 and AC-20: it carries the missed call badge for that person, and
/// "Call by phone instead" beside it.
void main() {
  const peer = CallPeer(
    userId: '',
    firstName: 'Chinedu',
    roleLabel: 'Your driver',
  );

  Widget host({
    required Future<bool> Function() audioCalls,
    required CallingWindow calling,
    MissedCalls missed = MissedCalls.none,
    CallPeer callPeer = peer,
    String? phone,
  }) => ProviderScope(
    overrides: [
      audioCallsEnabledProvider.overrideWith((ref) => audioCalls()),
      missedCallsProvider.overrideWith(
        (ref, rideId) => MissedCallsNotifier(
          repository: _MissedRepo(missed),
          events: const Stream.empty(),
          rideId: rideId,
        ),
      ),
    ],
    child: MaterialApp(
      theme: AppTheme.light,
      home: Scaffold(
        body: CallButton(
          rideId: 'r1',
          peer: callPeer,
          otherPerson: 'your driver',
          calling: calling,
          phone: phone,
        ),
      ),
    ),
  );

  const live = CallingWindow(open: true);

  testWidgets('shows with the switch on and the window open', (tester) async {
    await tester.pumpWidget(host(audioCalls: () async => true, calling: live));
    await tester.pump();
    expect(find.text('Call'), findsOneWidget);
  });

  testWidgets('hidden while the switch is loading', (tester) async {
    final pending = Completer<bool>();
    await tester.pumpWidget(
      host(audioCalls: () => pending.future, calling: live),
    );
    await tester.pump();
    expect(find.text('Call'), findsNothing);
    pending.complete(true);
  });

  testWidgets('hidden when the switch is off or can not be read', (
    tester,
  ) async {
    await tester.pumpWidget(host(audioCalls: () async => false, calling: live));
    await tester.pump();
    expect(find.text('Call'), findsNothing);

    await tester.pumpWidget(
      host(audioCalls: () async => throw Exception('offline'), calling: live),
    );
    await tester.pump();
    expect(find.text('Call'), findsNothing);
  });

  testWidgets('hidden when the window is closed or its closing time passed', (
    tester,
  ) async {
    await tester.pumpWidget(
      host(audioCalls: () async => true, calling: CallingWindow.closed),
    );
    await tester.pump();
    expect(find.text('Call'), findsNothing);

    final passed = CallingWindow(
      open: true,
      closesAt: DateTime.now().subtract(const Duration(minutes: 1)),
    );
    await tester.pumpWidget(
      host(audioCalls: () async => true, calling: passed),
    );
    await tester.pump();
    expect(find.text('Call'), findsNothing);
  });

  testWidgets('shows the missed call count for that person (AC-12)', (
    tester,
  ) async {
    const missed = MissedCalls({'p1': 2, 'p2': 1});
    await tester.pumpWidget(
      host(
        audioCalls: () async => true,
        calling: live,
        missed: missed,
        callPeer: const CallPeer(userId: 'p2', roleLabel: 'Passenger'),
      ),
    );
    await tester.pump();
    await tester.pump(); // the badge read lands
    expect(find.text('1'), findsOneWidget);
    expect(
      find.bySemanticsLabel('1 missed call from your driver'),
      findsOneWidget,
    );

    // A rider's screen has no driver id: every caller on the ride counts.
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(
      host(audioCalls: () async => true, calling: live, missed: missed),
    );
    await tester.pump();
    await tester.pump();
    expect(find.text('3'), findsOneWidget);
  });

  testWidgets('no badge with no missed calls', (tester) async {
    await tester.pumpWidget(host(audioCalls: () async => true, calling: live));
    await tester.pump();
    final badge = tester.widget<Badge>(find.byType(Badge));
    expect(badge.isLabelVisible, isFalse);
  });

  testWidgets('Call by phone instead sits next to Call when there is a number '
      '(AC-20)', (tester) async {
    await tester.pumpWidget(
      host(
        audioCalls: () async => true,
        calling: live,
        phone: '+2348000000001',
      ),
    );
    await tester.pump();
    expect(find.text('Call by phone instead'), findsOneWidget);
    final size = tester.getSize(
      find.ancestor(
        of: find.text('Call by phone instead'),
        matching: find.byType(TextButton),
      ),
    );
    expect(size.height, greaterThanOrEqualTo(48));

    // No number, no phone action.
    await tester.pumpWidget(
      host(audioCalls: () async => true, calling: live, phone: '  '),
    );
    await tester.pump();
    expect(find.text('Call by phone instead'), findsNothing);
  });

  testWidgets('with the Call button hidden the screen stays as before', (
    tester,
  ) async {
    await tester.pumpWidget(
      host(
        audioCalls: () async => false,
        calling: live,
        phone: '+2348000000001',
      ),
    );
    await tester.pump();
    expect(find.text('Call by phone instead'), findsNothing);
  });

  test('reads calling from a ride and treats anything else as closed', () {
    expect(CallingWindow.fromJson(null), CallingWindow.closed);
    expect(CallingWindow.fromJson({'open': true, 'closesAt': null}), live);
    final after = CallingWindow.fromJson({
      'open': true,
      'closesAt': '2026-12-23T10:15:00.000Z',
    });
    expect(after.isOpenAt(DateTime.utc(2026, 12, 23, 10, 10)), isTrue);
    expect(after.isOpenAt(DateTime.utc(2026, 12, 23, 10, 16)), isFalse);
  });
}

class _MissedRepo implements CallsRepository {
  _MissedRepo(this.result);

  final MissedCalls result;

  @override
  Future<MissedCalls> missed(String rideId) async => result;

  @override
  Stream<void> get missedChanges => const Stream.empty();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
