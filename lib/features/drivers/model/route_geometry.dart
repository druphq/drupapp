import 'dart:math' as math;

import 'package:google_maps_flutter/google_maps_flutter.dart';

import '../../../core/utils/car_motion.dart';

/// Line maths for the driver's route (spec 0006, AC-4, AC-5). Segments are
/// short, so each one is treated as flat (metres around its start point).
class RouteGeometry {
  RouteGeometry._();

  /// Total length of [points] in metres.
  static double length(List<LatLng> points) {
    var total = 0.0;
    for (var i = 1; i < points.length; i++) {
      total += distanceMeters(points[i - 1], points[i]);
    }
    return total;
  }

  /// Distance in metres from [p] to the nearest segment of [points].
  static double distanceToLine(LatLng p, List<LatLng> points) =>
      _nearest(p, points)?.distance ?? double.infinity;

  /// Metres of [points] still ahead of [p]: [p] projected onto the nearest
  /// segment, then the rest of the line from there (AC-4).
  static double lengthAhead(LatLng p, List<LatLng> points) {
    if (points.length < 2) return 0;
    final hit = _nearest(p, points)!;
    var ahead =
        (1 - hit.t) * distanceMeters(points[hit.index], points[hit.index + 1]);
    for (var i = hit.index + 2; i < points.length; i++) {
      ahead += distanceMeters(points[i - 1], points[i]);
    }
    return ahead;
  }

  /// Compass bearing of the first segment longer than a few metres, or null.
  static double? firstBearing(List<LatLng> points) {
    for (var i = 1; i < points.length; i++) {
      if (distanceMeters(points[0], points[i]) > 3) {
        return bearingDegrees(points[0], points[i]);
      }
    }
    return null;
  }

  /// GPS heading is trusted from this speed (m/s) up (AC-6).
  static const headingSpeed = 2.0;

  /// The follow camera's bearing (AC-6): the GPS [heading] once the driver
  /// moves at [headingSpeed] or faster; slower than that the [previous]
  /// bearing holds, so a stopped car doesn't spin; with none yet, the
  /// direction of the [route]'s first segment.
  static double? followBearing({
    required double? previous,
    required double? heading,
    required double? speed,
    required List<LatLng> route,
  }) {
    if (heading != null && (speed ?? 0) >= headingSpeed) return heading;
    return previous ?? firstBearing(route);
  }

  static _Hit? _nearest(LatLng p, List<LatLng> points) {
    if (points.isEmpty) return null;
    if (points.length == 1) return _Hit(0, 0, distanceMeters(p, points[0]));
    _Hit? best;
    for (var i = 0; i < points.length - 1; i++) {
      final hit = _toSegment(p, points[i], points[i + 1], i);
      if (best == null || hit.distance < best.distance) best = hit;
    }
    return best;
  }

  static _Hit _toSegment(LatLng p, LatLng a, LatLng b, int index) {
    // Metres east and north of a.
    const mPerDegLat = 111320.0;
    final mPerDegLng = mPerDegLat * math.cos(a.latitude * math.pi / 180);
    final bx = (b.longitude - a.longitude) * mPerDegLng;
    final by = (b.latitude - a.latitude) * mPerDegLat;
    final px = (p.longitude - a.longitude) * mPerDegLng;
    final py = (p.latitude - a.latitude) * mPerDegLat;
    final len2 = bx * bx + by * by;
    final t = len2 == 0 ? 0.0 : ((px * bx + py * by) / len2).clamp(0.0, 1.0);
    final dx = px - t * bx;
    final dy = py - t * by;
    return _Hit(index, t, math.sqrt(dx * dx + dy * dy));
  }
}

class _Hit {
  const _Hit(this.index, this.t, this.distance);
  final int index;
  final double t;
  final double distance;
}
