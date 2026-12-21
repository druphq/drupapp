import 'package:drup/di/notifiers.dart';
import 'package:drup/di/providers.dart';
import 'package:drup/features/passenger/model/delivery_api_models.dart';
import 'package:drup/features/passenger/model/delivery_stop.dart';
import 'package:drup/features/passenger/model/location_model.dart';
import 'package:drup/features/passenger/model/ride.dart';
import 'package:drup/features/passenger/provider/ride_notifier.dart';
import 'package:drup/features/passenger/repository/delivery_repository.dart';
import 'package:drup/features/passenger/repository/ride_repository.dart';
import 'package:drup/network/api_response.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// Spec 0007: the sender's side of a multi stop delivery in the ride
/// notifier: which stops are priced and booked, and the error paths.
void main() {
  DeliveryEstimate est(String type, double total) => DeliveryEstimate.fromJson({
    'vehicleType': type,
    'packageSize': 'small',
    'estimatedDistance': 12000,
    'estimatedDuration': 1500,
    'orderedStops': [0, 2, 1],
    'returnFare': 800,
    'fare': {'totalFare': total, 'stopFees': 300, 'stopFeeEach': 300},
    'pricedByRule': true,
  });

  late _FakeDeliveries server;
  late ProviderContainer container;

  setUp(() {
    server = _FakeDeliveries();
    container = ProviderContainer(
      overrides: [
        deliveryRepositoryProvider.overrideWithValue(server),
        rideRepositoryProvider.overrideWithValue(_FakeRides()),
      ],
    );
    addTearDown(container.dispose);
  });

  RideNotifier notifier() => container.read(rideNotifierProvider.notifier);
  RideState state() => container.read(rideNotifierProvider);

  const yaba = LocationModel(
    latitude: 6.5,
    longitude: 3.37,
    name: 'Yaba',
    address: 'Lagos, Nigeria',
  );
  const ikeja = LocationModel(
    latitude: 6.6,
    longitude: 3.35,
    name: 'Ikeja City Mall',
    address: 'Ojodu, Nigeria',
  );
  const lekki = LocationModel(latitude: 6.44, longitude: 3.47, name: 'Lekki');

  void pickStops({List<LocationModel> extra = const [lekki]}) {
    final n = notifier();
    n.state = n.state.copyWith(
      pickupLocation: yaba,
      dropoffLocation: ikeja,
      extraDrops: extra,
    );
  }

  ApiResponse<DeliveryEstimateResponse> prices(double total) =>
      ApiResponse.success(
        data: DeliveryEstimateResponse(estimates: [est('motorcycle', total)]),
      );

  test(
    'prices every stop, each drop at the sheet size, place name first',
    () async {
      pickStops();
      server.answers.add(prices(3100));

      await notifier().calculateDeliveryFare();

      final stops = server.asked.single.stops;
      expect(stops.map((s) => s.kind), [
        DeliveryStopKind.pickup,
        DeliveryStopKind.dropoff,
        DeliveryStopKind.dropoff,
      ]);
      expect(stops[1].address, 'Ikeja City Mall, Ojodu, Nigeria');
      expect(stops[2].address, 'Lekki');
      expect(stops[0].packageSize, isNull);
      expect(stops[1].packageSize, 'small');
      expect(state().deliveryEstimate?.fare.stopFees, 300);
      expect(state().deliveryEstimate?.returnFare, 800);
    },
  );

  test('a single drop sends no stops at all', () async {
    pickStops(extra: const []);
    server.answers.add(prices(1500));

    await notifier().calculateDeliveryFare();

    expect(server.asked.single.stops, isEmpty);
    expect(server.asked.single.toJson().containsKey('pickup'), isTrue);
  });

  test(
    'a route that could not be planned shows the server words (AC-5)',
    () async {
      pickStops();
      server.answers.add(
        ApiResponse.failure(
          message: "We couldn't plan this route right now. Try again.",
          statusCode: 503,
        ),
      );

      await notifier().calculateDeliveryFare();

      expect(state().deliveryPricesFailed, isTrue);
      expect(state().deliveryEstimate, isNull);
      expect(
        state().deliveryPricesError,
        "We couldn't plan this route right now. Try again.",
      );
    },
  );

  test('switching back to one drop clears the old extra drops', () async {
    pickStops();
    notifier().setExtraDrops(const []);
    expect(state().isMultiStop, isFalse);
    expect(state().stopDrafts, isEmpty);
  });

  group('many pickups (AC-2, AC-7)', () {
    void pickPickups() {
      final n = notifier();
      n.state = n.state.copyWith(pickupLocation: yaba, dropoffLocation: ikeja);
      n.setExtraPickups(const [lekki]);
    }

    test('prices every pickup before the one drop, each pickup sized', () async {
      pickPickups();
      server.answers.add(prices(3100));

      await notifier().calculateDeliveryFare();

      final stops = server.asked.single.stops;
      expect(stops.map((s) => s.kind), [
        DeliveryStopKind.pickup,
        DeliveryStopKind.pickup,
        DeliveryStopKind.dropoff,
      ]);
      expect(stops[1].address, 'Lekki');
      // The many side carries the size; the one drop's package is optional.
      expect(stops[0].packageSize, 'small');
      expect(stops[1].packageSize, 'small');
      expect(stops[2].packageSize, isNull);
      expect(state().isMultiStop, isTrue);
      expect(state().isManyPickups, isTrue);
    });

    test('never keeps both sides: adding drops clears the pickups', () {
      pickPickups();
      notifier().setExtraDrops(const [lekki]);
      expect(state().extraPickups, isEmpty);
      expect(state().isManyPickups, isFalse);
      expect(
        state().stopDrafts.where((s) => s.kind == DeliveryStopKind.pickup),
        hasLength(1),
      );

      notifier().setExtraPickups(const [lekki]);
      expect(state().extraDrops, isEmpty);
    });

    test('switching back to a single delivery clears the extra pickups', () {
      pickPickups();
      notifier().setExtraDrops(const []);
      expect(state().isMultiStop, isFalse);
      expect(state().stopDrafts, isEmpty);
    });
  });

  group('booking (AC-7)', () {
    Future<void> priced(double total) async {
      pickStops();
      server.answers.add(prices(total));
      await notifier().calculateDeliveryFare();
    }

    List<DeliveryStopDraft> withContacts() => [
      for (final s in state().stopDrafts)
        s.withContact(
          name: 'Contact',
          phone: '+2348011112222',
          packageDescription: s.kind == DeliveryStopKind.dropoff ? 'Box' : null,
        ),
    ];

    test('sends the stops and the total the sender saw', () async {
      await priced(3100);
      server.bookAnswers.add(
        ApiResponse.failure(message: 'stop here', statusCode: 500),
      );

      await notifier().bookDelivery(
        recipientName: 'Contact',
        recipientPhone: '+2348011112222',
        packageDescription: 'Box',
        stops: withContacts(),
      );

      final sent = server.booked.single;
      expect(sent.expectedTotal, 3100);
      expect(sent.stops, hasLength(3));
      expect(sent.toJson().containsKey('recipient'), isFalse);
    });

    test('a changed price shows the message and the new prices', () async {
      await priced(3100);
      server.bookAnswers.add(
        ApiResponse.failure(
          message: 'The price changed to ₦3,300. Check it and book again.',
          statusCode: 409,
          errorCode: 'price_changed',
        ),
      );
      server.answers.add(prices(3300));

      final booked = await notifier().bookDelivery(
        recipientName: 'Contact',
        recipientPhone: '+2348011112222',
        packageDescription: 'Box',
        stops: withContacts(),
      );

      expect(booked, isNull);
      expect(
        state().errorMessage,
        'The price changed to ₦3,300. Check it and book again.',
      );
      expect(state().deliveryEstimate?.fare.totalFare, 3300);
      expect(state().isLoading, isFalse);
    });

    test('money owed or the switch off is shown in plain words', () async {
      await priced(3100);
      server.bookAnswers.add(
        ApiResponse.failure(
          message:
              'You owe ₦1,500 from a returned delivery. Top up your wallet to book again.',
          statusCode: 409,
          errorCode: 'wallet_owed',
        ),
      );

      final booked = await notifier().bookDelivery(
        recipientName: 'Contact',
        recipientPhone: '+2348011112222',
        packageDescription: 'Box',
        stops: withContacts(),
      );

      expect(booked, isNull);
      expect(state().errorMessage, startsWith('You owe ₦1,500'));
      expect(state().errorCode, 'wallet_owed');
      // Nothing entered is lost.
      expect(state().extraDrops, [lekki]);
    });
  });
}

class _FakeDeliveries implements DeliveryRepository {
  final answers = <ApiResponse<DeliveryEstimateResponse>>[];
  final asked = <DeliveryEstimateRequest>[];
  final bookAnswers = <ApiResponse<BookDeliveryResponse>>[];
  final booked = <BookDeliveryRequest>[];

  @override
  Future<ApiResponse<DeliveryEstimateResponse>> getDeliveryEstimate(
    DeliveryEstimateRequest request,
  ) async {
    asked.add(request);
    return answers.removeAt(0);
  }

  @override
  Future<ApiResponse<BookDeliveryResponse>> bookDelivery(
    BookDeliveryRequest request,
  ) async {
    booked.add(request);
    return bookAnswers.removeAt(0);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeRides implements RideRepository {
  @override
  Stream<Ride?> get activeRideStream => const Stream.empty();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
