import 'dart:convert';

import 'package:drup/core/notifications/push_notifications.dart';
import 'package:drup/features/drivers/provider/driver_notifier.dart';
import 'package:drup/features/passenger/model/ride_api_models.dart';
import 'package:drup/features/passenger/model/ride_history_filter.dart';
import 'package:drup/features/passenger/model/rider_trip_status.dart';
import 'package:drup/features/passenger/provider/ride_notifier.dart';
import 'package:drup/utils/phone_number.dart';
import 'package:drup/utils/photo_url.dart';
import 'package:flutter_test/flutter_test.dart';

BookedRide ride(
  String id, {
  String status = 'booked',
  String type = 'individual',
  String payment = 'pending',
  String created = '2026-12-17T10:00:00.000Z',
}) => BookedRide.fromJson(
  jsonDecode('''
{
  "_id": "$id", "rideNumber": "DRP-$id", "rideType": "$type", "vehicleType": "sedan",
  "pickup": {"address": "A", "coordinates": {"type": "Point", "coordinates": [3.3, 6.5]}},
  "dropoff": {"address": "B", "coordinates": {"type": "Point", "coordinates": [3.4, 6.4]}},
  "stops": [], "isScheduled": false,
  "fare": {"baseFare": 1000, "totalFare": 5000},
  "paymentStatus": "$payment", "status": "$status", "sharedWith": [],
  "createdAt": "$created",
  "paymentDeadline": "2026-12-17T11:00:00.000Z"
}
''')
      as Map<String, dynamic>,
);

