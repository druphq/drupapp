import 'dart:async';

import 'package:drup/features/passenger/provider/nearby_cars_notifier.dart';
import 'package:drup/network/socket_models.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

/// Spec 0004, AC-1, AC-2, AC-8: nearby cars on the rider home map.
class _FakeSource {
  final cars = StreamController<List<NearbyCar>>.broadcast();
  final car = StreamController<NearbyCar>.broadcast();
  final gone = StreamController<String>.broadcast();
  final watches = <(double, double)>[];
  int unwatches = 0;

  NearbyCarsSource get source => NearbyCarsSource(
    cars: cars.stream,
    car: car.stream,
    gone: gone.stream,
    watch: (lat, lng) => watches.add((lat, lng)),
    unwatch: () => unwatches++,
  );
}

const rider = LatLng(6.5244, 3.3792);

/// [km] north of the rider (about 111 km per degree of latitude).
NearbyCar carAt(String id, double km, {double? heading}) => NearbyCar(
  carId: id,
  latitude: rider.latitude + km / 111.0,
  longitude: rider.longitude,
  heading: heading,
);

Future<void> settle() => Future<void>.delayed(Duration.zero);

void main() {
  late _FakeSource fake;
  late DateTime now;
  late NearbyCarsNotifier notifier;

  setUp(() {
    fake = _FakeSource();
    now = DateTime(2026, 12, 20, 9);
    notifier = NearbyCarsNotifier(fake.source, clock: () => now);
  });
  tearDown(() => notifier.dispose());

  test('watches from the rider spot once, and again after moving 500 m', () {
    notifier.start(rider);
    notifier.start(LatLng(rider.latitude + 0.002, rider.longitude)); // ~220 m
    expect(fake.watches, hasLength(1));
    now = now.add(const Duration(seconds: 6));
    notifier.start(LatLng(rider.latitude + 0.006, rider.longitude)); // ~670 m
    expect(fake.watches, hasLength(2));
  });

  test('shows cars within 5 km, nearest first, at most 15', () async {
    notifier.start(rider);
    fake.cars.add([
      carAt('far', 6),
      carAt('b', 2),
      carAt('a', 0.5),
      for (var i = 0; i < 20; i++) carAt('x$i', 3 + i * 0.05),
    ]);
    await settle();
    expect(notifier.state, hasLength(15));
    expect(notifier.state.first.carId, 'a');
    expect(notifier.state[1].carId, 'b');
    expect(notifier.state.any((c) => c.carId == 'far'), isFalse);
  });

  test('moves a car on an update and removes it when gone', () async {
    notifier.start(rider);
    fake.car.add(carAt('a', 1));
    await settle();
    fake.car.add(carAt('a', 0.8, heading: 45));
    await settle();
    expect(notifier.state.single.heading, 45);
    fake.gone.add('a');
    await settle();
    expect(notifier.state, isEmpty);
  });

  test('hides a car that drives past 5 km', () async {
    notifier.start(rider);
    fake.car.add(carAt('a', 4.9));
    await settle();
    fake.car.add(carAt('a', 5.3));
    await settle();
    expect(notifier.state, isEmpty);
  });

  test('drops a car with no update for 2 minutes', () async {
    notifier.start(rider);
    fake.car.add(carAt('quiet', 1));
    await settle();
    now = now.add(const Duration(seconds: 90));
    fake.car.add(carAt('fresh', 2));
    await settle();
    now = now.add(const Duration(seconds: 31));
    notifier.prune();
    expect(notifier.state.map((c) => c.carId), ['fresh']);
  });

  test('stop unwatches, clears the cars and ignores later events', () async {
    notifier.start(rider);
    fake.car.add(carAt('a', 1));
    await settle();
    notifier.stop();
    expect(fake.unwatches, 1);
    expect(notifier.state, isEmpty);
    fake.car.add(carAt('b', 1));
    await settle();
    expect(notifier.state, isEmpty);
    notifier.stop();
    expect(fake.unwatches, 1);
  });

  test('a quick stop and start waits out the 5 second gap, then watches', () {
    fakeAsync((clock) {
      final t = DateTime(2026, 12, 20, 9);
      final quick = NearbyCarsNotifier(
        fake.source,
        clock: () => t.add(clock.elapsed),
      );
      quick.start(rider);
      clock.elapse(const Duration(seconds: 1));
      quick.stop();
      quick.start(rider);
      expect(fake.watches, hasLength(1));
      clock.elapse(const Duration(seconds: 4));
      expect(fake.watches, hasLength(2));

      // Stopped again before the wait ends: nothing is sent.
      quick.stop();
      quick.start(rider);
      quick.stop();
      clock.elapse(const Duration(seconds: 10));
      expect(fake.watches, hasLength(2));
      quick.dispose();
    });
  });
}
