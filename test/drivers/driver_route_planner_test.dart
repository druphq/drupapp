import 'package:drup/features/drivers/model/driver_route_planner.dart';
import 'package:drup/features/drivers/model/route_geometry.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

/// Spec 0006: which job shows a route, which stop it leads to, and the line
/// maths for the time left and the off route check.
void main() {
  final now = DateTime.utc(2026, 12, 21, 12);

  Map<String, dynamic> place(double lat, double lng, [String? name]) => {
    'name': ?name,
    'address': 'Somewhere',
    'coordinates': {
      'type': 'Point',
      'coordinates': [lng, lat],
    },
  };

  Map<String, dynamic> ride({
    String id = 'r1',
    String status = 'matched',
    String rideType = 'individual',
    DateTime? scheduledTime,
    List<Map<String, dynamic>>? passengers,
  }) => {
    '_id': id,
    'status': status,
    'rideType': rideType,
    'scheduledTime': scheduledTime?.toIso8601String(),
    'pickup': place(6.50, 3.30, 'Ikeja'),
    'dropoff': place(6.45, 3.40, 'Lekki'),
    'passengers': ?passengers,
  };

  group('window (AC-1)', () {
    test('a job with no time is in the window at once', () {
      expect(DriverRoutePlanner.inWindow(ride(), now), isTrue);
    });

    test('opens 30 minutes before pickup, not 31', () {
      final at = now.add(const Duration(minutes: 31));
      expect(
        DriverRoutePlanner.inWindow(ride(scheduledTime: at), now),
        isFalse,
      );
      expect(
        DriverRoutePlanner.inWindow(
          ride(scheduledTime: at),
          now.add(const Duration(minutes: 1)),
        ),
        isTrue,
      );
    });

    test('a trip in progress is always in the window', () {
      final tomorrow = now.add(const Duration(days: 1));
      expect(
        DriverRoutePlanner.inWindow(
          ride(status: 'in_progress', scheduledTime: tomorrow),
          now,
        ),
        isTrue,
      );
    });

    test('a ride accepted for tomorrow has no stop', () {
      final tomorrow = now.add(const Duration(days: 1));
      expect(
        DriverRoutePlanner.stopFor(ride(scheduledTime: tomorrow), now: now),
        isNull,
      );
    });
  });

  group('promotion (AC-1)', () {
    test('nothing is promoted while a job is active', () {
      expect(
        DriverRoutePlanner.jobToPromote(
          activeRide: ride(),
          acceptedRides: [ride(id: 'r2')],
          now: now,
        ),
        isNull,
      );
    });

    test('the earliest accepted job whose window is open is promoted', () {
      final soon = ride(
        id: 'soon',
        scheduledTime: now.add(const Duration(minutes: 20)),
      );
      final sooner = ride(
        id: 'sooner',
        scheduledTime: now.add(const Duration(minutes: 10)),
      );
      final later = ride(
        id: 'later',
        scheduledTime: now.add(const Duration(hours: 3)),
      );
      final job = DriverRoutePlanner.jobToPromote(
        activeRide: null,
        acceptedRides: [later, soon, sooner],
        now: now,
      );
      expect(job?['_id'], 'sooner');
    });

    test('no job is promoted before its window', () {
      final later = ride(scheduledTime: now.add(const Duration(hours: 3)));
      expect(
        DriverRoutePlanner.jobToPromote(
          activeRide: null,
          acceptedRides: [later],
          now: now,
        ),
        isNull,
      );
    });
  });

  group('single trips (AC-2)', () {
    test('before the trip starts the stop is the booked pickup', () {
      for (final status in ['matched', 'driver_arriving']) {
        final stop = DriverRoutePlanner.stopFor(
          ride(status: status),
          now: now,
        )!;
        expect(stop.kind, DriverStopKind.pickup);
        expect(stop.point, const LatLng(6.50, 3.30));
        expect(stop.legKey, 'r1|pickup|-');
      }
    });

    test('a delivery before pickup leads to the package', () {
      final stop = DriverRoutePlanner.stopFor(
        ride(rideType: 'delivery'),
        now: now,
      )!;
      expect(stop.kind, DriverStopKind.package);
    });

    test('a delivery with no pickup time shows its route at once', () {
      final stop = DriverRoutePlanner.stopFor(
        ride(rideType: 'delivery', status: 'driver_arriving'),
        now: now,
      );
      expect(stop, isNotNull);
    });

    test('in progress the stop is the drop off, a new leg', () {
      final stop = DriverRoutePlanner.stopFor(
        ride(status: 'in_progress'),
        now: now,
      )!;
      expect(stop.kind, DriverStopKind.dropoff);
      expect(stop.point, const LatLng(6.45, 3.40));
      expect(stop.legKey, 'r1|dropoff|-');
    });

    test('a finished or cancelled job has no stop', () {
      for (final status in ['completed', 'cancelled']) {
        expect(
          DriverRoutePlanner.stopFor(ride(status: status), now: now),
          isNull,
        );
      }
    });

    test('reads socket style [lng, lat] coordinates too', () {
      final r = ride()
        ..['pickup'] = {
          'address': 'X',
          'coordinates': [3.31, 6.51],
        };
      expect(
        DriverRoutePlanner.stopFor(r, now: now)!.point,
        const LatLng(6.51, 3.31),
      );
    });
  });

  group('shared trips (AC-3)', () {
    const driver = LatLng(6.50, 3.30);
    Map<String, dynamic> passenger(String id, String status, double lat) => {
      '_id': id,
      'status': status,
      'pickup': place(lat, 3.30, 'Pickup $id'),
      'dropoff': place(lat, 3.40, 'Drop $id'),
    };

    DriverStop? stop(List<Map<String, dynamic>> ps, {DriverStop? previous}) =>
        DriverRoutePlanner.stopFor(
          ride(status: 'in_progress', passengers: ps),
          now: now,
          driver: driver,
          previous: previous,
        );

    test('the nearest waiting passenger is first', () {
      final s = stop([
        passenger('far', 'waiting', 6.60),
        passenger('near', 'waiting', 6.51),
      ])!;
      expect(s.passengerId, 'near');
      expect(s.kind, DriverStopKind.pickup);
      expect(s.placeName, 'Pickup near');
    });

    test('an arrived passenger stays the stop until picked up', () {
      final s = stop([
        passenger('near', 'waiting', 6.51),
        passenger('far', 'arrived', 6.60),
      ])!;
      expect(s.passengerId, 'far');
    });

    test('the nearest choice is kept for the leg, not recomputed', () {
      final first = stop([
        passenger('a', 'waiting', 6.51),
        passenger('b', 'waiting', 6.60),
      ])!;
      expect(first.passengerId, 'a');
      // The driver drives on; b is now nearer, but the leg to a goes on.
      final again = DriverRoutePlanner.stopFor(
        ride(
          status: 'in_progress',
          passengers: [
            passenger('a', 'waiting', 6.51),
            passenger('b', 'waiting', 6.60),
          ],
        ),
        now: now,
        driver: const LatLng(6.60, 3.30),
        previous: first,
      )!;
      expect(again.passengerId, 'a');
    });

    test('once nobody waits, the nearest drop off is next', () {
      final s = stop([
        passenger('a', 'picked_up', 6.60),
        passenger('b', 'arriving_dropoff', 6.51),
        passenger('c', 'dropped_off', 6.50),
      ])!;
      expect(s.kind, DriverStopKind.dropoff);
      expect(s.passengerId, 'b');
      expect(s.legKey, 'r1|dropoff|b');
    });

    test('no show, cancelled and dropped off passengers are skipped', () {
      expect(
        stop([
          passenger('a', 'no_show', 6.51),
          passenger('b', 'cancelled', 6.52),
          passenger('c', 'dropped_off', 6.53),
        ]),
        isNull,
      );
    });

    test('an empty passengers list follows the single ride rules', () {
      final s = DriverRoutePlanner.stopFor(
        ride(status: 'in_progress', passengers: []),
        now: now,
      )!;
      expect(s.legKey, 'r1|dropoff|-');
    });
  });

  group('route geometry (AC-4, AC-5)', () {
    // About 1.1 km east along the equator, in two segments.
    const line = [LatLng(0, 0), LatLng(0, 0.005), LatLng(0, 0.01)];

    test('length sums the segments', () {
      expect(RouteGeometry.length(line), closeTo(1113, 5));
    });

    test('a point on the line is 0 m off it, one north of it is not', () {
      expect(
        RouteGeometry.distanceToLine(const LatLng(0, 0.003), line),
        lessThan(1),
      );
      // 0.0006 degrees of latitude is about 67 m.
      expect(
        RouteGeometry.distanceToLine(const LatLng(0.0006, 0.003), line),
        closeTo(67, 2),
      );
    });

    test('length ahead is measured from the projected point', () {
      final ahead = RouteGeometry.lengthAhead(
        const LatLng(0.0001, 0.0025),
        line,
      );
      expect(ahead, closeTo(835, 5));
      expect(
        RouteGeometry.lengthAhead(const LatLng(0, 0.01), line),
        lessThan(1),
      );
    });

    test('follow bearing: GPS heading when moving, held when slow', () {
      double? bearing(double? previous, double? heading, double? speed) =>
          RouteGeometry.followBearing(
            previous: previous,
            heading: heading,
            speed: speed,
            route: line,
          );
      // Nothing yet and standing still: the route's first segment (east).
      expect(bearing(null, 180, 0), closeTo(90, 0.5));
      // Driving: the GPS heading wins, so the camera turns with the car.
      expect(bearing(90, 180, 12), 180);
      expect(bearing(180, 270, 2), 270);
      // Slowing below 2 m/s or no heading: the last bearing holds.
      expect(bearing(270, 10, 1.9), 270);
      expect(bearing(270, null, 15), 270);
    });

    test('the first bearing points east', () {
      expect(RouteGeometry.firstBearing(line), closeTo(90, 0.5));
    });
  });
}
