import 'dart:async';

import 'package:drup/core/widgets/custom_button.dart';
import 'package:drup/core/widgets/permission_explainer_sheet.dart';
import 'package:drup/features/ads/model/ad.dart';
import 'package:drup/features/ads/ui/ad_slot.dart';
import 'package:drup/features/drivers/ui/widgets/accepted_rides_sheet.dart';
import 'package:drup/features/drivers/provider/identity_notifier.dart';
import 'package:drup/features/drivers/ui/widgets/driver_app_drawer.dart';
import 'package:drup/features/drivers/ui/widgets/identity_widgets.dart';
import 'package:drup/features/drivers/ui/widgets/incoming_ride_popup.dart';
import 'package:drup/features/drivers/ui/widgets/ride_detail_sheet.dart';
import 'package:drup/resources/app_assets.dart';
import 'package:drup/resources/app_dimen.dart';
import 'package:drup/core/notifications/push_notifications.dart';
import 'package:drup/router/app_routes.dart';
import 'package:drup/theme/app_colors.dart';
import 'package:drup/theme/app_style.dart';
import 'package:drup/utils/convert_util.dart';
import 'package:drup/utils/extension.dart';
import 'package:drup/utils/util_functions.dart';
import 'package:flutter/material.dart';
import 'package:drup/features/drivers/model/ride_status_label.dart';
import 'package:flutter/services.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gap/gap.dart';
import 'package:go_router/go_router.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import '../../provider/driver_notifier.dart';
import '../../model/rider_pins.dart';
import '../../../../network/socket_models.dart';
import '../../../passenger/model/location_model.dart';
import '../../../../core/utils/map_helper.dart';
import '../../../../data/services/location_service.dart';
import '../../../../di/providers.dart';
import 'package:drup/theme/map_style.dart';
import '../../../../core/animation/fade_rise.dart';
import '../../../../core/animation/reduce_motion.dart';
import '../../../../core/utils/car_motion.dart';
import '../../model/driver_route_planner.dart';
import '../../model/follow_camera_gate.dart';
import '../../model/driver_route_tracker.dart';
import '../../model/route_geometry.dart';
import '../../provider/driver_route_notifier.dart';
import '../widgets/driver_route_bits.dart';

/// The waiting card carries an ad only while the driver is online with
/// nothing waiting, accepted or under way, and drops it the moment a request
/// arrives (spec 0010, AC-11).
bool showDriverWaitingAd(DriverState state) =>
    state.isOnline &&
    state.activeRide == null &&
    state.nearbyRides.isEmpty &&
    state.acceptedRides.isEmpty;

class DriverHomeScreen extends ConsumerStatefulWidget {
  const DriverHomeScreen({super.key});

  @override
  ConsumerState<DriverHomeScreen> createState() => _DriverHomeScreenState();
}

class _DriverHomeScreenState extends ConsumerState<DriverHomeScreen> {
  /// Reloads the BVN or NIN banner when an approve, reject or limit push
  /// arrives while the app is open (spec 0005, AC-4, AC-9).
  StreamSubscription<RemoteMessage>? _identityPushes;

  /// Reloads the banner when the app comes back to the front: an approve or
  /// reject push that arrived in the background never reaches [onMessage]
  /// (spec 0005, AC-4).
  AppLifecycleListener? _lifecycle;

  // ── The rider's live spot on the way to pickup (spec 0004) ──
  final _riderPins = RiderPins();
  StreamSubscription<RiderLocation>? _riderLocationSub;
  Timer? _riderPinsTimer;
  LiveMapIcon? _riderIcon;

  /// The map's location dot asks for location by itself on iPhone, so it
  /// stays off until permission is granted (spec 0005).
  bool _locationAllowed = false;

  void _checkLocationAllowed() {
    ref.read(locationServiceProvider).hasPermission().then((ok) {
      if (mounted && ok != _locationAllowed) _setLocationAllowed(ok);
    });
  }

  /// Keeps the map's dot and the driver's route in step with the permission
  /// (spec 0006, AC-10).
  void _setLocationAllowed(bool ok) {
    setState(() => _locationAllowed = ok);
    ref.read(driverRouteProvider.notifier).setLocationAllowed(ok);
  }

  // ── The route to the current stop and the follow camera (spec 0006) ──
  /// The camera follows the driver, heading up, while a route shows (AC-6),
  /// until the driver moves the map themselves (AC-7).
  final _followGate = FollowCameraGate();
  bool get _following => _followGate.following;

  /// The follow camera's last bearing, kept while the driver is slow so the
  /// map doesn't spin (AC-6).
  double? _bearing;
  String? _legKey;
  late final CarMotion _carMotion = CarMotion(
    onTick: () {
      if (mounted) setState(() {});
    },
  );
  LiveMapIcon? _carIcon;

  GoogleMapController? _mapController;

  /// The camera's latest position, so a chip tap keeps its tilt and heading.
  CameraPosition? _camera;
  bool _hasCenteredOnDriver = false;
  BitmapDescriptor? _myLocationIcon;
  // The same pin with a light outline, so it stands out on the dark map.
  BitmapDescriptor? _myLocationIconDark;

  void _onMapCreated(GoogleMapController controller) {
    _mapController = controller;
    _animateToDriverLocation();
  }

  /// Animate to the driver's current location once (first time map + location
  /// are both available).
  void _animateToDriverLocation() {
    if (_hasCenteredOnDriver || _mapController == null) return;
    // While a route shows, the follow camera owns the map (AC-6).
    if (_routeActive(ref.read(driverRouteProvider))) return;
    final loc = ref.read(driverNotifierProvider).currentLocation;
    if (loc != null) {
      _hasCenteredOnDriver = true;
      _mapController!.animateCamera(
        CameraUpdate.newCameraPosition(
          CameraPosition(target: loc.latLng, zoom: 15),
        ),
      );
    }
  }

