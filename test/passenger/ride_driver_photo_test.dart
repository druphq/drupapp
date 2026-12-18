import 'dart:convert';

import 'package:drup/features/passenger/model/ride_api_models.dart';
import 'package:flutter_test/flutter_test.dart';

/// GET /rides/history (local test data) shaped like the server sends it: the
/// assigned driver is populated and their photo is `{url, publicId}`. The app
/// read the photo as text, so the whole history failed to load and the Rides
/// screen showed a raw "is not a subtype of type 'String?' in type cast" error
/// under Upcoming.
void main() {
  Map<String, dynamic> ride(Object? photo) =>
      jsonDecode(_ride(jsonEncode(photo))) as Map<String, dynamic>;

  test('reads a ride whose driver photo is an object', () {
    final booked = BookedRide.fromJson(
      ride({
        'url': 'https://res.cloudinary.com/demo/image/upload/dan.jpg',
        'publicId': 'drivers/dan',
      }),
    );

    expect(booked.driver!.firstName, 'Dan');
    expect(
      booked.driver!.profilePhoto,
      'https://res.cloudinary.com/demo/image/upload/dan.jpg',
    );
  });

  test('still reads a driver photo sent as a plain link', () {
    final booked = BookedRide.fromJson(
      ride('https://res.cloudinary.com/demo/image/upload/dan.jpg'),
    );

    expect(
      booked.driver!.profilePhoto,
      'https://res.cloudinary.com/demo/image/upload/dan.jpg',
    );
  });

  test('reads a driver with no photo', () {
    expect(BookedRide.fromJson(ride(null)).driver!.profilePhoto, isNull);
    expect(BookedRide.fromJson(ride({})).driver!.profilePhoto, isNull);
  });
}

String _ride(String photo) => '''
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
  "isScheduled": true,
  "scheduledTime": "2026-12-20T09:00:00.000Z",
  "fare": {"baseFare": 1000, "totalFare": 5000},
  "currency": "NGN",
  "paymentMethod": "card",
  "paymentStatus": "paid",
  "status": "driver_assigned",
  "sharedWith": [],
  "createdAt": "2026-12-17T10:00:00.000Z",
  "driver": {
    "_id": "6760a1b2c3d4e5f6000000aa",
    "firstName": "Dan",
    "lastName": "Okafor",
    "profilePhoto": $photo,
    "vehicle": {"type": "sedan", "make": "Toyota", "model": "Corolla"},
    "rating": {"average": 4.8, "count": 12}
  }
}
''';
