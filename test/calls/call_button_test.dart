import 'dart:async';

import 'package:drup/features/app_config/app_config_repository.dart';
import 'package:drup/features/calls/model/call.dart';
import 'package:drup/features/calls/ui/widgets/call_button.dart';
import 'package:drup/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// Spec 0009, AC-1 and AC-3: the in app Call button shows only when the admin
/// switch says yes and the ride's calling window is open. It stays hidden
/// while the switch loads, when it can't be read, and when it is off.
void main() {
  const peer = CallPeer(
    userId: '',
    firstName: 'Chinedu',
    roleLabel: 'Your driver',
  );

  Widget host({
    required Future<bool> Function() audioCalls,
    required CallingWindow calling,
  }) => ProviderScope(
    overrides: [audioCallsEnabledProvider.overrideWith((ref) => audioCalls())],
    child: MaterialApp(
      theme: AppTheme.light,
      home: Scaffold(
        body: CallButton(
          rideId: 'r1',
          peer: peer,
          otherPerson: 'your driver',
          calling: calling,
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
