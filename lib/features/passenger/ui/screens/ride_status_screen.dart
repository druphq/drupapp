import 'package:drup/di/providers.dart';
import 'package:drup/di/notifiers.dart';
import 'package:drup/features/ads/model/ad.dart';
import 'package:drup/features/ads/ui/ad_slot.dart';
import 'package:drup/features/passenger/ui/widgets/driver_vehicle_row.dart';
import 'package:drup/features/calls/model/call.dart';
import 'package:drup/features/calls/ui/widgets/call_button.dart';
import 'package:drup/features/chat/ui/widgets/chat_button.dart';
import 'package:drup/features/calls/ui/widgets/riding_with_card.dart';
import 'package:drup/router/app_routes.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import '../../model/ride_api_models.dart' show RideLocation;
import '../../provider/ride_notifier.dart';
import '../../model/rider_trip_status.dart';
import 'package:drup/utils/util_functions.dart' show formatThousand;
import '../../../../core/utils/map_helper.dart';
import '../widgets/live_driver_car.dart';
import '../../../../core/widgets/custom_button.dart';
import 'package:drup/theme/map_style.dart';
import 'package:drup/utils/extension.dart';

class RideStatusScreen extends ConsumerStatefulWidget {
  const RideStatusScreen({super.key, this.rideId});

  /// The ride a push was about. Loaded directly, so a trip that has already
  /// ended still shows its outcome instead of waiting forever.
  final String? rideId;

  @override
  ConsumerState<RideStatusScreen> createState() => _RideStatusScreenState();
}

