import 'package:google_maps_flutter/google_maps_flutter.dart';

import '../../../core/utils/car_motion.dart';
import '../../../utils/api_time.dart';

/// What kind of stop the driver's route leads to (spec 0006, AC-4). A
/// multi stop delivery's return stop has its own kind (spec 0007, AC-13).
enum DriverStopKind { pickup, package, dropoff, returning }

/// The one stop the driver's route leads to right now.
class DriverStop {
  const DriverStop({
    required this.point,
    required this.kind,
    required this.legKey,
    this.placeName,
    this.passengerId,
    this.stopNumber,
    this.stopCount,
  });

  final LatLng point;
  final DriverStopKind kind;

  /// Ride id + stop kind + passenger id (or `-`). A new key is a new leg, and a
  /// new leg always fetches a fresh route (AC-5).
  final String legKey;

  /// Shown after the time and distance on a shared trip (AC-4).
  final String? placeName;
  final String? passengerId;

  /// Multi stop deliveries (spec 0007, AC-13): "Stop [stopNumber] of
  /// [stopCount]", counting return stops.
  final int? stopNumber;
  final int? stopCount;

  bool get isMultiStop => stopCount != null;

  bool get isPickupSide =>
      kind != DriverStopKind.dropoff && kind != DriverStopKind.returning;
}

/// Pure rules for which job shows a route and which stop it leads to
/// (spec 0006, AC-1 to AC-3). No Flutter, no I/O, so it is unit tested.
class DriverRoutePlanner {
  DriverRoutePlanner._();

  /// The route shows from this long before the pickup time (AC-1). Mirrors the
  /// server's `EARLIEST_ARRIVAL_MINUTES` (spec 0004).
  static const window = Duration(minutes: 30);

  static const _beforePickup = {
    'matched',
    'confirmed',
    'accepted',
    'driver_arriving',
    'arrived',
  };
  static const _onTrip = {'in_progress', 'picked_up'};

  static String rideId(Map<String, dynamic> ride) =>
      (ride['_id'] ?? ride['id'] ?? '').toString();

  static String _status(Map<String, dynamic> ride) =>
      (ride['status'] ?? '').toString();

  static bool _isDelivery(Map<String, dynamic> ride) =>
      (ride['rideType'] ?? ride['ride_type']) == 'delivery';

  /// Whether [ride] is inside its route window at [now] (AC-1).
  static bool inWindow(Map<String, dynamic> ride, DateTime now) {
    if (_onTrip.contains(_status(ride))) return true;
    final raw = ride['scheduledTime'];
    if (raw == null) return true;
    final at = parseApiTime(raw.toString());
    if (at == null) return true;
    return !now.isBefore(at.subtract(window));
  }

  /// The accepted job to make active on its own: none while a job is active,
  /// else the one with the earliest `scheduledTime` whose window is open
  /// (AC-1). Jobs with no time count as due now.
  static Map<String, dynamic>? jobToPromote({
    required Map<String, dynamic>? activeRide,
    required List<Map<String, dynamic>> acceptedRides,
    required DateTime now,
  }) {
    if (activeRide != null) return null;
    final open = acceptedRides.where((r) => inWindow(r, now)).toList()
      ..sort((a, b) => _timeOf(a).compareTo(_timeOf(b)));
    return open.isEmpty ? null : open.first;
  }

  static DateTime _timeOf(Map<String, dynamic> ride) {
    final raw = ride['scheduledTime'];
    return (raw == null ? null : parseApiTime(raw.toString())) ??
        DateTime.fromMillisecondsSinceEpoch(0);
  }

  /// The stop [ride]'s route leads to, or null when no route should show
  /// (outside the window, finished, or no coordinates).
  ///
  /// [driver] picks the nearest passenger on a shared trip. [previous] is the
  /// stop of the leg in progress: a nearest choice is kept until that
  /// passenger is no longer a candidate, so it isn't recomputed mid leg (AC-3).
  static DriverStop? stopFor(
    Map<String, dynamic> ride, {
    required DateTime now,
    LatLng? driver,
    DriverStop? previous,
  }) {
    if (!inWindow(ride, now)) return null;
    // A multi stop delivery leads to its current stop, whatever the Ride's
    // status: `in_progress` can still mean more pickups (spec 0007, AC-13).
    final deliveryStops = ride['deliveryStops'];
    if (deliveryStops is List && deliveryStops.isNotEmpty) {
      return _deliveryStop(ride, deliveryStops);
    }
    final passengers = ride['passengers'];
    if (passengers is List && passengers.isNotEmpty) {
      return _sharedStop(ride, passengers, driver, previous);
    }
    final status = _status(ride);
    final id = rideId(ride);
    if (_beforePickup.contains(status)) {
      final kind = _isDelivery(ride)
          ? DriverStopKind.package
          : DriverStopKind.pickup;
      return _stopAt(ride['pickup'], kind, '$id|${kind.name}|-');
    }
    if (_onTrip.contains(status)) {
      return _stopAt(
        ride['dropoff'],
        DriverStopKind.dropoff,
        '$id|${DriverStopKind.dropoff.name}|-',
      );
    }
    return null;
  }