  @override
  void initState() {
    super.initState();
    _checkLocationAllowed();
    _lifecycle = AppLifecycleListener(
      onResume: () {
        if (!mounted) return;
        ref.read(identityNotifierProvider.notifier).refresh();
        // Coming back from Google Maps fetches the route once (AC-5).
        ref.read(driverRouteProvider.notifier).setInFront(true);
        // A multi stop job may have changed while away (spec 0007, AC-10).
        final active = ref.read(driverNotifierProvider).activeRide;
        final stops = active?['deliveryStops'];
        final id = (active?['_id'] ?? active?['id'])?.toString();
        if (id != null && stops is List && stops.isNotEmpty) {
          ref.read(driverNotifierProvider.notifier).refreshActiveRide(id);
        }
      },
      onPause: () {
        if (mounted) ref.read(driverRouteProvider.notifier).setInFront(false);
      },
    );
    // The driver's own vehicle: motorcycle, car, SUV or van (spec 0006, AC-6).
    ref.listenManual<String?>(
      driverNotifierProvider.select((s) => s.driver?.vehicle?.type),
      (_, type) => MapHelper.vehicleIcon(type).then((icon) {
        if (mounted) setState(() => _carIcon = icon);
      }),
      fireImmediately: true,
    );

    MapHelper.riderIcon().then((icon) {
      if (mounted) setState(() => _riderIcon = icon);
    });
    _riderLocationSub = ref.read(socketClientProvider).onRiderLocation.listen((
      location,
    ) {
      _riderPins.add(location);
      if (mounted) setState(() {});
    });
    // A spot older than 60 seconds gives way to the pickup point (AC-5).
    _riderPinsTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (!mounted) return;
      final ride = ref.read(driverNotifierProvider).activeRide;
      if (RiderPins.waitingStatuses.contains(ride?['status']?.toString())) {
        setState(() {});
      }
    });

    // Load custom location icon
    BitmapDescriptor.asset(
      const ImageConfiguration(size: Size(31, 48)),
      AppAssets.pickupIcon,
    ).then((icon) {
      if (!mounted) return;
      setState(() => _myLocationIcon = icon);
    });
    BitmapDescriptor.asset(
      const ImageConfiguration(size: Size(36, 53)),
      AppAssets.pickupIconDark,
    ).then((icon) {
      if (!mounted) return;
      setState(() => _myLocationIconDark = icon);
    });

    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(driverNotifierProvider.notifier).registerDeviceToken();
      // Free rides used and the BVN or NIN status, for the banner (spec 0005).
      ref.read(identityNotifierProvider.notifier).refresh();
      try {
        _identityPushes = FirebaseMessaging.onMessage.listen((message) {
          final type = '${message.data['type'] ?? ''}';
          if (mounted && type.startsWith('identity_')) {
            ref.read(identityNotifierProvider.notifier).refresh();
          }
        });
      } catch (e) {
        // Firebase may be unavailable (tests, a failed start): the banner
        // still reloads on the next ride or visit.
        debugPrint('Identity push listener not started: $e');
      }
      // If already online, fetch active ride
      if (ref.read(driverNotifierProvider).isOnline) {
        ref.read(driverNotifierProvider.notifier).fetchActiveRide();
      }
      // One sheet at a time: notifications first (the location sheets
      // below don't wait), then the driver's current location.
      _askForNotifications().then((_) {
        if (mounted) _initializeLocation();
      });
    });
  }

  /// First driver Home: notifications, so ride requests, calls from riders
  /// and missed call notices reach this phone, even for a driver who never
  /// applied on it (spec 0005 explainer, spec 0009 AC-11). Once per phone.
  Future<void> _askForNotifications() async {
    if (!mounted) return;
    await maybeAskForNotifications(
      context,
      ref.read(userRepositoryProvider),
      title: "Don't miss a ride or a call",
      line:
          "We'll tell you about new ride requests, ring you when a passenger calls, and show calls you missed.",
      onAllowed: ref.read(driverNotifierProvider.notifier).registerDeviceToken,
    );
  }

  // ---------------------------------------------------------------------------
  // Location Permission
  // ---------------------------------------------------------------------------

  Future<void> _initializeLocation() async {
    final locationService = ref.read(locationServiceProvider);
    final permissionStatus = await locationService.checkPermissionStatus();

    if (!mounted) return;

    switch (permissionStatus) {
      case LocationPermissionStatus.granted:
        await _fetchCurrentLocation();
        break;
      case LocationPermissionStatus.denied:
      case LocationPermissionStatus.notDetermined:
        _showLocationPermissionSheet();
        break;
      case LocationPermissionStatus.deniedForever:
        _showOpenSettingsSheet(isAppSettings: true);
        break;
      case LocationPermissionStatus.serviceDisabled:
        _showOpenSettingsSheet(isAppSettings: false);
        break;
    }
  }

  /// Going offline always works. Going online needs location, so without it
  /// say why (with a button to the right settings) instead of doing nothing.
  Future<void> _toggleOnline(bool isOnline) async {
    final notifier = ref.read(driverNotifierProvider.notifier);
    if (isOnline) {
      await notifier.toggleAvailability();
      return;
    }
    // Payout details first (spec 0003, AC-8). A failed check never blocks:
    // the server's own go online rules still apply.
    final checked = await notifier.fetchBankAccount();
    if (!mounted) return;
    if (checked && ref.read(driverNotifierProvider).bankAccount == null) {
      _showPayoutFirstSheet();
      return;
    }
    final status = await ref
        .read(locationServiceProvider)
        .checkPermissionStatus();
    if (!mounted) return;
    switch (status) {
      case LocationPermissionStatus.granted:
        await notifier.toggleAvailability();
      case LocationPermissionStatus.denied:
      case LocationPermissionStatus.notDetermined:
        _showLocationPermissionSheet();
      case LocationPermissionStatus.deniedForever:
        _showOpenSettingsSheet(isAppSettings: true);
      case LocationPermissionStatus.serviceDisabled:
        _showOpenSettingsSheet(isAppSettings: false);
    }
  }

  /// Asks for a bank account before going online; the driver stays offline.
  void _showPayoutFirstSheet() {
    final reduceMotion = prefersLessMotion(context);
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      sheetAnimationStyle: AnimationStyle(
        curve: Curves.easeOut,
        reverseCurve: Curves.easeIn,
        duration: reduceMotion
            ? Duration.zero
            : const Duration(milliseconds: 220),
        reverseDuration: reduceMotion
            ? Duration.zero
            : const Duration(milliseconds: 180),
      ),
      builder: (sheetContext) => Container(
        padding: const EdgeInsets.fromLTRB(24, 12, 24, 16),
        decoration: BoxDecoration(
          color: sheetContext.colors.surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
        ),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: sheetContext.colors.divider,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const Gap(24),
              Container(
                width: 72,
                height: 72,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: sheetContext.colors.accent.withValues(alpha: 0.1),
                ),
                alignment: Alignment.center,
                child: ImageIcon(
                  const AssetImage(AppAssets.bankIcon),
                  size: 32,
                  color: sheetContext.colors.accent,
                ),
              ),
              const Gap(20),
              Text(
                'Add payout details first',
                textAlign: TextAlign.center,
                style: TextStyles.h2.copyWith(
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                  color: sheetContext.colors.textPrimary,
                ),
              ),
              const Gap(8),
              Text(
                'We need your bank account before you go online, so we can pay you.',
                textAlign: TextAlign.center,
                style: TextStyles.t2.copyWith(
                  fontSize: 16,
                  height: 1.45,
                  color: sheetContext.colors.textSecondary,
                ),
              ),
              const Gap(24),
              CustomButton(
                text: 'Add bank account',
                onPressed: () {
                  Navigator.pop(sheetContext);
                  context.push(AppRoutes.bankDetailRoute);
                },
              ),
              const Gap(4),
              SizedBox(
                width: double.infinity,
                height: 48,
                child: TextButton(
                  onPressed: () => Navigator.pop(sheetContext),
                  child: Text(
                    'Not now',
                    style: TextStyles.t2.copyWith(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: sheetContext.colors.textSecondary,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _fetchCurrentLocation() async {
    try {
      final locationService = ref.read(locationServiceProvider);
      final location = await locationService.getCurrentLocation();
      if (location != null) {
        if (!_locationAllowed && mounted) _setLocationAllowed(true);
        ref.read(driverNotifierProvider.notifier).updateLocation(location);
        _animateToDriverLocation();
      }
    } catch (_) {
      // Silently fail — location will be retried when going online
    }
  }

  void _showLocationPermissionSheet() {
    final locationService = ref.read(locationServiceProvider);

    showModalBottomSheet(
      context: context,
      isDismissible: true,
      enableDrag: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => Container(
        padding: const EdgeInsets.all(24.0),
        decoration: BoxDecoration(
          color: context.colors.surface,
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: context.colors.divider,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(height: 24),
              Container(
                width: 80,
                height: 80,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: context.colors.info.withValues(alpha: 0.1),
                ),
                child: Icon(
                  Icons.location_on,
                  size: 40,
                  color: context.colors.info,
                ),
              ),
              const SizedBox(height: 24),
              const Text(
                'Enable Location',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 12),
              Text(
                'You need to share your location to go online and receive nearby ride requests.',
                style: TextStyle(
                  fontSize: 14,
                  color: context.colors.textSecondary,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 24),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: () async {
                    final granted = await locationService.requestPermission();
                    if (!context.mounted) return;
                    if (granted) {
                      Navigator.pop(context);
                    } else {
                      final permStatus = await locationService
                          .checkPermissionStatus();
                      if (!context.mounted) return;
                      if (permStatus ==
                          LocationPermissionStatus.deniedForever) {
                        Navigator.pop(context);
                        _showOpenSettingsSheet(isAppSettings: true);
                      }
                    }
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: context.colors.info,
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: Text(
                    'Enable Location',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: context.colors.onAccent,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: Text(
                  'Skip for now',
                  style: TextStyle(
                    fontSize: 14,
                    color: context.colors.textSecondary,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ).then((_) {
      // After sheet is dismissed, try fetching location
      _fetchCurrentLocation();
    });
  }

  void _showOpenSettingsSheet({required bool isAppSettings}) {
    final locationService = ref.read(locationServiceProvider);

    showModalBottomSheet(
      context: context,
      isDismissible: true,
      enableDrag: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => Container(
        padding: const EdgeInsets.all(24.0),
        decoration: BoxDecoration(
          color: context.colors.surface,
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: context.colors.divider,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(height: 24),
              Container(
                width: 80,
                height: 80,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: context.colors.info.withValues(alpha: 0.1),
                ),
                child: Icon(
                  isAppSettings ? Icons.settings : Icons.location_off,
                  size: 40,
                  color: context.colors.info,
                ),
              ),
              const SizedBox(height: 24),
              Text(
                isAppSettings
                    ? 'Location Permission Required'
                    : 'Location Services Disabled',
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w600,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 12),
              Text(
                isAppSettings
                    ? 'Location is turned off for Drup. Open settings and allow location to go online.'
                    : 'Turn on location on your phone to go online and receive ride requests.',
                style: TextStyle(
                  fontSize: 14,
                  color: context.colors.textSecondary,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 24),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: () async {
                    Navigator.pop(context);
                    if (isAppSettings) {
                      await locationService.openAppSettings();
                    } else {
                      await locationService.openLocationSettings();
                    }
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: context.colors.info,
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: Text(
                    'Open Settings',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: context.colors.onAccent,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: Text(
                  'Maybe Later',
                  style: TextStyle(
                    fontSize: 14,
                    color: context.colors.textSecondary,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Helpers
  // ---------------------------------------------------------------------------

  /// The rider's live spot(s), or the pickup point when none (spec 0004).
  RiderPinsView _riderPinsView(Map<String, dynamic>? ride) {
    final pickup = ride?['pickup'];
    return _riderPins.viewFor(
      ride,
      pickup is Map<String, dynamic> ? _extractCoords(pickup) : null,
    );
  }

  Set<Marker> _buildMarkers(
    DriverState driverState,
    RiderPinsView riders, {
    required DriverRouteView route,
    required bool routing,
  }) {
    final markers = <Marker>{};

    // The turning car while routing (spec 0006, AC-6), else the pin below.
    final car = _carIcon;
    final carAt = _carMotion.positionOf('me');
    if (routing && car != null && carAt != null) {
      markers.add(
        MapHelper.createCarMarker(
          'driver_car',
          carAt,
          heading: _carMotion.headingOf('me'),
          icon: car,
        ),
      );
      // A shared trip's stop is a passenger's own spot, which has no pin yet.
      final stop = route.stop;
      if (stop != null && stop.passengerId != null) {
        markers.add(
          stop.isPickupSide
              ? MapHelper.createPickupMarker(stop.point, id: 'route_stop')
              : MapHelper.createDestinationMarker(stop.point, id: 'route_stop'),
        );
      }
    }

    // Driver location
    final loc = driverState.currentLocation;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final locationIcon = isDark
        ? (_myLocationIconDark ?? _myLocationIcon)
        : _myLocationIcon;
    if (!routing && loc != null && locationIcon != null) {
      markers.add(
        Marker(
          markerId: const MarkerId('driver_location'),
          position: loc.latLng,
          icon: locationIcon,
        ),
      );
    }

    // Active ride markers
    final active = driverState.activeRide;
    if (active != null) {
      _addRideMarkers(markers, active, prefix: 'active');
      final icon = _riderIcon;
      if (icon != null) {
        for (final pin in riders.pins) {
          markers.add(
            MapHelper.createRiderMarker(
              pin.id,
              pin.position,
              icon: icon,
              label: pin.label,
            ),
          );
        }
      }
    } else {
      // Nearby ride pickup markers
      for (final ride in driverState.nearbyRides) {
        final rideId = (ride['_id'] ?? ride['id'] ?? '').toString();
        _addPickupMarker(markers, ride, id: 'request_$rideId');
      }
    }

    return markers;
  }

  void _addRideMarkers(
    Set<Marker> markers,
    Map<String, dynamic> ride, {
    String prefix = '',
  }) {
    final pickup = ride['pickup'] is Map
        ? ride['pickup'] as Map<String, dynamic>
        : null;
    final dropoff = ride['dropoff'] is Map
        ? ride['dropoff'] as Map<String, dynamic>
        : null;

    if (pickup != null) {
      final coords = _extractCoords(pickup);
      if (coords != null) {
        markers.add(
          MapHelper.createPickupMarker(coords, id: '${prefix}_pickup'),
        );
      }
    }
    if (dropoff != null) {
      final coords = _extractCoords(dropoff);
      if (coords != null) {
        markers.add(
          MapHelper.createDestinationMarker(coords, id: '${prefix}_dropoff'),
        );
      }
    }
  }

  void _addPickupMarker(
    Set<Marker> markers,
    Map<String, dynamic> ride, {
    String id = 'pickup',
  }) {
    final pickup = ride['pickup'] is Map
        ? ride['pickup'] as Map<String, dynamic>
        : null;
    if (pickup == null) return;

    final coords = _extractCoords(pickup);
    if (coords != null) {
      markers.add(MapHelper.createPickupMarker(coords, id: id));
    }
  }

  /// Extract LatLng from a location map.
  /// Handles both `{ coordinates: { coordinates: [lng, lat] } }` (API format)
  /// and `{ coordinates: [lng, lat] }` (socket format).
  LatLng? _extractCoords(Map<String, dynamic> location) {
    final coordsField = location['coordinates'];
    if (coordsField is Map) {
      final list = coordsField['coordinates'];
      if (list is List && list.length >= 2) {
        return LatLng((list[1] as num).toDouble(), (list[0] as num).toDouble());
      }
    }
    if (coordsField is List && coordsField.length >= 2) {
      return LatLng(
        (coordsField[1] as num).toDouble(),
        (coordsField[0] as num).toDouble(),
      );
    }
    return null;
  }

  // ---------------------------------------------------------------------------
  // Build
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final driverState = ref.watch(driverNotifierProvider);
    final isOnline = driverState.isOnline;
    final activeRide = driverState.activeRide;
    final nearbyRides = driverState.nearbyRides;
    final acceptedRides = driverState.acceptedRides;
    final loc = driverState.currentLocation;
    final showWaitingAd = showDriverWaitingAd(driverState);
    // The BVN or NIN banner sits on top of the bottom card (spec 0005, AC-4),
    // so the buttons above that card move up by its height.
    final showIdentityBanner = ref.watch(
      identityNotifierProvider.select((s) => s.identity?.bannerText != null),
    );
    final bannerLift = showIdentityBanner ? _identityBannerLift : 0.0;

    // A finished ride changes the free rides count: reload it.
    ref.listen(driverNotifierProvider.select((s) => s.activeRide != null), (
      wasOnRide,
      onRide,
    ) {
      if (wasOnRide == true && !onRide) {
        ref.read(identityNotifierProvider.notifier).refresh();
      }
    });

    // The route to the current stop (spec 0006).
    final route = ref.watch(driverRouteProvider);
    final routing = _routeActive(route);
    ref.listen(driverRouteProvider, _onRouteChanged);
    ref.listen(
      driverNotifierProvider.select((s) => s.currentLocation),
      (_, _) => _followDriver(),
    );

    // Center on driver once location arrives (if map was ready first)
    if (!_hasCenteredOnDriver && loc != null) {
      _animateToDriverLocation();
    }
    final riders = _riderPinsView(activeRide);
    final markers = _buildMarkers(
      driverState,
      riders,
      route: route,
      routing: routing,
    );

    return Scaffold(
      resizeToAvoidBottomInset: false,
      extendBody: true,
      extendBodyBehindAppBar: true,
      drawer: const DriverAppDrawer(),
      body: AnnotatedRegion<SystemUiOverlayStyle>(
        value: context.statusBarStyle,
        child: Stack(
          children: [
            // ── Map ──
            // A finger on the map marks the next camera move as the driver's
            // own, which stops following (spec 0006, AC-7).
            Listener(
              onPointerDown: (_) => _followGate.pointerDown(),
              onPointerUp: (_) => _followGate.pointerUp(),
              onPointerCancel: (_) => _followGate.pointerUp(),
              child: GoogleMap(
                style: ref.mapStyle(context),
                mapType: MapType.normal,
                onMapCreated: _onMapCreated,
                onCameraMove: (position) => _camera = position,
                onCameraMoveStarted: () {
                  if (_followGate.cameraMoveStarted(routing: routing)) {
                    setState(() {});
                  }
                },
                initialCameraPosition: CameraPosition(
                  target: loc?.latLng ?? const LatLng(6.5244, 3.3792),
                  zoom: 14,
                ),
                markers: markers,
                polylines: driverRoutePolylines(
                  route,
                  driver: loc?.latLng,
                  dashColor: context.colors.textSecondary,
                ),
                // The turning car stands in for the dot while routing (AC-6).
                myLocationEnabled: _locationAllowed && !routing,
                myLocationButtonEnabled: false,
                zoomControlsEnabled: false,
                padding: EdgeInsets.only(
                  bottom: (activeRide != null ? 220 : 80) + bannerLift,
                ),
              ),
            ),

            // ── Top bar: menu + toggle ──
            _buildTopBar(isOnline, driverState.isLoading),

            // ── Incoming ride pop-in cards (max 2, slide from top) ──
            if (isOnline && activeRide == null && nearbyRides.isNotEmpty)
              IncomingRidePopups(
                rides: nearbyRides,
                onTap: _showRideDetail,
                onDismiss: (_) {},
                onNewRides: _ringForNewRides,
                onRingStop: PushNotifications.stopRing,
              ),

            // ── Bottom content ──
            // No vehicle type on record: no ride can match, say how to fix it
            // (spec 0002, AC-8).
            // The pickup point chip and the map buttons ride in the same column
            // as the banner and card, so a taller banner or card never covers
            // them (spec 0004, AC-5).
            _withIdentityBanner(
              above: _buildAboveCard(
                riders: riders,
                fabs: [
                  // Queued rides for later (only while waiting).
                  if (isOnline &&
                      activeRide == null &&
                      acceptedRides.isNotEmpty)
                    _buildAcceptedRidesFab(acceptedRides),
                  // While following, there is no My location button; after
                  // the driver moves the map, Recenter brings it back
                  // (spec 0006, AC-7).
                  if (routing && !_following)
                    _buildRecenterButton()
                  // While the waiting card may carry an ad, the location
                  // button rides on that card instead.
                  else if (!routing && !showWaitingAd)
                    _buildMyLocationFab(loc),
                ],
              ),
              driverState.driver != null &&
                      (driverState.driver!.vehicle?.type ?? '').isEmpty
                  ? _buildNoVehicleTypeCard()
                  : !isOnline
                  ? _buildOfflineBanner()
                  : activeRide != null
                  ? _buildActiveRideCard(activeRide, route: route, driver: loc)
                  : _buildWaitingIndicator(
                      nearbyRides.length,
                      showAd: showWaitingAd,
                      fab: showWaitingAd ? _buildMyLocationFab(loc) : null,
                    ),
            ),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Ride detail bottom sheet (from pop-in tap)
  // ---------------------------------------------------------------------------

  /// New ride cards while the app is in front ring and vibrate once
  /// (spec 0002, AC-10). In the background the push rings instead.
  void _ringForNewRides(List<Map<String, dynamic>> rides) {
    if (WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      return;
    }
    final pickup = rides.first['pickup'];
    final address = pickup is Map ? pickup['address']?.toString() : null;
    PushNotifications.ringNewRide(
      body: rides.length > 1
          ? '${rides.length} new ride requests near you'
          : 'Pickup: ${address ?? 'near you'}',
    );
  }

  void _showRideDetail(Map<String, dynamic> ride) {
    final rideId = (ride['_id'] ?? ride['id'] ?? '').toString();

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) =>
          _RideDetailSheetWrapper(ride: ride, rideId: rideId, ref: ref),
    );
  }

  // ---------------------------------------------------------------------------
  // Accepted rides FAB with badge
  // ---------------------------------------------------------------------------

  Widget _buildAcceptedRidesFab(List<Map<String, dynamic>> acceptedRides) {
    return GestureDetector(
      onTap: () => _showAcceptedRidesSheet(acceptedRides),
      child: Container(
        width: 52,
        height: 52,
        decoration: BoxDecoration(
          color: context.colors.accent,
          shape: BoxShape.circle,
          boxShadow: [
            BoxShadow(
              color: context.colors.accent.withValues(alpha: 0.3),
              blurRadius: 12,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Stack(
          alignment: Alignment.center,
          children: [
            Icon(Icons.drive_eta, color: context.colors.onAccent, size: 24),
            Positioned(
              top: 4,
              right: 4,
              child: Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: context.colors.error,
                  shape: BoxShape.circle,
                ),
                child: Text(
                  '${acceptedRides.length}',
                  style: TextStyles.t2.copyWith(
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    color: context.colors.onAccent,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showAcceptedRidesSheet(List<Map<String, dynamic>> rides) {
    AcceptedRidesSheet.show(
      context,
      rides: rides,
      onStart: (ride) {
        final rideId = (ride['_id'] ?? ride['id'] ?? '').toString();
        ref.read(driverNotifierProvider.notifier).startAcceptedRide(rideId);
      },
    );
  }

  // ---------------------------------------------------------------------------
  // Top bar (menu + toggle)
  // ---------------------------------------------------------------------------

  Widget _buildTopBar(bool isOnline, bool isLoading) {
    return Positioned(
      left: 16,
      right: 16,
      child: SafeArea(
        child: Row(
          children: [
            // Menu
            Container(
              decoration: BoxDecoration(
                color: context.colors.surface,
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color: context.colors.shadow.withValues(alpha: 0.12),
                    blurRadius: 8,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: Builder(
                builder: (ctx) => IconButton(
                  icon: const Icon(Icons.menu, size: 22),
                  color: context.colors.textPrimary,
                  onPressed: () => Scaffold.of(ctx).openDrawer(),
                ),
              ),
            ),
            const Spacer(),
            // Online toggle
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
              decoration: BoxDecoration(
                color: context.colors.surface,
                borderRadius: BorderRadius.circular(30),
                boxShadow: [
                  BoxShadow(
                    color: context.colors.shadow.withValues(alpha: 0.12),
                    blurRadius: 8,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Gap(8),
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: isOnline
                          ? context.colors.success
                          : context.colors.error,
                    ),
                  ),
                  const Gap(6),
                  Text(
                    isOnline ? 'Online' : 'Offline',
                    style: TextStyles.t2.copyWith(
                      fontSize: FontSizes.s14,
                      fontWeight: FontWeight.w600,
                      color: context.colors.textPrimary,
                    ),
                  ),
                  SizedBox(
                    height: 30,
                    child: Switch(
                      value: isOnline,
                      onChanged: isLoading
                          ? null
                          : (_) => _toggleOnline(isOnline),
                      activeThumbColor: context.colors.success,
                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Offline banner
  // ---------------------------------------------------------------------------

  /// Roughly the banner's height plus its gap, to lift the map buttons.
  static const double _identityBannerLift = 64;

  /// Puts the BVN or NIN banner just above a bottom card (spec 0005, AC-4).
  /// Every bottom card is a [Positioned] at the bottom holding a [SafeArea];
  /// the card keeps its own bottom inset and drops the top one, which would
  /// otherwise open a gap under the banner.
  ///
  /// A card that is not a [Positioned] (say, one wrapped in another widget)
  /// would lose the banner, so debug builds stop here to make that loud.
  /// The row that sits just above the banner and card: the "Showing pickup
  /// point" chip on the left, the map buttons stacked on the right.
  Widget? _buildAboveCard({
    required RiderPinsView riders,
    required List<Widget> fabs,
  }) {
    final showPickupChip = riders.showingPickupPoint;
    if (!showPickupChip && fabs.isEmpty) return null;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: showPickupChip
                  ? _PickupPointChip(
                      onTap: () => _showPickupPoint(riders.pins.first.position),
                    )
                  : null,
            ),
          ),
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final (i, fab) in fabs.indexed) ...[
                if (i > 0) const SizedBox(height: 12),
                fab,
              ],
            ],
          ),
        ],
      ),
    );
  }

  ///
  /// [above] sits on top of the banner, moving with it and the card. A card
  /// placed flush to the screen edge keeps its own 16 margin inside, so
  /// [above] gets the same inset to line up with it.
  Widget _withIdentityBanner(Widget card, {Widget? above}) {
    assert(
      card is Positioned,
      'Bottom cards must be a Positioned for the BVN or NIN banner to show.',
    );
    if (card is! Positioned) return card;
    return Positioned(
      left: card.left,
      right: card.right,
      bottom: card.bottom,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (above != null)
            Padding(
              padding: EdgeInsets.symmetric(
                horizontal: (card.left ?? 0) == 0 ? 16 : 0,
              ),
              child: above,
            ),
          const IdentityBanner(bottomGap: 8),
          MediaQuery.removePadding(
            context: context,
            removeTop: true,
            child: card.child,
          ),
        ],
      ),
    );
  }

  Widget _buildNoVehicleTypeCard() {
    return Positioned(
      left: 16,
      right: 16,
      bottom: 20,
      child: SafeArea(
        child: Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: context.colors.surface,
            borderRadius: BorderRadius.circular(Corners.c20),
            boxShadow: [
              BoxShadow(
                color: context.colors.shadow.withValues(alpha: 0.10),
                blurRadius: 12,
                offset: const Offset(0, -2),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.directions_car_outlined,
                size: 36,
                color: context.colors.textHint,
              ),
              const Gap(10),
              Text(
                'Add your vehicle type to get ride requests.',
                style: TextStyles.t1.copyWith(
                  fontSize: FontSizes.s16,
                  fontWeight: FontWeight.w700,
                ),
                textAlign: TextAlign.center,
              ),
              const Gap(16),
              SizedBox(
                width: double.infinity,
                height: 48,
                child: ElevatedButton(
                  onPressed: () => context.push(AppRoutes.vehicleInfoRoute),
                  child: const Text('Add vehicle type'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildOfflineBanner() {
    return Positioned(
      left: 16,
      right: 16,
      bottom: 20,
      child: SafeArea(
        child: Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: context.colors.surface,
            borderRadius: BorderRadius.circular(Corners.c20),
            boxShadow: [
              BoxShadow(
                color: context.colors.shadow.withValues(alpha: 0.10),
                blurRadius: 12,
                offset: const Offset(0, -2),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.wifi_off_rounded,
                size: 36,
                color: context.colors.textHint,
              ),
              const Gap(10),
              Text(
                'You\'re offline',
                style: TextStyles.t1.copyWith(
                  fontSize: FontSizes.s18,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const Gap(4),
              Text(
                'Go online to start receiving ride requests.',
                style: TextStyles.t2.copyWith(
                  fontSize: FontSizes.s14,
                  color: context.colors.textSecondary,
                ),
                textAlign: TextAlign.center,
              ),
              const Gap(16),
              SizedBox(
                width: double.infinity,
                height: 50,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: context.colors.accent,
                    foregroundColor: context.colors.onAccent,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(Corners.c10),
                    ),
                  ),
                  onPressed: () => _toggleOnline(false),
                  child: Text(
                    'Go Online',
                    style: TextStyles.btnStyle.copyWith(
                      fontSize: FontSizes.s16,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Waiting indicator (online but no rides)
  // ---------------------------------------------------------------------------

  Widget _buildMyLocationFab(LocationModel? loc) {
    return FloatingActionButton.small(
      heroTag: 'myLoc',
      backgroundColor: context.colors.surface,
      onPressed: () {
        if (loc != null && _mapController != null) {
          _mapController!.animateCamera(CameraUpdate.newLatLng(loc.latLng));
        }
      },
      child: Icon(
        Icons.my_location,
        color: context.colors.textPrimary,
        size: 20,
      ),
    );
  }

  /// Pop-ups close after 30 seconds, but the request stays open until a driver
  /// takes it. With requests waiting, this card counts them and opens the full
  /// list, so a missed pop-up is never lost.
  Widget _buildWaitingIndicator(
    int waiting, {
    required bool showAd,
    Widget? fab,
  }) {
    final hasRequests = waiting > 0;
    return Positioned(
      left: 16,
      right: 16,
      bottom: 0,
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            if (fab != null) ...[fab, const Gap(12)],
            _buildWaitingCard(
              waiting,
              hasRequests: hasRequests,
              showAd: showAd,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildWaitingCard(
    int waiting, {
    required bool hasRequests,
    required bool showAd,
  }) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: hasRequests
          ? () => context.push(AppRoutes.driverRideRequestsRoute)
          : null,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
        decoration: BoxDecoration(
          color: context.colors.surface,
          borderRadius: const BorderRadius.vertical(
            top: Radius.circular(Corners.c20),
          ),
          boxShadow: [
            BoxShadow(
              color: context.colors.shadow.withValues(alpha: 0.10),
              blurRadius: 12,
              offset: const Offset(0, -2),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Ad slot (spec 0010): only while waiting with nothing to do.
            if (showAd)
              const AdSlot(
                placement: AdPlacement.driverWaiting,
                padding: EdgeInsets.only(bottom: 12),
              ),
            Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: context.colors.accent.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    Icons.explore_outlined,
                    color: context.colors.accent,
                    size: 22,
                  ),
                ),
                const Gap(14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        hasRequests
                            ? '$waiting ride request${waiting == 1 ? '' : 's'} waiting'
                            : 'Nearby rides will show here',
                        style: TextStyles.t1.copyWith(
                          fontSize: FontSizes.s16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const Gap(2),
                      Text(
                        hasRequests
                            ? 'Tap to see them all'
                            : 'You\'ll be notified when a request comes in.',
                        style: TextStyles.t2.copyWith(
                          fontSize: 12,
                          color: context.colors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                if (hasRequests)
                  Icon(
                    Icons.chevron_right,
                    color: context.colors.textSecondary,
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Active ride card
  // ---------------------------------------------------------------------------

  Widget _buildActiveRideCard(
    Map<String, dynamic> ride, {
    required DriverRouteView route,
    required LocationModel? driver,
  }) {
    final status = (ride['status'] ?? '').toString().toLowerCase();
    // Time and distance left, "You're at…", or why there is no route
    // (spec 0006, AC-4, AC-9, AC-10).
    final passengers = ride['passengers'];
    final routeText = driverRouteText(
      route,
      driver: driver?.latLng,
      shared: passengers is List && passengers.isNotEmpty,
    );
    final routeWarning =
        route.locationOff || route.status == DriverRouteStatus.failed;
    final stop = route.stop;

    Future<void> openDetail() async {
      await context.push(AppRoutes.driverRideDetailRoute, extra: ride);
      // Picked up or dropped off on the detail screen: reload the statuses
      // so the route moves on (spec 0006, AC-3).
      final id = DriverRoutePlanner.rideId(ride);
      if (mounted && id.isNotEmpty) {
        unawaited(
          ref.read(driverNotifierProvider.notifier).refreshActiveRide(id),
        );
      }
    }

    final detailsButton = ElevatedButton(
      style: ElevatedButton.styleFrom(
        backgroundColor: context.colors.accent,
        foregroundColor: context.colors.onAccent,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Corners.c10),
        ),
      ),
      onPressed: openDetail,
      child: Text(
        'View Details',
        style: TextStyles.t2.copyWith(
          fontSize: FontSizes.s14,
          fontWeight: FontWeight.w600,
          color: context.colors.onAccent,
        ),
      ),
    );
    final rideType = (ride['rideType'] ?? ride['ride_type'] ?? '').toString();
    final isDelivery = rideType.toLowerCase() == 'delivery';

    final pickup = ride['pickup'] is Map
        ? ride['pickup'] as Map<String, dynamic>
        : <String, dynamic>{};
    final dropoff = ride['dropoff'] is Map
        ? ride['dropoff'] as Map<String, dynamic>
        : <String, dynamic>{};
    final pickupName = (pickup['name'] ?? pickup['address'] ?? 'Pickup')
        .toString();
    final dropoffName = (dropoff['name'] ?? dropoff['address'] ?? 'Dropoff')
        .toString();

    // Fare
    final fare = ride['fare'] is Map
        ? ride['fare'] as Map<String, dynamic>
        : null;
    final totalFare =
        fare?['totalFare'] ?? fare?['total_fare'] ?? ride['totalFare'] ?? 0;

    // Passenger
    final passenger = ride['passenger'] is Map
        ? ride['passenger'] as Map<String, dynamic>
        : (ride['user'] is Map ? ride['user'] as Map<String, dynamic> : null);
    final passengerName = passenger != null
        ? '${passenger['firstName'] ?? ''} ${passenger['lastName'] ?? ''}'
              .trim()
        : '';

    // Status label
    String statusLabel;
    switch (status) {
      case 'matched':
      case 'confirmed':
      case 'accepted':
        statusLabel = 'Head to pickup';
        break;
      case 'driver_arriving':
      case 'arrived':
        statusLabel = isDelivery
            ? 'Pick up the package'
            : 'Waiting for passenger';
        break;
      case 'in_progress':
      case 'picked_up':
        statusLabel = isDelivery ? 'Delivering package' : 'Trip in progress';
        break;
      default:
        statusLabel = driverRideStatusLabel(status);
    }

    return Positioned(
      left: 0,
      right: 0,
      bottom: 0,
      child: SafeArea(
        child: Container(
          margin: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: context.colors.surface,
            borderRadius: BorderRadius.circular(Corners.c20),
            boxShadow: [
              BoxShadow(
                color: context.colors.shadow.withValues(alpha: 0.12),
                blurRadius: 12,
                offset: const Offset(0, -2),
              ),
            ],
          ),
          child: Material(
            color: Colors.transparent,
            borderRadius: BorderRadius.circular(Corners.c20),
            child: InkWell(
              borderRadius: BorderRadius.circular(Corners.c20),
              onTap: openDetail,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // ── Status bar ──
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: statusBg(context, status),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Text(
                            statusLabel,
                            style: TextStyles.t2.copyWith(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: statusColor(context, status),
                            ),
                          ),
                        ),
                        const Gap(8),
                        Icon(
                          isDelivery
                              ? Icons.local_shipping_outlined
                              : Icons.drive_eta,
                          size: 16,
                          color: context.colors.textSecondary,
                        ),
                        const Spacer(),
                        Text(
                          '₦${formatThousand((totalFare is num ? totalFare.toDouble() : 0))}',
                          style: TextStyles.t1.copyWith(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),

                    const Gap(12),

                    // ── Route to the current stop (spec 0006) ──
                    if (routeText != null) ...[
                      DriverRouteLine(text: routeText, warning: routeWarning),
                      const Gap(12),
                    ],

                    // ── Passenger ──
                    if (passengerName.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Row(
                          children: [
                            CircleAvatar(
                              radius: 14,
                              backgroundColor: context.colors.accent.withValues(
                                alpha: 0.1,
                              ),
                              child: Text(
                                passengerName[0].toUpperCase(),
                                style: TextStyles.t2.copyWith(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: context.colors.accent,
                                ),
                              ),
                            ),
                            const Gap(8),
                            Expanded(
                              child: Text(
                                passengerName,
                                style: TextStyles.t2.copyWith(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w500,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                      ),

                    // ── Route ──
                    _buildRoutePreview(pickupName, dropoffName),

                    const Gap(12),

                    // ── Actions: spoken directions in Google Maps (spec 0006,
                    // AC-8) beside the details, both 48 high ──
                    DriverCardActions(
                      details: detailsButton,
                      onOpenMaps: stop == null
                          ? null
                          : () => openGoogleMapsTo(stop.point),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Shared route preview widget
  // ---------------------------------------------------------------------------

  Widget _buildRoutePreview(String pickupName, String dropoffName) {
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Column(
            children: [
              Container(
                height: 12,
                width: 12,
                decoration: const BoxDecoration(
                  color: AppColors.pickupMarker,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.circle,
                  color: context.colors.onAccent,
                  size: 5,
                ),
              ),
              Expanded(
                child: Container(width: 2, color: context.colors.divider),
              ),
              Icon(Icons.location_on, size: 16, color: context.colors.error),
            ],
          ),
          const Gap(8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  pickupName,
                  style: TextStyles.t2.copyWith(fontSize: 13),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const Gap(10),
                Text(
                  dropoffName,
                  style: TextStyles.t2.copyWith(fontSize: 13),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Cleanup
  // ---------------------------------------------------------------------------

  @override
  void dispose() {
    _lifecycle?.dispose();
    _riderLocationSub?.cancel();
    _riderPinsTimer?.cancel();
    _identityPushes?.cancel();
    _mapController?.dispose();
    _carMotion.dispose();
    super.dispose();
  }

  // ---------------------------------------------------------------------------
  // Route to the current stop and follow camera (spec 0006)
  // ---------------------------------------------------------------------------

  /// A route (or its dashed fallback) shows and the camera may follow.
  bool _routeActive(DriverRouteView route) =>
      route.stop != null &&
      !route.locationOff &&
      ref.read(driverNotifierProvider).currentLocation != null;

  /// A new leg starts following again and forgets the old bearing.
  void _onRouteChanged(DriverRouteView? previous, DriverRouteView next) {
    final key = next.stop?.legKey;
    if (key != _legKey) {
      _legKey = key;
      _bearing = null;
      if (key != null && _followGate.resume()) setState(() {});
    }
    _followDriver();
  }

  /// Heading up, tilted, at street level, centred on the driver (AC-6).
  void _followDriver() {
    final route = ref.read(driverRouteProvider);
    final loc = ref.read(driverNotifierProvider).currentLocation;
    if (loc == null || !_routeActive(route)) return;
    _bearing = RouteGeometry.followBearing(
      previous: _bearing,
      heading: loc.heading,
      speed: loc.speed,
      route: route.points,
    );
    final less = prefersLessMotion(context);
    _carMotion.reduceMotion = less;
    // The car's nose follows where it really goes: the GPS heading when
    // moving, else the direction between fixes (worked out by CarMotion), and
    // the route's direction only before it has moved at all.
    final gpsHeading =
        loc.heading != null && (loc.speed ?? 0) >= RouteGeometry.headingSpeed
        ? loc.heading
        : null;
    _carMotion.moveTo(
      'me',
      loc.latLng,
      heading: gpsHeading ?? (_carMotion.contains('me') ? null : _bearing),
    );
    final controller = _mapController;
    if (!_following || controller == null) return;
    final update = CameraUpdate.newCameraPosition(
      CameraPosition(
        target: loc.latLng,
        zoom: 17,
        tilt: 45,
        bearing: _bearing ?? 0,
      ),
    );
    if (less) {
      controller.moveCamera(update);
    } else {
      controller.animateCamera(update);
    }
  }

  /// The "Showing pickup point" chip was tapped: stop following so the
  /// camera stays on the pickup, and Recenter brings the driver back.
  void _showPickupPoint(LatLng pickup) {
    final controller = _mapController;
    if (controller == null) return; // The map hasn't loaded yet.
    final routing = _routeActive(ref.read(driverRouteProvider));
    if (_followGate.pause(routing: routing)) setState(() {});
    final update = CameraUpdate.newCameraPosition(
      CameraPosition(
        target: pickup,
        zoom: 17,
        tilt: _camera?.tilt ?? 0,
        bearing: _camera?.bearing ?? 0,
      ),
    );
    if (prefersLessMotion(context)) {
      controller.moveCamera(update);
    } else {
      controller.animateCamera(update);
    }
  }

  /// Back to following after the driver moved the map (AC-7).
  void _recenter() {
    setState(_followGate.resume);
    _followDriver();
  }

  Widget _buildRecenterButton() {
    // The tooltip is the button's spoken label.
    return SizedBox(
      width: 48,
      height: 48,
      child: FloatingActionButton(
        heroTag: 'recenter',
        tooltip: 'Recenter the map on you',
        backgroundColor: context.colors.surface,
        elevation: 3,
        onPressed: _recenter,
        child: Icon(
          Icons.navigation_rounded,
          color: context.colors.accent,
          size: 22,
        ),
      ),
    );
  }
}

/// "Showing pickup point": the rider's live spot isn't coming in, so the
/// person pin marks the booked pickup instead (spec 0004, AC-5).
/// A tap moves the map to that pin.
class _PickupPointChip extends StatelessWidget {
  const _PickupPointChip({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return PressScale(
      child: Material(
        color: scheme.surface,
        elevation: 3,
        shadowColor: scheme.shadow.withValues(alpha: 0.3),
        shape: const StadiumBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Semantics(
            button: true,
            hint: 'Moves the map to the pickup point',
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 12,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.person_pin_circle,
                      size: 20,
                      color: scheme.primary,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'Showing pickup point',
                      style: Theme.of(
                        context,
                      ).textTheme.bodyLarge?.copyWith(color: scheme.onSurface),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// =============================================================================
// Stateful wrapper for RideDetailSheet (manages isActioning state)
// =============================================================================

class _RideDetailSheetWrapper extends StatefulWidget {
  const _RideDetailSheetWrapper({
    required this.ride,
    required this.rideId,
    required this.ref,
  });

  final Map<String, dynamic> ride;
  final String rideId;
  final WidgetRef ref;

  @override
  State<_RideDetailSheetWrapper> createState() =>
      _RideDetailSheetWrapperState();
}

class _RideDetailSheetWrapperState extends State<_RideDetailSheetWrapper> {
  bool _isActioning = false;
  String? _error;

  /// Accept was refused at the free ride limit (spec 0005, AC-2).
  bool _identityRequired = false;

  Future<void> _handleAccept() async {
    setState(() {
      _isActioning = true;
      _error = null;
      _identityRequired = false;
    });
    final notifier = widget.ref.read(driverNotifierProvider.notifier);
    final success = await notifier.acceptRide(widget.rideId);

    if (mounted) {
      setState(() => _isActioning = false);
      if (success) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Ride accepted!')));
        Navigator.of(context).pop();
      } else {
        final driverState = widget.ref.read(driverNotifierProvider);
        setState(() {
          _error =
              driverState.errorMessage ??
              'Couldn\'t accept this ride. Try again.';
          _identityRequired = driverState.identityRequired;
        });
      }
    }
  }

  Future<void> _handleDecline() async {
    final reason = await _showDeclineDialog();
    if (reason == null) return;

    setState(() {
      _isActioning = true;
      _error = null;
    });
    final notifier = widget.ref.read(driverNotifierProvider.notifier);
    final success = await notifier.declineRide(
      widget.rideId,
      reason: reason.isNotEmpty ? reason : null,
    );

    if (mounted) {
      setState(() => _isActioning = false);
      if (success) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Ride declined.')));
        Navigator.of(context).pop();
      } else {
        setState(() => _error = 'Couldn\'t decline this ride. Try again.');
      }
    }
  }

  Future<String?> _showDeclineDialog() async {
    final controller = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Decline Ride'),
        content: TextField(
          controller: controller,
          decoration: const InputDecoration(
            hintText: 'Reason (optional)',
            border: OutlineInputBorder(),
          ),
          maxLines: 2,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(controller.text),
            child: const Text('Decline'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return RideDetailSheet(
      ride: widget.ride,
      isActioning: _isActioning,
      errorMessage: _error,
      onAccept: _handleAccept,
      onDecline: _handleDecline,
      onAddIdentity: _identityRequired
          ? () => openIdentityForm(context, widget.ref, closeFirst: true)
          : null,
    );
  }
}
