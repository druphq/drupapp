import 'package:drup/core/notifications/push_notifications.dart';
import 'package:drup/router/app_routes.dart';
import 'package:flutter_test/flutter_test.dart';

/// Which pushes ring and where a tap goes, for every push type drup-api sends
/// (src/services/push.service.js and src/jobs/scheduledRide.jobs.js).
void main() {
  group('channelIdFor', () {
    test('a ride offered to a driver rings', () {
      expect(channelIdFor({'type': 'ride_new'}), rideRequestChannelId);
      expect(channelIdFor({'type': 'scheduled_ride_urgent'}), rideRequestChannelId);
    });

    test('every other update uses the normal channel', () {
      for (final type in [
        'scheduled_ride_broadcast',
        'ride_scheduled',
        'ride_matched',
        'driver_arrived',
        'ride_started',
        'ride_completed',
        'ride_cancelled',
        'payment_success',
        'driver_approved',
      ]) {
        expect(channelIdFor({'type': type}), defaultChannelId, reason: type);
      }
      expect(channelIdFor({}), defaultChannelId);
    });

    test('matches the channel ids the server names', () {
      expect(rideRequestChannelId, 'drup_ride_requests');
      expect(defaultChannelId, 'drup_default');
    });
  });

  group('routeFor', () {
    test('opens the trip screen for that exact ride', () {
      expect(
        routeFor({'type': 'ride_started', 'rideId': 'r1'}),
        '${AppRoutes.rideStatusRoute}?rideId=r1',
      );
      expect(
        routeFor({'type': 'ride_matched'}),
        AppRoutes.rideStatusRoute,
      );
    });

    test('ride offers open the driver ride requests list', () {
      for (final type in [
        'ride_new',
        'ride_scheduled',
        'scheduled_ride_broadcast',
        'scheduled_ride_urgent',
      ]) {
        expect(routeFor({'type': type}), AppRoutes.driverRideRequestsRoute, reason: type);
      }
    });

    test('a passenger cancelling sends the driver home', () {
      expect(
        routeFor({'type': 'ride_cancelled', 'cancelledBy': 'user'}),
        AppRoutes.driverHomeRoute,
      );
      expect(routeFor({'type': 'driver_approved'}), AppRoutes.driverHomeRoute);
    });

    test('live trip updates open the ride status for the passenger', () {
      for (final type in ['ride_matched', 'driver_arrived', 'ride_started']) {
        expect(routeFor({'type': type}), AppRoutes.rideStatusRoute, reason: type);
      }
    });

    test('finished, cancelled and paid rides open My Rides', () {
      expect(routeFor({'type': 'ride_completed'}), AppRoutes.rideHistoryRoute);
      expect(routeFor({'type': 'payment_success'}), AppRoutes.rideHistoryRoute);
      expect(
        routeFor({'type': 'ride_cancelled', 'cancelledBy': 'driver'}),
        AppRoutes.rideHistoryRoute,
      );
      expect(
        routeFor({'type': 'ride_cancelled', 'cancelledBy': 'system'}),
        AppRoutes.rideHistoryRoute,
      );
    });

    test('an unknown push just opens the app', () {
      expect(routeFor({'type': 'something_new'}), isNull);
      expect(routeFor({}), isNull);
    });
  });
}
