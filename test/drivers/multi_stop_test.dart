import 'package:drup/features/drivers/model/driver_route_planner.dart';
import 'package:drup/features/drivers/model/driver_route_tracker.dart';
import 'package:drup/features/drivers/ui/widgets/delivery_stops_card.dart';
import 'package:drup/features/drivers/ui/widgets/driver_route_bits.dart';
import 'package:drup/features/passenger/model/delivery_api_models.dart';
import 'package:drup/features/passenger/model/delivery_stop.dart';
import 'package:drup/features/passenger/model/ride_api_models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

/// Spec 0007: multi stop deliveries in the app. The planner's stop rule, the
/// stop model, the next action and the request bodies.
void main() {
  final now = DateTime.utc(2026, 12, 21, 12);

  Map<String, dynamic> stop(
    String id,
    String kind,
    int order,
    String status, {
    double lat = 6.5,
    double lng = 3.3,
    String? code,
    int? wait,
  }) => {
    '_id': id,
    'kind': kind,
    'order': order,
    'status': status,
    'location': {
      'address': 'Stop $id street',
      'coordinates': {
        'type': 'Point',
        'coordinates': [lng, lat],
      },
    },
    'contact': {'name': 'Contact $id', 'phone': '+2348011110000'},
    'package': {'description': 'Box $id', 'size': 'small'},
    'deliveryCode': ?code,
    'waitSecondsLeft': ?wait,
  };

  Map<String, dynamic> ride(
    List<Map<String, dynamic>> stops, {
    String status = 'matched',
  }) => {
    '_id': 'r1',
    'status': status,
    'rideType': 'delivery',
    'pickup': stops.first['location'],
    'dropoff': stops.last['location'],
    'deliveryStops': stops,
  };

  group('the route planner leads to the current stop (AC-13)', () {
    test(
      'the pickup stop first, as the package kind, with its id in the leg key',
      () {
        final r = ride([
          stop('a', 'pickup', 1, 'pending'),
          stop('b', 'dropoff', 2, 'pending', lat: 6.6),
          stop('c', 'dropoff', 3, 'pending', lat: 6.7),
        ]);
        final s = DriverRoutePlanner.stopFor(r, now: now)!;
        expect(s.kind, DriverStopKind.package);
        expect(s.legKey, 'r1|package|a');
        expect(s.point, const LatLng(6.5, 3.3));
        expect(s.stopNumber, 1);
        expect(s.stopCount, 3);
      },
    );

    test('finishing a stop starts a new leg to the next one', () {
      final before = DriverRoutePlanner.stopFor(
        ride([
          stop('a', 'pickup', 1, 'arrived'),
          stop('b', 'dropoff', 2, 'pending', lat: 6.6),
        ], status: 'driver_arriving'),
        now: now,
      )!;
      final after = DriverRoutePlanner.stopFor(
        ride([
          stop('a', 'pickup', 1, 'done'),
          stop('b', 'dropoff', 2, 'pending', lat: 6.6),
        ], status: 'in_progress'),
        now: now,
      )!;
      expect(before.legKey, isNot(after.legKey));
      expect(after.kind, DriverStopKind.dropoff);
      expect(after.point, const LatLng(6.6, 3.3));
    });

    test(
      'in_progress can still mean another pickup on a many pickups trip',
      () {
        final s = DriverRoutePlanner.stopFor(
          ride([
            stop('a', 'pickup', 1, 'done'),
            stop('b', 'pickup', 2, 'pending', lat: 6.6),
            stop('c', 'dropoff', 3, 'pending', lat: 6.7),
          ], status: 'in_progress'),
          now: now,
        )!;
        expect(s.kind, DriverStopKind.package);
        expect(s.legKey, 'r1|package|b');
      },
    );

    test('a failed stop is skipped, and a return stop has its own kind', () {
      final s = DriverRoutePlanner.stopFor(
        ride([
          stop('a', 'pickup', 1, 'done'),
          stop('b', 'dropoff', 2, 'failed'),
          stop('c', 'return', 3, 'pending'),
        ], status: 'in_progress'),
        now: now,
      )!;
      expect(s.kind, DriverStopKind.returning);
      expect(s.isPickupSide, isFalse);
      expect(s.stopNumber, 3);
    });

    test('no route once every stop is finished', () {
      final s = DriverRoutePlanner.stopFor(
        ride([
          stop('a', 'pickup', 1, 'done'),
          stop('b', 'dropoff', 2, 'done'),
        ], status: 'in_progress'),
        now: now,
      );
      expect(s, isNull);
    });

    test('an empty stop list keeps the single delivery rules', () {
      final r = ride([stop('a', 'pickup', 1, 'pending')])
        ..['deliveryStops'] = [];
      final s = DriverRoutePlanner.stopFor(r, now: now)!;
      expect(s.legKey, 'r1|package|-');
      expect(s.isMultiStop, isFalse);
    });

    test('the card names the stop and the return wording', () {
      const returning = DriverStop(
        point: LatLng(6.5, 3.3),
        kind: DriverStopKind.returning,
        legKey: 'r1|returning|c',
        placeName: 'Yaba',
        stopNumber: 3,
        stopCount: 3,
      );
      final view = DriverRouteView(stop: returning);
      // Standing on it: "You're at the return".
      expect(
        driverRouteText(view, driver: const LatLng(6.5, 3.3), shared: false),
        "Stop 3 of 3 · You're at the return",
      );
    });
  });

  group('the stop model (AC-10)', () {
    test('reads stops in order, with no code for a driver', () {
      final stops = DeliveryStop.listFrom([
        stop('b', 'dropoff', 2, 'pending', wait: 30),
        stop('a', 'pickup', 1, 'arrived'),
      ]);
      expect(stops.map((s) => s.id), ['a', 'b']);
      expect(stops.first.kind, DeliveryStopKind.pickup);
      expect(stops.last.waitSecondsLeft, 30);
      expect(stops.last.deliveryCode, isNull);
      expect(currentDeliveryStop(stops)!.id, 'a');
    });

    test('skips anything that is not a stop', () {
      expect(
        DeliveryStop.listFrom([
          1,
          'x',
          {'_id': 'a'},
        ]),
        isEmpty,
      );
      expect(DeliveryStop.listFrom(null), isEmpty);
    });

    test('the next action follows the stop (AC-11)', () {
      final stops = DeliveryStop.listFrom([
        stop('a', 'pickup', 1, 'arrived'),
        stop('b', 'dropoff', 2, 'pending'),
      ]);
      expect(nextStopAction(stops[0]), DeliveryStopAction.collect);
      expect(nextStopAction(stops[1]), DeliveryStopAction.arrive);
      final atDrop = DeliveryStop.listFrom([
        stop('b', 'dropoff', 2, 'arrived'),
      ]);
      expect(nextStopAction(atDrop.single), DeliveryStopAction.deliver);
      expect(nextStopAction(null), isNull);
    });
  });

  group('request bodies (AC-3, AC-7)', () {
    const pickup = DeliveryStopDraft(
      kind: DeliveryStopKind.pickup,
      address: 'Yaba',
      name: 'Yaba',
      latitude: 6.5,
      longitude: 3.37,
      contactName: 'Ada',
      contactPhone: '+2348011112222',
    );
    const drop = DeliveryStopDraft(
      kind: DeliveryStopKind.dropoff,
      address: 'Lekki',
      name: 'Lekki',
      latitude: 6.44,
      longitude: 3.47,
      contactName: 'Bola',
      contactPhone: '+2348011113333',
      packageDescription: 'Shoes',
      packageSize: 'medium',
    );
    final loc = RideLocation(
      address: 'x',
      name: 'x',
      coordinates: RideCoordinates(latitude: 1, longitude: 1),
    );

    test('an estimate with stops sends only the stops', () {
      final json = DeliveryEstimateRequest(
        pickup: loc,
        dropoff: loc,
        packageSize: 'medium',
        stops: const [pickup, drop, drop],
      ).toJson();
      expect(json.keys, ['stops']);
      expect((json['stops'] as List)[1], {
        'kind': 'dropoff',
        'location': {
          'address': 'Lekki',
          'coordinates': {'latitude': 6.44, 'longitude': 3.47},
        },
        'packageSize': 'medium',
      });
    });

    test(
      'a booking with stops sends stops and the total seen, no single fields',
      () {
        final json = BookDeliveryRequest(
          pickup: loc,
          dropoff: loc,
          vehicleType: 'sedan',
          recipient: const DeliveryRecipient(name: 'R', phone: '1'),
          package: const DeliveryPackage(description: 'Box'),
          stops: const [pickup, drop, drop],
          expectedTotal: 4550,
        ).toJson();
        expect(json.containsKey('pickup'), isFalse);
        expect(json.containsKey('recipient'), isFalse);
        expect(json['expectedTotal'], 4550);
        expect((json['stops'] as List).first, {
          'kind': 'pickup',
          'location': {
            'address': 'Yaba',
            'coordinates': {'latitude': 6.5, 'longitude': 3.37},
          },
          'contact': {'name': 'Ada', 'phone': '+2348011112222'},
        });
      },
    );

    test(
      'a multi stop estimate reads its stop fees, order and return fare',
      () {
        final e = DeliveryEstimate.fromJson({
          'vehicleType': 'sedan',
          'packageSize': 'medium',
          'estimatedDistance': 12000,
          'estimatedDuration': 1500,
          'orderedStops': [0, 2, 1],
          'returnFare': 1200,
          'fare': {'totalFare': 4550, 'stopFees': 300, 'stopFeeEach': 300},
        });
        expect(e.orderedStops, [0, 2, 1]);
        expect(e.returnFare, 1200);
        expect(e.fare.stopFees, 300);
      },
    );
  });

  group('a failed stop (AC-12, AC-20)', () {
    test('the countdown reads minutes and seconds, never below zero', () {
      expect(waitClock(605), '10:05');
      expect(waitClock(59), '0:59');
      expect(waitClock(-3), '0:00');
    });

    test('a failed stop shows its reason', () {
      final s = DeliveryStop.listFrom([
        {...stop('b', 'dropoff', 2, 'failed'), 'failReason': 'no_answer'},
      ]).single;
      expect(s.failReason, 'no_answer');
      expect(stopFailReasons[s.failReason], 'No answer');
      expect(stopFailReasons.keys, [
        'no_answer',
        'wrong_address',
        'refused',
        'closed',
        'other',
      ]);
    });

    test('a return stop is delivered with a code, not collected', () {
      final back = DeliveryStop.listFrom([
        stop('c', 'return', 5, 'arrived'),
      ]).single;
      expect(back.kind, DeliveryStopKind.returning);
      expect(nextStopAction(back), DeliveryStopAction.deliver);
      expect(
        stopActionLabel(DeliveryStopAction.deliver, back),
        'Returned the parcels',
      );
    });

    test('the wallet read carries what is owed', () {
      final w = WalletBalanceResponse.fromJson({
        'balance': 0,
        'owed': 450,
        'currency': 'NGN',
      });
      expect(w.owed, 450);
      expect(WalletBalanceResponse.fromJson({'balance': 10}).owed, 0);
    });
  });
}
