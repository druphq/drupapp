import 'dart:math' as math;

import 'package:google_maps_flutter/google_maps_flutter.dart';

import '../../../core/utils/car_motion.dart';
import '../../passenger/model/location_model.dart';
import 'driver_route_planner.dart';
import 'route_geometry.dart';

/// Where the driver's route is in its life (spec 0006, State transitions).
enum DriverRouteStatus { hidden, fetching, shown, failed }

/// One answer from the Routes API.
class RouteFetch {
  const RouteFetch({
    required this.points,
    required this.distanceMeters,
    required this.durationSeconds,
  });

  final List<LatLng> points;
  final int distanceMeters;
  final int durationSeconds;
}

/// Fetches a route from [origin] to [destination], or null when it failed.
typedef RouteFetcher =
    Future<RouteFetch?> Function(LocationModel origin, LatLng destination);

/// What the driver Home shows for the route right now.
class DriverRouteView {
  const DriverRouteView({
    this.status = DriverRouteStatus.hidden,
    this.stop,
    this.points = const [],
    this.distanceMeters = 0,
    this.durationSeconds = 0,
    this.lineLengthAtFetch = 0,
    this.locationOff = false,
    this.fetchedFrom,
  });

  final DriverRouteStatus status;

  /// The current stop, also set when the location is off so the Google Maps
  /// button still works (AC-10).
  final DriverStop? stop;
  final List<LatLng> points;
  final int distanceMeters;
  final int durationSeconds;
  final double lineLengthAtFetch;
  final bool locationOff;

  /// Where the driver was when [points] was fetched (AC-5). Google starts the
  /// route on the nearest road, so the stretch from here to the route's start
  /// (the access leg) counts as on the line for the off route check.
  final LatLng? fetchedFrom;

  /// The line the off route check measures against: the access leg, then
  /// the route. Time left still uses [points] alone.
  List<LatLng> get checkedLine =>
      fetchedFrom == null ? points : [fetchedFrom!, ...points];

  bool get hasLine => points.length >= 2;

  /// Time and distance left from [driver]: the last answer scaled by how much
  /// of the line is still ahead (AC-4). Null when there is no line.
  ({double meters, int minutes})? remainingFrom(LatLng driver) {
    if (!hasLine || lineLengthAtFetch <= 0) return null;
    final share =
        (RouteGeometry.lengthAhead(driver, points) / lineLengthAtFetch).clamp(
          0.0,
          1.0,
        );
    final seconds = durationSeconds * share;
    return (
      meters: distanceMeters * share,
      minutes: math.max(1, (seconds / 60).ceil()),
    );
  }
}

