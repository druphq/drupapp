import 'package:drup/di/providers.dart';
import 'package:drup/features/drivers/provider/driver_notifier.dart';
import 'package:drup/features/drivers/repository/driver_repository.dart';
import 'package:drup/network/api_response.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// POST /rides/:id/accept replies `{ride: {...}}` (drup-api ride.controller.js).
/// The app stored the wrapper as the ride, so the accepted ride showed
/// "Pickup", "Dropoff" and ₦0, and Start did nothing because it had no id.
void main() {
  test('an accepted ride keeps its details and can be started', () async {
    final container = ProviderContainer(
      overrides: [driverRepositoryProvider.overrideWithValue(_Accepts())],
    );
    addTearDown(container.dispose);
    final notifier = container.read(driverNotifierProvider.notifier);

    expect(await notifier.acceptRide(_rideId), isTrue);

    final accepted = container.read(driverNotifierProvider).acceptedRides;
    expect(accepted, hasLength(1));
    expect(accepted.single['_id'], _rideId);
    expect(
      (accepted.single['pickup'] as Map)['address'],
      'Murtala Muhammed Airport',
    );
    expect((accepted.single['fare'] as Map)['totalFare'], 5000);

    notifier.startAcceptedRide(_rideId);

    final state = container.read(driverNotifierProvider);
    expect(state.activeRide?['_id'], _rideId);
    expect(state.acceptedRides, isEmpty);

    // Ride steps reply the same `{ride: {...}}` shape.
    expect(await notifier.arrivedAtPickup(_rideId), isTrue);
    final active = container.read(driverNotifierProvider).activeRide!;
    expect(active['_id'], _rideId);
    expect(active['status'], 'driver_arriving');
    expect((active['pickup'] as Map)['address'], 'Murtala Muhammed Airport');
  });
}

const _rideId = '6760a1b2c3d4e5f601234567';

class _Accepts implements DriverRepository {
  @override
  Future<ApiResponse<Map<String, dynamic>>> acceptRide(String rideId) async =>
      _reply(rideId, 'matched');

  @override
  Future<ApiResponse<Map<String, dynamic>>> arrivedAtPickup(
    String rideId,
  ) async => _reply(rideId, 'driver_arriving');

  ApiResponse<Map<String, dynamic>> _reply(String rideId, String status) =>
      ApiResponse.success(
        data: {
          'ride': {
            '_id': rideId,
            'rideNumber': 'DRP-1001',
            'status': status,
            'pickup': {
              'address': 'Murtala Muhammed Airport',
              'coordinates': {
                'type': 'Point',
                'coordinates': [3.3211, 6.5774],
              },
            },
            'dropoff': {
              'address': 'Lekki Phase 1',
              'coordinates': {
                'type': 'Point',
                'coordinates': [3.4746, 6.4478],
              },
            },
            'fare': {'totalFare': 5000},
          },
        },
      );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
