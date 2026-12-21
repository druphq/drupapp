import 'package:drup/data/services/google_maps_service.dart';
import 'package:drup/di/notifiers.dart';
import 'package:drup/di/providers.dart';
import 'package:drup/features/passenger/model/location_model.dart';
import 'package:drup/features/passenger/model/ride.dart';
import 'package:drup/features/passenger/model/ride_api_models.dart';
import 'package:drup/features/passenger/repository/ride_repository.dart';
import 'package:drup/network/api_response.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// Spec 0004, AC-4: a rider who reopens the app while their driver is on the
/// way gets their ride back, so their spot is shared again.
void main() {
  late _FakeRides rides;
  late ProviderContainer container;

  setUp(() {
    rides = _FakeRides();
    container = ProviderContainer(
      overrides: [
        rideRepositoryProvider.overrideWithValue(rides),
        googleMapsServiceProvider.overrideWithValue(_FakeMaps()),
      ],
    );
    addTearDown(container.dispose);
  });

  test('picks the matched ride back up after a relaunch', () async {
    rides.active = _ride('r1', 'matched');

    await container.read(rideNotifierProvider.notifier).restoreActiveRide();

    final booked = container.read(rideNotifierProvider).bookedRide;
    expect(booked?.id, 'r1');
    expect(booked?.status, 'matched');
  });

  test('leaves a ride matched for tomorrow alone', () async {
    rides.active = _ride(
      'later',
      'matched',
      at: DateTime.now().add(const Duration(days: 1)),
    );

    await container.read(rideNotifierProvider.notifier).restoreActiveRide();

    expect(container.read(rideNotifierProvider).bookedRide, isNull);
  });

  test('leaves a ride booked in the meantime alone', () async {
    rides.active = _ride('old', 'matched');
    final notifier = container.read(rideNotifierProvider.notifier);
    notifier.state = notifier.state.copyWith(
      bookedRide: _ride('new', 'booked'),
    );

    await notifier.restoreActiveRide();

    expect(container.read(rideNotifierProvider).bookedRide?.id, 'new');
    expect(rides.asked, 0);
  });

  test('no active ride and a failed call both leave things quiet', () async {
    final notifier = container.read(rideNotifierProvider.notifier);
    await notifier.restoreActiveRide();
    rides.fail = true;
    await notifier.restoreActiveRide();

    final state = container.read(rideNotifierProvider);
    expect(state.bookedRide, isNull);
    expect(state.isLoading, isFalse);
    expect(state.errorMessage, isNull);
  });
}

BookedRide _ride(String id, String status, {DateTime? at}) =>
    BookedRide.fromJson({
      'id': id,
      'rideNumber': 'DRP-$id',
      'status': status,
      'scheduledTime': (at ?? DateTime.now().add(const Duration(minutes: 10)))
          .toUtc()
          .toIso8601String(),
      'pickup': {
        'address': 'a',
        'coordinates': {'latitude': 1.0, 'longitude': 2.0},
      },
      'dropoff': {
        'address': 'b',
        'coordinates': {'latitude': 1.0, 'longitude': 2.0},
      },
      'fare': {'totalFare': 1000},
    });

class _FakeRides implements RideRepository {
  BookedRide? active;
  bool fail = false;
  int asked = 0;

  @override
  Stream<Ride?> get activeRideStream => const Stream.empty();

  @override
  Future<ApiResponse<ActiveRideResponse>> getActiveRideFromApi() async {
    asked++;
    if (fail) throw Exception('offline');
    return ApiResponse.success(data: ActiveRideResponse(ride: active));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeMaps implements GoogleMapsService {
  @override
  Future<Map<String, dynamic>?> getDirections(
    LocationModel origin,
    LocationModel destination, {
    String? routingPreference,
    Duration? timeout,
  }) async => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
