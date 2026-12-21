import 'dart:async';

import 'package:drup/features/drivers/model/driver_route_tracker.dart';
import 'package:drup/features/passenger/model/location_model.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

/// Spec 0006, AC-5 and AC-9: when the driver's route is fetched.
void main() {
  // The pickup sits about 1.1 km east of the driver along the equator.
  Map<String, dynamic> ride({String status = 'matched', String id = 'r1'}) => {
    '_id': id,
    'status': status,
    'rideType': 'individual',
    'pickup': {
      'address': 'Pickup',
      'coordinates': {
        'coordinates': [0.01, 0.0],
      },
    },
    'dropoff': {
      'address': 'Drop',
      'coordinates': {
        'coordinates': [0.02, 0.0],
      },
    },
  };
  const line = [LatLng(0, 0), LatLng(0, 0.005), LatLng(0, 0.01)];
  LocationModel at(double lat, double lng, {double? accuracy}) =>
      LocationModel(latitude: lat, longitude: lng, accuracy: accuracy);

  late DateTime now;
  late List<LatLng> calls;
  late List<Completer<RouteFetch?>> pending;
  late DriverRouteTracker tracker;

  setUp(() {
    now = DateTime(2026, 12, 21, 12);
    calls = [];
    pending = [];
    tracker = DriverRouteTracker(
      clock: () => now,
      onChange: (_) {},
      fetcher: (origin, destination) {
        calls.add(destination);
        final c = Completer<RouteFetch?>();
        pending.add(c);
        return c.future;
      },
    );
  });

  Future<void> answer(int i, {bool ok = true}) async {
    pending[i].complete(
      ok
          ? const RouteFetch(
              points: line,
              distanceMeters: 1200,
              durationSeconds: 300,
            )
          : null,
    );
    await Future<void>.delayed(Duration.zero);
  }

  test('a new leg fetches at once and shows the line', () async {
    tracker.update(ride: ride(), driver: at(0, 0));
    expect(calls, [const LatLng(0, 0.01)]);
    expect(tracker.view.status, DriverRouteStatus.fetching);
    await answer(0);
    expect(tracker.view.status, DriverRouteStatus.shown);
    expect(tracker.view.points, line);
  });

  test('updates on the line never fetch', () async {
    tracker.update(ride: ride(), driver: at(0, 0));
    await answer(0);
    for (var i = 1; i <= 5; i++) {
      now = now.add(const Duration(minutes: 1));
      tracker.update(ride: ride(), driver: at(0, 0.001 * i));
    }
    expect(calls, hasLength(1));
  });

  test('one fix off the line does nothing, two in a row fetch once', () async {
    tracker.update(ride: ride(), driver: at(0, 0));
    await answer(0);
    now = now.add(const Duration(minutes: 1));
    // 0.0006 degrees north is about 67 m off the line.
    tracker.update(ride: ride(), driver: at(0.0006, 0.003));
    expect(calls, hasLength(1));
    tracker.update(ride: ride(), driver: at(0.0006, 0.004));
    expect(calls, hasLength(2));
  });

  test('a timer check with no new fix never counts it twice', () async {
    tracker.update(ride: ride(), driver: at(0, 0));
    await answer(0);
    now = now.add(const Duration(minutes: 1));
    final off = at(0.0006, 0.003);
    tracker.update(ride: ride(), driver: off);
    // The 30 second check and a job refresh bring the same fix again.
    now = now.add(const Duration(minutes: 1));
    tracker.update(ride: ride(), driver: off);
    tracker.update(ride: ride(), driver: off);
    expect(calls, hasLength(1));
  });

  test('the fix accuracy widens the slack', () async {
    tracker.update(ride: ride(), driver: at(0, 0));
    await answer(0);
    now = now.add(const Duration(minutes: 1));
    tracker.update(ride: ride(), driver: at(0.0006, 0.003, accuracy: 30));
    tracker.update(ride: ride(), driver: at(0.0006, 0.004, accuracy: 30));
    expect(calls, hasLength(1));
  });

  test('another drift inside 30 seconds waits for the limit', () async {
    tracker.update(ride: ride(), driver: at(0, 0));
    await answer(0);
    now = now.add(const Duration(minutes: 1));
    tracker.update(ride: ride(), driver: at(0.0006, 0.003));
    tracker.update(ride: ride(), driver: at(0.0006, 0.004));
    await answer(1);
    expect(calls, hasLength(2));
    now = now.add(const Duration(seconds: 10));
    tracker.update(ride: ride(), driver: at(0.0006, 0.005));
    tracker.update(ride: ride(), driver: at(0.0006, 0.006));
    expect(calls, hasLength(2));
    now = now.add(const Duration(seconds: 21));
    tracker.update(ride: ride(), driver: at(0.0006, 0.007));
    expect(calls, hasLength(3));
  });

  group('a driver away from the road (access leg)', () {
    // Fetched from 0.0016 degrees (about 178 m) north of where Google's route
    // starts on the road at (0, 0).
    const parked = LatLng(0.0016, 0);
    Future<void> startParked() async {
      tracker.update(
        ride: ride(),
        driver: at(parked.latitude, parked.longitude),
      );
      await answer(0);
      expect(tracker.view.fetchedFrom, parked);
    }

    test('GPS wobble while parked never refetches', () async {
      await startParked();
      final wobble = [
        at(0.0017, 0.0001),
        at(0.0015, -0.0001),
        at(0.0017, -0.0001),
        at(0.0015, 0.0001),
      ];
      for (final fix in wobble) {
        now = now.add(const Duration(minutes: 1));
        tracker.update(ride: ride(), driver: fix);
      }
      expect(calls, hasLength(1));
    });

    test('driving out to the road never refetches', () async {
      await startParked();
      for (final lat in [0.0012, 0.0008, 0.0004, 0.0]) {
        now = now.add(const Duration(minutes: 1));
        tracker.update(ride: ride(), driver: at(lat, 0));
      }
      expect(calls, hasLength(1));
    });

    test('driving away elsewhere still refetches after two fixes', () async {
      await startParked();
      now = now.add(const Duration(minutes: 1));
      tracker.update(ride: ride(), driver: at(0.0030, 0));
      expect(calls, hasLength(1));
      tracker.update(ride: ride(), driver: at(0.0032, 0));
      expect(calls, hasLength(2));
    });

    test('time left still uses the route alone', () async {
      await startParked();
      final left = tracker.view.remainingFrom(const LatLng(0, 0))!;
      expect(left.meters, closeTo(1200, 5));
    });
  });

  test('a new leg fetches inside the limit and drops the old reply', () async {
    tracker.update(ride: ride(), driver: at(0, 0));
    // The trip starts before the pickup route answered.
    tracker.update(
      ride: ride(status: 'in_progress'),
      driver: at(0, 0),
    );
    expect(calls, [const LatLng(0, 0.01), const LatLng(0, 0.02)]);
    await answer(0);
    expect(tracker.view.status, DriverRouteStatus.fetching);
    expect(tracker.view.stop!.legKey, 'r1|dropoff|-');
    await answer(1);
    expect(tracker.view.status, DriverRouteStatus.shown);
  });

  test('a failed fetch shows failed and retries after 30 seconds', () async {
    tracker.update(ride: ride(), driver: at(0, 0));
    await answer(0, ok: false);
    expect(tracker.view.status, DriverRouteStatus.failed);
    now = now.add(const Duration(seconds: 10));
    tracker.update(ride: ride(), driver: at(0, 0.001));
    expect(calls, hasLength(1));
    now = now.add(const Duration(seconds: 20));
    tracker.update(ride: ride(), driver: at(0, 0.001));
    expect(calls, hasLength(2));
  });

  test('nothing fetches in the background; coming back fetches once', () async {
    tracker.update(ride: ride(), driver: at(0, 0));
    await answer(0);
    tracker.setInFront(false);
    now = now.add(const Duration(minutes: 2));
    tracker.update(
      ride: ride(status: 'in_progress'),
      driver: at(0, 0.005),
    );
    tracker.update(
      ride: ride(status: 'in_progress'),
      driver: at(0.001, 0.006),
    );
    expect(calls, hasLength(1));
    tracker.setInFront(true);
    expect(calls, hasLength(2));
    expect(calls.last, const LatLng(0, 0.02));
  });

  test('location off hides the route but keeps the stop', () {
    tracker.update(ride: ride(), driver: null, locationOn: false);
    expect(calls, isEmpty);
    expect(tracker.view.locationOff, isTrue);
    expect(tracker.view.stop, isNotNull);
  });

  test('no job hides everything', () async {
    tracker.update(ride: ride(), driver: at(0, 0));
    await answer(0);
    tracker.update(ride: null, driver: at(0, 0));
    expect(tracker.view.status, DriverRouteStatus.hidden);
    expect(tracker.view.stop, isNull);
  });

  test('time left scales the last answer by the line still ahead', () async {
    tracker.update(ride: ride(), driver: at(0, 0));
    await answer(0);
    final half = tracker.view.remainingFrom(const LatLng(0, 0.005))!;
    expect(half.meters, closeTo(600, 5));
    expect(half.minutes, 3); // 150 s rounds up
    final end = tracker.view.remainingFrom(const LatLng(0, 0.01))!;
    expect(end.minutes, 1); // never below 1
  });
}
