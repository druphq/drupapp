import 'package:drup/di/providers.dart';
import 'package:drup/features/passenger/model/delivery_api_models.dart';
import 'package:drup/features/passenger/model/ride.dart';
import 'package:drup/features/passenger/model/ride_api_models.dart';
import 'package:drup/features/passenger/repository/ride_repository.dart';
import 'package:drup/features/passenger/ui/bottomsheets/delivery_detail_bottomsheet.dart';
import 'package:drup/features/passenger/ui/bottomsheets/ride_detail_bottomsheet.dart';
import 'package:drup/features/passenger/ui/widgets/booking_result_dialog.dart';
import 'package:drup/network/api_response.dart';
import 'package:drup/router/app_routes.dart';
import 'package:drup/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

/// After booking, the Pending Payment sheet must close once the rider pays or
/// picks Pay later. Set up like the app: home lives in a ShellRoute with its
/// own navigator, the sheet opens there, and the payment page and ride
/// details open on the root navigator.
void main() {
  final ride = BookedRide.fromJson({
    'id': 'r1',
    'rideNumber': 'DRP-r1',
    'pickup': {
      'address': 'a',
      'coordinates': {'latitude': 1.0, 'longitude': 2.0},
    },
    'dropoff': {
      'address': 'b',
      'coordinates': {'latitude': 1.0, 'longitude': 2.0},
    },
    'fare': {'totalFare': 1000},
    'paymentDeadline': DateTime.now()
        .add(const Duration(minutes: 61))
        .toUtc()
        .toIso8601String(),
  });

  late VoidCallback onPaymentComplete;
  Object? detailsExtra;

  Future<void> openSheet(WidgetTester tester) async {
    final root = GlobalKey<NavigatorState>();
    final shell = GlobalKey<NavigatorState>();
    final router = GoRouter(
      navigatorKey: root,
      initialLocation: AppRoutes.homeRoute,
      routes: [
        ShellRoute(
          navigatorKey: shell,
          builder: (context, state, child) => child,
          routes: [
            GoRoute(
              path: AppRoutes.homeRoute,
              builder: (context, state) => Scaffold(
                body: Builder(
                  builder: (context) => TextButton(
                    onPressed: () => showModalBottomSheet(
                      context: context,
                      isScrollControlled: true,
                      builder: (_) => RideDetailBottomsheet(bookedRide: ride),
                    ),
                    child: const Text('open'),
                  ),
                ),
              ),
            ),
          ],
        ),
        GoRoute(
          parentNavigatorKey: root,
          path: AppRoutes.paymentWebViewRoute,
          builder: (context, state) {
            final extra = state.extra as Map<String, dynamic>;
            onPaymentComplete = extra['onPaymentComplete'] as void Function();
            return const Scaffold(body: Text('Paystack page'));
          },
        ),
        GoRoute(
          parentNavigatorKey: root,
          path: AppRoutes.rideDetailsRoute,
          builder: (context, state) {
            detailsExtra = state.extra;
            return const Scaffold(body: Text('Ride details page'));
          },
        ),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [rideRepositoryProvider.overrideWithValue(_FakeRides())],
        child: MaterialApp.router(theme: AppTheme.light, routerConfig: router),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('Make Payment'), findsOneWidget);
  }

  testWidgets('paying closes the payment page and the sheet', (tester) async {
    await openSheet(tester);
    await tester.tap(find.text('Make Payment'));
    await tester.pumpAndSettle();
    expect(find.text('Paystack page'), findsOneWidget);

    onPaymentComplete();
    await tester.pumpAndSettle();

    expect(find.text('Paystack page'), findsNothing);
    expect(find.text('Ride details page'), findsOneWidget);
    expect(find.text('Make Payment'), findsNothing);
    // Ride details then says whether the payment went through.
    expect(detailsExtra, {'ride': ride, 'justPaid': true});
    expect(tester.takeException(), isNull);
  });

  testWidgets('Pay later closes the dialog and the sheet', (tester) async {
    await openSheet(tester);
    await tester.tap(find.text('Pay later'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirm'));
    await tester.pumpAndSettle();

    expect(find.text('Pay Later'), findsNothing);
    expect(find.text('Make Payment'), findsNothing);
    expect(find.text('Ride Reserved'), findsOneWidget);
    expect(
      find.textContaining('Please make payment within 1 hour'),
      findsOneWidget,
    );

    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(find.text('Ride Reserved'), findsNothing);
    expect(find.text('open'), findsOneWidget);
  });

  testWidgets('Pay later closes the delivery sheet too', (tester) async {
    final delivery = BookedDelivery.fromJson({
      'id': 'd1',
      'pickup': {
        'address': 'a',
        'coordinates': {'latitude': 1.0, 'longitude': 2.0},
      },
      'dropoff': {
        'address': 'b',
        'coordinates': {'latitude': 1.0, 'longitude': 2.0},
      },
      'recipient': <String, dynamic>{},
      'package': <String, dynamic>{},
      'fare': <String, dynamic>{},
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [rideRepositoryProvider.overrideWithValue(_FakeRides())],
        child: MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showModalBottomSheet(
                  context: context,
                  isScrollControlled: true,
                  builder: (_) =>
                      DeliveryDetailBottomsheet(bookedDelivery: delivery),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pay later'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirm'));
    await tester.pumpAndSettle();

    expect(find.text('Pay Later'), findsNothing);
    expect(find.text('Pay later'), findsNothing);
    expect(find.text('Delivery Reserved'), findsOneWidget);
    expect(
      find.textContaining('before the deadline to book your delivery'),
      findsOneWidget,
    );
  });

  testWidgets('a payment that cannot start says so above the sheet', (
    tester,
  ) async {
    failPayment = true;
    addTearDown(() => failPayment = false);
    await openSheet(tester);
    await tester.tap(find.text('Make Payment'));
    await tester.pumpAndSettle();

    expect(find.text("Payment didn't start"), findsOneWidget);
    expect(find.text('Paystack page'), findsNothing);
  });

  group('the Ride Reserved message', () {
    final now = DateTime(2027, 1, 1, 20);

    test('says how long is left, in plain words', () {
      String left(Duration d) => paymentWindowText(now.add(d), now: now);
      expect(left(const Duration(minutes: 60)), '1 hour');
      expect(left(const Duration(minutes: 58)), '1 hour');
      expect(left(const Duration(minutes: 54)), '54 minutes');
      expect(left(const Duration(hours: 2)), '2 hours');
      expect(left(const Duration(hours: 12)), '12 hours');
      expect(left(const Duration(minutes: 25)), '25 minutes');
      expect(left(const Duration(seconds: 20)), '1 minute');
    });

    test('names the deadline time', () {
      expect(
        reservedMessage('ride', DateTime(2027, 1, 1, 21), now: now),
        'Please make payment within 1 hour (by 9:00 PM) to book your ride. '
        'You can pay any time from My Rides.',
      );
    });

    test('still reads well with no deadline', () {
      expect(
        reservedMessage('ride', null),
        'Please make payment before the deadline to book your ride.',
      );
    });
  });
}

bool failPayment = false;

class _FakeRides implements RideRepository {
  @override
  Stream<Ride?> get activeRideStream => const Stream.empty();

  @override
  Future<ApiResponse<InitPaymentResponse>> initializePayment(
    InitPaymentRequest request,
  ) async => failPayment
      ? ApiResponse.failure(message: 'Paystack said no', statusCode: 500)
      : ApiResponse.success(
          data: const InitPaymentResponse(
            authorizationUrl: 'https://pay.test/x',
          ),
        );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
