import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:drup/di/providers.dart';
import 'package:drup/features/drivers/model/driver_identity.dart';
import 'package:drup/features/drivers/provider/driver_notifier.dart';
import 'package:drup/features/drivers/provider/identity_notifier.dart';
import 'package:drup/features/drivers/repository/driver_repository.dart';
import 'package:drup/features/drivers/ui/screens/identity_form_screen.dart';
import 'package:drup/features/drivers/ui/widgets/identity_widgets.dart';
import 'package:drup/features/drivers/ui/widgets/ride_detail_sheet.dart';
import 'package:drup/network/api_exceptions.dart';
import 'package:drup/network/api_response.dart';
import 'package:drup/network/interceptors/error_interceptor.dart';
import 'package:drup/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// Spec 0005: five free rides until the driver's BVN or NIN is approved.
void main() {
  const refusal =
      "Add your BVN or NIN to keep taking rides. You've used your 5 free rides.";

  group('the identity from the server', () {
    test('reads the status, ride count and masked number', () {
      final identity = DriverIdentity.fromJson({
        'status': 'rejected',
        'idType': 'bvn',
        'last4': '2649',
        'rejectionReason': 'The photo is blurry',
        'used': 5,
        'limit': 5,
      });
      expect(identity.isRejected, isTrue);
      expect(identity.canSubmit, isTrue);
      expect(identity.maskedLabel, 'BVN ending 2649');
      expect(identity.chipLabel, 'Not approved');
      expect(identity.left, 0);
    });

    test('an unknown or missing status is "none"', () {
      expect(DriverIdentity.fromJson({}).status, IdentityStatus.none);
      expect(DriverIdentity.fromJson({'status': 'odd'}).chipLabel, 'Not added');
    });

    test('the banner says what AC-4 asks for each state', () {
      expect(
        const DriverIdentity(used: 2, limit: 5).bannerText,
        '2 of 5 free rides used. Add your BVN or NIN.',
      );
      // At or past the limit it says they are used up, never "40 of 5".
      expect(
        const DriverIdentity(used: 5, limit: 5).bannerText,
        "You've used your 5 free rides. Add your BVN or NIN.",
      );
      expect(
        const DriverIdentity(used: 40, limit: 5).bannerText,
        "You've used your 5 free rides. Add your BVN or NIN.",
      );
      expect(
        const DriverIdentity(status: IdentityStatus.pending).bannerText,
        'Your BVN or NIN is being checked.',
      );
      expect(
        const DriverIdentity(
          status: IdentityStatus.rejected,
          rejectionReason: 'The photo is blurry',
        ).bannerText,
        'Your BVN or NIN was not approved: The photo is blurry. '
        'Fix it and send again.',
      );
      // A reason that already ends with a full stop doesn't get a second one.
      expect(
        const DriverIdentity(
          status: IdentityStatus.rejected,
          rejectionReason: 'The photo is blurry. ',
        ).bannerText,
        'Your BVN or NIN was not approved: The photo is blurry. '
        'Fix it and send again.',
      );
      expect(
        const DriverIdentity(status: IdentityStatus.approved).bannerText,
        isNull,
      );
      final grace = DriverIdentity(
        used: 40,
        graceUntil: DateTime.now().add(const Duration(days: 5)),
      );
      expect(grace.bannerText, contains(formatGraceDate(grace.graceUntil!)));
    });

    test('a number is 11 digits, spaces and dashes removed (AC-3)', () {
      expect(normaliseIdentityNumber('204 8163-2649'), '20481632649');
      expect(normaliseIdentityNumber(' 20481632649 '), '20481632649');
      expect(normaliseIdentityNumber('2048163264'), isNull);
      expect(normaliseIdentityNumber('2048163264a'), isNull);
    });
  });

  test('a 403 keeps its code, so the app can offer the form', () async {
    final dio = Dio(BaseOptions(baseUrl: 'http://localhost/api/v1'))
      ..httpClientAdapter = _Adapter(403, {
        'success': false,
        'message': refusal,
        'code': 'identity_required',
        'data': {'used': 5, 'limit': 5},
      })
      ..interceptors.add(ErrorInterceptor());

    final error = await dio
        .post('/rides/1/accept')
        .then<Object?>((_) => null)
        .catchError((Object e) => e);

    final forbidden = (error as DioException).error as ForbiddenException;
    expect(forbidden.message, refusal);
    expect(forbidden.code, identityRequiredCode);
  });

  group('Accept at the limit (AC-2)', () {
    test('marks the refusal and reloads the count', () async {
      final repo = _FakeDriverRepo(
        accept: ApiResponse.failure(
          message: refusal,
          statusCode: 403,
          errorCode: identityRequiredCode,
        ),
      );
      final container = ProviderContainer(
        overrides: [driverRepositoryProvider.overrideWithValue(repo)],
      );
      addTearDown(container.dispose);

      final ok = await container
          .read(driverNotifierProvider.notifier)
          .acceptRide('r1');
      await Future<void>.delayed(Duration.zero);

      expect(ok, isFalse);
      final state = container.read(driverNotifierProvider);
      expect(state.errorMessage, refusal);
      expect(state.identityRequired, isTrue);
      expect(repo.identityLoads, 1);
    });

    test('any other refusal does not offer the form', () async {
      final container = ProviderContainer(
        overrides: [
          driverRepositoryProvider.overrideWithValue(
            _FakeDriverRepo(
              accept: ApiResponse.failure(
                message: 'Ride is no longer available',
              ),
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      await container.read(driverNotifierProvider.notifier).acceptRide('r1');

      expect(container.read(driverNotifierProvider).identityRequired, isFalse);
    });

    testWidgets('the ride sheet shows the message with Add BVN or NIN', (
      tester,
    ) async {
      var opened = false;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: RideDetailSheet(
              ride: const {
                '_id': 'r1',
                'pickup': {'address': 'Ikeja'},
                'dropoff': {'address': 'Lekki'},
              },
              onAccept: () {},
              onDecline: () {},
              errorMessage: refusal,
              onAddIdentity: () => opened = true,
            ),
          ),
        ),
      );

      expect(find.text(refusal), findsOneWidget);
      await tester.tap(find.text('Add BVN or NIN'));
      expect(opened, isTrue);
    });
  });

  group('the home banner (AC-4)', () {
    Future<void> pumpBanner(
      WidgetTester tester,
      DriverIdentity identity,
    ) async {
      final container = ProviderContainer(
        overrides: [
          driverRepositoryProvider.overrideWithValue(_FakeDriverRepo()),
        ],
      );
      addTearDown(container.dispose);
      final notifier = container.read(identityNotifierProvider.notifier);
      notifier.state = IdentityState(identity: identity);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: AppTheme.light,
            home: const Scaffold(body: IdentityBanner()),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('counts free rides from the real numbers', (tester) async {
      await pumpBanner(tester, const DriverIdentity(used: 3, limit: 7));
      expect(
        find.text('3 of 7 free rides used. Add your BVN or NIN.'),
        findsOneWidget,
      );
    });

    testWidgets('is gone once approved', (tester) async {
      await pumpBanner(
        tester,
        const DriverIdentity(status: IdentityStatus.approved),
      );
      expect(find.byType(InkWell), findsNothing);
    });

    testWidgets('is red only when the driver must act', (tester) async {
      Color? iconColor() => tester.widget<Icon>(find.byType(Icon).first).color;
      await pumpBanner(tester, const DriverIdentity(used: 5));
      final blocked = iconColor();
      await pumpBanner(
        tester,
        const DriverIdentity(status: IdentityStatus.pending, used: 5),
      );
      final pending = iconColor();
      await pumpBanner(
        tester,
        const DriverIdentity(status: IdentityStatus.rejected, used: 5),
      );
      expect(iconColor(), blocked);
      expect(pending, isNot(blocked));
    });

    testWidgets('has a tap target at least 48 high', (tester) async {
      await pumpBanner(tester, const DriverIdentity(used: 1));
      expect(
        tester.getSize(find.byType(InkWell)).height,
        greaterThanOrEqualTo(48),
      );
    });
  });

  group('the form (AC-3)', () {
    testWidgets('checks the number on Send, not while typing', (tester) async {
      final repo = _FakeDriverRepo();
      final container = ProviderContainer(
        overrides: [driverRepositoryProvider.overrideWithValue(repo)],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: AppTheme.light,
            home: const IdentityFormScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), '2048');
      await tester.pump();
      expect(find.text('Your NIN should be 11 digits.'), findsNothing);

      await tester.ensureVisible(find.text('Send'));
      await tester.tap(find.text('Send'));
      await tester.pump();
      expect(find.text('Your NIN should be 11 digits.'), findsOneWidget);
      expect(find.text('Add a photo of your ID, then send.'), findsOneWidget);
      expect(repo.submits, 0);

      // Reward early: the error clears as soon as they start fixing it.
      await tester.enterText(find.byType(TextField), '20481');
      await tester.pump();
      expect(find.text('Your NIN should be 11 digits.'), findsNothing);
    });

    testWidgets('shows the status instead of the form while checked', (
      tester,
    ) async {
      final container = ProviderContainer(
        overrides: [
          driverRepositoryProvider.overrideWithValue(
            _FakeDriverRepo(identity: {'status': 'pending', 'last4': '2649'}),
          ),
        ],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: AppTheme.light,
            home: const IdentityFormScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Your BVN or NIN is being checked.'), findsOneWidget);
      expect(find.text('Send'), findsNothing);
    });
  });
}

class _FakeDriverRepo implements DriverRepository {
  _FakeDriverRepo({this.accept, this.identity = const {'status': 'none'}});

  final ApiResponse<Map<String, dynamic>>? accept;
  final Map<String, dynamic> identity;
  int identityLoads = 0;
  int submits = 0;

  @override
  Future<ApiResponse<Map<String, dynamic>>> acceptRide(String rideId) async =>
      accept ?? ApiResponse.failure(message: 'no');

  @override
  Future<ApiResponse<Map<String, dynamic>>> getIdentity() async {
    identityLoads++;
    return ApiResponse.success(data: identity);
  }

  @override
  Future<ApiResponse<Map<String, dynamic>>> submitIdentity({
    required String idType,
    required String number,
    required File photo,
  }) async {
    submits++;
    return ApiResponse.success(data: {'status': 'pending'});
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Adapter implements HttpClientAdapter {
  _Adapter(this.status, this.body);

  final int status;
  final Map<String, dynamic> body;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async => ResponseBody.fromString(
    jsonEncode(body),
    status,
    headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    },
  );

  @override
  void close({bool force = false}) {}
}
