import 'dart:io';

import 'package:drup/core/notifications/push_notifications.dart';
import 'package:drup/router/app_routes.dart';
import 'package:flutter_test/flutter_test.dart';

/// Every route a push can open must exist in the router. Before this test,
/// `AppScreens.riderStatusRoute` was defined but never registered, so tapping
/// a ride matched, driver arrived or ride started push showed
/// "GoException: no routes for location: /ride-status".
void main() {
  final screens = File('lib/router/app_routes.dart').readAsStringSync();
  final router = File('lib/router/app_router.dart').readAsStringSync();

  test('every route declared in AppScreens is registered', () {
    final declared = RegExp(
      r'static final (\w+) = (?:GoRoute|ShellRoute|StatefulShellRoute)',
    ).allMatches(screens).map((m) => m.group(1)!);
    // Registered either in the router's list or as a child of a shell route.
    final children = RegExp(r'routes: \[([^\]]*)\]')
        .allMatches(screens)
        .expand((m) => m.group(1)!.split(','))
        .map((s) => s.trim());
    final missing = [
      for (final name in declared)
        if (!router.contains('AppScreens.$name') && !children.contains(name))
          name,
    ];
    expect(missing, isEmpty, reason: 'Declared but never registered: $missing');
  });

  test('the routes pushes open are declared paths', () {
    final pushRoutes = {
      for (final type in [
        'ride_new',
        'driver_approved',
        'ride_matched',
        'driver_arrived',
        'ride_started',
        'ride_completed',
        'payment_success',
      ])
        routeFor({'type': type}),
    }.whereType<String>();
    for (final path in pushRoutes) {
      expect(
        [AppRoutes.rideStatusRoute, AppRoutes.rideHistoryRoute,
         AppRoutes.driverRideRequestsRoute, AppRoutes.driverHomeRoute],
        contains(path),
      );
    }
  });
}
