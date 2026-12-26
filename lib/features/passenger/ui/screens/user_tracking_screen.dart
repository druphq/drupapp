import 'package:drup/di/providers.dart';
import 'package:drup/di/notifiers.dart';
import 'package:drup/router/app_routes.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import '../../provider/ride_notifier.dart';
import '../../../../core/utils/map_helper.dart';
import '../widgets/live_driver_car.dart';
import '../../../../core/utils/location_helper.dart';
import '../../../../core/widgets/custom_button.dart';
import '../widgets/driver_vehicle_row.dart';
import 'package:drup/theme/map_style.dart';
import 'package:drup/utils/extension.dart';

class UserTrackingScreen extends ConsumerStatefulWidget {
  const UserTrackingScreen({super.key});

  @override
  ConsumerState<UserTrackingScreen> createState() => _UserTrackingScreenState();
}

class _UserTrackingScreenState extends ConsumerState<UserTrackingScreen>
    with LiveDriverCar {
  GoogleMapController? _mapController;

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
  }

  void _onMapCreated(GoogleMapController controller) {
    _mapController = controller;
    _updateCamera();
  }

  void _updateCamera() {
    final rideState = ref.read(rideNotifierProvider);

    if (_mapController == null) return;

    final pickupLocation = rideState.pickupLocation;
    final driverLocation = rideState.driverLocation;

    if (pickupLocation != null && driverLocation != null) {
      final bounds = MapHelper.calculateBounds([
        pickupLocation.latLng,
        driverLocation.latLng,
      ]);

      MapHelper.animateCameraToBounds(_mapController!, bounds, padding: 100);
    } else if (pickupLocation != null) {
      MapHelper.animateCameraToPosition(_mapController!, pickupLocation.latLng);
    }
  }

  @override
  Widget build(BuildContext context) {
    final rideState = ref.watch(rideNotifierProvider);

    final currentRide = rideState.currentRide;
    final pickupLocation = rideState.pickupLocation;
    final driverLocation = rideState.driverLocation;
    final driver = currentRide?.driver;

    Set<Marker> markers = {};

    if (pickupLocation != null) {
      markers.add(MapHelper.createPickupMarker(pickupLocation.latLng));
    }

    // The driver's car, gliding and turning with each live update (spec 0004).
    if (liveDriverCarMarker case final car?) markers.add(car);

    Set<Polyline> polylines = {};
    if (rideState.routePoints.isNotEmpty) {
      polylines.add(MapHelper.createRoutePolyline(rideState.routePoints));
    }

    // Calculate ETA and distance
    String? eta;
    String? distance;

    if (pickupLocation != null && driverLocation != null) {
      final distanceKm = LocationHelper.calculateDistance(
        driverLocation.latitude,
        driverLocation.longitude,
        pickupLocation.latitude,
        pickupLocation.longitude,
      );
      final timeMin = LocationHelper.estimateTravelTime(distanceKm, 40);

      distance = LocationHelper.formatDistance(distanceKm);
      eta = LocationHelper.formatDuration(timeMin);
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Driver is on the way'),
        leading: const SizedBox(), // Remove back button
      ),
      body: Stack(
        children: [
          // Google Map
          GoogleMap(
            style: ref.mapStyle(context),
            onMapCreated: _onMapCreated,
            initialCameraPosition: CameraPosition(
              target:
                  pickupLocation?.latLng ?? const LatLng(37.7749, -122.4194),
              zoom: 14,
            ),
            markers: markers,
            polylines: polylines,
            myLocationEnabled: _locationAllowed,
            myLocationButtonEnabled: true,
            zoomControlsEnabled: false,
          ),

          // Driver info at bottom
          if (driver != null)
            Positioned(
              bottom: 0,
              left: 0,
              right: 0,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    padding: const EdgeInsets.all(16),
                    color: context.colors.surface,
                    child: Column(
                      children: [
                        DriverVehicleRow(
                          name: driver.firstName,
                          photoUrl: driver.profilePhoto,
                          vehicle: [
                            driver.vehicle?.color,
                            driver.vehicle?.make,
                            driver.vehicle?.model,
                          ].whereType<String>().join(' '),
                          plate: driver.vehicle?.licensePlate,
                        ),
                        const SizedBox(height: 16),
                        CustomButton(
                          text: 'Start Trip',
                          onPressed: () async {
                            // Trip should be started by driver, just navigate to status screen
                            if (mounted) {
                              context.go(AppRoutes.rideStatusRoute);
                            }
                          },
                          backgroundColor: context.colors.success,
                        ),
                        const SizedBox(height: 8),
                        TextButton(
                          onPressed: () async {
                            final confirm = await showDialog<bool>(
                              context: context,
                              builder: (context) => AlertDialog(
                                title: const Text('Cancel Ride'),
                                content: const Text(
                                  'Are you sure you want to cancel this ride?',
                                ),
                                actions: [
                                  TextButton(
                                    onPressed: () =>
                                        Navigator.pop(context, false),
                                    child: const Text('No'),
                                  ),
                                  TextButton(
                                    onPressed: () =>
                                        Navigator.pop(context, true),
                                    child: const Text('Yes'),
                                  ),
                                ],
                              ),
                            );

                            if (confirm == true && mounted) {
                              final rideState = ref.read(rideNotifierProvider);
                              if (rideState.currentRide != null) {
                                await ref
                                    .read(rideNotifierProvider.notifier)
                                    .cancelRide(rideState.currentRide!.id);
                              }
                              if (mounted) {
                                context.go(AppRoutes.homeRoute);
                              }
                            }
                          },
                          child: Text(
                            'Cancel Ride',
                            style: TextStyle(color: context.colors.errorText),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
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
