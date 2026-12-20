import 'package:google_maps_flutter/google_maps_flutter.dart';

import '../../../network/socket_models.dart';
import 'ride_kind.dart';

/// One person icon on the driver's map.
class RiderPin {
  const RiderPin({required this.id, required this.position, this.label});
  final String id;
  final LatLng position;

  /// The passenger's first name, shown on a shared trip.
  final String? label;
}

/// What the driver's map shows for the rider(s) on the way to pickup.
class RiderPinsView {
  const RiderPinsView(this.pins, {required this.showingPickupPoint});
  static const none = RiderPinsView([], showingPickupPoint: false);

  final List<RiderPin> pins;

  /// No live spot to show, so the pin is the booked pickup point and the map
  /// says "Showing pickup point" (spec 0004, AC-5).
  final bool showingPickupPoint;
}

/// Keeps the riders' live spots for the driver heading to pickup
/// (spec 0004, AC-4, AC-5, AC-7). Spots older than 60 seconds are not shown;
/// with none left, the booked pickup point stands in.
class RiderPins {
  RiderPins({DateTime Function()? clock}) : _clock = clock ?? DateTime.now;

  static const freshFor = Duration(seconds: 60);
  static const waitingStatuses = {'matched', 'driver_arriving'};

  final DateTime Function() _clock;
  final _spots = <String, ({RiderLocation location, DateTime at})>{};

  void add(RiderLocation location) {
    _spots[location.userId] = (location: location, at: _clock());
  }

  void clear() => _spots.clear();

  /// The pins for [ride] (the driver's active ride, as the API sends it), with
  /// [pickup] its booked pickup point.
  RiderPinsView viewFor(Map<String, dynamic>? ride, LatLng? pickup) {
    if (ride == null) return RiderPinsView.none;
    final status = ride['status']?.toString();
    if (!waitingStatuses.contains(status)) return RiderPinsView.none;

    final rideIds = _rideIdsOf(ride);
    final cutoff = _clock().subtract(freshFor);
    final shared = isSharedRideType(ride['rideType'] ?? ride['ride_type']);
    final pins = [
      for (final MapEntry(key: userId, value: spot) in _spots.entries)
        if (spot.at.isAfter(cutoff) &&
            (spot.location.rideId == null ||
                rideIds.contains(spot.location.rideId)))
          RiderPin(
            id: 'rider_$userId',
            position: LatLng(spot.location.latitude, spot.location.longitude),
            label: shared ? spot.location.firstName : null,
          ),
    ];
    if (pins.isNotEmpty) {
      return RiderPinsView(pins, showingPickupPoint: false);
    }
    if (pickup == null) return RiderPinsView.none;
    return RiderPinsView([
      RiderPin(id: 'rider_pickup', position: pickup),
    ], showingPickupPoint: true);
  }

  /// The trip's own id plus, on a shared trip, each joining passenger's ride:
  /// a joiner sends their spot from their own ride.
  static Set<String> _rideIdsOf(Map<String, dynamic> ride) {
    String? idOf(Object? v) =>
        v is Map ? (v['_id'] ?? v['id'])?.toString() : v?.toString();
    final shared = ride['sharedWith'];
    final passengers = ride['passengers'];
    return {
      ?idOf(ride),
      if (shared is List)
        for (final id in shared) ?idOf(id),
      if (passengers is List)
        for (final p in passengers)
          if (p is Map) ?idOf(p['ride']),
    };
  }
}
