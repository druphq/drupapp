import 'package:dio/dio.dart';
import 'package:drup/di/notifiers.dart';
import 'package:drup/di/providers.dart';
import 'package:drup/features/passenger/model/ride.dart';
import 'package:drup/features/passenger/model/ride_api_models.dart';
import 'package:drup/features/passenger/repository/ride_repository.dart';
import 'package:drup/network/api_exceptions.dart';
import 'package:drup/network/api_response.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// A ride that failed to parse made My Rides show raw code words:
/// "is not a subtype of type 'String?' in type cast". Errors now pass through
/// one translator, so people only ever see plain words.
void main() {
  group('plainErrorMessage', () {
    test('hides code words from a parsing error', () {
      Object? caught;
      try {
        // Reproduces the real failure: a photo object read as text.
        final Object photo = <String, dynamic>{'url': 'x'};
        photo as String?;
      } catch (e) {
        caught = e;
      }

      expect(plainErrorMessage(caught!), plainErrorFallback);
    });

    test('keeps the friendly words the network layer already wrote', () {
      const offline = NetworkException(
        message: 'No internet connection. Please check your network.',
      );

      expect(plainErrorMessage(offline), offline.message);
      expect(
        plainErrorMessage(
          DioException(requestOptions: RequestOptions(), error: offline),
        ),
        offline.message,
      );
    });

    test('falls back when a network error has no words', () {
      expect(
        plainErrorMessage(const UnknownException(message: ' ')),
        plainErrorFallback,
      );
    });
  });

  test('ride history keeps plain words when a ride fails to parse', () async {
    final container = ProviderContainer(
      overrides: [rideRepositoryProvider.overrideWithValue(_BrokenRides())],
    );
    addTearDown(container.dispose);

    final ok = await container
        .read(rideNotifierProvider.notifier)
        .fetchRideHistory();

    expect(ok, isFalse);
    expect(container.read(rideNotifierProvider).errorMessage, plainErrorFallback);
  });
}

/// Ride history whose reply fails to parse, the way the photo bug did.
class _BrokenRides implements RideRepository {
  @override
  Stream<Ride?> get activeRideStream => const Stream.empty();

  @override
  Future<ApiResponse<RideHistoryResponse>> getRideHistory({
    int page = 1,
    int limit = 20,
    String? status,
    DateTime? startDate,
    DateTime? endDate,
  }) async {
    final Object photo = <String, dynamic>{'url': 'x'};
    photo as String?;
    throw StateError('unreachable');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