class _RideStatusScreenState extends ConsumerState<RideStatusScreen>
    with LiveDriverCar {
  GoogleMapController? _mapController;

  /// True once the ride has been asked for, so "no ride" stops looking like
  /// "still loading".
  bool _loaded = false;

  /// The map's location dot asks for location by itself on iPhone, so it
  /// stays off until permission is granted (spec 0005).
  bool _locationAllowed = false;

  void _checkLocationAllowed() {
    ref.read(locationServiceProvider).hasPermission().then((ok) {
      if (mounted && ok != _locationAllowed) {
        setState(() => _locationAllowed = ok);
      }
    });
  }

  @override
  void initState() {
    super.initState();
    initLiveDriverCar();
    _checkLocationAllowed();
    // Opened from a push, nothing from booking is in memory: load the ride so
    // the map has its pickup, drop-off and (live) driver.
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final notifier = ref.read(rideNotifierProvider.notifier);
      final rideId = widget.rideId;
      if (rideId != null) {
        await notifier.refreshBookedRide(rideId);
      } else {
        await notifier.fetchActiveRide();
      }
      if (!mounted) return;
      setState(() => _loaded = true);
      _updateCamera();
    });
  }

  /// Pickup and drop-off from what was just booked, else from the ride itself.
  (LatLng?, LatLng?) _ends(RideState rideState) {
    final ride = rideState.bookedRide;
    LatLng? fromRide(RideLocation? l) {
      final c = l?.coordinates;
      if (c == null || (c.latitude == 0 && c.longitude == 0)) return null;
      return LatLng(c.latitude, c.longitude);
    }

    return (
      rideState.pickupLocation?.latLng ?? fromRide(ride?.pickup),
      rideState.dropoffLocation?.latLng ?? fromRide(ride?.dropoff),
    );
  }

  void _onMapCreated(GoogleMapController controller) {
    _mapController = controller;
    _updateCamera();
  }

  void _updateCamera() {
    final rideState = ref.read(rideNotifierProvider);

    if (_mapController == null) return;

    final (pickup, dropoff) = _ends(rideState);
    final driver = rideState.driverLocation?.latLng;

    if (pickup != null && dropoff != null) {
      final bounds = MapHelper.calculateBounds([
        pickup,
        dropoff,
        if (driver != null) driver,
      ]);

      MapHelper.animateCameraToBounds(_mapController!, bounds, padding: 100);
    }
  }

  @override
  Widget build(BuildContext context) {
    final rideState = ref.watch(rideNotifierProvider);

    final ride = rideState.bookedRide;
    final trip = _loaded && ride == null
        ? const RiderTripStatus(
            RiderTripPhase.cancelled,
            'No trip right now',
            "You don't have a trip in progress.",
          )
        : riderTripStatus(ride?.status);
    final (pickupLocation, destinationLocation) = _ends(rideState);

    Set<Marker> markers = {};

    if (pickupLocation != null) {
      markers.add(MapHelper.createPickupMarker(pickupLocation));
    }

    if (destinationLocation != null) {
      markers.add(MapHelper.createDestinationMarker(destinationLocation));
    }

    // The driver, moved live by the socket while the ride has one (A46).
    // The driver's car, gliding and turning with each live update (spec 0004).
    if (liveDriverCarMarker case final car?) markers.add(car);

    Set<Polyline> polylines = {};
    if (rideState.routePoints.isNotEmpty) {
      polylines.add(MapHelper.createRoutePolyline(rideState.routePoints));
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Your trip'),
        leading: IconButton(
          tooltip: 'Back to home',
          icon: const Icon(Icons.arrow_back),
          onPressed: () => context.go(AppRoutes.homeRoute),
        ),
      ),
      body: Stack(
        children: [
          // Google Map
          GoogleMap(
            style: ref.mapStyle(context),
            onMapCreated: _onMapCreated,
            initialCameraPosition: CameraPosition(
              // Lagos until the ride loads
              target: pickupLocation ?? const LatLng(6.5244, 3.3792),
              zoom: 14,
            ),
            markers: markers,
            polylines: polylines,
            myLocationEnabled: _locationAllowed,
            myLocationButtonEnabled: true,
            zoomControlsEnabled: false,
          ),

          // Status indicator at top
          Positioned(
            top: 16,
            left: 16,
            right: 16,
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: trip.phase == RiderTripPhase.cancelled
                            ? context.colors.error
                            : context.colors.success,
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        trip.phase == RiderTripPhase.cancelled
                            ? Icons.close
                            : trip.phase == RiderTripPhase.completed
                            ? Icons.check
                            : Icons.directions_car,
                        color: context.colors.onAccent,
                        size: 24,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            trip.title,
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          Text(
                            trip.subtitle,
                            style: TextStyle(
                              fontSize: 14,
                              color: context.colors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),

          // Fare, and the way home once the trip is over
          Positioned(
            bottom: 0,
            left: 0,
            right: 0,
            child: Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: context.colors.surface,
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(20),
                ),
                boxShadow: [
                  BoxShadow(
                    color: context.colors.shadow,
                    blurRadius: 10,
                    offset: const Offset(0, -2),
                  ),
                ],
              ),
              child: SafeArea(
                top: false,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Who is driving and which car, so the rider can check
                    // the car that pulls up.
                    if (ride?.driver case final driver?
                        when !trip.isFinished) ...[
                      DriverVehicleRow(
                        name: driver.firstName,
                        photoUrl: driver.profilePhoto,
                        vehicle: driver.vehicle?.displayName,
                        plate: driver.vehicle?.licensePlate,
                      ),
                      // Call or chat with the driver in the app (spec 0009,
                      // AC-6; drupapp spec 0012, AC-29). The server says
                      // whether calling, and so chat, is open for this ride.
                      if (ride != null) ...[
                        const SizedBox(height: 12),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              if (ride.calling.isOpenAt(DateTime.now()))
                                CallButton(
                                  rideId: ride.id,
                                  otherPerson: 'your driver',
                                  calling: ride.calling,
                                  peer: CallPeer(
                                    userId: '',
                                    firstName: driver.firstName,
                                    photoUrl: driver.profilePhoto,
                                    roleLabel: 'Your driver',
                                  ),
                                ),
                              ChatButton(
                                rideId: ride.id,
                                calling: ride.calling,
                                otherPerson: 'your driver',
                              ),
                            ],
                          ),
                        ),
                      ],
                      const SizedBox(height: 16),
                    ],
                    // The riders sharing this trip and Call group (drupapp
                    // spec 0010, AC-4).
                    if (ride?.group case final group?
                        when ride != null && !trip.isFinished) ...[
                      RidingWithCard(rideId: ride.id, group: group),
                      const SizedBox(height: 16),
                    ],
                    if (ride != null)
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'Fare',
                            style: TextStyle(
                              fontSize: 16,
                              color: context.colors.textSecondary,
                            ),
                          ),
                          Text(
                            '₦${formatThousand(ride.fare.totalFare)}',
                            style: TextStyle(
                              fontSize: 24,
                              fontWeight: FontWeight.bold,
                              color: context.colors.successText,
                            ),
                          ),
                        ],
                      ),
                    if (trip.phase == RiderTripPhase.completed)
                      AdSlot(
                        placement: AdPlacement.rideComplete,
                        padding: const EdgeInsets.only(top: 16),
                        beforeScreenAction: () =>
                            context.go(AppRoutes.homeRoute),
                      ),
                    if (trip.isFinished) ...[
                      const SizedBox(height: 16),
                      CustomButton(
                        text: 'Back to home',
                        onPressed: () => context.go(AppRoutes.homeRoute),
                        backgroundColor: context.colors.success,
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    disposeLiveDriverCar();
    _mapController?.dispose();
    super.dispose();
  }
}
