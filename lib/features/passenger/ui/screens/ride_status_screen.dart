import 'package:drup/di/notifiers.dart';
import 'package:drup/features/ads/model/ad.dart';
import 'package:drup/features/ads/ui/ad_slot.dart';
import 'package:drup/router/app_routes.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import '../../provider/ride_notifier.dart';
import '../../../../core/utils/map_helper.dart';
import '../../../../core/widgets/custom_button.dart';
import 'package:drup/theme/map_style.dart';
import 'package:drup/utils/extension.dart';

class RideStatusScreen extends ConsumerStatefulWidget {
  const RideStatusScreen({super.key});

  @override
  ConsumerState<RideStatusScreen> createState() => _RideStatusScreenState();
}

class _RideStatusScreenState extends ConsumerState<RideStatusScreen> {
  GoogleMapController? _mapController;

  void _onMapCreated(GoogleMapController controller) {
    _mapController = controller;
    _updateCamera();
  }

  void _updateCamera() {
    final rideState = ref.read(rideNotifierProvider);

    if (_mapController == null) return;

    final pickupLocation = rideState.pickupLocation;
    final destinationLocation = rideState.dropoffLocation;

    if (pickupLocation != null && destinationLocation != null) {
      final bounds = MapHelper.calculateBounds([
        pickupLocation.latLng,
        destinationLocation.latLng,
      ]);

      MapHelper.animateCameraToBounds(_mapController!, bounds, padding: 100);
    }
  }

  @override
  Widget build(BuildContext context) {
    final rideState = ref.watch(rideNotifierProvider);

    final currentRide = rideState.currentRide;
    final pickupLocation = rideState.pickupLocation;
    final destinationLocation = rideState.dropoffLocation;

    Set<Marker> markers = {};

    if (pickupLocation != null) {
      markers.add(MapHelper.createPickupMarker(pickupLocation.latLng));
    }

    if (destinationLocation != null) {
      markers.add(
        MapHelper.createDestinationMarker(destinationLocation.latLng),
      );
    }

    Set<Polyline> polylines = {};
    if (rideState.routePoints.isNotEmpty) {
      polylines.add(MapHelper.createRoutePolyline(rideState.routePoints));
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Trip in Progress'),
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
            myLocationEnabled: true,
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
                        color: context.colors.success,
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        Icons.directions_car,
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
                            'Trip Started',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          Text(
                            'Heading to your destination',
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

          // Complete trip button at bottom
          Positioned(
            bottom: 0,
            left: 0,
            right: 0,
            child: Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: context.colors.surface,
                borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
                boxShadow: [
                  BoxShadow(
                    color: context.colors.shadow,
                    blurRadius: 10,
                    offset: Offset(0, -2),
                  ),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (currentRide != null) ...[
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Fare:',
                          style: TextStyle(
                            fontSize: 16,
                            color: context.colors.textSecondary,
                          ),
                        ),
                        Text(
                          '\$${currentRide.estimatedFare.toStringAsFixed(2)}',
                          style: TextStyle(
                            fontSize: 24,
                            fontWeight: FontWeight.bold,
                            color: context.colors.successText,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                  ],

                  CustomButton(
                    text: 'Complete Trip',
                    onPressed: () async {
                      final rideState = ref.read(rideNotifierProvider);
                      if (rideState.currentRide != null) {
                        await ref
                            .read(rideNotifierProvider.notifier)
                            .completeRide(rideState.currentRide!.id);
                      }

                      if (mounted) {
                        showDialog(
                          context: context,
                          barrierDismissible: false,
                          builder: (context) => AlertDialog(
                            title: const Text('Trip Completed!'),
                            content: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.check_circle,
                                  color: context.colors.success,
                                  size: 64,
                                ),
                                const SizedBox(height: 16),
                                Text(
                                  'Total Fare: \$${currentRide?.estimatedFare.toStringAsFixed(2) ?? '0.00'}',
                                  style: const TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                const SizedBox(height: 8),
                                const Text(
                                  'Thank you for riding with us!',
                                  textAlign: TextAlign.center,
                                ),
                                // Ad slot (spec 0010). A tap that opens an
                                // app screen leaves the dialog and this
                                // finished ride the way Done does, so going
                                // back never lands on Complete Trip again.
                                AdSlot(
                                  placement: AdPlacement.rideComplete,
                                  padding: const EdgeInsets.only(top: 16),
                                  beforeScreenAction: () {
                                    Navigator.pop(context);
                                    context.go(AppRoutes.homeRoute);
                                  },
                                ),
                              ],
                            ),
                            actions: [
                              TextButton(
                                onPressed: () {
                                  Navigator.pop(context);
                                  context.go(AppRoutes.homeRoute);
                                },
                                child: const Text('Done'),
                              ),
                            ],
                          ),
                        );
                      }
                    },
                    backgroundColor: context.colors.success,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    _mapController?.dispose();
    super.dispose();
  }
}
