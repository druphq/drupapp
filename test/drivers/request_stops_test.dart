import 'package:drup/features/drivers/model/request_stops.dart';
import 'package:drup/network/socket_models.dart';
import 'package:flutter_test/flutter_test.dart';

/// The driver sees how many stops an offer has before accepting (spec 0007).
void main() {
  test('a live offer says how many stops and drops', () {
    expect(
      requestStopsLabel({'deliveryShape': 'many_drops', 'stopCount': 4}),
      '4 stops · 3 drops',
    );
    expect(
      requestStopsLabel({'deliveryShape': 'many_pickups', 'stopCount': 3}),
      '3 stops · 2 pickups',
    );
  });

  test('the nearby list counts the stops it carries, not return stops', () {
    expect(
      requestStopsLabel({
        'deliveryShape': 'many_drops',
        'deliveryStops': [
          {'kind': 'pickup'},
          {'kind': 'dropoff'},
          {'kind': 'dropoff'},
          {'kind': 'return'},
        ],
      }),
      '3 stops · 2 drops',
    );
  });

  test('a single delivery or a ride shows nothing', () {
    expect(requestStopsLabel({'rideType': 'ride'}), isNull);
    expect(requestStopsLabel({'deliveryStops': <dynamic>[]}), isNull);
  });

  test('the live offer keeps the stop count it was sent', () {
    final event = RideNewEvent.fromJson({
      'rideId': 'r1',
      'rideNumber': 'DR1',
      'rideType': 'delivery',
      'pickup': {
        'address': 'A',
        'coordinates': {
          'type': 'Point',
          'coordinates': [3.3, 6.5],
        },
      },
      'dropoff': {
        'address': 'B',
        'coordinates': {
          'type': 'Point',
          'coordinates': [3.4, 6.6],
        },
      },
      'vehicleType': 'sedan',
      'estimatedFare': 5000,
      'deliveryShape': 'many_drops',
      'stopCount': 4,
    });
    expect(event.deliveryShape, 'many_drops');
    expect(event.stopCount, 4);
  });
}
