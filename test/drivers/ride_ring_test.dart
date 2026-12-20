import 'package:drup/core/notifications/push_notifications.dart';
import 'package:drup/features/drivers/ui/widgets/incoming_ride_popup.dart';
import 'package:drup/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Spec 0002: with the app open, new ride cards ring once, and the push for
/// the same ride does not show a second notification.
void main() {
  Map<String, dynamic> ride(String id) => {
    '_id': id,
    'rideType': 'individual',
    'pickup': {'address': 'Umueze Road'},
    'dropoff': {'address': 'Airport'},
    'fare': {'totalFare': 12100},
  };

  Widget host({
    required List<Map<String, dynamic>> rides,
    required void Function(List<Map<String, dynamic>>) onNew,
    required VoidCallback onStop,
    void Function(Map<String, dynamic>)? onTap,
  }) => MaterialApp(
    theme: AppTheme.light,
    home: Scaffold(
      body: Stack(
        children: [
          IncomingRidePopups(
            rides: rides,
            onTap: onTap ?? (_) {},
            onDismiss: (_) {},
            onNewRides: onNew,
            onRingStop: onStop,
          ),
        ],
      ),
    ),
  );

  testWidgets('two rides arriving together ring once (AC-13)', (tester) async {
    final rings = <int>[];
    await tester.pumpWidget(
      host(
        rides: [ride('a'), ride('b')],
        onNew: (r) => rings.add(r.length),
        onStop: () {},
      ),
    );
    await tester.pump();

    expect(rings, [2]);
  });

  testWidgets('a ride already shown does not ring again (AC-10)', (
    tester,
  ) async {
    final rings = <int>[];
    void onNew(List<Map<String, dynamic>> r) => rings.add(r.length);
    await tester.pumpWidget(
      host(rides: [ride('a')], onNew: onNew, onStop: () {}),
    );
    await tester.pump();
    await tester.pumpWidget(
      host(rides: [ride('a')], onNew: onNew, onStop: () {}),
    );
    await tester.pump();

    expect(rings, [1]);
  });

  testWidgets('tapping a card stops the ring (AC-10)', (tester) async {
    var stops = 0;
    await tester.pumpWidget(
      host(rides: [ride('a')], onNew: (_) {}, onStop: () => stops++),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    await tester.tap(find.byKey(const ValueKey('a')));
    expect(stops, 1);
    // Let the card's 30 seconds run out so no timer is left behind.
    await tester.pump(const Duration(seconds: 31));
    await tester.pumpAndSettle();
  });

  testWidgets('the ring stops when the card runs out (AC-10)', (tester) async {
    var stops = 0;
    await tester.pumpWidget(
      host(rides: [ride('a')], onNew: (_) {}, onStop: () => stops++),
    );
    await tester.pump(const Duration(seconds: 31));
    await tester.pumpAndSettle();

    expect(stops, greaterThanOrEqualTo(1));
  });

  test('ride requests are not shown again as a notification while open (AC-11)',
      () {
    expect(shownWhileOpen({'type': 'ride_new'}), isFalse);
    expect(shownWhileOpen({'type': 'scheduled_ride_urgent'}), isFalse);
    expect(shownWhileOpen({'type': 'scheduled_ride_broadcast'}), isTrue);
    expect(shownWhileOpen({'type': 'ride_matched'}), isTrue);
  });
}
