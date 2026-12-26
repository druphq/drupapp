import 'dart:async';

import 'package:drup/di/notifiers.dart';
import 'package:drup/features/ads/ui/ad_actions.dart';
import 'package:drup/features/passenger/ui/widgets/current_trip_card.dart';
import 'package:drup/features/passenger/ui/widgets/location_dot_widget.dart';
import 'package:drup/resources/app_assets.dart';
import 'package:drup/router/app_routes.dart';
import 'package:drup/features/passenger/ui/bottomsheets/schedule_form_bottomsheet.dart';
import 'package:drup/features/passenger/ui/bottomsheets/ride_booking_bottomsheet.dart';
import 'package:drup/features/passenger/ui/widgets/passenger_app_drawer.dart';
import 'package:drup/core/widgets/permission_explainer_sheet.dart';
import 'package:drup/features/passenger/repository/user_repository.dart';
import 'package:drup/theme/app_style.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import '../../provider/nearby_cars_notifier.dart';
import '../../provider/user_notifier.dart';
import '../../provider/ride_notifier.dart';
import '../../../../core/utils/car_motion.dart';
import '../../../../network/socket_models.dart';
import '../../model/location_model.dart';
import '../../../../core/constants/constants.dart';
import '../../../../core/utils/map_helper.dart';
import '../../../../di/providers.dart';
import '../../../../data/services/location_service.dart';
import 'package:drup/theme/map_style.dart';
import 'package:drup/utils/extension.dart';
import '../../../../core/animation/reduce_motion.dart';

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

/// Why Home shows the location banner (spec 0005).
enum _LocationBanner { none, denied, servicesOff }

