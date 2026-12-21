import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:drup/data/services/google_maps_service.dart';
import 'package:drup/di/notifiers.dart';
import 'package:drup/di/providers.dart';
import 'package:drup/features/passenger/model/location_model.dart';
import 'package:drup/features/passenger/model/ride.dart';
import 'package:drup/features/passenger/model/ride_api_models.dart';
import 'package:drup/features/passenger/provider/ride_notifier.dart';
import 'package:drup/features/passenger/repository/ride_repository.dart';
import 'package:drup/features/passenger/repository/user_repository.dart';
import 'package:drup/features/passenger/ui/bottomsheets/ride_detail_bottomsheet.dart';
import 'package:drup/features/passenger/ui/widgets/nearby_booking_dialog.dart';
import 'package:drup/network/api_exceptions.dart';
import 'package:drup/network/api_response.dart';
import 'package:drup/network/interceptors/error_interceptor.dart';
import 'package:drup/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// Spec 0003: a booking near another one asks first, and the rider can book
/// another car for the same trip.
void main() {
  const question = 'You already have a ride at 9:00 PM. Book another one?';
  const pickup = LocationModel(latitude: 6.61, longitude: 3.35, name: 'Ikeja');
  const dropoff = LocationModel(latitude: 6.44, longitude: 3.47, name: 'Lekki');
  final at = DateTime(2027, 1, 1, 21);

  late _FakeRides rides;
  late ProviderContainer container;

  setUp(() {
    rides = _FakeRides();
    container = ProviderContainer(
      overrides: [
        rideRepositoryProvider.overrideWithValue(rides),
        userRepositoryProvider.overrideWithValue(_FakeUser()),
        googleMapsServiceProvider.overrideWithValue(_FakeMaps()),
      ],
    );
    addTearDown(container.dispose);
  });

  RideNotifier notifier() => container.read(rideNotifierProvider.notifier);
  RideState state() => container.read(rideNotifierProvider);

  void pickTrip({String vehicle = 'suv'}) {
    final n = notifier();
    n.state = n.state.copyWith(
      pickupLocation: pickup,
      dropoffLocation: dropoff,
      scheduleTime: at,
      fareEstimates: [
        for (final type in ['sedan', vehicle])
          VehicleEstimate.fromJson({
            'vehicleType': type,
            'rideType': 'individual',
            'fare': {'totalFare': 1000},
            'pricedByRule': true,
          }),
      ],
      selectedVehicleType: vehicle,
    );
  }

  group('the near booking question (AC-2, AC-3)', () {
    test('Cancel books nothing and leaves the options as they were', () async {
      rides.answers = [_nearby()];
      pickTrip();
      String? asked;

      final booked = await notifier().bookRide(
        rideType: 'individual',
        confirmNearby: (q) async {
          asked = q;
          return false;
        },
      );

      expect(booked, isNull);
      expect(asked, question);
      expect(rides.sent, hasLength(1));
      expect(rides.sent.single.toJson().containsKey('allowNearby'), isFalse);
      expect(state().errorMessage, isNull);
      expect(state().isLoading, isFalse);
      expect(state().pickupLocation, pickup);
      expect(state().selectedVehicleType, 'suv');
    });

    test('Book another sends the same booking with allowNearby', () async {
      rides.answers = [_nearby(), _booked('r2')];
      pickTrip();

      final booked = await notifier().bookRide(
        rideType: 'individual',
        confirmNearby: (_) async => true,
      );

      expect(booked?.id, 'r2');
      expect(rides.sent, hasLength(2));
      final first = rides.sent[0].toJson();
      final second = rides.sent[1].toJson();
      expect(second['allowNearby'], true);
      expect(second['scheduledTime'], first['scheduledTime']);
      expect(second['vehicleType'], 'suv');
    });

    test('a booking with nothing near goes straight through', () async {
      rides.answers = [_booked('r1')];
      pickTrip();
      var asked = false;

      final booked = await notifier().bookRide(
        rideType: 'individual',
        confirmNearby: (_) async => asked = true,
      );

      expect(booked?.id, 'r1');
      expect(asked, isFalse);
    });

    test('any other refusal still shows as an error', () async {
      rides.answers = [
        ApiResponse.failure(
          message: 'You can have at most 5 scheduled bookings at a time',
          statusCode: 400,
        ),
      ];
      pickTrip();

      final booked = await notifier().bookRide(
        rideType: 'individual',
        confirmNearby: (_) async => fail('must not ask'),
      );

      expect(booked, isNull);
      expect(
        state().errorMessage,
        'You can have at most 5 scheduled bookings at a time',
      );
    });
  });

  group('Book another car (AC-6)', () {
    test('reopens the options for the same trip, nothing selected', () async {
      rides.answers = [_booked('r1')];
      pickTrip(vehicle: 'van');
      await notifier().bookRide(rideType: 'individual');

      expect(state().pickupLocation, isNull); // the booking reset the state
      expect(notifier().lastRideBookingFor('r1'), isNotNull);
      expect(notifier().lastRideBookingFor('other'), isNull);

      await notifier().bookAnotherCar();

      expect(state().pickupLocation, pickup);
      expect(state().dropoffLocation, dropoff);
      expect(state().scheduleTime, at);
      expect(state().selectedVehicleType, 'van');
      expect(state().offeredVehicleTypes, contains('van'));
      expect(state().selectedRideSlot, isNull);
      expect(state().rideScheduleState, RideScheduleState.showAvailableRides);
      expect(rides.slotsAskedFor.single.vehicleType, 'van');
    });
  });

  group('the 409 keeps its code on the way in', () {
    test('ErrorInterceptor reads code from the body', () async {
      final dio = Dio(BaseOptions(baseUrl: 'http://localhost/api/v1'))
        ..httpClientAdapter = _Adapter(409, {
          'success': false,
          'message': question,
          'code': 'nearby_booking',
        })
        ..interceptors.add(ErrorInterceptor());

      final error = await dio
          .post('/rides')
          .then<Object?>((_) => null)
          .catchError((Object e) => e);

      final conflict = (error as DioException).error as ConflictException;
      expect(conflict.message, question);
      expect(conflict.code, 'nearby_booking');
    });

    test('requests leave allowNearby out unless the rider said yes', () {
      final loc = RideLocation(
        name: 'n',
        address: 'a',
        coordinates: const RideCoordinates(latitude: 1, longitude: 2),
      );
      expect(
        BookRideRequest(pickup: loc, dropoff: loc).toJson(),
        isNot(contains('allowNearby')),
      );
      expect(
        BookRideRequest(
          pickup: loc,
          dropoff: loc,
          allowNearby: true,
        ).toJson()['allowNearby'],
        true,
      );
    });
  });

  test('no Book another car after joining a shared trip', () async {
    rides.answers = [_booked('seat')];
    pickTrip();

    await notifier().bookRide(rideType: 'shared_3', joinRideId: 'host1');

    expect(notifier().lastRideBookingFor('seat'), isNull);
  });

  test('a 409 whose code is not text is still a plain conflict', () async {
    final dio = Dio(BaseOptions(baseUrl: 'http://localhost/api/v1'))
      ..httpClientAdapter = _Adapter(409, {
        'success': false,
        'message': question,
        'code': 42,
      })
      ..interceptors.add(ErrorInterceptor());

    final error = await dio
        .post('/rides')
        .then<Object?>((_) => null)
        .catchError((Object e) => e);

    final conflict = (error as DioException).error as ConflictException;
    expect(conflict.message, question);
    expect(conflict.code, isNull);
  });

  group('the Book another car button (AC-6)', () {
    Future<void> showSheet(WidgetTester tester, {required bool canBook}) async {
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: AppTheme.light,
            home: Scaffold(
              body: RideDetailBottomsheet(
                bookedRide: _booked('r1').data!.ride,
                canBookAnotherCar: canBook,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
    }

    testWidgets('shows right after the rider booked the ride', (tester) async {
      await showSheet(tester, canBook: true);
      final button = find.widgetWithText(TextButton, 'Book another car');
      expect(button, findsOneWidget);
      expect(tester.getSize(button).height, greaterThanOrEqualTo(48));
    });

    testWidgets('is hidden otherwise', (tester) async {
      await showSheet(tester, canBook: false);
      expect(find.text('Book another car'), findsNothing);
    });
  });

  group('the dialog', () {
    Future<Future<bool>> open(WidgetTester tester) async {
      late Future<bool> answer;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () =>
                  answer = showNearbyBookingDialog(context, question),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.text(question), findsOneWidget);
      return answer;
    }

    testWidgets('Book another answers yes', (tester) async {
      final answer = await open(tester);
      await tester.tap(find.text('Book another'));
      await tester.pumpAndSettle();
      expect(await answer, isTrue);
    });

    testWidgets('Cancel answers no', (tester) async {
      final answer = await open(tester);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(await answer, isFalse);
    });

    testWidgets('both buttons are at least 48 tall', (tester) async {
      await open(tester);
      for (final label in ['Cancel', 'Book another']) {
        final button = find.ancestor(
          of: find.text(label),
          matching: find.byType(TextButton),
        );
        expect(tester.getSize(button).height, greaterThanOrEqualTo(48));
      }
    });
  });
}

ApiResponse<BookRideResponse> _nearby() => ApiResponse.failure(
  message: 'You already have a ride at 9:00 PM. Book another one?',
  statusCode: 409,
  errorCode: nearbyBookingCode,
);

ApiResponse<BookRideResponse> _booked(String id) => ApiResponse.success(
  statusCode: 201,
  data: BookRideResponse(
    ride: BookedRide.fromJson({
      'id': id,
      'rideNumber': 'DRP-$id',
      'pickup': {
        'address': 'a',
        'coordinates': {'latitude': 1.0, 'longitude': 2.0},
      },
      'dropoff': {
        'address': 'b',
        'coordinates': {'latitude': 1.0, 'longitude': 2.0},
      },
      'fare': {'totalFare': 1000},
    }),
  ),
);

class _FakeRides implements RideRepository {
  List<ApiResponse<BookRideResponse>> answers = [];
  final sent = <BookRideRequest>[];
  final slotsAskedFor = <AvailableSlotsRequest>[];

  @override
  Stream<Ride?> get activeRideStream => const Stream.empty();

  @override
  Future<ApiResponse<BookRideResponse>> bookRide(
    BookRideRequest request,
  ) async {
    sent.add(request);
    return answers.removeAt(0);
  }

  @override
  Future<ApiResponse<AvailableSlotsResponse>> getAvailableSlots(
    AvailableSlotsRequest request,
  ) async {
    slotsAskedFor.add(request);
    return ApiResponse.success(data: const AvailableSlotsResponse(slots: []));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeUser implements UserRepository {
  @override
  Future<void> storeFlag(String key) async {}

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
