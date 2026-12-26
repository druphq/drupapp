// drupapp spec 0011, AC-11: when the server refuses a shared ride rider's
// Arrived (pickup) or Arriving (drop off), the driver reads the server's
// reason, such as not being at that rider's pickup yet, instead of a generic
// "Action failed". A reason that reads as code still shows the fallback.
import 'package:drup/di/providers.dart';
import 'package:drup/features/calls/model/call.dart';
import 'package:drup/features/calls/repository/calls_repository.dart';
import 'package:drup/features/drivers/provider/driver_notifier.dart';
import 'package:drup/features/drivers/repository/driver_repository.dart';
import 'package:drup/features/drivers/ui/screens/driver_ride_detail_screen.dart';
import 'package:drup/network/api_response.dart';
import 'package:drup/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

const _rideId = '6b2acb9894a667f9604ab772';
const _pickupReason =
    'You need to be at the pickup to tap Arrived. Check your location is on.';
const _dropoffReason =
    'You need to be at the drop off to tap Arrived. Check your location is on.';

class _NoCalls implements CallsRepository {
  @override
  Future<CallingWindow> callingFor(String rideId) async => CallingWindow.closed;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// A server that refuses every rider arrival with [refusal].
class _Repo implements DriverRepository {
  _Repo(this.refusal);

  final String refusal;
  final calls = <String>[];

  @override
  Future<ApiResponse<Map<String, dynamic>>> getActiveRide() async =>
      ApiResponse.success(data: {'ride': _sharedRide()});

  @override
  Future<ApiResponse<Map<String, dynamic>>> getPassengers(
    String rideId,
  ) async => ApiResponse.success(
    data: {
      'passengers': [
        _seat('p1', 'Ada', 'waiting'),
        _seat('p2', 'Bola', 'picked_up'),
      ],
    },
  );

  @override
  Future<ApiResponse<Map<String, dynamic>>> arrivedAtPassengerPickup(
    String rideId,
    String passengerId,
  ) async {
    calls.add('arrived:$passengerId');
    return ApiResponse.failure(message: refusal, statusCode: 409);
  }

  @override
  Future<ApiResponse<Map<String, dynamic>>> arrivedAtPassengerDropoff(
    String rideId,
    String passengerId,
  ) async {
    calls.add('dropoff:$passengerId');
    return ApiResponse.failure(message: refusal, statusCode: 409);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Map<String, dynamic> _seat(String id, String name, String status) => {
  '_id': id,
  'status': status,
  'user': {'_id': 'u$id', 'firstName': name, 'lastName': 'Rider'},
  'pickup': {'address': '$name pickup, Ikeja'},
  'dropoff': {'address': '$name drop off, Yaba'},
};

/// A shared trip under way, shaped like the server's answer.
Map<String, dynamic> _sharedRide() => {
  '_id': _rideId,
  'rideNumber': 'DBG2',
  'rideType': 'shared_2',
  'vehicleType': 'sedan',
  'status': 'matched',
  'createdAt': '2026-12-22T19:11:48.751Z',
  'estimatedDistance': 4500,
  'estimatedDuration': 720,
  'fare': {'baseFare': 500, 'distanceFare': 800, 'totalFare': 1800},
  'pickup': {'address': 'Allen Avenue, Ikeja', 'name': 'Allen Avenue'},
  'dropoff': {'address': 'Yaba Market, Yaba', 'name': 'Yaba Market'},
};

Future<_Repo> _open(WidgetTester tester, String refusal) async {
  final repo = _Repo(refusal);
  final container = ProviderContainer(
    overrides: [
      driverRepositoryProvider.overrideWithValue(repo),
      callsRepositoryProvider.overrideWithValue(_NoCalls()),
    ],
  );
  addTearDown(container.dispose);
  await container.read(driverNotifierProvider.notifier).fetchActiveRide();

  tester.view.physicalSize = const Size(1800, 3200);
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: AppTheme.light,
        home: DriverRideDetailScreen(ride: _sharedRide()),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return repo;
}

void main() {
  testWidgets('a refused rider pickup shows the server\'s reason', (
    tester,
  ) async {
    final repo = await _open(tester, _pickupReason);
    await tester.tap(find.text('Arrived'));
    await tester.pumpAndSettle();
    expect(repo.calls, ['arrived:p1']);
    expect(find.text(_pickupReason), findsOneWidget);
    // The button stays, so the driver can move closer and tap again.
    expect(find.text('Arrived'), findsOneWidget);
  });

  testWidgets('a refused rider drop off shows the server\'s reason', (
    tester,
  ) async {
    final repo = await _open(tester, _dropoffReason);
    await tester.tap(find.text('Arriving'));
    await tester.pumpAndSettle();
    expect(repo.calls, ['dropoff:p2']);
    expect(find.text(_dropoffReason), findsOneWidget);
    expect(find.text('Arriving'), findsOneWidget);
  });

  testWidgets('a refusal whose reason reads as code shows the fallback', (
    tester,
  ) async {
    await _open(tester, 'not_at_location');
    await tester.tap(find.text('Arrived'));
    await tester.pumpAndSettle();
    expect(find.text('not_at_location'), findsNothing);
    expect(find.text('Action failed. Please try again.'), findsOneWidget);
  });

  testWidgets('each rider shows by first name only, never their last name', (
    tester,
  ) async {
    await _open(tester, _pickupReason);
    expect(find.text('Ada'), findsOneWidget);
    expect(find.text('Bola'), findsOneWidget);
    expect(find.textContaining('Rider'), findsNothing);
  });
}
