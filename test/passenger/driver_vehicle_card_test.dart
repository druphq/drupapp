import 'dart:convert';

import 'package:drup/features/passenger/model/ride_api_models.dart';
import 'package:drup/features/passenger/ui/widgets/driver_info_card.dart';
import 'package:drup/features/passenger/ui/widgets/driver_matched_widget.dart';
import 'package:drup/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Known issue #9: the rider's driver card showed a made up plate
/// ("ABC-123-XY") and no car, so riders couldn't check the car pulling up.
/// The card now shows the driver's real car and plate from the ride
/// (GET /rides/:id populates `driver` with `vehicle` and `rating`).
void main() {
  BookedRide ride(Map<String, dynamic> driver) {
    final json = jsonDecode(_ride) as Map<String, dynamic>;
    json['driver'] = driver;
    return BookedRide.fromJson(json);
  }

  const vehicle = {
    'type': 'sedan',
    'make': 'Toyota',
    'model': 'Corolla',
    'year': 2019,
    'color': 'Black',
    'licensePlate': 'lnd 123 ab',
  };

  Map<String, dynamic> driver({Object? vehicle, Object? rating}) => {
    '_id': '6760a1b2c3d4e5f6000000aa',
    'firstName': 'Dan',
    'lastName': 'Okafor',
    if (vehicle != null) 'vehicle': vehicle,
    if (rating != null) 'rating': rating,
  };

  Future<void> pump(WidgetTester tester, Widget child) => tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light,
      home: Scaffold(body: child),
    ),
  );

  testWidgets('the driver card shows the real car and plate', (tester) async {
    await pump(
      tester,
      DriverInfoCard(
        bookedRide: ride(
          driver(vehicle: vehicle, rating: {'average': 4.8, 'count': 12}),
        ),
      ),
    );

    expect(find.text('Dan'), findsOneWidget);
    expect(find.textContaining('Okafor'), findsNothing);
    expect(find.text('Black Toyota Corolla'), findsOneWidget);
    expect(find.text('LND 123 AB'), findsOneWidget);
    expect(find.bySemanticsLabel('Plate number LND 123 AB'), findsOneWidget);
    expect(find.text('ABC-123-XY'), findsNothing);
  });

  testWidgets('the plate chip hides when the plate is missing', (tester) async {
    await pump(
      tester,
      DriverInfoCard(
        bookedRide: ride(
          driver(vehicle: {'make': 'Toyota', 'model': 'Corolla'}),
        ),
      ),
    );

    expect(find.text('Toyota Corolla'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('Plate number')), findsNothing);
    expect(find.text('ABC-123-XY'), findsNothing);
  });

  testWidgets('a driver with no car or rating still shows their name', (
    tester,
  ) async {
    // The deliveries list populates the driver without `rating`, and a driver
    // may have no car yet: parsing used to throw on both.
    final booked = ride(driver());
    expect(booked.driver!.vehicle, isNull);
    expect(booked.driver!.rating, isNull);

    await pump(tester, DriverInfoCard(bookedRide: booked));

    expect(find.text('Dan'), findsOneWidget);
    expect(find.textContaining('Okafor'), findsNothing);
    expect(find.bySemanticsLabel(RegExp('Plate number')), findsNothing);
  });

  test('a driver sent as a plain id is treated as not shown yet', () {
    final json = jsonDecode(_ride) as Map<String, dynamic>;
    json['driver'] = '6760a1b2c3d4e5f6000000aa';
    expect(BookedRide.fromJson(json).driver, isNull);
  });

  testWidgets('the driver matched view shows the car from the ride', (
    tester,
  ) async {
    await pump(
      tester,
      DriverMatchedWidget(ride: ride(driver(vehicle: vehicle))),
    );

    expect(find.text('Black Toyota Corolla'), findsOneWidget);
    expect(find.text('LND 123 AB'), findsOneWidget);
    expect(find.textContaining('Ifeanyi'), findsNothing);
    expect(find.textContaining('ratings'), findsNothing);
    expect(find.textContaining('Arriving in 3 Days'), findsNothing);
  });
}

const _ride = '''
{
  "_id": "6760a1b2c3d4e5f601234567",
  "rideNumber": "DRP-1001",
  "rideType": "individual",
  "vehicleType": "sedan",
  "pickup": {
    "address": "Murtala Muhammed Airport",
    "coordinates": {"type": "Point", "coordinates": [3.3211, 6.5774]}
  },
  "dropoff": {
    "address": "Lekki Phase 1",
    "coordinates": {"type": "Point", "coordinates": [3.4746, 6.4478]}
  },
  "stops": [],
  "isScheduled": false,
  "fare": {"baseFare": 1000, "totalFare": 5000},
  "currency": "NGN",
  "paymentMethod": "card",
  "paymentStatus": "paid",
  "status": "matched",
  "sharedWith": [],
  "createdAt": "2026-12-17T10:00:00.000Z"
}
''';