void main() {
  group('normalizeNigerianPhone', () {
    test('turns what people type into +234', () {
      expect(normalizeNigerianPhone('0803 123 4567'), '+2348031234567');
      expect(normalizeNigerianPhone('(0803) 123-4567'), '+2348031234567');
      expect(normalizeNigerianPhone('+234 803 123 4567'), '+2348031234567');
      expect(normalizeNigerianPhone('2348031234567'), '+2348031234567');
      expect(normalizeNigerianPhone('+2340803 123 4567'), '+2348031234567');
      expect(normalizeNigerianPhone('8031234567'), '+2348031234567');
    });
    test('rejects what is not a Nigerian number', () {
      expect(normalizeNigerianPhone(''), isNull);
      expect(normalizeNigerianPhone('0803 123'), isNull);
      expect(normalizeNigerianPhone('+44 7911 123456'), isNull);
    });
  });

  group('times show in the phone time zone', () {
    test('createdAt and paymentDeadline are local, not UTC', () {
      final r = ride('1');
      expect(r.createdAt.isUtc, isFalse);
      expect(r.paymentDeadline!.isUtc, isFalse);
      expect(r.createdAt, DateTime.utc(2026, 12, 17, 10).toLocal());
    });
  });

  group('rider trip status words', () {
    test('matches the loaded ride', () {
      expect(riderTripStatus('matched').phase, RiderTripPhase.matched);
      expect(riderTripStatus('driver_arriving').title, 'Driver has arrived');
      expect(riderTripStatus('in_progress').title, 'Trip in progress');
      expect(riderTripStatus('completed').isFinished, isTrue);
      expect(riderTripStatus('cancelled').isFinished, isTrue);
      expect(riderTripStatus('expired').phase, RiderTripPhase.cancelled);
    });
    test('an unloaded ride is never "started"', () {
      final s = riderTripStatus(null);
      expect(s.phase, RiderTripPhase.finding);
      expect(s.isFinished, isFalse);
      expect(s.title.toLowerCase(), isNot(contains('started')));
    });
    test('no status text has an underscore', () {
      for (final s in [
        'matched', 'driver_arriving', 'in_progress', 'completed',
        'cancelled', 'expired', null, 'weird_value',
      ]) {
        final t = riderTripStatus(s);
        expect('${t.title}${t.subtitle}', isNot(contains('_')));
      }
    });
  });

  group('Make Payment only while awaiting payment', () {
    test('shown for booked or pending and unpaid', () {
      expect(isAwaitingPayment('booked', 'pending'), isTrue);
      expect(isAwaitingPayment('pending', 'pending'), isTrue);
    });
    test('hidden for cancelled, expired, paid', () {
      expect(isAwaitingPayment('cancelled', 'pending'), isFalse);
      expect(isAwaitingPayment('expired', 'pending'), isFalse);
      expect(isAwaitingPayment('booked', 'paid'), isFalse);
      expect(isAwaitingPayment('confirmed', 'paid'), isFalse);
    });
  });

  group('ride history', () {
    final history = [
      ride('a', status: 'booked'),
      ride('b', status: 'expired'),
      ride('c', status: 'completed'),
      ride('d', status: 'cancelled'),
      ride('e', status: 'booked', type: 'delivery'),
    ];
    List<String> ids(RideHistoryFilter f, {bool delivery = false}) =>
        filterRides(
          history: history,
          active: const [],
          filter: f,
          delivery: delivery,
        ).map((r) => r.id).toList();

    test('expired rides are not upcoming', () {
      expect(ids(RideHistoryFilter.upcoming), ['a']);
      expect(ids(RideHistoryFilter.cancelled), ['b', 'd']);
      expect(ids(RideHistoryFilter.completed), ['c']);
      expect(ids(RideHistoryFilter.upcoming, delivery: true), ['e']);
    });

    test('the active ride comes first and is not repeated', () {
      final active = [history[0]];
      final out = filterRides(
        history: history,
        active: active,
        filter: RideHistoryFilter.upcoming,
        delivery: false,
      );
      expect(out.map((r) => r.id), ['a']);
    });

    test('later pages are added once, in order', () {
      final first = [ride('1'), ride('2')];
      final merged = mergeRidePage(first, [ride('2'), ride('3')]);
      expect(merged.map((r) => r.id), ['1', '2', '3']);
      expect(mergeRidePage(const [], first).length, 2);
    });
  });

  group('declined rides', () {
    test('are filtered out of the next poll', () {
      final rides = [
        {'_id': 'r1'},
        {'id': 'r2'},
        {'_id': 'r3'},
      ];
      final left = withoutDeclinedRides(rides, {'r1', 'r2'});
      expect(left.map((r) => r['_id']), ['r3']);
    });
  });

  group('photoUrlOf', () {
    test('reads an object or a string', () {
      expect(photoUrlOf({'url': 'https://x.test/a.jpg', 'publicId': 'p'}),
          'https://x.test/a.jpg');
      expect(photoUrlOf('https://x.test/a.jpg'), 'https://x.test/a.jpg');
      expect(photoUrlOf(null), '');
      expect(photoUrlOf({}), '');
      expect(photoUrlOf('{url: x}'), '');
    });
  });

  group('a push tapped while the app starts', () {
    setUp(PendingPush.reset);

    test('waits, then opens once when signed in', () {
      final opened = <String>[];
      PendingPush.handle('/ride-status', opened.add);
      expect(opened, isEmpty);
      PendingPush.settle(signedIn: true, open: opened.add);
      expect(opened, ['/ride-status']);
      PendingPush.settle(signedIn: true, open: opened.add);
      expect(opened, ['/ride-status']);
    });

    test('is dropped when signed out', () {
      final opened = <String>[];
      PendingPush.handle('/ride-status', opened.add);
      PendingPush.settle(signedIn: false, open: opened.add);
      expect(opened, isEmpty);
    });

    test('opens straight away once the app has started', () {
      final opened = <String>[];
      PendingPush.settle(signedIn: true, open: opened.add);
      PendingPush.handle('/history', opened.add);
      expect(opened, ['/history']);
    });
  });

  group('ride state', () {
    test('changing a place clears the old fares and route', () {
      final s = RideState(estimatedFare: 900, estimatedDistance: 4);
      final c = s.copyWith(clearEstimates: true);
      expect(c.estimatedFare, isNull);
      expect(c.estimatedDistance, isNull);
      expect(c.fareEstimates, isEmpty);
      expect(c.routePoints, isEmpty);
    });
  });
}
