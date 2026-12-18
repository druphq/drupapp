import 'package:drup/features/passenger/model/ride_api_models.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _existing(String id, String time, int booked, int total) =>
    {
      'rideId': id,
      'scheduledTime': time,
      'bookedSeats': booked,
      'availableSeats': total - booked,
      'pickupAddress': 'A',
      'dropoffAddress': 'B',
    };

AvailableSlotsResponse _parse() => AvailableSlotsResponse.fromJson({
  'options': {
    'individual': {
      'rideType': 'individual',
      'price': 5000,
      'luggageAllowance': 20,
    },
    'shared2': {
      'rideType': 'shared_2',
      'price': 3000,
      'totalSeats': 2,
      'existingRides': [
        _existing('far', '2030-01-01T12:00:00.000Z', 1, 2),
      ],
    },
    'shared3': {
      'rideType': 'shared_3',
      'price': 2500,
      'totalSeats': 3,
      'existingRides': [
        _existing('far', '2030-01-01T12:25:00.000Z', 1, 3),
        _existing('near', '2030-01-01T12:05:00.000Z', 2, 3),
      ],
    },
  },
});

void main() {
  final requested = DateTime.parse('2030-01-01T12:00:00.000Z');

  test('seat count comes from booked seats, not number of rides', () {
    final slots = _parse().slots;
    final shared3 = slots.firstWhere((s) => s.rideType == 'shared_3');
    expect(shared3.existingRides.length, 2);
    expect(shared3.filledSeats(requested), 2); // the nearest ride has 2 taken
    final shared2 = slots.firstWhere((s) => s.rideType == 'shared_2');
    expect(shared2.filledSeats(requested), 1);
  });

  test('joins the ride closest in time; individual never joins', () {
    final slots = _parse().slots;
    expect(
      slots.firstWhere((s) => s.rideType == 'shared_3')
          .joinTarget(requested)
          ?.rideId,
      'near',
    );
    final individual = slots.firstWhere((s) => s.rideType == 'individual');
    expect(individual.joinTarget(requested), isNull);
    expect(individual.filledSeats(requested), 0);
  });

  test('no joinable ride means a new ride with no taken seats', () {
    final slot = RideSlot.fromJson({
      'slotId': 's',
      'rideType': 'shared_2',
      'totalSeats': 2,
      'existingRides': <dynamic>[],
    });
    expect(slot.joinTarget(requested), isNull);
    expect(slot.filledSeats(requested), 0);
  });

  test('booking body includes joinRideId only when joining', () {
    final loc = RideLocation(
      name: 'n',
      address: 'a',
      coordinates: const RideCoordinates(latitude: 1, longitude: 2),
    );
    final join = BookRideRequest(
      pickup: loc,
      dropoff: loc,
      rideType: 'shared_3',
      joinRideId: 'near',
      scheduledTime: requested,
    ).toJson();
    expect(join['joinRideId'], 'near');
    final fresh = BookRideRequest(
      pickup: loc,
      dropoff: loc,
      rideType: 'shared_3',
      scheduledTime: requested,
    ).toJson();
    expect(fresh.containsKey('joinRideId'), isFalse);
    expect(fresh['rideType'], 'shared_3');
    expect(fresh['vehicleType'], 'sedan');
  });
}