/// The fetch rules for the driver's route (spec 0006, AC-5, AC-9), with no
/// Flutter, so the limits are tested with a fake clock:
/// - a new leg always fetches at once, and a reply for an older leg is dropped;
/// - two fixes in a row off the line (50 m plus the fix's accuracy) fetch
///   again, at most once every 30 seconds;
/// - a failed fetch retries on the next update, within the same limit;
/// - nothing fetches in the background; coming back fetches once.
class DriverRouteTracker {
  DriverRouteTracker({
    required this.fetcher,
    required this.onChange,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  static const minGap = Duration(seconds: 30);
  static const offRouteSlackMeters = 50.0;

  final RouteFetcher fetcher;
  final void Function(DriverRouteView view) onChange;
  final DateTime Function() _clock;

  DriverRouteView _view = const DriverRouteView();
  DriverRouteView get view => _view;

  DateTime? _fetchedAt;
  int _offRouteCount = 0;
  int _generation = 0;
  bool _paused = false;
  bool _fetchOnResume = false;
  LocationModel? _driver;

  /// The last fix judged on or off the line, so a timer check or job refresh
  /// that brings no new fix never counts twice (AC-5).
  LocationModel? _judged;

  /// Called on every location update, job change and 30 second check.
  void update({
    required Map<String, dynamic>? ride,
    required LocationModel? driver,
    bool locationOn = true,
  }) {
    _driver = driver;
    final now = _clock();
    final previous = _view.stop;
    final stop = ride == null
        ? null
        : DriverRoutePlanner.stopFor(
            ride,
            now: now,
            driver: driver?.latLng,
            previous: previous,
          );

    if (stop == null) {
      _reset();
      _emit(const DriverRouteView());
      return;
    }

    if (!locationOn || driver == null) {
      // Location off: no route and no camera, but the stop is still known.
      _reset();
      _emit(DriverRouteView(stop: stop, locationOff: true));
      return;
    }

    if (stop.legKey != previous?.legKey || _view.locationOff) {
      _reset();
      _emit(DriverRouteView(status: DriverRouteStatus.fetching, stop: stop));
      _fetch(force: true);
      return;
    }

    switch (_view.status) {
      case DriverRouteStatus.shown:
        if (!identical(driver, _judged) && driver != _judged) {
          _judged = driver;
          final slack = offRouteSlackMeters + (driver.accuracy ?? 0);
          final off = RouteGeometry.distanceToLine(
            driver.latLng,
            _view.checkedLine,
          );
          _offRouteCount = off > slack ? _offRouteCount + 1 : 0;
        }
        if (_offRouteCount >= 2 && _limitPassed(now)) _fetch();
      case DriverRouteStatus.failed:
        if (_limitPassed(now)) _fetch();
      case DriverRouteStatus.fetching:
      case DriverRouteStatus.hidden:
        break;
    }
    // A move along the line changes the time left.
    _emit(_copy(stop: stop));
  }

  /// The app went to the background ([inFront] false) or came back.
  void setInFront(bool inFront) {
    if (inFront == !_paused) return;
    _paused = !inFront;
    if (inFront && _view.stop != null && !_view.locationOff) {
      final wanted =
          _fetchOnResume || _view.status != DriverRouteStatus.fetching;
      _fetchOnResume = false;
      if (wanted) _fetch(force: true);
    }
  }

  /// When the next limited fetch (off route or a retry) may start, or null
  /// when nothing has been fetched on this leg.
  DateTime? get nextFetchAllowedAt => _fetchedAt?.add(minGap);

  bool _limitPassed(DateTime now) =>
      _fetchedAt == null || now.difference(_fetchedAt!) >= minGap;

  Future<void> _fetch({bool force = false}) async {
    final stop = _view.stop;
    final driver = _driver;
    if (stop == null || driver == null) return;
    if (_paused) {
      _fetchOnResume = true;
      return;
    }
    if (!force && !_limitPassed(_clock())) return;
    final generation = ++_generation;
    _fetchedAt = _clock();
    _offRouteCount = 0;
    if (_view.status != DriverRouteStatus.shown) {
      _emit(_copy(status: DriverRouteStatus.fetching));
    }

    RouteFetch? result;
    try {
      result = await fetcher(driver, stop.point);
    } catch (_) {
      result = null;
    }
    // A newer fetch or a new leg started while this one was out: drop it.
    if (generation != _generation || _view.stop?.legKey != stop.legKey) return;

    if (result == null || result.points.length < 2) {
      _emit(
        DriverRouteView(status: DriverRouteStatus.failed, stop: _view.stop),
      );
      return;
    }
    _emit(
      DriverRouteView(
        status: DriverRouteStatus.shown,
        stop: _view.stop,
        points: result.points,
        distanceMeters: result.distanceMeters,
        durationSeconds: result.durationSeconds,
        lineLengthAtFetch: RouteGeometry.length(result.points),
        fetchedFrom: driver.latLng,
      ),
    );
  }

  void _reset() {
    _generation++;
    _fetchedAt = null;
    _offRouteCount = 0;
    _judged = null;
    _fetchOnResume = false;
  }

  DriverRouteView _copy({DriverRouteStatus? status, DriverStop? stop}) =>
      DriverRouteView(
        status: status ?? _view.status,
        stop: stop ?? _view.stop,
        points: _view.points,
        distanceMeters: _view.distanceMeters,
        durationSeconds: _view.durationSeconds,
        lineLengthAtFetch: _view.lineLengthAtFetch,
        fetchedFrom: _view.fetchedFrom,
      );

  void _emit(DriverRouteView next) {
    _view = next;
    onChange(next);
  }
}

/// Straight line metres from [driver] to [stop] (the "You're at…" check,
/// AC-4).
double metersToStop(LatLng driver, DriverStop stop) =>
    distanceMeters(driver, stop.point);
