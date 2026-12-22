import 'package:drup/features/passenger/model/delivery_api_models.dart';
import 'package:drup/features/passenger/model/delivery_stop.dart';
import 'package:drup/features/passenger/ui/widgets/sender_stops_card.dart';
import 'package:flutter_test/flutter_test.dart';

/// Spec 0007, AC-22: what the sender reads for each stop, and when the
/// "We're checking on your delivery." notice shows.
void main() {
  Map<String, dynamic> stop(
    String kind,
    String status, {
    Map<String, dynamic> extra = const {},
  }) => {
    '_id': '$kind-$status',
    'kind': kind,
    'order': 1,
    'status': status,
    'location': {
      'address': 'Somewhere',
      'coordinates': {
        'type': 'Point',
        'coordinates': [3.3, 6.5],
      },
    },
    ...extra,
  };

  DeliveryStop one(
    String kind,
    String status, [
    Map<String, dynamic> extra = const {},
  ]) => DeliveryStop.tryParse(stop(kind, status, extra: extra))!;

  String label(DeliveryStop s, {bool current = false, bool moving = true}) =>
      senderStopStatus(s, isCurrent: current, driverOnTheWay: moving);

  test('each status reads in plain words', () {
    expect(label(one('dropoff', 'pending')), 'Waiting');
    expect(
      label(one('dropoff', 'pending'), current: true),
      'Driver on the way',
    );
    expect(
      label(one('dropoff', 'pending'), current: true, moving: false),
      'Waiting',
    );
    expect(label(one('dropoff', 'arrived')), 'Driver is there');
    expect(label(one('pickup', 'done')), 'Collected');
    expect(
      label(
        one('dropoff', 'done', {
          'proof': {'receivedBy': 'Ada'},
        }),
      ),
      'Delivered to Ada',
    );
    expect(
      label(one('dropoff', 'failed', {'failReason': 'no_answer'})),
      "Couldn't deliver: nobody answered",
    );
    expect(
      label(one('pickup', 'failed', {'failReason': 'closed'})),
      "Couldn't collect: the place was closed",
    );
    expect(label(one('return', 'pending')), 'Going back to the pickup');
    expect(label(one('return', 'done')), 'Returned');
  });

  test('a cancelled delivery shows its open stops as cancelled', () {
    expect(
      senderStopStatus(
        one('dropoff', 'pending'),
        isCurrent: true,
        driverOnTheWay: true,
        cancelled: true,
      ),
      'Cancelled',
    );
    expect(
      senderStopStatus(
        one('pickup', 'done'),
        isCurrent: false,
        driverOnTheWay: false,
        cancelled: true,
      ),
      'Collected',
    );
  });

  test('a return stop waiting on support says so', () {
    final s = one('return', 'arrived', {
      'helpRequestedAt': '2026-12-21T10:00:00.000Z',
    });
    expect(s.hasOpenHelpRequest, isTrue);
    expect(label(s), 'Support is helping the driver');
  });

  BookedDelivery delivery(Map<String, dynamic> extra) =>
      BookedDelivery.fromJson({
        '_id': 'r1',
        'pickup': {
          'address': 'A',
          'coordinates': {
            'type': 'Point',
            'coordinates': [3.3, 6.5],
          },
        },
        'dropoff': {
          'address': 'B',
          'coordinates': {
            'type': 'Point',
            'coordinates': [3.4, 6.6],
          },
        },
        'recipient': {'name': 'R', 'phone': '1'},
        'package': {'description': 'Box'},
        'fare': {'totalFare': 3000, 'refunds': 300, 'returnCharged': 850},
        ...extra,
      });

  test('the notice shows while the trip stalled or help is open', () {
    expect(
      delivery({
        'deliveryStops': [stop('pickup', 'done')],
      }).isBeingChecked,
      isFalse,
    );
    expect(
      delivery({
        'stalledAt': '2026-12-21T10:00:00.000Z',
        'deliveryStops': [stop('pickup', 'done')],
      }).isBeingChecked,
      isTrue,
    );
    expect(
      delivery({
        'deliveryStops': [
          stop(
            'return',
            'arrived',
            extra: {'helpRequestedAt': '2026-12-21T10:00:00.000Z'},
          ),
        ],
      }).isBeingChecked,
      isTrue,
    );
    expect(
      delivery({
        'deliveryStops': [
          stop(
            'return',
            'done',
            extra: {
              'helpRequestedAt': '2026-12-21T10:00:00.000Z',
              'helpClosedAt': '2026-12-21T10:30:00.000Z',
            },
          ),
        ],
      }).isBeingChecked,
      isFalse,
    );
  });

  test('a handed back return stop shows no notice, even with help never closed', () {
    final handedBack = delivery({
      'deliveryStops': [
        stop(
          'return',
          'done',
          extra: {'helpRequestedAt': '2026-12-21T10:00:00.000Z'},
        ),
      ],
    });
    expect(handedBack.deliveryStops.single.hasOpenHelpRequest, isFalse);
    expect(handedBack.isBeingChecked, isFalse);
  });

  test('the final charges are read', () {
    final d = delivery({});
    expect(d.fare.refunds, 300);
    expect(d.fare.returnCharged, 850);
  });
}
