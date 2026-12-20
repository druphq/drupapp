import 'package:drup/network/socket_models.dart';
import 'package:flutter_test/flutter_test.dart';

/// The server's ride:driver_arrived carries only rideId and message (and a
/// passengerId on a shared trip), never rideNumber. Parsing must not fail.
void main() {
  test('parses the payload the server actually sends', () {
    final event = RideDriverArrivedEvent.fromJson({
      'rideId': 'r1',
      'message': 'Your driver has arrived',
    });

    expect(event.rideId, 'r1');
    expect(event.rideNumber, '');
    expect(event.message, 'Your driver has arrived');
  });

  test('parses the shared trip payload with a passengerId', () {
    final event = RideDriverArrivedEvent.fromJson({
      'rideId': 'r2',
      'passengerId': 'p1',
      'message': 'Your driver has arrived at your pickup location',
    });

    expect(event.rideId, 'r2');
  });
}