class _HomeScreenState extends ConsumerState<HomeScreen>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  final GlobalKey _bottomSheetKey = GlobalKey();
  GoogleMapController? _mapController;
  ProviderSubscription<RideState>? _rideSub;
  ProviderSubscription<UserState>? _userSub;

  bool _isAtUserLocation = true;

  Set<Polyline> polylines = {};
  Set<Marker> markers = {};
  LocationModel? currentLocation;

  double _bottomSheetHeight = 0;

  // Center pin state
  bool _isDraggingMap = false;
  String? _pickedAddress;
  bool _isGeocodingCenter = false;
  LatLng? _lastCameraTarget;
  bool _locationReady = false;
  bool _isProgrammaticMove = false;
  late AnimationController _pinAnimController;
  late Animation<double> _pinTranslation;

  _LocationBanner _banner = _LocationBanner.none;

  /// Closed for this session only (spec 0005).
  bool _bannerClosed = false;

  /// The map's own location dot. On iPhone, turning it on makes Google Maps
  /// ask for location by itself, so it stays off until permission is granted
  /// (spec 0005: the explainer comes first).
  bool _locationAllowed = false;

  /// The Getting started card (spec 0004); off until the flag is read.
  bool _showTips = false;

  // ── Nearby cars (spec 0004) ──
  ProviderSubscription<List<NearbyCar>>? _nearbySub;
  late final CarMotion _carMotion = CarMotion(onTick: _rebuildCarMarkers);

  /// Icons by vehicle type, and each nearby car's type (spec 0004).
  final Map<String, LiveMapIcon> _carIcons = {};
  final Map<String, String?> _carTypes = {};
  Set<Marker> _carMarkers = {};

  /// Watch only while the app is in front and home is the top screen (AC-8).
  bool _appInFront = true;
  bool _homeOnTop = true;

  /// Reads the phone's GPS for the nearby cars while watching, so a rider who
  /// moves 500 m gets the cars around their new spot.
  Timer? _nearbyGpsTimer;

  bool get _showCenterPin {
    final rideState = ref.read(rideNotifierProvider);
    return rideState.pickupLocation == null &&
        rideState.dropoffLocation == null;
  }

  @override
  void initState() {
    super.initState();

    // Pin lift/drop animation
    _pinAnimController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 200),
    );
    _pinTranslation = Tween<double>(begin: 0, end: -16).animate(
      CurvedAnimation(parent: _pinAnimController, curve: Curves.easeOut),
    );

    // An ad tapped before home was built may have left a request here.
    _runPendingHomeAction();

    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // One sheet at a time: location first, then notifications.
      _initializeLocation().then((_) => _askForNotifications());
      _measureBottomSheetHeight();
      _loadTips();
    });

    _rideSub = ref.listenManual<RideState>(rideNotifierProvider, (prev, next) {
      _updateMapOverlays(next, allowCameraUpdate: true);
      _onRideStateChanged(prev, next);
    });

    _loadCarIcon(null);
    _nearbySub = ref.listenManual<List<NearbyCar>>(nearbyCarsProvider, (
      _,
      cars,
    ) {
      _carMotion.retainOnly({for (final c in cars) c.carId});
      _carTypes
        ..clear()
        ..addEntries(cars.map((c) => MapEntry(c.carId, c.vehicleType)));
      for (final car in cars) {
        _loadCarIcon(car.vehicleType);
        _carMotion.moveTo(
          car.carId,
          LatLng(car.latitude, car.longitude),
          heading: car.heading,
        );
      }
    });

    _userSub = ref.listenManual<UserState>(userNotifierProvider, (prev, next) {
      final loc = next.currentLocation;
      if (loc == null) return;

      currentLocation = loc;

      // Only re-center if the location update came from GPS (not from pin picker)
      // and user hasn't panned away
      if (_mapController != null &&
          _isAtUserLocation &&
          prev?.currentLocation?.latLng != next.currentLocation?.latLng &&
          !_locationReady) {
        _animateCameraToUserLocation();
      }

      // keep marker refreshed
      _updateMapOverlays(
        ref.read(rideNotifierProvider),
        allowCameraUpdate: false,
      );
    });
  }

  void _measureBottomSheetHeight() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final RenderBox? renderBox =
          _bottomSheetKey.currentContext?.findRenderObject() as RenderBox?;
      if (renderBox != null) {
        final height = renderBox.size.height;
        if (height != _bottomSheetHeight && mounted) {
          setState(() => _bottomSheetHeight = height);
        }
      }
    });
  }

  // void _measureBookBottomSheetHeight() {
  //   WidgetsBinding.instance.addPostFrameCallback((_) {
  //     final RenderBox? renderBox =
  //         _bookBottomSheetKey.currentContext?.findRenderObject() as RenderBox?;
  //     if (renderBox != null) {
  //       final height = renderBox.size.height;
  //       if (height != _bookingBottomSheetHeight && mounted) {
  //         setState(() => _bookingBottomSheetHeight = height);
  //       }
  //     }
  //   });
  // }

  /// First Home: explain, then ask (spec 0005). The phone reports "denied"
  /// both before it has ever asked and after a no; the once per phone flag
  /// tells the two apart, so the explainer never shows twice.
  Future<void> _initializeLocation() async {
    final locationService = ref.read(locationServiceProvider);
    final status = await locationService.checkPermissionStatus();
    if (!mounted) return;

    if (status == LocationPermissionStatus.denied ||
        status == LocationPermissionStatus.notDetermined) {
      final userRepo = ref.read(userRepositoryProvider);
      if (!await userRepo.getFlag(UserRepository.locationExplainerShownKey)) {
        await userRepo.storeFlag(UserRepository.locationExplainerShownKey);
        if (!mounted) return;
        final allowed = await showPermissionExplainer(
          context,
          icon: AppAssets.pinIcon,
          title: 'Find rides near you',
          line:
              'We use your location to set your pickup and show drivers nearby.',
        );
        if (allowed) await locationService.requestPermission();
        if (!mounted) return;
      }
    }
    await _refreshLocationState();
  }

  /// First Home: notifications, so a ride update or a call from the driver
  /// (and a missed call notice) can reach this phone even before a booking
  /// (spec 0005 explainer, spec 0009 AC-11). Once per phone.
  Future<void> _askForNotifications() async {
    if (!mounted) return;
    await maybeAskForNotifications(
      context,
      ref.read(userRepositoryProvider),
      title: 'Know when your driver calls',
      line:
          "We'll tell you when a driver accepts, arrives or calls you, and when you miss a call.",
      onAllowed: ref.read(authRepositoryProvider).registerDeviceToken,
    );
  }

  /// Reads the permission again: fetches the location when allowed, else
  /// shows the banner. Never asks the phone.
  Future<void> _refreshLocationState() async {
    final status = await ref
        .read(locationServiceProvider)
        .checkPermissionStatus();
    if (!mounted) return;
    final banner = switch (status) {
      LocationPermissionStatus.granted => _LocationBanner.none,
      LocationPermissionStatus.serviceDisabled => _LocationBanner.servicesOff,
      _ => _LocationBanner.denied,
    };
    final allowed = banner == _LocationBanner.none;
    if (banner != _banner || allowed != _locationAllowed) {
      setState(() {
        _banner = banner;
        _locationAllowed = allowed;
      });
    }
    if (allowed) await _fetchCurrentLocation();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Back from Settings: pick up a change without asking again.
    if (state == AppLifecycleState.resumed && _banner != _LocationBanner.none) {
      _refreshLocationState();
    }
    // Nearby cars stop while the app is away (AC-8).
    if (state == AppLifecycleState.resumed) {
      _appInFront = true;
      // The trip may have moved on while away: keep "Your trip" current.
      final booked = ref.read(rideNotifierProvider).bookedRide;
      if (booked != null) {
        unawaited(
          ref.read(rideNotifierProvider.notifier).refreshBookedRide(booked.id),
        );
      }
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      _appInFront = false;
    }
    _syncNearbyWatch();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Another screen pushed over home pauses the nearby cars (AC-8).
    _homeOnTop = ModalRoute.isCurrentOf(context) ?? true;
    _carMotion.reduceMotion = prefersLessMotion(context);
    _syncNearbyWatch();
  }

  bool get _shouldWatchNearby => mounted && _appInFront && _homeOnTop;

  /// Watch nearby cars around the rider's phone GPS (not the map's centre
  /// pin) while home is in view, else stop. No location permission: no cars.
  Future<void> _syncNearbyWatch() async {
    if (!_shouldWatchNearby) {
      _nearbyGpsTimer?.cancel();
      _nearbyGpsTimer = null;
      ref.read(nearbyCarsProvider.notifier).stop();
      return;
    }
    _nearbyGpsTimer ??= Timer.periodic(
      const Duration(seconds: 30),
      (_) => _syncNearbyWatch(),
    );
    final here = await ref.read(locationServiceProvider).currentCoordinates();
    if (here == null || !_shouldWatchNearby) return;
    ref.read(nearbyCarsProvider.notifier).start(here.latLng);
  }

  /// Load the icon for a vehicle type once, then redraw the cars.
  void _loadCarIcon(String? vehicleType) {
    final asset = MapHelper.vehicleIconAsset(vehicleType);
    if (_carIcons.containsKey(asset)) return;
    MapHelper.vehicleIcon(vehicleType).then((icon) {
      if (!mounted) return;
      _carIcons[asset] = icon;
      _rebuildCarMarkers();
    });
  }

  void _rebuildCarMarkers() {
    if (!mounted) return;
    setState(() {
      _carMarkers = {
        for (final id in _carMotion.ids)
          if (_carIcons[MapHelper.vehicleIconAsset(_carTypes[id])]
              case final icon?)
            MapHelper.createCarMarker(
              'car_$id',
              _carMotion.positionOf(id)!,
              heading: _carMotion.headingOf(id),
              icon: icon,
            ),
      };
    });
  }

  /// The banner's button, tapped by the person. While the phone can still
  /// show its own prompt (a "Not now" on our explainer), ask there: on iPhone
  /// the app's Settings page has no Location switch until it has asked once.
  /// After a phone level "Don't allow", open Settings.
  Future<void> _fixLocationFromBanner() async {
    final service = ref.read(locationServiceProvider);
    if (_banner == _LocationBanner.servicesOff) {
      await service.openLocationSettings();
      return;
    }
    final status = await service.checkPermissionStatus();
    if (status == LocationPermissionStatus.denied ||
        status == LocationPermissionStatus.notDetermined) {
      await service.requestPermission();
      await _refreshLocationState();
      if (_banner == _LocationBanner.none) return;
      final after = await service.checkPermissionStatus();
      if (after != LocationPermissionStatus.deniedForever) return;
    }
    await service.openAppSettings();
  }

  Future<void> _loadTips() async {
    final done = await ref
        .read(userRepositoryProvider)
        .getFlag(UserRepository.riderGettingStartedDoneKey);
    if (mounted && !done) setState(() => _showTips = true);
  }

  void _closeTips() {
    setState(() => _showTips = false);
    ref
        .read(userRepositoryProvider)
        .storeFlag(UserRepository.riderGettingStartedDoneKey);
  }

  Future<void> _fetchCurrentLocation() async {
    await ref.read(userNotifierProvider.notifier).updateUserLocation();
    // Location is allowed now: start the nearby cars (spec 0004).
    unawaited(_syncNearbyWatch());
    final userState = ref.read(userNotifierProvider);

    if (userState.currentLocation != null) {
      currentLocation = userState.currentLocation;
      _lastCameraTarget = userState.currentLocation!.latLng;
      if (mounted) {
        setState(() {
          _pickedAddress = userState.currentLocation!.address;
        });
      }
      await _animateCameraToUserLocation();
      _locationReady = true;
    }
  }

  Future<void> _animateCameraToUserLocation() async {
    final userState = ref.read(userNotifierProvider);
    if (userState.currentLocation == null || _mapController == null) return;

    _isProgrammaticMove = true;
    await _mapController!.animateCamera(
      CameraUpdate.newCameraPosition(
        CameraPosition(
          target: userState.currentLocation!.latLng,
          zoom: AppConstants.defaultCameraZoom,
        ),
      ),
    );
    _isProgrammaticMove = false;
  }

  void _onMapCreated(GoogleMapController controller) {
    _mapController = controller;

    // center once when map is ready
    _animateCameraToUserLocation();

    // apply ride-state camera logic once
    final rideState = ref.read(rideNotifierProvider);
    _onRideStateChanged(null, rideState);
  }

  void _onCameraMove(CameraPosition position) {
    _lastCameraTarget = position.target;

    final userState = ref.read(userNotifierProvider);
    final loc = userState.currentLocation;
    if (loc == null) return;

    final distance = _calculateDistance(
      position.target.latitude,
      position.target.longitude,
      loc.latitude,
      loc.longitude,
    );

    // Rough ~50m threshold
    final isNearUser = distance < 0.0005;

    if (_isAtUserLocation != isNearUser && mounted) {
      setState(() => _isAtUserLocation = isNearUser);
    }
  }

  void _onCameraMoveStarted() {
    if (!_showCenterPin || !_locationReady) return;
    if (_isProgrammaticMove) return;
    _pinAnimController.forward();
    if (!_isDraggingMap && mounted) {
      setState(() {
        _isDraggingMap = true;
        _pickedAddress = null;
      });
    }
  }

  Future<void> _onCameraIdle() async {
    if (!_showCenterPin || !_locationReady) return;
    if (_isProgrammaticMove) return;
    _pinAnimController.reverse();

    if (mounted) {
      setState(() => _isDraggingMap = false);
    }

    // Reverse-geocode the map center
    final center = _lastCameraTarget;
    if (center == null) return;

    setState(() => _isGeocodingCenter = true);

    final loc = LocationModel(
      latitude: center.latitude,
      longitude: center.longitude,
    );

    final mapsService = ref.read(googleMapsServiceProvider);
    final details = await mapsService.getLocationDetails(loc);

    if (!mounted) return;

    final address = details['address'];
    final name = details['name'];

    setState(() {
      _pickedAddress = name;
      _isGeocodingCenter = false;
    });

    // Update user's current location with the picked position
    final updatedLocation = LocationModel(
      latitude: center.latitude,
      longitude: center.longitude,
      name: name,
      address: address,
    );
    currentLocation = updatedLocation;
    ref.read(userNotifierProvider.notifier).setCurrentLocation(updatedLocation);
  }

  double _calculateDistance(
    double lat1,
    double lon1,
    double lat2,
    double lon2,
  ) {
    final dLat = lat2 - lat1;
    final dLon = lon2 - lon1;
    return dLat * dLat + dLon * dLon;
  }

  Future<void> _onMyLocationButtonPressed() async {
    final userState = ref.read(userNotifierProvider);
    if (userState.currentLocation != null && _mapController != null) {
      await _animateCameraToUserLocation();
      if (mounted) setState(() => _isAtUserLocation = true);
    }
  }

  // Camera logic based on ride state
  Future<void> _onRideStateChanged(RideState? prev, RideState next) async {
    if (!mounted) return;
    if (_mapController == null) return;

    if (!_isAtUserLocation) return;

    final hasPickup = next.pickupLocation != null;
    final hasDropoff = next.dropoffLocation != null;
    final hasRoute = next.routePoints.isNotEmpty;

    // Idle state: no pickup/dropoff
    if (!hasPickup && !hasDropoff) {
      final target = ref.read(userNotifierProvider).currentLocation?.latLng;
      if (target != null) {
        await _setZoom(14.5, target);
      }
      return;
    }

    // Pickup set but no dropoff yet: zoom closer to pickup
    if (hasPickup && !hasDropoff) {
      await _setZoom(16.8, next.pickupLocation!.latLng);
      return;
    }

    // Pickup + dropoff set: fit route bounds for best UX
    if (hasPickup && hasDropoff) {
      if (hasRoute) {
        await _animateCameraToRoute();
      } else {
        await _fitTwoPoints(
          next.pickupLocation!.latLng,
          next.dropoffLocation!.latLng,
        );
      }
    }
  }

  Future<void> _setZoom(double zoom, LatLng target) async {
    if (_mapController == null) return;
    _isProgrammaticMove = true;
    await _mapController!.animateCamera(
      CameraUpdate.newCameraPosition(
        CameraPosition(target: target, zoom: zoom),
      ),
    );
    _isProgrammaticMove = false;
  }

  Future<void> _fitTwoPoints(LatLng a, LatLng b) async {
    if (_mapController == null) return;

    final bounds = LatLngBounds(
      southwest: LatLng(
        a.latitude < b.latitude ? a.latitude : b.latitude,
        a.longitude < b.longitude ? a.longitude : b.longitude,
      ),
      northeast: LatLng(
        a.latitude > b.latitude ? a.latitude : b.latitude,
        a.longitude > b.longitude ? a.longitude : b.longitude,
      ),
    );

    await _mapController!.animateCamera(
      CameraUpdate.newLatLngBounds(bounds, 120),
    );
  }

  Future<void> _animateCameraToRoute() async {
    final rideState = ref.read(rideNotifierProvider);

    if (rideState.pickupLocation == null || rideState.dropoffLocation == null) {
      return;
    }
    if (_mapController == null) return;

    final List<LatLng> allPoints = [
      rideState.pickupLocation!.latLng,
      rideState.dropoffLocation!.latLng,
      ...rideState.routePoints,
    ];

    final bounds = MapHelper.calculateBounds(allPoints);
    const double boundsPadding = 120.0;

    await _mapController!.animateCamera(
      CameraUpdate.newLatLngBounds(bounds, boundsPadding),
    );
  }

  /// Update map overlays when ride state changes
  void _updateMapOverlays(
    RideState rideState, {
    required bool allowCameraUpdate,
  }) {
    final pickupLocation = rideState.pickupLocation;
    final destinationLocation = rideState.dropoffLocation;
    final routePoints = rideState.routePoints;

    final newMarkers = <Marker>{};

    // pickup marker
    if (pickupLocation != null) {
      newMarkers.add(MapHelper.createPickupMarker(pickupLocation.latLng));
    }

    // destination marker
    if (destinationLocation != null) {
      newMarkers.add(
        MapHelper.createDestinationMarker(destinationLocation.latLng),
      );
    }

    final newPolylines = <Polyline>{};
    if (routePoints.isNotEmpty) {
      newPolylines.add(MapHelper.createRoutePolyline(routePoints));
    }

    final markersChanged = !_setEquals(markers, newMarkers);
    final polylinesChanged = !_setEquals(polylines, newPolylines);

    if ((markersChanged || polylinesChanged) && mounted) {
      setState(() {
        markers = newMarkers;
        polylines = newPolylines;
      });
    }
  }

  bool _setEquals<T>(Set<T> a, Set<T> b) {
    if (a.length != b.length) return false;
    for (final item in a) {
      if (!b.contains(item)) return false;
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final rideState = ref.watch(rideNotifierProvider);
    // An ad can ask home to open its schedule sheet (spec 0010, AC-14).
    ref.listen<String?>(pendingHomeActionProvider, (_, next) {
      if (next != null) _runPendingHomeAction();
    });
    // Any booking puts the Getting started card away (AC-15).
    ref.listen<int>(bookingSucceededProvider, (_, __) {
      if (_showTips) setState(() => _showTips = false);
    });
    final showBanner = _banner != _LocationBanner.none && !_bannerClosed;
    // A ride happening now, picked back up when the app connects.
    final booked = rideState.bookedRide;
    final currentTrip =
        booked != null && currentTripTitle(booked.status) != null
        ? booked
        : null;
    final topInset = MediaQuery.of(context).padding.top;

    return Scaffold(
      resizeToAvoidBottomInset: false,
      extendBody: true,
      extendBodyBehindAppBar: true,
      drawer: const PassengerAppDrawer(),
      body: AnnotatedRegion<SystemUiOverlayStyle>(
        value: context.statusBarStyle,
        child: Stack(
          children: [
            // Map Layer
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              bottom: 0,
              child: GoogleMap(
                style: ref.mapStyle(context),
                mapType: MapType.normal,
                padding: EdgeInsets.only(bottom: _bottomSheetHeight * 0.9),
                onMapCreated: _onMapCreated,
                onCameraMoveStarted: _onCameraMoveStarted,
                onCameraMove: _onCameraMove,
                onCameraIdle: _onCameraIdle,
                initialCameraPosition: CameraPosition(
                  target:
                      currentLocation?.latLng ??
                      const LatLng(37.7749, -122.4194),
                  zoom: AppConstants.defaultCameraZoom,
                ),
                markers: {...markers, ..._carMarkers},
                polylines: polylines,
                myLocationEnabled: _locationAllowed,
                myLocationButtonEnabled: false,
                zoomControlsEnabled: false,
              ),
            ),

            // ── Center pin overlay (idle mode only) ──
            if (_showCenterPin)
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                bottom: _bottomSheetHeight * 0.9,
                child: IgnorePointer(
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 48),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          AnimatedBuilder(
                            animation: _pinTranslation,
                            builder: (context, child) => Transform.translate(
                              offset: Offset(0, _pinTranslation.value),
                              child: child,
                            ),
                            child: const _CenterPin(),
                          ),
                          // Shadow dot
                          AnimatedContainer(
                            duration: const Duration(milliseconds: 200),
                            width: _isDraggingMap ? 12 : 6,
                            height: _isDraggingMap ? 12 : 6,
                            decoration: BoxDecoration(
                              color: context.colors.textPrimary.withValues(
                                alpha: 0.38,
                              ),
                              shape: BoxShape.circle,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),

            // ── Address label (shown after pin drop) ──
            if (_showCenterPin &&
                (_pickedAddress != null) &&
                !_isGeocodingCenter)
              Positioned(
                left: 32,
                right: 32,
                bottom: _bottomSheetHeight + 12,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: context.colors.surface,
                    borderRadius: BorderRadius.circular(12),
                    boxShadow: [
                      BoxShadow(
                        color: context.colors.shadow.withValues(alpha: 0.12),
                        blurRadius: 8,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                  child: Row(
                    children: [
                      LocationDotWidget(
                        bgColor: context.colors.success,
                        isActive: true,
                        size: 20,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _pickedAddress ?? '',
                          style: TextStyles.h2.copyWith(fontSize: 13),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
              ),

            if (!_isAtUserLocation)
              Positioned(
                right: 16,
                bottom:
                    _bottomSheetHeight +
                    (_showCenterPin &&
                            (_pickedAddress != null || _isGeocodingCenter)
                        ? 72
                        : 24),
                child: FloatingActionButton(
                  mini: true,
                  backgroundColor: context.colors.surface,
                  onPressed: _onMyLocationButtonPressed,
                  child: Icon(Icons.my_location, color: context.colors.info),
                ),
              ),

            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: NotificationListener<SizeChangedLayoutNotification>(
                onNotification: (notification) {
                  _measureBottomSheetHeight();
                  return true;
                },
                child: SizeChangedLayoutNotifier(
                  child: Container(
                    key: _bottomSheetKey,
                    child: RideBookingBottomsheet(
                      onWhereToTap: () async {
                        await context.push(AppRoutes.pickRideLocationRoute);
                      },
                      onScheduleRide: _scheduleRideBottomsheet,
                      onEditRide: () {},
                    ),
                  ),
                ),
              ),
            ),

            // ── Location banner and Getting started card, under the top
            // bar: clear of the location button and the booking sheet ──
            Positioned(
              left: 16,
              right: 16,
              top: topInset + 64,
              child: Column(
                children: [
                  // The way back to a trip happening now.
                  _HomeReveal(
                    visible: currentTrip != null,
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: currentTrip == null
                          ? const SizedBox(width: double.infinity)
                          : CurrentTripCard(
                              ride: currentTrip,
                              onOpen: () => context.push(
                                '${AppRoutes.rideStatusRoute}?rideId='
                                '${Uri.encodeQueryComponent(currentTrip.id)}',
                              ),
                            ),
                    ),
                  ),
                  _HomeReveal(
                    visible: showBanner,
                    child: _LocationOffBanner(
                      servicesOff: _banner == _LocationBanner.servicesOff,
                      onOpenSettings: _fixLocationFromBanner,
                      onClose: () => setState(() => _bannerClosed = true),
                    ),
                  ),
                  _HomeReveal(
                    visible:
                        _showTips &&
                        !rideState.hasActiveRide &&
                        !rideState.hasActiveRoutes,
                    delay: const Duration(milliseconds: 220),
                    child: Padding(
                      padding: EdgeInsets.only(top: showBanner ? 8 : 0),
                      child: _GettingStartedCard(onClose: _closeTips),
                    ),
                  ),
                ],
              ),
            ),

            Positioned(
              left: 16,
              right: 16,
              child: SafeArea(
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Container(
                      decoration: BoxDecoration(
                        color: rideState.hasActiveRoutes
                            ? context.colors.surface.withValues(alpha: 0.54)
                            : context.colors.surface,
                        shape: BoxShape.circle,
                        boxShadow: [
                          BoxShadow(
                            color: context.colors.shadow.withValues(
                              alpha: 0.15,
                            ),
                            blurRadius: 8,
                            offset: const Offset(0, 2),
                          ),
                        ],
                      ),
                      child: Builder(
                        builder: (context) => IconButton(
                          icon: const Icon(Icons.menu, size: 24.0),
                          color: rideState.hasActiveRoutes
                              ? context.colors.surfaceMuted
                              : context.colors.accent,
                          onPressed: () {
                            if (rideState.hasActiveRoutes) return;
                            Scaffold.of(context).openDrawer();
                          },
                        ),
                      ),
                    ),
                    if (rideState.hasActiveRoutes)
                      Container(
                        decoration: BoxDecoration(
                          color: context.colors.surface,
                          shape: BoxShape.circle,
                          boxShadow: [
                            BoxShadow(
                              color: context.colors.shadow.withValues(
                                alpha: 0.15,
                              ),
                              blurRadius: 8,
                              offset: const Offset(0, 2),
                            ),
                          ],
                        ),
                        child: IconButton(
                          icon: const Icon(Icons.close, size: 24.0),
                          color: context.colors.textPrimary,
                          onPressed: () {
                            _showClearRoute(context);
                            _clearMapMarkers();
                          },
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Runs and clears a one time request left for home, such as an ad's
  /// schedule action. Called after a frame, never during build.
  void _runPendingHomeAction() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (takePendingHomeAction(ref) == AdScreen.schedule) {
        _scheduleRideBottomsheet();
      }
    });
  }

  void _scheduleRideBottomsheet() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => ScheduleFormBottomsheet(
        onConfirm: () {
          Navigator.of(context).pop();
        },
      ),
    );
  }

  void _clearMapMarkers() {
    if (!mounted) return;
    setState(() {
      markers = {};
      polylines = {};
    });
  }

  void _showClearRoute(BuildContext context) async {
    final rideState = ref.read(rideNotifierProvider);
    final shouldLogout = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(
          'Cancel ${rideState.rideType == RideType.delivery ? 'Delivery' : 'Ride'}',
          style: TextStyles.t3.copyWith(
            fontSize: FontSizes.s20,
            fontWeight: FontWeight.w600,
          ),
        ),
        content: Text(
          'Are you sure you want to cancel the ${rideState.rideType == RideType.delivery ? 'delivery' : 'ride'}?',
          style: TextStyles.h3.copyWith(
            fontSize: FontSizes.s14,
            color: context.colors.textSecondary,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(
              'No',
              style: TextStyles.t2.copyWith(
                fontSize: FontSizes.s16,
                color: context.colors.textSecondary,
              ),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(
              'Yes',
              style: TextStyles.t1.copyWith(
                fontSize: FontSizes.s16,
                color: context.colors.accent,
              ),
            ),
          ),
        ],
      ),
    );

    if (shouldLogout == true) {
      await _onMyLocationButtonPressed();
      ref.read(rideNotifierProvider.notifier).clearRoute();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _pinAnimController.dispose();
    _rideSub?.close();
    _userSub?.close();
    _nearbyGpsTimer?.cancel();
    _nearbySub?.close();
    _carMotion.dispose();
    _mapController?.dispose();
    super.dispose();
  }
}

/// The pickup pin in the middle of the map. The navy pin almost vanishes on
/// the dark map style, so dark uses the same pin with a light outline
/// (spec 0011, AC-8).
class _CenterPin extends StatelessWidget {
  const _CenterPin();

  @override
  Widget build(BuildContext context) {
    if (Theme.of(context).brightness == Brightness.dark) {
      // Padded for the outline; the tip lands where the plain pin's does.
      return Image.asset(AppAssets.pickupIconDark, width: 36, height: 53);
    }
    return Image.asset(AppAssets.pickupIcon, width: 31, height: 48);
  }
}

/// Shows or hides a Home overlay: slides down 12 px and fades in (ease out,
/// 220 ms), fades and collapses away (ease in, 180 ms). Instant with reduce
/// motion on.
class _HomeReveal extends StatefulWidget {
  const _HomeReveal({
    required this.visible,
    required this.child,
    this.delay = Duration.zero,
  });

  final bool visible;
  final Widget child;
  final Duration delay;

  @override
  State<_HomeReveal> createState() => _HomeRevealState();
}

class _HomeRevealState extends State<_HomeReveal>
    with SingleTickerProviderStateMixin {
  static const _enter = Duration(milliseconds: 220);
  static const _exit = Duration(milliseconds: 180);

  // The delay is the start of the animation itself (no timer to leak).
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: _enter + widget.delay,
    reverseDuration: _exit,
  );
  late final Animation<double> _curve = CurvedAnimation(
    parent: _c,
    curve: Interval(
      widget.delay.inMicroseconds / (_enter + widget.delay).inMicroseconds,
      1,
      curve: Curves.easeOut,
    ),
    reverseCurve: Curves.easeIn,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (widget.visible) _c.value = 1;
  }

  @override
  void didUpdateWidget(_HomeReveal old) {
    super.didUpdateWidget(old);
    if (old.visible == widget.visible) return;
    if (prefersLessMotion(context)) {
      _c.value = widget.visible ? 1 : 0;
    } else if (widget.visible) {
      _c.forward();
    } else {
      _c.reverse();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _curve,
      builder: (context, child) {
        if (_curve.value == 0) return const SizedBox.shrink();
        return ClipRect(
          child: Align(
            alignment: Alignment.topCenter,
            heightFactor: _c.status == AnimationStatus.reverse
                ? _curve.value
                : 1,
            child: Opacity(
              opacity: _curve.value,
              child: Transform.translate(
                offset: Offset(0, -12 * (1 - _curve.value)),
                child: child,
              ),
            ),
          ),
        );
      },
      child: widget.child,
    );
  }
}

/// "Location is off" with a way to fix it (spec 0005). Replaces the old
/// "Location Permission Required" dialog.
class _LocationOffBanner extends StatelessWidget {
  const _LocationOffBanner({
    required this.servicesOff,
    required this.onOpenSettings,
    required this.onClose,
  });

  final bool servicesOff;
  final VoidCallback onOpenSettings;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: context.colors.surface,
      elevation: 3,
      shadowColor: context.colors.shadow.withValues(alpha: 0.2),
      borderRadius: BorderRadius.circular(16),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 4, 8),
        child: Row(
          children: [
            Icon(Icons.location_off, color: context.colors.warning, size: 22),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    servicesOff
                        ? 'Location services are off on your phone.'
                        : 'Location is off. Turn it on to set your pickup faster.',
                    style: TextStyles.t2.copyWith(
                      fontSize: 15,
                      color: context.colors.textPrimary,
                    ),
                  ),
                  TextButton(
                    onPressed: onOpenSettings,
                    style: TextButton.styleFrom(
                      padding: EdgeInsets.zero,
                      minimumSize: const Size(48, 44),
                      alignment: Alignment.centerLeft,
                      foregroundColor: context.colors.accent,
                      textStyle: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    child: Text(
                      servicesOff ? 'Open Settings' : 'Turn on in Settings',
                    ),
                  ),
                ],
              ),
            ),
            IconButton(
              icon: const Icon(Icons.close, size: 20),
              tooltip: 'Close',
              color: context.colors.textSecondary,
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              onPressed: onClose,
            ),
          ],
        ),
      ),
    );
  }
}

