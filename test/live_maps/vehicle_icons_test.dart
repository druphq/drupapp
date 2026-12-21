import 'dart:io';

import 'package:drup/core/utils/car_motion.dart';
import 'package:drup/core/utils/map_helper.dart';
import 'package:drup/network/socket_models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

/// The map icon follows the vehicle (motorcycle, car, SUV, van, luxury) and
/// its nose follows where the vehicle really goes (spec 0004, spec 0006 AC-6).
void main() {
  test('each vehicle type has its own top view, sedan by default', () {
    expect(
      MapHelper.vehicleIconAsset('motorcycle'),
      contains('motorcycle_top'),
    );
    expect(MapHelper.vehicleIconAsset('suv'), contains('suv_top'));
    expect(MapHelper.vehicleIconAsset('VAN'), contains('van_top'));
    expect(MapHelper.vehicleIconAsset('luxury'), contains('luxury_top'));
    expect(MapHelper.vehicleIconAsset('sedan'), contains('car_top'));
    expect(MapHelper.vehicleIconAsset(null), contains('car_top'));
    expect(MapHelper.vehicleIconAsset('tricycle'), contains('car_top'));
  });

  test('every icon file exists at 1x, 2x and 3x', () {
    for (final type in ['motorcycle', 'sedan', 'suv', 'van', 'luxury']) {
      final asset = MapHelper.vehicleIconAsset(type);
      final name = asset.split('/').last;
      for (final folder in ['', '2.0x/', '3.0x/']) {
        expect(
          File('assets/icons/$folder$name').existsSync(),
          isTrue,
          reason: 'assets/icons/$folder$name',
        );
      }
    }
  });

  test('a nearby car carries its vehicle type', () {
    final car = NearbyCar.tryParse({
      'carId': 'a1',
      'latitude': 6.5,
      'longitude': 3.3,
      'vehicleType': 'motorcycle',
    })!;
    expect(car.vehicleType, 'motorcycle');
    final old = NearbyCar.tryParse({
      'carId': 'a1',
      'latitude': 6.5,
      'longitude': 3.3,
    })!;
    expect(old.vehicleType, isNull);
  });

  test('with no GPS heading the nose turns the way the car moved', () {
    var now = DateTime(2026, 12, 21);
    final motion = CarMotion(onTick: () {}, clock: () => now);
    addTearDown(motion.dispose);
    motion.moveTo('me', const LatLng(0, 0), heading: 300); // route direction
    now = now.add(const Duration(seconds: 2));
    motion.moveTo('me', const LatLng(0, 0.001)); // drove east
    now = now.add(const Duration(seconds: 2));
    expect(motion.headingOf('me'), closeTo(90, 0.5));
    motion.moveTo('me', const LatLng(-0.001, 0.001)); // then south
    expect(motion.headingOf('me'), closeTo(180, 0.5));
    now = now.add(const Duration(seconds: 2));
    motion.moveTo('me', const LatLng(-0.001, 0.001)); // stopped
    expect(motion.headingOf('me'), closeTo(180, 0.5));
  });
}
