import 'package:drup/features/passenger/model/ride_api_models.dart';
import 'package:drup/utils/fare_rows.dart';
import 'package:flutter_test/flutter_test.dart';

/// Fare breakdowns always add up to the total they sit above (spec 0007).
void main() {
  double sum(List<FareRow> rows) =>
      rows.fold<double>(0, (t, r) => t + r.amount);

  test('a sender trip with a stop fee adds up, rounding on its own line', () {
    // Seen on a phone: ₦800 + ₦816 + ₦242 + ₦300 stop fee under a ₦2,200 total.
    final rows = fareBreakdownRows(
      baseFare: 800,
      distanceFare: 816,
      timeFare: 0,
      serviceFee: 242,
      stopFees: 300,
      stopFeeEach: 300,
      totalFare: 2200,
    );
    expect(
      rows.singleWhere((r) => r.label == 'Rounding and minimum fare').amount,
      42,
    );
    expect(rows.last.label, 'Stop fee (1 extra stop)');
    expect(sum(rows), 2200);
  });

  test('a discount stays negative and the rows still add up', () {
    final rows = fareBreakdownRows(
      baseFare: 1000,
      distanceFare: 500,
      timeFare: 100,
      serviceFee: 160,
      discount: 200,
      totalFare: 1600,
    );
    expect(rows.singleWhere((r) => r.label == 'Discount').amount, -200);
    expect(sum(rows), 1600);
  });

  test('a total below its parts gets an adjustment, not a hidden gap', () {
    final rows = fareBreakdownRows(
      baseFare: 5000,
      distanceFare: 3000,
      timeFare: 0,
      serviceFee: 800,
      totalFare: 8000,
    );
    expect(rows.last, (label: 'Adjustment', amount: -800.0));
    expect(sum(rows), 8000);
  });

  test('a ride lists its booking fee and adds up, rounding on its own line', () {
    final fare = FareDetails.fromJson({
      'baseFare': 500,
      'distanceFare': 1230,
      'timeFare': 88,
      'bookingFee': 200,
      'surgePricing': 0,
      'serviceFee': 202,
      'totalFare': 2250,
    });
    final rows = fare.rows;
    expect(rows.singleWhere((r) => r.label == 'Booking fee').amount, 200);
    expect(
      rows.singleWhere((r) => r.label == 'Rounding and minimum fare').amount,
      30,
    );
    expect(sum(rows), 2250);
  });

  test('a shared ride keeps its discount and still adds up', () {
    final fare = FareDetails.fromJson({
      'baseFare': 500,
      'distanceFare': 700,
      'timeFare': 0,
      'discount': 300,
      'serviceFee': 90,
      'totalFare': 1000,
    });
    expect(fare.rows.singleWhere((r) => r.label == 'Discount').amount, -300);
    expect(sum(fare.rows), 1000);
  });
}
