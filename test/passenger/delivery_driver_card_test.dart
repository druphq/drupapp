// Spec 0009, AC-28: the sender's delivery details show the driver who
// accepted, with the in app Call button (never a phone number) while
// calling is open; the card stays as a record without them once calling
// closes or the switch is off, and nothing shows before a driver accepts.
import 'package:drup/di/notifiers.dart';
import 'package:drup/features/app_config/app_config_repository.dart';
import 'package:drup/features/calls/model/call.dart';
import 'package:drup/features/calls/provider/missed_calls_notifier.dart';
import 'package:drup/features/calls/repository/calls_repository.dart';
import 'package:drup/features/calls/ui/widgets/call_button.dart';
import 'package:drup/features/passenger/model/delivery_api_models.dart';
import 'package:drup/features/passenger/ui/widgets/delivery_driver_card.dart';
import 'package:drup/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _location() => {
  'address': 'Aba Main Market, Aba',
  'coordinates': {
    'type': 'Point',
    'coordinates': [7.37, 5.11],
  },
};

const _driver = {
  '_id': 'driver-profile-1',
  'firstName': 'Chinedu',
  'lastName': 'Okafor',
  'phone': '+2348000000003',
  // No photo: a network image can't load under `flutter test`.
  'vehicle': {
    'make': 'Toyota',
    'model': 'Corolla',
    'color': 'Black',
    'licensePlate': 'abc123xy',
  },
};

BookedDelivery _delivery({Object? driver = _driver, Object? calling}) =>
    BookedDelivery.fromJson({
      'id': 'd1',
      'pickup': _location(),
      'dropoff': _location(),
      'recipient': <String, dynamic>{},
      'package': <String, dynamic>{},
      'fare': <String, dynamic>{},
      'status': 'matched',
      'driver': driver,
      'calling': calling,
    });

class _MissedRepo implements CallsRepository {
  _MissedRepo(this.result);

  final MissedCalls result;

  @override
  Future<MissedCalls> missed(String rideId) async => result;

  @override
  Stream<void> get missedChanges => const Stream.empty();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Widget _host(
  BookedDelivery delivery, {
  bool audioCalls = true,
  MissedCalls missed = MissedCalls.none,
}) => ProviderScope(
  overrides: [
    audioCallsEnabledProvider.overrideWith((ref) async => audioCalls),
    missedCallsProvider.overrideWith(
      (ref, rideId) => MissedCallsNotifier(
        repository: _MissedRepo(missed),
        events: const Stream.empty(),
        rideId: rideId,
      ),
    ),
  ],
  child: MaterialApp(
    theme: AppTheme.light,
    home: Scaffold(body: DeliveryDriverCard(delivery: delivery)),
  ),
);

void main() {
  group('BookedDelivery reads the driver and the calling window', () {
    test('from a ride read with a populated driver', () {
      final delivery = _delivery(
        driver: {
          ..._driver,
          'profilePhoto': {
            'url': 'https://img.example/chi.jpg',
            'publicId': 'chi',
          },
        },
        calling: {'open': true, 'closesAt': '2026-12-24T12:15:00.000Z'},
      );
      expect(delivery.driver?.fullName, 'Chinedu Okafor');
      expect(delivery.driver?.phone, '+2348000000003');
      expect(delivery.driver?.profilePhoto, 'https://img.example/chi.jpg');
      expect(delivery.driver?.vehicle?.licensePlate, 'abc123xy');
      expect(delivery.calling.open, isTrue);
      expect(
        delivery.calling.closesAt,
        DateTime.utc(2026, 12, 24, 12, 15).toLocal(),
      );
    });

    test('a bare driver id, or none, reads as no driver; no calling is '
        'closed', () {
      expect(_delivery(driver: 'driver-profile-1').driver, isNull);
      expect(_delivery(driver: null).driver, isNull);
      expect(_delivery().calling, CallingWindow.closed);
    });
  });

  testWidgets('shows the driver and Call, never the number, while calling '
      'is open', (tester) async {
    await tester.pumpWidget(_host(_delivery(calling: {'open': true})));
    await tester.pump();
    expect(find.text('Your driver'), findsOneWidget);
    expect(find.text('Chinedu'), findsOneWidget);
    expect(find.textContaining('Okafor'), findsNothing);
    expect(find.text('ABC123XY'), findsOneWidget);
    expect(find.text('Call'), findsOneWidget);
    expect(find.textContaining('by phone'), findsNothing);
    expect(find.text('+2348000000003'), findsNothing);

    final button = tester.widget<CallButton>(find.byType(CallButton));
    expect(button.rideId, 'd1');
    expect(button.otherPerson, 'your driver');
    // The badge counts every caller: the ride read has the driver's profile
    // id, not their user id (AC-12).
    expect(button.peer.userId, '');
    expect(button.peer.roleLabel, 'Your driver');
  });

  testWidgets('carries the missed call badge', (tester) async {
    await tester.pumpWidget(
      _host(
        _delivery(calling: {'open': true}),
        missed: const MissedCalls({'driver-user-1': 2}),
      ),
    );
    await tester.pump();
    await tester.pump(); // the badge read lands
    expect(find.text('2'), findsOneWidget);
    expect(
      find.bySemanticsLabel('2 missed calls from your driver'),
      findsOneWidget,
    );
  });

  testWidgets('with the switch off the card stays, without Call or the '
      'number', (tester) async {
    await tester.pumpWidget(
      _host(_delivery(calling: {'open': true}), audioCalls: false),
    );
    await tester.pump();
    expect(find.text('Chinedu'), findsOneWidget);
    expect(find.text('Call'), findsNothing);
    expect(find.text('Call by phone instead'), findsNothing);
  });

  testWidgets('after the window closes the card stays as a record', (
    tester,
  ) async {
    final closed = DateTime.now().subtract(const Duration(minutes: 1));
    await tester.pumpWidget(
      _host(
        _delivery(
          calling: {'open': true, 'closesAt': closed.toUtc().toIso8601String()},
        ),
      ),
    );
    await tester.pump();
    expect(find.text('Chinedu'), findsOneWidget);
    expect(find.text('Call'), findsNothing);
    expect(find.text('Call by phone instead'), findsNothing);
  });

  testWidgets('a closed window hides Call too', (tester) async {
    await tester.pumpWidget(_host(_delivery(calling: {'open': false})));
    await tester.pump();
    expect(find.text('Call'), findsNothing);
  });

  testWidgets('shows nothing before a driver accepts', (tester) async {
    await tester.pumpWidget(_host(_delivery(driver: null)));
    await tester.pump();
    expect(find.text('Your driver'), findsNothing);
    expect(find.byType(CallButton), findsNothing);
  });

  testWidgets('a driver with no name or photo shows "Your driver" and a '
      'person icon', (tester) async {
    await tester.pumpWidget(
      _host(_delivery(driver: {'_id': 'p2'}, calling: {'open': true})),
    );
    await tester.pump();
    // The card title and the name line.
    expect(find.text('Your driver'), findsNWidgets(2));
    expect(find.byIcon(Icons.person), findsOneWidget);
  });
}
