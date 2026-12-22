import 'package:drup/utils/fare_rows.dart';

export 'package:drup/utils/fare_rows.dart' show FareRow;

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

/// The fare breakdown a driver sees before accepting: every part, stop fees
/// and what the rate rule adds after the parts, so the rows add up to the
/// total (see [fareBreakdownRows]).
List<FareRow> requestFareRows(Map<String, dynamic> fare) {
  double n(Object? v) => v is num ? v.toDouble() : 0;
  return fareBreakdownRows(
    baseFare: n(fare['baseFare'] ?? fare['base_fare']),
    distanceFare: n(fare['distanceFare'] ?? fare['distance_fare']),
    timeFare: n(fare['timeFare'] ?? fare['time_fare']),
    bookingFee: n(fare['bookingFee']),
    airportSurcharge: n(fare['airportSurcharge']),
    nightSurcharge: n(fare['nightSurcharge']),
    surgePricing: n(fare['surgePricing'] ?? fare['surge_pricing']),
    packageSurcharge: n(fare['packageSurcharge']),
    serviceFee: n(fare['serviceFee'] ?? fare['service_fee']),
    tax: n(fare['tax']),
    discount: n(fare['discount']),
    waitingFare: n(fare['waitingFare'] ?? fare['waiting_fare']),
    tip: n(fare['tip']),
    stopFees: n(fare['stopFees']),
    stopFeeEach: n(fare['stopFeeEach']),
    totalFare: n(fare['totalFare'] ?? fare['total_fare']),
  );
}
