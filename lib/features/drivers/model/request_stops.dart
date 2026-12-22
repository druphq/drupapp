/// What a driver reads about a multi stop offer before accepting it
/// (spec 0007): "4 stops · 3 drops". Null for a single delivery or a ride.
///
/// The live offer carries `stopCount`; the nearby list carries the stops
/// themselves, with codes already removed by the server.
String? requestStopsLabel(Map<String, dynamic> ride) {
  var count = (ride['stopCount'] as num?)?.toInt();
  final stops = ride['deliveryStops'];
  if (count == null && stops is List) {
    count = stops.where((s) => s is Map && s['kind'] != 'return').length;
  }
  if (count == null || count < 3) return null;
  return switch (ride['deliveryShape']) {
    'many_pickups' => '$count stops · ${count - 1} pickups',
    'many_drops' => '$count stops · ${count - 1} drops',
    _ => '$count stops',
  };
}

/// Each parcel on a multi stop offer, in visit order (spec 0007): from the
/// live offer's `stopPackages` or the nearby list's stops. Empty for a single
/// delivery, which keeps its one Package card.
List<Map<String, dynamic>> requestStopPackages(Map<String, dynamic> ride) {
  if (requestStopsLabel(ride) == null) return const [];
  bool hasParcel(Map p) =>
      (p['size'] ?? '').toString().isNotEmpty ||
      (p['description'] ?? '').toString().isNotEmpty;
  final sent = ride['stopPackages'];
  if (sent is List) {
    return [
      for (final p in sent)
        if (p is Map && hasParcel(p)) Map<String, dynamic>.from(p),
    ];
  }
  final stops = ride['deliveryStops'];
  if (stops is! List) return const [];
  // A pickup on a many drops trip stores an empty package: skip it.
  return [
    for (final s in stops)
      if (s is Map &&
          s['kind'] != 'return' &&
          s['package'] is Map &&
          hasParcel(s['package'] as Map))
        {'kind': s['kind'], ...Map<String, dynamic>.from(s['package'] as Map)},
  ];
}

/// One line of a request's fare breakdown.
typedef FareRow = ({String label, double amount});

/// The fare breakdown a driver sees before accepting. Lists stop fees and the
/// package surcharge, and a last row for what the rate rule adds after the
/// parts (rounding up to ₦50, the minimum fare), so the rows add up to the
/// total.
List<FareRow> requestFareRows(Map<String, dynamic> fare) {
  double n(Object? v) => v is num ? v.toDouble() : 0;
  final stopFees = n(fare['stopFees']);
  final each = n(fare['stopFeeEach']);
  final extraStops = each > 0 ? (stopFees / each).round() : 0;
  final rows = <FareRow>[
    (label: 'Base fare', amount: n(fare['baseFare'] ?? fare['base_fare'])),
    (
      label: 'Distance fare',
      amount: n(fare['distanceFare'] ?? fare['distance_fare']),
    ),
    (label: 'Time fare', amount: n(fare['timeFare'] ?? fare['time_fare'])),
    if (n(fare['surgePricing'] ?? fare['surge_pricing']) > 0)
      (
        label: 'Surge pricing',
        amount: n(fare['surgePricing'] ?? fare['surge_pricing']),
      ),
    if (n(fare['packageSurcharge']) > 0)
      (label: 'Package size', amount: n(fare['packageSurcharge'])),
    (label: 'Service fee', amount: n(fare['serviceFee'] ?? fare['service_fee'])),
    if (n(fare['tax']) > 0) (label: 'Tax', amount: n(fare['tax'])),
    if (n(fare['discount']) > 0)
      (label: 'Discount', amount: -n(fare['discount'])),
  ];
  final total = n(fare['totalFare'] ?? fare['total_fare']);
  final beforeStops = total - stopFees;
  final parts = rows.fold<double>(0, (sum, r) => sum + r.amount);
  final gap = (beforeStops - parts).roundToDouble();
  if (gap != 0) {
    rows.add((
      label: gap > 0 ? 'Rounding and minimum fare' : 'Fare limit',
      amount: gap,
    ));
  }
  if (stopFees > 0) {
    rows.add((
      label: extraStops == 1
          ? 'Stop fee (1 extra stop)'
          : 'Stop fees ($extraStops extra stops)',
      amount: stopFees,
    ));
  }
  return rows;
}