  static DriverStop? _sharedStop(
    Map<String, dynamic> ride,
    List passengers,
    LatLng? driver,
    DriverStop? previous,
  ) {
    final list = passengers.whereType<Map>().map(
      (p) => Map<String, dynamic>.from(p),
    );
    String pid(Map<String, dynamic> p) =>
        (p['_id'] ?? p['id'] ?? '').toString();
    String st(Map<String, dynamic> p) => (p['status'] ?? '').toString();
    final id = rideId(ride);

    DriverStop? build(Map<String, dynamic> p, DriverStopKind kind) {
      final loc = kind == DriverStopKind.pickup ? p['pickup'] : p['dropoff'];
      return _stopAt(
        loc,
        kind,
        '$id|${kind.name}|${pid(p)}',
        passengerId: pid(p),
      );
    }

    // A passenger the driver is waiting for stays the stop until picked up.
    final arrived = list.where((p) => st(p) == 'arrived');
    if (arrived.isNotEmpty) return build(arrived.first, DriverStopKind.pickup);

    DriverStop? nearest(
      Iterable<Map<String, dynamic>> group,
      DriverStopKind kind,
    ) {
      final stops = group
          .map((p) => build(p, kind))
          .whereType<DriverStop>()
          .toList();
      if (stops.isEmpty) return null;
      // Keep the leg's passenger while they are still a candidate.
      if (previous != null && previous.kind == kind) {
        for (final s in stops) {
          if (s.passengerId == previous.passengerId) return s;
        }
      }
      if (driver == null) return stops.first;
      stops.sort(
        (a, b) => distanceMeters(
          driver,
          a.point,
        ).compareTo(distanceMeters(driver, b.point)),
      );
      return stops.first;
    }

    final waiting = list.where((p) => st(p) == 'waiting');
    if (waiting.isNotEmpty) return nearest(waiting, DriverStopKind.pickup);

    final aboard = list.where(
      (p) => st(p) == 'picked_up' || st(p) == 'arriving_dropoff',
    );
    if (aboard.isNotEmpty) return nearest(aboard, DriverStopKind.dropoff);
    return null;
  }

  /// The current stop of a multi stop delivery: the lowest `order` still
  /// `pending` or `arrived` (spec 0007, AC-10). Its id joins the leg key, so
  /// finishing a stop starts a new leg and a fresh route.
  static DriverStop? _deliveryStop(Map<String, dynamic> ride, List raw) {
    final stops =
        raw.whereType<Map>().map((s) => Map<String, dynamic>.from(s)).toList()
          ..sort(
            (a, b) => ((a['order'] as num?) ?? 0).compareTo(
              (b['order'] as num?) ?? 0,
            ),
          );
    final index = stops.indexWhere(
      (s) => s['status'] == 'pending' || s['status'] == 'arrived',
    );
    if (index < 0) return null;
    final stop = stops[index];
    final kind = switch (stop['kind']) {
      'pickup' => DriverStopKind.package,
      'return' => DriverStopKind.returning,
      _ => DriverStopKind.dropoff,
    };
    final location = stop['location'];
    if (location is! Map) return null;
    final point = coordsOf(Map<String, dynamic>.from(location));
    if (point == null) return null;
    final stopId = (stop['_id'] ?? stop['id'] ?? '').toString();
    return DriverStop(
      point: point,
      kind: kind,
      legKey: '${rideId(ride)}|${kind.name}|$stopId',
      placeName: (location['name'] ?? location['address'])?.toString(),
      stopNumber: index + 1,
      stopCount: stops.length,
    );
  }

  static DriverStop? _stopAt(
    Object? location,
    DriverStopKind kind,
    String legKey, {
    String? passengerId,
  }) {
    if (location is! Map) return null;
    final point = coordsOf(Map<String, dynamic>.from(location));
    if (point == null) return null;
    final name = location['name'] ?? location['address'];
    return DriverStop(
      point: point,
      kind: kind,
      legKey: legKey,
      placeName: name?.toString(),
      passengerId: passengerId,
    );
  }

  /// A place map's point. Reads `{coordinates: {coordinates: [lng, lat]}}`
  /// (API), `{coordinates: [lng, lat]}` (socket) and
  /// `{coordinates: {latitude, longitude}}`.
  static LatLng? coordsOf(Map<String, dynamic> location) {
    final field = location['coordinates'];
    List? list;
    if (field is Map) {
      final inner = field['coordinates'];
      if (inner is List) list = inner;
      final lat = field['latitude'];
      final lng = field['longitude'];
      if (lat is num && lng is num) {
        return LatLng(lat.toDouble(), lng.toDouble());
      }
    } else if (field is List) {
      list = field;
    }
    if (list != null && list.length >= 2 && list[0] is num && list[1] is num) {
      return LatLng((list[1] as num).toDouble(), (list[0] as num).toDouble());
    }
    return null;
  }
}
