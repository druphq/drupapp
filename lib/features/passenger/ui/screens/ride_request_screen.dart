import 'package:drup/di/notifiers.dart';
import 'package:drup/router/app_routes.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../auth/provider/auth_notifier.dart';
import '../../../../theme/app_colors.dart';
import '../../../../core/constants/constants.dart';
import '../../../../core/utils/location_helper.dart';
import '../../../../core/widgets/custom_button.dart';
import 'package:drup/utils/extension.dart';

class RideRequestScreen extends ConsumerWidget {
  const RideRequestScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final currentUser = ref.watch(currentUserProvider);
    final rideState = ref.watch(rideNotifierProvider);

    final pickupLocation = rideState.pickupLocation;
    final destinationLocation = rideState.dropoffLocation;
    final distance = rideState.estimatedDistance;
    final duration = rideState.estimatedDuration;
    final fare = rideState.estimatedFare;

    return Scaffold(
      appBar: AppBar(title: const Text('Confirm Ride')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Ride details card
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Trip Details',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 16),
                    _buildLocationRow(context,
                      Icons.location_on,
                      'Pickup',
                      pickupLocation?.address ?? 'Selected on map',
                      AppColors.pickupMarker,
                    ),
                    const SizedBox(height: 12),
                    _buildLocationRow(context,
                      Icons.flag,
                      'Destination',
                      destinationLocation?.address ?? 'Selected on map',
                      AppColors.destinationMarker,
                    ),
                  ],
                ),
              ),
            ),

            const SizedBox(height: 16),

            // Fare breakdown card
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Fare Estimate',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 16),
                    if (distance != null)
                      _buildInfoRow(context,
                        'Distance',
                        LocationHelper.formatDistance(distance),
                      ),
                    if (duration != null)
                      _buildInfoRow(context,
                        'Duration',
                        LocationHelper.formatDuration(duration),
                      ),
                    const Divider(height: 24),
                    _buildInfoRow(context,
                      'Base Fare',
                      '\$${AppConstants.baseFare.toStringAsFixed(2)}',
                    ),
                    _buildInfoRow(context,
                      'Booking Fee',
                      '\$${AppConstants.bookingFee.toStringAsFixed(2)}',
                    ),
                    const Divider(height: 24),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          'Total Fare',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        Text(
                          '\$${fare?.toStringAsFixed(2) ?? '0.00'}',
                          style: TextStyle(
                            fontSize: 24,
                            fontWeight: FontWeight.bold,
                            color: context.colors.successText,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),

            const SizedBox(height: 16),

            // Payment method card
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  children: [
                    Icon(Icons.payment, color: context.colors.info),
                    const SizedBox(width: 12),
                    const Text(
                      'Cash',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const Spacer(),
                    TextButton(
                      onPressed: () {
                        // Change payment method
                      },
                      child: const Text('Change'),
                    ),
                  ],
                ),
              ),
            ),

            const SizedBox(height: 24),

            // Request ride button
            CustomButton(
              text: 'Request Ride',
              onPressed: () async {
                if (currentUser == null) return;

                final success = await ref
                    .read(rideNotifierProvider.notifier)
                    .requestRide(
                      userId: currentUser.id,
                      userName: currentUser.displayName,
                      paymentMethod: 'cash',
                    );

                if (success && context.mounted) {
                  context.go(AppRoutes.userTrackingRoute);
                }
              },
              isLoading: rideState.isLoading,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLocationRow(BuildContext context, IconData icon,
    String label,
    String address,
    Color color,
  ) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, color: color, size: 24),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  color: context.colors.textSecondary,
                ),
              ),
              Text(
                address,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildInfoRow(BuildContext context, String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 14,
              color: context.colors.textSecondary,
            ),
          ),
          Text(
            value,
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
          ),
        ],
      ),
    );
  }
}
