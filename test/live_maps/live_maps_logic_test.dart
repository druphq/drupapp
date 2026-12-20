import 'package:drup/core/utils/car_motion.dart';
import 'package:drup/features/drivers/model/rider_pins.dart';
import 'package:drup/features/passenger/model/location_model.dart';
import 'package:drup/features/passenger/provider/rider_location_sharer.dart';
import 'package:drup/network/socket_models.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

/// Spec 0004: the car glide, the rider's live spot, and the driver's pins.
void main() {
  group('CarMotion (AC-2, AC-3)', () {
    late DateTime now;
    late CarMotion motion;
    const a = LatLng(6.5, 3.3);
    const east = LatLng(6.5, 3.301);

    setUp(() {
      now = DateTime(2026, 12, 20);
      motion = CarMotion(onTick: () {}, clock: () => now);
    });
    tearDown(() => motion.dispose());

    test('a new car appears where it is', () {
      motion.moveTo('c', a, heading: 30);
      expect(motion.positionOf('c'), a);
      expect(motion.headingOf('c'), 30);
    });

    test('glides over a second, easing out, then rests at the new spot', () {
      motion.moveTo('c', a);
      motion.moveTo('c', east);
      now = now.add(const Duration(milliseconds: 500));
      final mid = motion.positionOf('c')!;
      // Ease out: past half way at half time.
      expect(mid.longitude, greaterThan(3.3005));
      expect(mid.longitude, lessThan(3.301));
      now = now.add(const Duration(milliseconds: 600));
      expect(motion.positionOf('c'), east);
    });

    test('turns to the direction it moved when no heading came', () {
      motion.moveTo('c', a);
      motion.moveTo('c', east);
      expect(motion.headingOf('c'), closeTo(90, 1));
    });

    test('keeps its heading for GPS jitter', () {
      motion.moveTo('c', a, heading: 10);
      motion.moveTo('c', const LatLng(6.500001, 3.300001));
      expect(motion.headingOf('c'), 10);
    });

    test('jumps straight there with reduced motion', () {
      motion.reduceMotion = true;
      motion.moveTo('c', a);
      motion.moveTo('c', east);
      expect(motion.positionOf('c'), east);
    });

    test('retainOnly drops the cars not listed', () {
      motion.moveTo('x', a);
      motion.moveTo('y', east);
      motion.retainOnly({'y'});
      expect(motion.ids, ['y']);
    });
  });

  group('RiderLocationSharer (AC-4)', () {
    test('sends every 10 seconds while a driver is coming, then stops', () {
      fakeAsync((clock) {
        final sent = <String>[];
        final sharer = RiderLocationSharer(
          locate: () async =>
              const LocationModel(latitude: 6.5, longitude: 3.3),
          send: (rideId, lat, lng) => sent.add(rideId),
        );

        sharer.updateRide('r1', 'confirmed');
        clock.elapse(const Duration(seconds: 30));
        expect(sent, isEmpty);

        sharer.updateRide('r1', 'matched');
        clock.flushMicrotasks();
        expect(sent, ['r1']);
        clock.elapse(const Duration(seconds: 20));
        expect(sent, hasLength(3));

        sharer.updateRide('r1', 'driver_arriving');
        clock.elapse(const Duration(seconds: 10));
        expect(sent, hasLength(4));

        sharer.updateRide('r1', 'in_progress');
        clock.elapse(const Duration(seconds: 30));
        expect(sent, hasLength(4));
        expect(sharer.isSharing, isFalse);
        sharer.dispose();
      });
    });

    test('pauses in the background and sends nothing without a location', () {
      fakeAsync((clock) {
        final sent = <String>[];
        LocationModel? where = const LocationModel(
          latitude: 6.5,
          longitude: 3.3,
        );
        final sharer = RiderLocationSharer(
          locate: () async => where,
          send: (rideId, lat, lng) => sent.add(rideId),
        );
        sharer.updateRide('r1', 'matched');
        clock.flushMicrotasks();
        sharer.updateForeground(false);
        clock.elapse(const Duration(seconds: 30));
        expect(sent, hasLength(1));

        where = null;
        sharer.updateForeground(true);
        clock.elapse(const Duration(seconds: 30));
        expect(sent, hasLength(1));
        sharer.dispose();
      });
    });
  });

  group('RiderPins (AC-4, AC-5, AC-7)', () {
    late DateTime now;
    late RiderPins pins;
    const pickup = LatLng(6.6, 3.4);

    Map<String, dynamic> ride(String status, {String type = 'individual'}) => {
      '_id': 'r1',
      'status': status,
      'rideType': type,
    };

    RiderLocation spot(String user, String name, {String rideId = 'r1'}) =>
        RiderLocation(
          userId: user,
          rideId: rideId,
          firstName: name,
          latitude: 6.61,
          longitude: 3.41,
        );

    setUp(() {
      now = DateTime(2026, 12, 20, 9);
      pins = RiderPins(clock: () => now);
    });

    test('shows the live spot with no label on a solo ride', () {
      pins.add(spot('u1', 'Ada'));
      final view = pins.viewFor(ride('matched'), pickup);
      expect(view.showingPickupPoint, isFalse);
      expect(view.pins.single.position, const LatLng(6.61, 3.41));
      expect(view.pins.single.label, isNull);
    });

    test('falls back to the pickup point with no spot, or after 60 s', () {
      var view = pins.viewFor(ride('driver_arriving'), pickup);
      expect(view.showingPickupPoint, isTrue);
      expect(view.pins.single.position, pickup);

      pins.add(spot('u1', 'Ada'));
      now = now.add(const Duration(seconds: 61));
      view = pins.viewFor(ride('driver_arriving'), pickup);
      expect(view.showingPickupPoint, isTrue);
    });

    test('one labelled pin per sharing passenger on a shared trip', () {
      pins
        ..add(spot('u1', 'Ada'))
        ..add(spot('u2', 'Tunde'));
      final view = pins.viewFor(ride('matched', type: 'shared_2'), pickup);
      expect(view.pins.map((p) => p.label), ['Ada', 'Tunde']);
    });

    test('shows nothing once the trip has started', () {
      pins.add(spot('u1', 'Ada'));
      final view = pins.viewFor(ride('in_progress'), pickup);
      expect(view.pins, isEmpty);
      expect(view.showingPickupPoint, isFalse);
    });

    test('counts a joining passenger sending from their own ride', () {
      pins
        ..add(spot('u1', 'Ada'))
        ..add(spot('u2', 'Tunde', rideId: 'join1'))
        ..add(spot('u3', 'Bola', rideId: 'join2'));
      final host = {
        ...ride('driver_arriving', type: 'shared_3'),
        'sharedWith': ['join1'],
        'passengers': [
          {'ride': 'r1'},
          {
            'ride': {'_id': 'join2'},
          },
        ],
      };
      expect(pins.viewFor(host, pickup).pins.map((p) => p.label), [
        'Ada',
        'Tunde',
        'Bola',
      ]);
    });

    test("ignores a spot from another ride", () {
      pins.add(spot('u1', 'Ada', rideId: 'other'));
      expect(pins.viewFor(ride('matched'), pickup).showingPickupPoint, isTrue);
    });
  });

  group('socket payloads', () {
    test('a nearby car needs an id and a position', () {
      expect(NearbyCar.tryParse({'carId': 'abc', 'latitude': 6.5}), isNull);
      final car = NearbyCar.tryParse({
        'carId': 'abc',
        'latitude': 6.5,
        'longitude': 3,
        'heading': null,
      })!;
      expect(car.longitude, 3.0);
      expect(car.heading, isNull);
    });

    test('a rider location carries the first name', () {
      final at = RiderLocation.tryParse({
        'userId': 'u1',
        'rideId': 'r1',
        'firstName': ' Ada ',
        'location': {'latitude': 6.5, 'longitude': 3.3, 'timestamp': 1},
      })!;
      expect(at.firstName, 'Ada');
      expect(RiderLocation.tryParse({'userId': 'u1'}), isNull);
    });
  });
}