/// Three light tips for a new rider (spec 0004). Closing it is for good.
class _GettingStartedCard extends StatelessWidget {
  const _GettingStartedCard({required this.onClose});

  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    Widget tip(String icon, String bold, String rest) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          ImageIcon(AssetImage(icon), size: 20, color: context.colors.accent),
          const SizedBox(width: 12),
          Expanded(
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: bold,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  TextSpan(text: rest),
                ],
              ),
              style: TextStyles.t2.copyWith(
                fontSize: 15,
                height: 1.35,
                color: context.colors.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );

    return Material(
      color: context.colors.surface,
      elevation: 3,
      shadowColor: context.colors.shadow.withValues(alpha: 0.2),
      borderRadius: BorderRadius.circular(16),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 4, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text(
                      'Getting started',
                      style: TextStyles.t1.copyWith(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        color: context.colors.textPrimary,
                      ),
                    ),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close, size: 20),
                  tooltip: 'Close tips',
                  color: context.colors.textSecondary,
                  constraints: const BoxConstraints(
                    minWidth: 48,
                    minHeight: 48,
                  ),
                  onPressed: onClose,
                ),
              ],
            ),
            tip(
              AppAssets.pinIcon,
              'Tap "Where to?"',
              ' and pick your drop off.',
            ),
            tip(
              AppAssets.rideIcon,
              'Choose your ride',
              ': on your own, shared to pay less, or send a package.',
            ),
            tip(
              AppAssets.walletIcon,
              'Pay and track',
              ' your driver live on the map.',
            ),
          ],
        ),
      ),
    );
  }
}
