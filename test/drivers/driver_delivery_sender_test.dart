// Spec 0009, AC-27: on a delivery, the driver's ride detail names the person
// who booked "Sender" (card title, name fallback, placeholder), and its Call
// button carries that label; an ordinary ride still says "Passenger".
import 'package:drup/di/notifiers.dart';
import 'package:drup/di/providers.dart';
import 'package:drup/features/app_config/app_config_repository.dart';
import 'package:drup/features/calls/model/call.dart';
import 'package:drup/features/calls/provider/missed_calls_notifier.dart';
import 'package:drup/features/calls/repository/calls_repository.dart';
import 'package:drup/features/calls/ui/widgets/call_button.dart';
import 'package:drup/features/drivers/provider/driver_notifier.dart';
import 'package:drup/features/drivers/repository/driver_repository.dart';
import 'package:drup/features/drivers/ui/screens/driver_ride_detail_screen.dart';
import 'package:drup/network/api_response.dart';
import 'package:drup/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

const _rideId = '6b2acb9894a667f9604ab772';

class _Calls implements CallsRepository {
  _Calls(this.window);

  final CallingWindow window;

  @override
  Future<CallingWindow> callingFor(String rideId) async => window;

  @override
  Future<MissedCalls> missed(String rideId) async => MissedCalls.none;

  @override
  Stream<void> get missedChanges => const Stream.empty();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Repo implements DriverRepository {
  _Repo(this.ride);

  final Map<String, dynamic> ride;

  @override
  Future<ApiResponse<Map<String, dynamic>>> getActiveRide() async =>
      ApiResponse.success(data: {'ride': ride});

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Map<String, dynamic> _ride({
  String rideType = 'delivery',
  Map<String, dynamic>? user,
}) => {
  '_id': _rideId,
  'rideNumber': 'DBG2',
  'rideType': rideType,
  'vehicleType': 'bike',
  'status': 'matched',
  'createdAt': '2026-12-24T10:00:00.000Z',
  'estimatedDistance': 4500,
  'estimatedDuration': 720,
  'fare': {'baseFare': 500, 'distanceFare': 800, 'totalFare': 1800},
  'pickup': {'address': 'Aba Main Market, Aba', 'name': 'Aba Main Market'},
  'dropoff': {'address': 'Asa Road, Aba', 'name': 'Asa Road'},
  'calling': {'open': true},
  'user': ?user,
};

Future<void> _open(WidgetTester tester, Map<String, dynamic> ride) async {
  final container = ProviderContainer(
    overrides: [
      driverRepositoryProvider.overrideWithValue(_Repo(ride)),
      callsRepositoryProvider.overrideWithValue(
        _Calls(const CallingWindow(open: true)),
      ),
      audioCallsEnabledProvider.overrideWith((ref) async => true),
      missedCallsProvider.overrideWith(
        (ref, rideId) => MissedCallsNotifier(
          repository: _Calls(const CallingWindow(open: true)),
          events: const Stream.empty(),
          rideId: rideId,
        ),
      ),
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
        home: DriverRideDetailScreen(ride: ride),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('a delivery names the sender "Sender", with a Call button', (
    tester,
  ) async {
    await _open(
      tester,
      _ride(user: {'_id': 'u1', 'firstName': 'Ada', 'phone': '+2348000000002'}),
    );
    expect(find.text('Sender'), findsOneWidget);
    expect(find.text('Passenger'), findsNothing);
    expect(find.text('Call'), findsOneWidget);
    final button = tester.widget<CallButton>(find.byType(CallButton));
    expect(button.peer.roleLabel, 'Sender');
    expect(button.otherPerson, 'the sender');
  });

  testWidgets("the sender's phone number never shows, even when sent", (
    tester,
  ) async {
    await _open(
      tester,
      _ride(user: {'_id': 'u1', 'firstName': 'Ada', 'phone': '+2348000000002'}),
    );
    expect(find.text('Ada'), findsOneWidget);
    expect(find.textContaining('2348000000002'), findsNothing);
    expect(find.textContaining('by phone'), findsNothing);
  });

  testWidgets('a sender with no name falls back to "Sender"', (tester) async {
    await _open(tester, _ride(user: {'_id': 'u1'}));
    // The card title and the name line.
    expect(find.text('Sender'), findsNWidgets(2));
  });

  testWidgets('a delivery with no sender yet says "Sender details …"', (
    tester,
  ) async {
    await _open(tester, _ride());
    expect(
      find.text('Sender details will appear once assigned.'),
      findsOneWidget,
    );
  });

  testWidgets('an ordinary ride still says "Passenger"', (tester) async {
    await _open(
      tester,
      _ride(rideType: 'individual', user: {'_id': 'u1', 'firstName': 'Ada'}),
    );
    expect(find.text('Passenger'), findsOneWidget);
    expect(find.text('Sender'), findsNothing);
    final button = tester.widget<CallButton>(find.byType(CallButton));
    expect(button.peer.roleLabel, 'Passenger');
    expect(button.otherPerson, 'your passenger');
  });
}
