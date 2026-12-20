import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import '../../../core/utils/car_motion.dart';
import '../../../di/providers.dart';
import '../../../network/socket_client.dart';
import '../../../network/socket_models.dart';

/// Where the nearby cars come from: the live socket in the app, a fake in
/// tests.
class NearbyCarsSource {
  const NearbyCarsSource({
    required this.cars,
    required this.car,
    required this.gone,
    required this.watch,
    required this.unwatch,
  });

  factory NearbyCarsSource.socket(SocketClient socket) => NearbyCarsSource(
    cars: socket.onNearbyCars,
    car: socket.onNearbyCar,
    gone: socket.onNearbyCarGone,
    watch: socket.watchNearby,
    unwatch: socket.unwatchNearby,
  );

  final Stream<List<NearbyCar>> cars;
  final Stream<NearbyCar> car;
  final Stream<String> gone;
  final void Function(double latitude, double longitude) watch;
  final void Function() unwatch;
}

/// Free drivers near the rider, shown as cars on the home map (spec 0004).
///
/// Watches while the home map is open ([start]) and stops when the rider
/// leaves it or puts the app away ([stop]). Keeps at most 15 cars within 5 km,
/// nearest first, and drops any car with no update for 2 minutes.
class NearbyCarsNotifier extends StateNotifier<List<NearbyCar>> {
  NearbyCarsNotifier(this._source, {DateTime Function()? clock})
    : _clock = clock ?? DateTime.now,
      super(const []);

  static const radiusMeters = 5000.0;
  static const maxCars = 15;
  static const staleAfter = Duration(minutes: 2);

  /// Watch again from a new spot once the rider has moved this far.
  static const rewatchAfterMeters = 500.0;

  /// The server ignores a second watch within 5 seconds, so a quick stop and
  /// start waits this long before asking again.
  static const watchGap = Duration(seconds: 5);

  final NearbyCarsSource _source;
  final DateTime Function() _clock;
  final _cars = <String, NearbyCar>{};
  final _seenAt = <String, DateTime>{};
  final _subs = <StreamSubscription<dynamic>>[];
  Timer? _pruneTimer;
  LatLng? _rider;
  LatLng? _watchedFrom;
  bool _disposed = false;
  DateTime? _lastWatchSent;
  Timer? _pendingWatch;

  bool get isWatching => _watchedFrom != null;

  /// Start watching around the rider. Calling it again with a new spot only
  /// asks the server again once the rider has moved 500 m.
  void start(LatLng rider) {
    _rider = rider;
    if (_subs.isEmpty) {
      _subs
        ..add(_source.cars.listen(_onList))
        ..add(_source.car.listen(_onCar))
        ..add(_source.gone.listen(_onGone));
      // Every second, so a silent car leaves within 3 seconds of 2 minutes.
      _pruneTimer = Timer.periodic(const Duration(seconds: 1), (_) => prune());
    }
    final from = _watchedFrom;
    if (from == null || distanceMeters(from, rider) >= rewatchAfterMeters) {
      _watchedFrom = rider;
      _sendWatch();
    }
    _publish();
  }

  void _sendWatch() {
    _pendingWatch?.cancel();
    _pendingWatch = null;
    final last = _lastWatchSent;
    final wait = last == null
        ? Duration.zero
        : watchGap - _clock().difference(last);
    if (wait > Duration.zero) {
      _pendingWatch = Timer(wait, () {
        _pendingWatch = null;
        if (_watchedFrom != null) _sendWatch();
      });
      return;
    }
    final at = _watchedFrom!;
    _lastWatchSent = _clock();
    _source.watch(at.latitude, at.longitude);
  }

  /// Stop watching and clear the cars (AC-8).
  void stop() {
    if (_watchedFrom != null) _source.unwatch();
    _watchedFrom = null;
    _pendingWatch?.cancel();
    _pendingWatch = null;
    for (final sub in _subs) {
      sub.cancel();
    }
    _subs.clear();
    _pruneTimer?.cancel();
    _pruneTimer = null;
    _cars.clear();
    _seenAt.clear();
    _publish();
  }

  /// Drop cars with no update for 2 minutes.
  void prune() {
    final cutoff = _clock().subtract(staleAfter);
    final stale = [
      for (final e in _seenAt.entries)
        if (e.value.isBefore(cutoff)) e.key,
    ];
    if (stale.isEmpty) return;
    for (final id in stale) {
      _cars.remove(id);
      _seenAt.remove(id);
    }
    _publish();
  }

  void _onList(List<NearbyCar> cars) {
    _cars.clear();
    _seenAt.clear();
    final now = _clock();
    for (final car in cars) {
      _cars[car.carId] = car;
      _seenAt[car.carId] = now;
    }
    _publish();
  }

  void _onCar(NearbyCar car) {
    _cars[car.carId] = car;
    _seenAt[car.carId] = _clock();
    _publish();
  }

  void _onGone(String carId) {
    if (_cars.remove(carId) == null) return;
    _seenAt.remove(carId);
    _publish();
  }

  /// Within 5 km of the rider, nearest first, at most 15. Live updates come
  /// from the 9 cells around the rider, so some can be a little past 5 km.
  void _publish() {
    if (_disposed) return;
    final rider = _rider;
    if (rider == null || !isWatching) {
      if (state.isNotEmpty) state = const [];
      return;
    }
    final ranked =
        [
            for (final car in _cars.values)
              (
                car: car,
                distance: distanceMeters(
                  rider,
                  LatLng(car.latitude, car.longitude),
                ),
              ),
          ]
          ..removeWhere((c) => c.distance > radiusMeters)
          ..sort((a, b) => a.distance.compareTo(b.distance));
    state = [for (final c in ranked.take(maxCars)) c.car];
  }

  @override
  void dispose() {
    _disposed = true;
    stop();
    super.dispose();
  }
}

final nearbyCarsProvider =
    StateNotifierProvider.autoDispose<NearbyCarsNotifier, List<NearbyCar>>((
      ref,
    ) {
      final socket = ref.watch(socketClientProvider);
      return NearbyCarsNotifier(NearbyCarsSource.socket(socket));
    });
