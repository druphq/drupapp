import 'dart:convert';

import 'package:drup/network/socket_models.dart';
import 'package:flutter_test/flutter_test.dart';

/// Events built from the exact shapes drup-api sends. Before, a driver's
/// cancel event was dropped because it has no `rideNumber` or `message`.
void main() {
  Map<String, dynamic> fromServer(Map<String, Object?> payload) =>
      jsonDecode(jsonEncode(payload)) as Map<String, dynamic>;

  test('reads the cancel event the server sends to drivers', () {
    final event = RideCancelledEvent.fromJson(
      fromServer({
        'rideId': '6b25976f3f0127f790aaa9b9',
        'cancelledBy': 'user',
        'reason': 'Changed my plans',
      }),
    );

    expect(event.rideId, '6b25976f3f0127f790aaa9b9');
    expect(event.message, isNotEmpty);
  });

  test('reads a new ride offer with nested pickup and dropoff', () {
    final event = RideNewEvent.fromJson(
      fromServer({
        'rideId': 'r1',
        'rideNumber': 'DRP-1',
        'pickup': {
          'address': 'Ikeja',
          'coordinates': {
            'type': 'Point',
            'coordinates': [3.3674, 6.5544],
          },
        },
        'dropoff': {
          'address': 'Yaba',
          'coordinates': {
            'type': 'Point',
            'coordinates': [3.3214, 6.5774],
          },
        },
        'estimatedFare': 2500,
        'estimatedDistance': 8948,
        'estimatedDuration': 791,
        'vehicleType': 'sedan',
        'rideType': 'individual',
      }),
    );

    expect(event.rideNumber, 'DRP-1');
    expect(event.pickup.address, 'Ikeja');
    expect(event.fare.totalFare, 2500);
  });
}
