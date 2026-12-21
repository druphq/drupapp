import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import '../../../../core/utils/car_motion.dart';
import '../../../../core/utils/map_helper.dart';
import '../../../../di/notifiers.dart';
import '../../../../di/providers.dart';
import '../../model/location_model.dart';
import '../../../../core/animation/reduce_motion.dart';

/// The rider's own driver as the top view car that glides and turns with each
/// live `driver:location` (spec 0004, AC-3). Used by the tracking and ride
/// status screens: call [initLiveDriverCar] in `initState`, add
/// [liveDriverCarMarker] to the map's markers, and [disposeLiveDriverCar] in
/// `dispose`.
mixin LiveDriverCar<T extends ConsumerStatefulWidget> on ConsumerState<T> {
  static const _id = 'driver_live';

  late final CarMotion _driverMotion = CarMotion(
    onTick: () {
      if (mounted) setState(() {});
    },
  );
  LiveMapIcon? _driverIcon;
  ProviderSubscription<LocationModel?>? _driverSub;
  ProviderSubscription<String?>? _iconSub;
  StreamSubscription<dynamic>? _headingSub;
  ({double latitude, double longitude, double? heading})? _lastLive;

  void initLiveDriverCar() {
    // The icon matches the booked vehicle: motorcycle, car, SUV or van.
    _iconSub = ref.listenManual<String?>(
      rideNotifierProvider.select((s) => s.bookedRide?.vehicleType),
      (_, type) => MapHelper.vehicleIcon(type).then((icon) {
        if (mounted) setState(() => _driverIcon = icon);
      }),
      fireImmediately: true,
    );
    // The socket event carries a heading when the driver's phone sends one;
    // the ride state only keeps the position.
    // Whichever arrives second (this event or the ride state) applies it.
    _headingSub = ref.read(socketClientProvider).onDriverLocation.listen((p) {
      _lastLive = p;
      final at = ref.read(rideNotifierProvider).driverLocation;
      if (p.heading != null &&
          at != null &&
          at.latitude == p.latitude &&
          at.longitude == p.longitude) {
        _driverMotion.moveTo(_id, at.latLng, heading: p.heading);
      }
    });
    _driverSub = ref.listenManual<LocationModel?>(
      rideNotifierProvider.select((s) => s.driverLocation),
      (_, next) => _moveDriver(next),
      fireImmediately: true,
    );
  }

  void _moveDriver(LocationModel? at) {
    if (at == null) {
      _driverMotion.remove(_id);
      return;
    }
    final live = _lastLive;
    final heading =
        live != null &&
            live.latitude == at.latitude &&
            live.longitude == at.longitude
        ? live.heading
        : null;
    _driverMotion.moveTo(_id, at.latLng, heading: heading);
  }

  /// The driver's car, or null before there is a position or an icon.
  Marker? get liveDriverCarMarker {
    final icon = _driverIcon;
    final at = _driverMotion.positionOf(_id);
    if (icon == null || at == null) return null;
    return MapHelper.createCarMarker(
      _id,
      at,
      heading: _driverMotion.headingOf(_id),
      icon: icon,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _driverMotion.reduceMotion = prefersLessMotion(context);
  }

  void disposeLiveDriverCar() {
    _driverSub?.close();
    _iconSub?.close();
    _headingSub?.cancel();
    _driverMotion.dispose();
  }
}
