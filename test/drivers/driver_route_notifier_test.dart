import 'dart:async';

import 'package:drup/features/drivers/model/driver_route_tracker.dart';
import 'package:drup/features/drivers/provider/driver_notifier.dart';
import 'package:drup/features/drivers/provider/driver_route_notifier.dart';
import 'package:drup/features/passenger/model/location_model.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

/// Spec 0006: the route follows the phone's Location setting (AC-10) and a
/// failed fetch retries as soon as the 30 second limit allows (AC-9).
class _FakeDriver extends DriverNotifier {
  _FakeDriver(super.ref);
  void set(DriverState next) => state = next;
}

void main() {
  final ride = <String, dynamic>{
    '_id': 'r1',
    'status': 'matched',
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
  const ok = RouteFetch(
    points: line,
    distanceMeters: 1200,
    durationSeconds: 300,
  );

  late DateTime now;
  late int calls;
  late bool succeed;
  late StreamController<bool> service;
  late bool serviceOnNow;
  late ProviderContainer container;

  DriverRouteView view() => container.read(driverRouteProvider);
  _FakeDriver driver() =>
      container.read(driverNotifierProvider.notifier) as _FakeDriver;

  void build({Duration checkEvery = const Duration(seconds: 30)}) {
    container = ProviderContainer(
      overrides: [
        driverNotifierProvider.overrideWith((ref) => _FakeDriver(ref)),
        driverRouteProvider.overrideWith(
          (ref) => DriverRouteNotifier(
            ref,
            clock: () => now,
            checkEvery: checkEvery,
            locationServiceOn: () async => serviceOnNow,
            locationServiceChanges: service.stream,
            fetcher: (_, _) async {
              calls++;
              return succeed ? ok : null;
            },
          ),
        ),
      ],
    );
    container.listen(driverRouteProvider, (_, _) {});
    driver().set(
      DriverState(
        activeRide: ride,
        currentLocation: const LocationModel(latitude: 0, longitude: 0),
      ),
    );
  }

  setUp(() {
    now = DateTime(2026, 12, 21, 12);
    calls = 0;
    succeed = true;
    serviceOnNow = true;
    service = StreamController<bool>.broadcast();
  });
  tearDown(() {
    container.dispose();
    service.close();
  });

  test('Location switched off hides the route; back on fetches again', () {
    fakeAsync((async) {
      build();
      async.flushMicrotasks();
      expect(view().status, DriverRouteStatus.shown);
      expect(calls, 1);

      service.add(false);
      async.flushMicrotasks();
      expect(view().locationOff, isTrue);
      expect(view().hasLine, isFalse);
      expect(view().stop, isNotNull, reason: 'the Maps button still works');

      service.add(true);
      async.flushMicrotasks();
      expect(view().locationOff, isFalse);
      expect(view().status, DriverRouteStatus.shown);
      expect(calls, 2);
    });
  });

  test('Location found off on coming back to the app hides the route', () {
    fakeAsync((async) {
      build();
      async.flushMicrotasks();
      serviceOnNow = false;
      container.read(driverRouteProvider.notifier).setInFront(false);
      container.read(driverRouteProvider.notifier).setInFront(true);
      async.flushMicrotasks();
      expect(view().locationOff, isTrue);
    });
  });

  test('a failed fetch retries once the 30 seconds are up, not later', () {
    fakeAsync((async) {
      succeed = false;
      // A slow periodic check, so only the retry timer can fetch here.
      build(checkEvery: const Duration(minutes: 10));
      async.flushMicrotasks();
      expect(view().status, DriverRouteStatus.failed);
      expect(calls, 1);

      succeed = true;
      now = now.add(const Duration(seconds: 29));
      async.elapse(const Duration(seconds: 29));
      expect(calls, 1, reason: 'still inside the 30 second limit');

      now = now.add(const Duration(seconds: 2));
      async.elapse(const Duration(seconds: 2));
      expect(calls, 2);
      expect(view().status, DriverRouteStatus.shown);
    });
  });
}
