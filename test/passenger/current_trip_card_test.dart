import 'package:drup/features/passenger/model/ride_api_models.dart';
import 'package:drup/features/passenger/ui/widgets/current_trip_card.dart';
import 'package:drup/router/app_routes.dart';
import 'package:drup/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// "Your trip" on the rider's home screen: the way back to a trip happening
/// now, shown only for a matched, arriving or under way ride.
void main() {
  BookedRide ride(
    String status, {
    String? driver = 'Diego',
    String rideType = 'shared_3',
  }) => BookedRide.fromJson({
    '_id': 'r1',
    'rideNumber': 'DRP-1',
    'rideType': rideType,
    'vehicleType': 'sedan',
    'pickup': {
      'address': 'Door 3',
      'coordinates': {
        'type': 'Point',
        'coordinates': [3.32, 6.57],
      },
    },
    'dropoff': {
      'address': 'Lekki',
      'coordinates': {
        'type': 'Point',
        'coordinates': [3.47, 6.44],
      },
    },
    'stops': [],
    'fare': {'baseFare': 500, 'totalFare': 1892},
    'currency': 'NGN',
    'paymentMethod': 'card',
    'paymentStatus': 'completed',
    'status': status,
    'sharedWith': [],
    'createdAt': '2026-12-26T17:00:00.000Z',
    if (driver != null)
      'driver': {'_id': 'd1', 'firstName': driver, 'lastName': 'Eke'},
  });

  test('says where the trip stands, and nothing for a ride not happening', () {
    expect(currentTripTitle('matched'), 'Your driver is matched');
    expect(currentTripTitle('driver_arriving'), 'Your driver is on the way');
    expect(currentTripTitle('in_progress'), "You're on your trip");
    for (final status in ['booked', 'confirmed', 'completed', 'cancelled']) {
      expect(currentTripTitle(status), isNull);
    }
  });

  testWidgets('shows the driver and opens the trip from one big target', (
    tester,
  ) async {
    var opened = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: CurrentTripCard(
            ride: ride('driver_arriving'),
            onOpen: () => opened++,
          ),
        ),
      ),
    );

    expect(find.text('Your driver is on the way'), findsOneWidget);
    expect(find.text('Diego · See your trip'), findsOneWidget);
    expect(
      tester.getSize(find.byType(CurrentTripCard)).height,
      greaterThanOrEqualTo(64),
    );
    await tester.tap(find.byType(CurrentTripCard));
    expect(opened, 1);
  });

  testWidgets('without a driver name it just offers the trip', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: CurrentTripCard(
            ride: ride('matched', driver: null),
            onOpen: () {},
          ),
        ),
      ),
    );
    expect(find.text('See your trip'), findsOneWidget);
  });

  test('a ride opens the trip screen, a delivery its details', () {
    expect(
      currentTripLocation(ride('matched')),
      '${AppRoutes.rideStatusRoute}?rideId=r1',
    );
    expect(
      currentTripLocation(ride('matched', rideType: 'delivery')),
      '${AppRoutes.deliveryDetailsRoute}?rideId=r1',
    );
  });

  testWidgets('a delivery says delivery, not trip', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: CurrentTripCard(
            ride: ride('in_progress', rideType: 'delivery'),
            onOpen: () {},
          ),
        ),
      ),
    );
    expect(find.text('Your package is on its way'), findsOneWidget);
    expect(find.text('Diego · See your delivery'), findsOneWidget);
    expect(find.byIcon(Icons.local_shipping_outlined), findsOneWidget);
    expect(find.textContaining('trip'), findsNothing);
  });
}
