import 'package:drup/features/passenger/model/delivery_api_models.dart';
import 'package:drup/features/passenger/model/ride_api_models.dart';
import 'package:drup/features/passenger/provider/ride_notifier.dart';
import 'package:flutter_test/flutter_test.dart';

/// Spec 0002: the sender picks the package size and the delivery vehicle.
void main() {
  DeliveryEstimate est(
    String type,
    double total, {
    bool ruled = true,
    String size = 'small',
  }) => DeliveryEstimate.fromJson({
    'vehicleType': type,
    'packageSize': size,
    'estimatedDistance': 5000,
    'estimatedDuration': 900,
    'fare': {'totalFare': total},
    'pricedByRule': ruled,
  });

  List<String> types(List<DeliveryEstimate> list) => [
    for (final e in list) e.vehicleType,
  ];

  group('which vehicles get a chip (AC-16)', () {
    test('Motorcycle always; cars and vans only when a rule priced them', () {
      final all = [
        est('van', 3000),
        est('motorcycle', 1000, ruled: false),
        est('sedan', 2000, ruled: false),
        est('suv', 2500),
      ];
      expect(types(offeredDeliveryEstimatesFor(all, 'small')), [
        'motorcycle',
        'suv',
        'van',
      ]);
    });

    test('Motorcycle hides for a Large or Extra large package', () {
      final all = [est('motorcycle', 1000), est('van', 3000)];
      expect(types(offeredDeliveryEstimatesFor(all, 'large')), ['van']);
      expect(types(offeredDeliveryEstimatesFor(all, 'xl')), ['van']);
      expect(types(offeredDeliveryEstimatesFor(all, 'medium')), [
        'motorcycle',
        'van',
      ]);
    });
  });

  group('which chip is selected (AC-17)', () {
    test('Motorcycle first', () {
      final offered = [est('motorcycle', 1500), est('van', 900)];
      expect(pickDeliveryVehicle(offered, null), 'motorcycle');
    });

    test(
      'the cheapest when Motorcycle is hidden, a tie going by chip order',
      () {
        expect(
          pickDeliveryVehicle([est('sedan', 2000), est('van', 1800)], null),
          'van',
        );
        expect(
          pickDeliveryVehicle([est('sedan', 2000), est('van', 2000)], null),
          'sedan',
        );
      },
    );

    test('keeps the choice while it is still shown, else the cheapest', () {
      final offered = [est('sedan', 2000), est('suv', 2500), est('van', 1800)];
      expect(pickDeliveryVehicle(offered, 'suv'), 'suv');
      expect(pickDeliveryVehicle(offered, 'motorcycle'), 'van');
    });

    test('nothing when no chip is left', () {
      expect(pickDeliveryVehicle(const [], 'motorcycle'), isNull);
    });
  });

  group('the sheet always shows the selected vehicle (AC-17, AC-20)', () {
    test('price, distance and time are the selected vehicle\'s', () {
      final state = RideState(
        deliveryEstimates: [est('motorcycle', 1000), est('van', 3000)],
        deliveryVehicle: 'van',
      );
      expect(state.deliveryEstimate?.fare.totalFare, 3000);
    });

    test('no price while new prices load, so Continue stays off', () {
      final state = RideState(
        deliveryEstimates: [est('motorcycle', 1000)],
        deliveryVehicle: 'motorcycle',
        deliveryPricesLoading: true,
      );
      expect(state.deliveryEstimate, isNull);
    });

    test('no price for a vehicle the size has hidden', () {
      final state = RideState(
        deliveryEstimates: [est('motorcycle', 1000)],
        deliveryVehicle: 'motorcycle',
        deliverySize: 'xl',
      );
      expect(state.deliveryEstimate, isNull);
    });

    test('a new route starts the choice again', () {
      final picked = RideState(
        deliverySize: 'large',
        deliveryVehicle: 'van',
        deliveryEstimates: [est('van', 3000)],
        deliveryPricesFailed: true,
      ).copyWith(clearEstimates: true);
      expect(picked.deliverySize, 'small');
      expect(picked.deliveryVehicle, isNull);
      expect(picked.deliveryEstimates, isEmpty);
      expect(picked.deliveryPricesFailed, isFalse);
    });

    test('the vehicle can be cleared when no chip is left', () {
      final state = RideState(deliveryVehicle: 'van');
      expect(
        state.copyWith(clearDeliveryVehicle: true).deliveryVehicle,
        isNull,
      );
    });
  });

  group('requests (AC-16, AC-18)', () {
    final loc = RideLocation(
      name: 'n',
      address: 'a',
      coordinates: const RideCoordinates(latitude: 1, longitude: 2),
    );

    test('prices are asked for every vehicle at once, for the size', () {
      final body = DeliveryEstimateRequest(
        pickup: loc,
        dropoff: loc,
        packageSize: 'large',
      ).toJson();
      expect(body.containsKey('vehicleType'), isFalse);
      expect(body['packageSize'], 'large');
    });

    test('the booking carries the chosen vehicle and size', () {
      final body = BookDeliveryRequest(
        pickup: loc,
        dropoff: loc,
        recipient: const DeliveryRecipient(name: 'Ada', phone: '08012345678'),
        package: const DeliveryPackage(description: 'Box', size: 'medium'),
        vehicleType: 'van',
      ).toJson();
      expect(body['vehicleType'], 'van');
      expect((body['package'] as Map)['size'], 'medium');
    });

    test('reads every estimate, or the single one an older server sends', () {
      Map<String, dynamic> raw(String type) => {
        'vehicleType': type,
        'fare': {'totalFare': 1000},
        'pricedByRule': true,
      };
      final many = DeliveryEstimateResponse.fromJson({
        'estimates': [raw('motorcycle'), raw('van')],
      });
      final one = DeliveryEstimateResponse.fromJson({
        'estimate': raw('motorcycle'),
      });
      expect(types(many.estimates), ['motorcycle', 'van']);
      expect(types(one.estimates), ['motorcycle']);
      expect(many.estimates.last.pricedByRule, isTrue);
    });
  });

  test('package sizes read as plain words for drivers (AC-21)', () {
    expect(packageSizeLabel('large'), 'Large');
    expect(packageSizeLabel('xl'), 'Extra large');
  });
}
