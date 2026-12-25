// The ride detail screen's "Arrived at Pickup" and "Cancel Ride" buttons must
// reach the server and show an answer, and a ride that already ended
// elsewhere must close the screen instead of leaving buttons that never work.
import 'package:drup/features/calls/model/call.dart';
import 'package:drup/features/calls/repository/calls_repository.dart';
import 'package:drup/features/drivers/provider/driver_notifier.dart';
import 'package:drup/di/providers.dart';
import 'package:drup/features/drivers/repository/driver_repository.dart';
import 'package:drup/features/drivers/ui/screens/driver_ride_detail_screen.dart';
import 'package:drup/network/api_response.dart';
import 'package:drup/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

const _rideId = '6b2acb9894a667f9604ab771';

/// The screen reads the in app calling window on open (spec 0009); closed
/// here, so no Call button shows in these tests.
class _NoCalls implements CallsRepository {
  @override
  Future<CallingWindow> callingFor(String rideId) async => CallingWindow.closed;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Repo implements DriverRepository {
  _Repo({
    this.serverRefuses = false,
    this.arrivedRefusal = 'Invalid ride status',
  });

  /// The server already ended the ride, so it refuses every action.
  final bool serverRefuses;

  /// The server's words when it refuses Arrived.
  final String arrivedRefusal;

  /// What the server says the driver's active ride is.
  Map<String, dynamic>? activeRide = _matchedRide();

  final calls = <String>[];

  @override
  Future<ApiResponse<Map<String, dynamic>>> getActiveRide() async {
    calls.add('active');
    return ApiResponse.success(data: {'ride': activeRide});
  }

  @override
  Future<ApiResponse<Map<String, dynamic>>> arrivedAtPickup(
    String rideId,
  ) async {
    calls.add('arrived:$rideId');
    if (serverRefuses) {
      return ApiResponse.failure(message: arrivedRefusal, statusCode: 400);
    }
    return ApiResponse.success(
      data: {
        'ride': {'_id': rideId, 'status': 'driver_arriving'},
      },
    );
  }

  @override
  Future<ApiResponse<Map<String, dynamic>>> cancelRide(
    String rideId, {
    required String reason,
  }) async {
    calls.add('cancel:$rideId');
    if (serverRefuses) {
      return ApiResponse.failure(
        message: 'This ride cannot be cancelled',
        statusCode: 400,
      );
    }
    return ApiResponse.success(
      data: {
        'ride': {'_id': rideId, 'status': 'cancelled'},
      },
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// A matched ride shaped like the server's answer.
Map<String, dynamic> _matchedRide() => {
  '_id': _rideId,
  'rideNumber': 'DBG1',
  'rideType': 'individual',
  'vehicleType': 'sedan',
  'status': 'matched',
  'createdAt': '2026-12-22T19:11:48.751Z',
  'estimatedDistance': 4500,
  'estimatedDuration': 720,
  'fare': {'baseFare': 500, 'distanceFare': 800, 'totalFare': 1800},
  'pickup': {'address': 'Aba Main Market, Aba', 'name': 'Aba Main Market'},
  'dropoff': {'address': 'Asa Road, Aba', 'name': 'Asa Road'},
};

/// Opens the detail screen from a home page, with the ride as the driver's
/// active ride, the way the app reaches it.
Future<(_Repo, ProviderContainer)> _open(
  WidgetTester tester, {
  bool serverRefuses = false,
  String arrivedRefusal = 'Invalid ride status',
}) async {
  final repo = _Repo(
    serverRefuses: serverRefuses,
    arrivedRefusal: arrivedRefusal,
  );
  final container = ProviderContainer(
    overrides: [
      driverRepositoryProvider.overrideWithValue(repo),
      callsRepositoryProvider.overrideWithValue(_NoCalls()),
    ],
  );
  addTearDown(container.dispose);
  await container.read(driverNotifierProvider.notifier).fetchActiveRide();
  repo.calls.clear();

  tester.view.physicalSize = const Size(1800, 3200);
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: AppTheme.light,
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => DriverRideDetailScreen(ride: _matchedRide()),
                ),
              ),
              child: const Text('Open ride'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Open ride'));
  await tester.pumpAndSettle();
  return (repo, container);
}

void main() {
  testWidgets('Arrived at Pickup reaches the server and moves on', (
    tester,
  ) async {
    final (repo, _) = await _open(tester);
    await tester.tap(find.text('Arrived at Pickup'));
    await tester.pumpAndSettle();
    expect(repo.calls, ['arrived:$_rideId']);
    expect(find.text('Start Ride'), findsOneWidget);
  });

  testWidgets('Cancel Ride asks, then reaches the server', (tester) async {
    final (repo, _) = await _open(tester);
    await tester.tap(find.text('Cancel Ride'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Yes, Cancel'));
    await tester.pumpAndSettle();
    expect(repo.calls, ['cancel:$_rideId']);
    expect(find.byType(DriverRideDetailScreen), findsNothing);
  });

  testWidgets('a refused Arrived on a ride that ended elsewhere closes the '
      'screen', (tester) async {
    final (repo, _) = await _open(tester, serverRefuses: true);
    repo.activeRide = null; // Ended on the server; the app wasn't told.
    await tester.tap(find.text('Arrived at Pickup'));
    await tester.pumpAndSettle();
    expect(repo.calls, ['arrived:$_rideId', 'active']);
    expect(find.text('This job has ended.'), findsOneWidget);
    expect(find.byType(DriverRideDetailScreen), findsNothing);
  });

  testWidgets('a refused Cancel on a ride that ended elsewhere closes the '
      'screen', (tester) async {
    final (repo, _) = await _open(tester, serverRefuses: true);
    repo.activeRide = null;
    await tester.tap(find.text('Cancel Ride'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Yes, Cancel'));
    await tester.pumpAndSettle();
    expect(repo.calls, ['cancel:$_rideId', 'active']);
    expect(find.text('This job has ended.'), findsOneWidget);
    expect(find.byType(DriverRideDetailScreen), findsNothing);
  });

  testWidgets('a rider cancelling while the screen is open closes it', (
    tester,
  ) async {
    final (repo, container) = await _open(tester);
    repo.activeRide = null;
    await container.read(driverNotifierProvider.notifier).fetchActiveRide();
    await tester.pumpAndSettle();
    expect(find.text('This job has ended.'), findsOneWidget);
    expect(find.byType(DriverRideDetailScreen), findsNothing);
  });

  testWidgets('a refusal on a ride still active keeps the screen open', (
    tester,
  ) async {
    await _open(tester, serverRefuses: true);
    await tester.tap(find.text('Arrived at Pickup'));
    await tester.pumpAndSettle();
    expect(find.text('Invalid ride status'), findsOneWidget);
    expect(find.byType(DriverRideDetailScreen), findsOneWidget);
  });

  // drupapp spec 0011, AC-11: the driver reads why Arrived was refused.
  testWidgets('a refused Arrived shows the server\'s reason', (tester) async {
    const reason =
        'You need to be at the pickup to tap Arrived. Check your location is on.';
    await _open(tester, serverRefuses: true, arrivedRefusal: reason);
    await tester.tap(find.text('Arrived at Pickup'));
    await tester.pumpAndSettle();
    expect(find.text(reason), findsOneWidget);
    // The button stays, so the driver can move closer and tap again.
    expect(find.text('Arrived at Pickup'), findsOneWidget);
  });

  testWidgets('a refused Arrived whose reason reads as code shows the '
      'fallback', (tester) async {
    await _open(tester, serverRefuses: true, arrivedRefusal: 'not_at_location');
    await tester.tap(find.text('Arrived at Pickup'));
    await tester.pumpAndSettle();
    expect(find.text('not_at_location'), findsNothing);
    expect(find.text('Action failed. Please try again.'), findsOneWidget);
  });
}
