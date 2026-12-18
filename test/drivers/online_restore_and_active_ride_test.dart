import 'dart:async';

import 'package:drup/data/services/location_service.dart';
import 'package:drup/features/passenger/model/location_model.dart';
import 'package:drup/di/providers.dart';
import 'package:drup/features/drivers/provider/driver_notifier.dart';
import 'package:drup/features/drivers/repository/driver_repository.dart';
import 'package:drup/network/api_response.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _Location implements LocationService {
  int started = 0;

  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.memberName == #startLocationTracking) {
      started++;
      return StreamController<LocationModel>.broadcast().stream;
    }
    return super.noSuchMethod(invocation);
  }
}

class _Repo implements DriverRepository {
  _Repo({this.online = true, this.ride});

  final bool online;
  Map<String, dynamic>? ride;

  @override
  Future<ApiResponse<Map<String, dynamic>>> getDriverProfile() async =>
      ApiResponse.success(
        data: {
          'driver': {
            'id': 'd1',
            'firstName': 'Dan',
            'lastName': 'Driver',
            'phone': '+2348000000009',
            'isOnline': online,
          },
        },
      );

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
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  // A17: a driver restored as online got no location tracking or polling.
  test('a driver restored as online starts tracking once', () async {
    final location = _Location();
    final container = ProviderContainer(
      overrides: [
        driverRepositoryProvider.overrideWithValue(_Repo()),
        locationServiceProvider.overrideWithValue(location),
      ],
    );
    addTearDown(container.dispose);
    final notifier = container.read(driverNotifierProvider.notifier);

    await notifier.loadDriverProfile();
    await notifier.loadDriverProfile(); // a second load must not double start

    expect(container.read(driverNotifierProvider).isOnline, isTrue);
    expect(location.started, 1);
  });

  test('a driver restored as offline starts nothing', () async {
    final location = _Location();
    final container = ProviderContainer(
      overrides: [
        driverRepositoryProvider.overrideWithValue(_Repo(online: false)),
        locationServiceProvider.overrideWithValue(location),
      ],
    );
    addTearDown(container.dispose);

    await container.read(driverNotifierProvider.notifier).loadDriverProfile();

    expect(location.started, 0);
  });

  // A18: copyWith(activeRide: null) kept the old ride.
  test('a ride the server no longer has is cleared', () async {
    final repo = _Repo(ride: {'_id': 'r1', 'status': 'matched'});
    final container = ProviderContainer(
      overrides: [driverRepositoryProvider.overrideWithValue(repo)],
    );
    addTearDown(container.dispose);
    final notifier = container.read(driverNotifierProvider.notifier);

    await notifier.fetchActiveRide();
    expect(container.read(driverNotifierProvider).activeRide?['_id'], 'r1');

    repo.ride = null; // the passenger cancelled
    await notifier.fetchActiveRide();
    expect(container.read(driverNotifierProvider).activeRide, isNull);
  });

  test('an error message can be cleared with null', () {
    final state = DriverState(errorMessage: 'Something failed');

    expect(state.copyWith(isLoading: true).errorMessage, 'Something failed');
    expect(state.copyWith(errorMessage: null).errorMessage, isNull);
  });
}
