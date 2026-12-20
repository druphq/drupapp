import 'package:drup/features/passenger/model/ride_api_models.dart';
import 'package:drup/features/passenger/provider/ride_notifier.dart';
import 'package:drup/features/passenger/ui/widgets/vehicle_type_chips.dart';
import 'package:drup/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Spec 0002: the rider picks the vehicle, and everything after is for it.
void main() {
  VehicleEstimate estimate(String type, {required bool ruled}) =>
      VehicleEstimate.fromJson({
        'vehicleType': type,
        'rideType': 'individual',
        'fare': {'totalFare': 1000},
        'pricedByRule': ruled,
      });

  final loc = RideLocation(
    name: 'n',
    address: 'a',
    coordinates: const RideCoordinates(latitude: 1, longitude: 2),
  );

  group('vehicles offered (AC-1)', () {
    test('Sedan always, others only when an admin rule prices them', () {
      final state = RideState(
        fareEstimates: [
          estimate('sedan', ruled: false),
          estimate('suv', ruled: true),
          estimate('van', ruled: false),
          estimate('luxury', ruled: true),
          estimate('motorcycle', ruled: true),
        ],
      );
      expect(state.offeredVehicleTypes, ['sedan', 'suv', 'luxury']);
      expect(state.selectedVehicleType, 'sedan');
    });

    test('Sedan alone before any estimate comes back', () {
      expect(RideState().offeredVehicleTypes, ['sedan']);
    });

    test('a new route starts again on Sedan', () {
      final picked = RideState().copyWith(selectedVehicleType: 'van');
      expect(picked.selectedVehicleType, 'van');
      expect(picked.copyWith(clearEstimates: true).selectedVehicleType, 'sedan');
    });
  });

  group('requests carry the chosen vehicle (AC-2, AC-3)', () {
    test('ride options are asked for that vehicle', () {
      final body = AvailableSlotsRequest(
        pickup: loc,
        dropoff: loc,
        scheduledTime: DateTime.utc(2027, 1, 1, 10),
        vehicleType: 'van',
      ).toJson();
      expect(body['vehicleType'], 'van');
    });

    test('booking sends the chosen vehicle, not a fixed sedan', () {
      final body = BookRideRequest(
        pickup: loc,
        dropoff: loc,
        rideType: 'individual',
        vehicleType: 'luxury',
      ).toJson();
      expect(body['vehicleType'], 'luxury');
    });
  });

  testWidgets('chips show the offered vehicles and report a new pick', (
    tester,
  ) async {
    String? picked;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: VehicleTypeChips(
            types: const ['sedan', 'suv'],
            selected: 'sedan',
            onSelected: (t) => picked = t,
          ),
        ),
      ),
    );

    expect(find.text('Sedan'), findsOneWidget);
    expect(find.text('SUV'), findsOneWidget);
    expect(find.text('Van'), findsNothing);

    await tester.tap(find.text('SUV'));
    expect(picked, 'suv');
  });
}
