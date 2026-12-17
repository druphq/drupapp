import 'package:drup/features/passenger/model/delivery_api_models.dart';
import 'package:drup/features/passenger/model/ride_api_models.dart';
import 'package:flutter_test/flutter_test.dart';

/// The API returns scheduled times in UTC ("...Z"). Screens format them
/// straight away, so the models must hand back local time. If they don't,
/// a ride picked for 9:12 PM in Lagos (UTC+1) shows as 8:12 PM.
void main() {
  // 22 Dec 2026, 9:12 PM in Lagos.
  const scheduled = '2026-12-22T20:12:00.000Z';
  const windowStart = '2026-12-22T20:02:00.000Z';
  final instant = DateTime.utc(2026, 12, 22, 20, 12);

  Map<String, dynamic> location() => {
    'address': 'Murtala Muhammed Airport',
    'coordinates': [3.3211, 6.5774],
  };

  test('BookedRide reads scheduled time and pickup window as local time', () {
    final ride = BookedRide.fromJson({
      'id': 'r1',
      'pickup': location(),
      'dropoff': location(),
      'isScheduled': true,
      'scheduledTime': scheduled,
      'pickupWindow': {'start': windowStart, 'end': scheduled},
      'fare': <String, dynamic>{},
    });

    expect(ride.scheduledTime!.isUtc, isFalse);
    expect(ride.scheduledTime!.isAtSameMomentAs(instant), isTrue);
    expect(ride.pickupWindow!.start.isUtc, isFalse);
    expect(ride.pickupWindow!.end.isUtc, isFalse);
    expect(ride.pickupWindow!.end.isAtSameMomentAs(instant), isTrue);
  });

  test('BookedDelivery reads scheduled time as local time', () {
    final delivery = BookedDelivery.fromJson({
      'id': 'd1',
      'pickup': location(),
      'dropoff': location(),
      'recipient': <String, dynamic>{},
      'package': <String, dynamic>{},
      'fare': <String, dynamic>{},
      'isScheduled': true,
      'scheduledTime': scheduled,
    });

    expect(delivery.scheduledTime!.isUtc, isFalse);
    expect(delivery.scheduledTime!.isAtSameMomentAs(instant), isTrue);
  });
}
