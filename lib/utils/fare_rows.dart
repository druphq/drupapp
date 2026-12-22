/// One line of a fare breakdown.
typedef FareRow = ({String label, double amount});

/// The lines of a fare breakdown, in the order a person reads them, made so
/// they always add up to [totalFare].
///
/// The rate rule rounds its total up to the next ₦50 and applies a minimum
/// fare after adding the parts, so the parts alone fall short. That
/// difference gets its own line instead of a total that doesn't match. Stop
/// fees (spec 0007) go on after the rule's total, so they come last.
List<FareRow> fareBreakdownRows({
  required double baseFare,
  required double distanceFare,
  required double timeFare,
  required double serviceFee,
  required double totalFare,
  double bookingFee = 0,
  double airportSurcharge = 0,
  double nightSurcharge = 0,
  double surgePricing = 0,
  double packageSurcharge = 0,
  double tax = 0,
  double discount = 0,
  double waitingFare = 0,
  double tip = 0,
  double stopFees = 0,
  double stopFeeEach = 0,
}) {
  final rows = <FareRow>[
    (label: 'Base fare', amount: baseFare),
    (label: 'Distance fare', amount: distanceFare),
    (label: 'Time fare', amount: timeFare),
    if (bookingFee > 0) (label: 'Booking fee', amount: bookingFee),
    if (airportSurcharge > 0) (label: 'Airport fee', amount: airportSurcharge),
    if (nightSurcharge > 0) (label: 'Night fee', amount: nightSurcharge),
    if (waitingFare > 0) (label: 'Waiting fare', amount: waitingFare),
    if (surgePricing > 0) (label: 'Surge pricing', amount: surgePricing),
    if (packageSurcharge > 0) (label: 'Package size', amount: packageSurcharge),
    (label: 'Service fee', amount: serviceFee),
    if (tax > 0) (label: 'Tax', amount: tax),
    if (tip > 0) (label: 'Tip', amount: tip),
    if (discount > 0) (label: 'Discount', amount: -discount),
  ];
  final parts = rows.fold<double>(0, (sum, r) => sum + r.amount);
  final gap = (totalFare - stopFees - parts).roundToDouble();
  if (gap != 0) {
    rows.add((
      label: gap > 0 ? 'Rounding and minimum fare' : 'Adjustment',
      amount: gap,
    ));
  }
  if (stopFees > 0) {
    final extra = stopFeeEach > 0 ? (stopFees / stopFeeEach).round() : 0;
    rows.add((
      label: extra == 1
          ? 'Stop fee (1 extra stop)'
          : extra > 1
          ? 'Stop fees ($extra extra stops)'
          : 'Stop fees',
      amount: stopFees,
    ));
  }
  return rows;
}
