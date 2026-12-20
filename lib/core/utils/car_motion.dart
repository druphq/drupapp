import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/animation.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

/// Distance in metres between two points (haversine).
double distanceMeters(LatLng a, LatLng b) {
  const earth = 6371000.0;
  final dLat = _rad(b.latitude - a.latitude);
  final dLng = _rad(b.longitude - a.longitude);
  final h =
      math.pow(math.sin(dLat / 2), 2) +
      math.cos(_rad(a.latitude)) *
          math.cos(_rad(b.latitude)) *
          math.pow(math.sin(dLng / 2), 2);
  return 2 * earth * math.asin(math.min(1, math.sqrt(h)));
}

/// Compass bearing in degrees (0 = north, 90 = east) from [a] to [b].
double bearingDegrees(LatLng a, LatLng b) {
  final lat1 = _rad(a.latitude);
  final lat2 = _rad(b.latitude);
  final dLng = _rad(b.longitude - a.longitude);
  final y = math.sin(dLng) * math.cos(lat2);
  final x =
      math.cos(lat1) * math.sin(lat2) -
      math.sin(lat1) * math.cos(lat2) * math.cos(dLng);
  return (math.atan2(y, x) * 180 / math.pi + 360) % 360;
}

double _rad(double deg) => deg * math.pi / 180;

/// Below this, a move is GPS jitter: it doesn't turn the car.
const _turnThresholdMeters = 3.0;

class _Track {
  _Track(this.from, this.to, this.heading, this.startedAt);
  LatLng from;
  LatLng to;
  double heading;
  DateTime startedAt;
}

/// Moves car markers smoothly between live positions (spec 0004).
///
/// Each new position glides over [duration] with ease out, and the car turns
/// to the given heading, or to the direction it moved when no heading came.
/// With [reduceMotion] on, cars jump straight to the new spot. [onTick] fires
/// whenever positions change, so the owner can rebuild its markers from
/// [positionOf] and [headingOf].
class CarMotion {
  CarMotion({
    required this.onTick,
    this.duration = const Duration(seconds: 1),
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final VoidCallback onTick;
  final Duration duration;
  final DateTime Function() _clock;
  final _tracks = <String, _Track>{};
  Timer? _timer;

  /// On when the platform asks for less motion: `MediaQuery.disableAnimations`
  /// (Android) or `MediaQuery.reduceMotion` (iOS Reduce Motion).
  bool reduceMotion = false;

  Iterable<String> get ids => _tracks.keys;

  bool contains(String id) => _tracks.containsKey(id);

  /// Send the car [id] to [to]. A car seen for the first time appears there.
  void moveTo(String id, LatLng to, {double? heading}) {
    final now = _clock();
    final track = _tracks[id];
    if (track == null) {
      _tracks[id] = _Track(to, to, heading ?? 0, now);
      onTick();
      return;
    }
    final from = _positionAt(track, now);
    if (heading != null) {
      track.heading = heading;
    } else if (distanceMeters(from, to) >= _turnThresholdMeters) {
      track.heading = bearingDegrees(from, to);
    }
    track
      ..from = from
      ..to = to
      ..startedAt = now;
    if (reduceMotion) {
      track.from = to;
      onTick();
      return;
    }
    _ensureTicking();
  }

  void remove(String id) {
    if (_tracks.remove(id) != null) onTick();
  }

  /// Drop every car not in [keep].
  void retainOnly(Set<String> keep) {
    final before = _tracks.length;
    _tracks.removeWhere((id, _) => !keep.contains(id));
    if (_tracks.length != before) onTick();
  }

  void clear() {
    if (_tracks.isEmpty) return;
    _tracks.clear();
    onTick();
  }

  LatLng? positionOf(String id) {
    final track = _tracks[id];
    return track == null ? null : _positionAt(track, _clock());
  }

  double headingOf(String id) => _tracks[id]?.heading ?? 0;

  LatLng _positionAt(_Track track, DateTime now) {
    final elapsed = now.difference(track.startedAt).inMicroseconds;
    final total = duration.inMicroseconds;
    if (total <= 0 || elapsed >= total) return track.to;
    final t = Curves.easeOut.transform(elapsed / total);
    return LatLng(
      track.from.latitude + (track.to.latitude - track.from.latitude) * t,
      track.from.longitude + (track.to.longitude - track.from.longitude) * t,
    );
  }

  bool get _anyMoving {
    final now = _clock();
    return _tracks.values.any(
      (t) => t.from != t.to && now.difference(t.startedAt) < duration,
    );
  }

  void _ensureTicking() {
    if (_timer != null) return;
    // About 30 frames a second is smooth enough for a map marker.
    _timer = Timer.periodic(const Duration(milliseconds: 33), (_) {
      onTick();
      if (!_anyMoving) {
        _timer?.cancel();
        _timer = null;
      }
    });
  }

  void dispose() {
    _timer?.cancel();
    _timer = null;
    _tracks.clear();
  }
}
