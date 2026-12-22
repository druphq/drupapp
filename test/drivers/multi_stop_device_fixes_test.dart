// Regression tests for the defects /check verify found on a real phone
// (spec 0007, 2026-12-22): a still driver went silent, so Arrive was refused
// and a stall could be raised; and a job finished elsewhere stayed on screen.
import 'dart:async';

import 'package:drup/data/services/location_service.dart';
import 'package:drup/di/providers.dart';
import 'package:drup/features/drivers/provider/driver_notifier.dart';
import 'package:drup/features/drivers/repository/driver_repository.dart';
import 'package:drup/features/passenger/model/location_model.dart';
import 'package:drup/network/api_response.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// A phone that never moves: the tracking stream stays quiet, but asking for
/// the position now always answers.
class _StillPhone implements LocationService {
  @override
  Stream<LocationModel> startLocationTracking() =>
      StreamController<LocationModel>.broadcast().stream;

  @override
  Future<LocationModel?> currentCoordinates() async =>
      const LocationModel(latitude: 5.424, longitude: 6.9702);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Repo implements DriverRepository {
  _Repo({this.ride});

  Map<String, dynamic>? ride;

  /// Every call in order: `location` or the stop action's name.
  final calls = <String>[];

  @override
  Future<ApiResponse<Map<String, dynamic>>> getDriverProfile() async =>
      ApiResponse.success(
        data: {
          'driver': {'id': 'd1', 'firstName': 'Dan', 'isOnline': true},
        },
      );

  @override
  Future<ApiResponse<Map<String, dynamic>>> updateOnlineStatus(
    bool isOnline,
  ) async => ApiResponse.success(data: {'isOnline': isOnline});

  @override
  Future<ApiResponse<Map<String, dynamic>>> getActiveRide() async =>
      ApiResponse.success(data: {'ride': ride});

  @override
  Future<ApiResponse<Map<String, dynamic>>> getNearbyRides({
    required double latitude,
    required double longitude,
    int? radius,
  }) async => ApiResponse.success(data: {'rides': <dynamic>[]});

  @override
  Future<ApiResponse<void>> updateLocation({
    required double latitude,
    required double longitude,
    double? heading,
    double? speed,
  }) async {
    calls.add('location');
    return ApiResponse.success(data: null);
  }

  @override
  Future<ApiResponse<Map<String, dynamic>>> workDeliveryStop(
    String rideId,
    String stopId,
    String action, {
    Map<String, dynamic> body = const {},
  }) async {
    calls.add(action);
    return ApiResponse.success(
      data: {'rideId': rideId, 'status': 'driver_arriving'},
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

ProviderContainer _container(_Repo repo) {
  final container = ProviderContainer(
    overrides: [
      driverRepositoryProvider.overrideWithValue(repo),
      locationServiceProvider.overrideWithValue(_StillPhone()),
    ],
  );
  addTearDown(container.dispose);
  return container;
}

void main() {
  test('Arrive sends where the phone is now, first (AC-12)', () async {
    final repo = _Repo(ride: {'_id': 'r1', 'status': 'matched'});
    final container = _container(repo);
    final notifier = container.read(driverNotifierProvider.notifier);
    await notifier.loadDriverProfile(); // online
    repo.calls.clear();

    await notifier.workDeliveryStop('r1', 's1', 'arrive');

    expect(repo.calls, ['location', 'arrive']);
  });

  test('collect and deliver send no extra location', () async {
    final repo = _Repo(ride: {'_id': 'r1', 'status': 'in_progress'});
    final container = _container(repo);
    final notifier = container.read(driverNotifierProvider.notifier);
    await notifier.loadDriverProfile();
    repo.calls.clear();

    await notifier.workDeliveryStop('r1', 's1', 'collect');

    expect(repo.calls, ['collect']);
  });

  test('a still driver online keeps reporting every minute (AC-12, AC-23)', () {
    fakeAsync((async) {
      final repo = _Repo();
      final container = _container(repo);
      final notifier = container.read(driverNotifierProvider.notifier);
      notifier.loadDriverProfile();
      async.flushMicrotasks();
      repo.calls.clear();

      async.elapse(const Duration(minutes: 3));

      expect(repo.calls.where((c) => c == 'location').length, 3);
    });
  });

  test(
    'a job the server no longer has is cleared on refresh (AC-10, AC-11)',
    () async {
      final repo = _Repo(ride: {'_id': 'r1', 'status': 'in_progress'});
      final container = _container(repo);
      final notifier = container.read(driverNotifierProvider.notifier);
      await notifier.fetchActiveRide();
      expect(container.read(driverNotifierProvider).activeRide?['_id'], 'r1');

      repo.ride = null; // an admin closed its last stop
      await notifier.refreshActiveRide('r1');

      expect(container.read(driverNotifierProvider).activeRide, isNull);
    },
  );
}
