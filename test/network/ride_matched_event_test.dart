import 'dart:convert';

import 'package:drup/network/socket_models.dart';
import 'package:flutter_test/flutter_test.dart';

/// The `ride:matched` socket event as drup-api sends it (src/services/ride.service.js,
/// local test data). The app expected `_id`, a number rating, a top level
/// vehicle, a ride number, an arrival estimate and a message, none of which the
/// server sends, so every matched event failed to parse and was dropped.
void main() {
  RideMatchedEvent parse(String payload) => RideMatchedEvent.fromJson(
    Map<String, dynamic>.from(jsonDecode(payload) as Map),
  );

  test('reads the matched event the server sends', () {
    final event = parse(_matched);

    expect(event.rideId, '6760a1b2c3d4e5f601234567');
    expect(event.rideNumber, isNull);
    expect(event.driver.id, '6760a1b2c3d4e5f6000000aa');
    expect(event.driver.fullName, 'Dan Okafor');
    expect(event.driver.phone, '+2348012345678');
    expect(
      event.driver.profilePhoto,
      'https://res.cloudinary.com/demo/image/upload/dan.jpg',
    );
    expect(event.driver.rating, 4.8);
    expect(event.vehicle!.displayName, 'Black Toyota Corolla');
    expect(event.vehicle!.licensePlate, 'LND123AB');
  });

  test('reads a driver with no photo, no vehicle and no ratings yet', () {
    final event = parse('''
{
  "rideId": "6760a1b2c3d4e5f601234567",
  "driver": {
    "id": "6760a1b2c3d4e5f6000000aa",
    "firstName": "Dan",
    "lastName": "Okafor",
    "phone": "+2348012345678",
    "rating": {"average": 0, "count": 0}
  }
}
''');

    expect(event.driver.profilePhoto, isNull);
    expect(event.driver.rating, 0);
    expect(event.vehicle, isNull);
  });

  test('still reads the older shape with a top level vehicle', () {
    final event = parse('''
{
  "rideId": "6760a1b2c3d4e5f601234567",
  "rideNumber": "DRP-1001",
  "driver": {
    "_id": "6760a1b2c3d4e5f6000000aa",
    "firstName": "Dan",
    "lastName": "Okafor",
    "phone": "+2348012345678",
    "profilePhoto": "https://res.cloudinary.com/demo/image/upload/dan.jpg",
    "rating": 4.5
  },
  "vehicle": {"make": "Toyota", "model": "Corolla", "licensePlate": "LND123AB", "color": "Black"},
  "estimatedArrival": 6,
  "message": "Your driver is on the way"
}
''');

    expect(event.rideNumber, 'DRP-1001');
    expect(event.driver.id, '6760a1b2c3d4e5f6000000aa');
    expect(event.driver.rating, 4.5);
    expect(event.vehicle!.make, 'Toyota');
    expect(event.estimatedArrival, 6);
    expect(event.message, 'Your driver is on the way');
  });
}

const _matched = '''
{
  "rideId": "6760a1b2c3d4e5f601234567",
  "driver": {
    "id": "6760a1b2c3d4e5f6000000aa",
    "firstName": "Dan",
    "lastName": "Okafor",
    "phone": "+2348012345678",
    "profilePhoto": {
      "url": "https://res.cloudinary.com/demo/image/upload/dan.jpg",
      "publicId": "drivers/dan"
    },
    "vehicle": {
      "type": "sedan",
      "make": "Toyota",
      "model": "Corolla",
      "year": 2020,
      "color": "Black",
      "licensePlate": "LND123AB",
      "photos": []
    },
    "rating": {"average": 4.8, "count": 12}
  }
}
''';
