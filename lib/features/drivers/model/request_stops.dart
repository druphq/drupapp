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
