import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import '../../../di/providers.dart';
import '../../passenger/model/location_model.dart';
import '../model/driver_route_planner.dart';
import '../model/driver_route_tracker.dart';
import 'driver_notifier.dart';

/// The driver's route to the current stop (spec 0006). It follows the active
/// job and the driver's location, runs the 30 second check while the driver
/// holds a job, and makes the earliest accepted job active once its window
/// opens (AC-1).
class DriverRouteNotifier extends StateNotifier<DriverRouteView> {
  DriverRouteNotifier(
    this.ref, {
    RouteFetcher? fetcher,
    Duration? checkEvery,
    Future<bool> Function()? locationServiceOn,
    Stream<bool>? locationServiceChanges,
    DateTime Function()? clock,
  }) : _checkEvery = checkEvery ?? const Duration(seconds: 30),
       _clock = clock ?? DateTime.now,
       super(const DriverRouteView()) {
    _tracker = DriverRouteTracker(
      clock: _clock,
      fetcher: fetcher ?? _fetchFromGoogle,
      onChange: (view) {
        if (!mounted) return;
        state = view;
        _scheduleRetry(view);
      },
    );
    final location = ref.read(locationServiceProvider);
    _serviceOnCheck = locationServiceOn ?? location.isServiceEnabled;
    // The phone's Location switch, not just this app's permission (AC-10).
    try {
      _serviceSub = (locationServiceChanges ?? location.serviceEnabledChanges())
          .listen(_setServiceOn, onError: (_) {});
    } catch (_) {
      // No service status on this platform: rely on the checks below.
    }
    unawaited(_checkService());
    ref.listen<DriverState>(driverNotifierProvider, (previous, next) {
      final moved =
          previous?.activeRide != next.activeRide ||
          previous?.currentLocation != next.currentLocation ||
          previous?.acceptedRides != next.acceptedRides;
      if (moved) _refresh();
    });
    _refresh();
  }

  final Ref ref;
  final Duration _checkEvery;
  final DateTime Function() _clock;
  late final DriverRouteTracker _tracker;
  Timer? _check;
  Timer? _retry;
  StreamSubscription<bool>? _serviceSub;
  late final Future<bool> Function() _serviceOnCheck;
  bool _locationAllowed = true;

  /// The phone's Location setting (AC-10). With it off, the last position
  /// is stale, so no route, card time or follow camera is shown.
  bool _serviceOn = true;

  /// Routes API timeout (AC-9).
  static const fetchTimeout = Duration(seconds: 10);

  /// Location permission as the Home screen knows it (AC-10).
  void setLocationAllowed(bool allowed) {
    if (allowed == _locationAllowed) return;
    _locationAllowed = allowed;
    _refresh();
  }

  /// The app went to the background or came back (AC-5). Coming back also
  /// checks the Location setting, which may have changed meanwhile (AC-10).
  void setInFront(bool inFront) {
    _tracker.setInFront(inFront);
    if (inFront) unawaited(_checkService());
  }

  void _setServiceOn(bool on) {
    if (!mounted || on == _serviceOn) return;
    _serviceOn = on;
    _refresh();
  }

  Future<void> _checkService() async {
    try {
      _setServiceOn(await _serviceOnCheck());
    } catch (_) {
      // Can't tell: keep the last known state.
    }
  }

  /// A failed fetch retries the moment the 30 second limit allows (AC-9),
  /// rather than waiting for the next periodic check, which can land just
  /// short of the limit and skip a round.
  void _scheduleRetry(DriverRouteView view) {
    _retry?.cancel();
    _retry = null;
    if (view.status != DriverRouteStatus.failed) return;
    final at = _tracker.nextFetchAllowedAt;
    if (at == null) return;
    var wait = at.difference(_clock()) + const Duration(milliseconds: 100);
    if (wait.isNegative) wait = Duration.zero;
    _retry = Timer(wait, () {
      if (mounted) _refresh();
    });
  }

  void _refresh() {
    final driverState = ref.read(driverNotifierProvider);
    final holdsJob =
        driverState.activeRide != null || driverState.acceptedRides.isNotEmpty;
    if (holdsJob) {
      _check ??= Timer.periodic(_checkEvery, (_) => _onCheck());
    } else {
      _check?.cancel();
      _check = null;
    }
    _tracker.update(
      ride: driverState.activeRide,
      driver: driverState.currentLocation,
      locationOn: _locationAllowed && _serviceOn,
    );
  }

  void _onCheck() {
    if (!mounted) return;
    unawaited(_checkService());
    final driverState = ref.read(driverNotifierProvider);
    final job = DriverRoutePlanner.jobToPromote(
      activeRide: driverState.activeRide,
      acceptedRides: driverState.acceptedRides,
      now: _clock(),
    );
    if (job != null) {
      final id = DriverRoutePlanner.rideId(job);
      final notifier = ref.read(driverNotifierProvider.notifier);
      // Same as tapping it in the accepted rides sheet. A job restored after a
      // relaunch comes from a short list, so load its full details too.
      notifier.startAcceptedRide(id);
      unawaited(notifier.refreshActiveRide(id));
      return; // the listener refreshes the route
    }
    _refresh();
  }

  Future<RouteFetch?> _fetchFromGoogle(
    LocationModel origin,
    LatLng destination,
  ) async {
    final maps = ref.read(googleMapsServiceProvider);
    final result = await maps.getDirections(
      origin,
      LocationModel(
        latitude: destination.latitude,
        longitude: destination.longitude,
      ),
      routingPreference: 'TRAFFIC_AWARE',
      timeout: fetchTimeout,
    );
    final encoded = result?['polylinePoints'];
    if (result == null || encoded is! String || encoded.isEmpty) return null;
    return RouteFetch(
      points: maps.decodePolyline(encoded),
      distanceMeters: (result['distanceMeters'] as num?)?.toInt() ?? 0,
      durationSeconds: (result['durationSeconds'] as num?)?.toInt() ?? 0,
    );
  }

  @override
  void dispose() {
    _check?.cancel();
    _retry?.cancel();
    _serviceSub?.cancel();
    super.dispose();
  }
}

final driverRouteProvider =
    StateNotifierProvider<DriverRouteNotifier, DriverRouteView>(
      (ref) => DriverRouteNotifier(ref),
    );
