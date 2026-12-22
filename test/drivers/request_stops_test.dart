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

  double sum(List<FareRow> rows) =>
      rows.fold<double>(0, (t, r) => t + r.amount);

  test('a multi stop fare lists the stop fee and adds up to the total', () {
    // A stored fare from a real 3 stop booking.
    final rows = requestFareRows({
      'baseFare': 800,
      'distanceFare': 48,
      'timeFare': 0,
      'serviceFee': 127,
      'totalFare': 1300,
      'packageSurcharge': 0,
      'stopFeeEach': 300,
      'stopFees': 300,
    });
    expect(rows.map((r) => r.label), contains('Stop fee (1 extra stop)'));
    expect(
      rows.firstWhere((r) => r.label == 'Rounding and minimum fare').amount,
      25,
    );
    expect(sum(rows), 1300);
  });

  test('a single delivery adds up too, with no stop fee row', () {
    final rows = requestFareRows({
      'baseFare': 800,
      'distanceFare': 493,
      'timeFare': 0,
      'serviceFee': 194,
      'totalFare': 1500,
      'stopFees': 0,
    });
    expect(rows.any((r) => r.label.startsWith('Stop fee')), isFalse);
    expect(sum(rows), 1500);
  });

  test('a fare whose parts already match shows no rounding row', () {
    final rows = requestFareRows({
      'baseFare': 1000,
      'distanceFare': 400,
      'packageSurcharge': 100,
      'serviceFee': 0,
      'totalFare': 2100,
      'stopFeeEach': 300,
      'stopFees': 600,
    });
    expect(rows.any((r) => r.label.startsWith('Rounding')), isFalse);
    expect(rows.map((r) => r.label), contains('Package size'));
    expect(rows.map((r) => r.label), contains('Stop fees (2 extra stops)'));
    expect(sum(rows), 2100);
  });

  test('every parcel shows on a multi stop offer, from either source', () {
    final live = requestStopPackages({
      'deliveryShape': 'many_drops',
      'stopCount': 3,
      'stopPackages': [
        {'kind': 'dropoff', 'size': 'small', 'description': 'Shoes'},
        {'kind': 'dropoff', 'size': 'medium', 'description': 'Bag'},
      ],
    });
    expect(live.map((p) => p['description']), ['Shoes', 'Bag']);

    final listed = requestStopPackages({
      'deliveryShape': 'many_drops',
      'deliveryStops': [
        {'kind': 'pickup', 'package': <String, dynamic>{}},
        {
          'kind': 'dropoff',
          'package': {'size': 'small', 'description': 'Shoes'},
        },
        {
          'kind': 'dropoff',
          'package': {'size': 'medium', 'description': 'Bag'},
        },
      ],
    });
    expect(listed.map((p) => p['size']), ['small', 'medium']);
    expect(
      requestStopPackages({
        'package': {'size': 'small'},
      }),
      isEmpty,
    );
  });

  test('the live offer keeps its parcels', () {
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
      'stopPackages': [
        {'kind': 'dropoff', 'size': 'small', 'description': 'Shoes'},
      ],
    });
    expect(event.stopPackages?.single['description'], 'Shoes');
  });
}
