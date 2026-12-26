import 'package:drup/features/drivers/model/ride_kind.dart';
import 'package:drup/features/passenger/model/ride_api_models.dart';
import 'package:drup/router/app_routes.dart';
import 'package:drup/theme/app_style.dart';
import 'package:drup/utils/extension.dart';
import 'package:flutter/material.dart';

/// What the home screen's trip card says for a ride happening now, or null
/// when the ride isn't one (booked, finished, cancelled).
String? currentTripTitle(String status, {bool delivery = false}) =>
    switch (status) {
      'matched' => 'Your driver is matched',
      'driver_arriving' => 'Your driver is on the way',
      'in_progress' =>
        delivery ? 'Your package is on its way' : "You're on your trip",
      _ => null,
    };

/// Where the trip card leads: a delivery's details (with the driver card,
/// Call and Chat), or the trip screen for a ride.
String currentTripLocation(BookedRide ride) {
  final id = Uri.encodeQueryComponent(ride.id);
  return isDeliveryRideType(ride.rideType)
      ? '${AppRoutes.deliveryDetailsRoute}?rideId=$id'
      : '${AppRoutes.rideStatusRoute}?rideId=$id';
}

/// "Your trip" on the rider's home screen: the way back to a trip happening
/// now, so a rider who left the trip screen (or reopened the app) can reach
/// the driver, the Call and Chat buttons and the shared trip's group again.
/// A delivery says "delivery" and opens its details instead. The whole card
/// is one 64 px tap target.
class CurrentTripCard extends StatelessWidget {
  const CurrentTripCard({super.key, required this.ride, required this.onOpen});

  final BookedRide ride;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final delivery = isDeliveryRideType(ride.rideType);
    final title =
        currentTripTitle(ride.status, delivery: delivery) ??
        (delivery ? 'Your delivery' : 'Your trip');
    final driver = ride.driver?.firstName.trim();
    final see = delivery ? 'See your delivery' : 'See your trip';
    final detail = driver == null || driver.isEmpty ? see : '$driver · $see';
    return Semantics(
      button: true,
      label: '$title. $detail',
      excludeSemantics: true,
      child: Material(
        color: colors.surface,
        elevation: 3,
        shadowColor: colors.shadow.withValues(alpha: 0.2),
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onOpen,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 64),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 20,
                    backgroundColor: colors.accentSoft,
                    child: Icon(
                      delivery
                          ? Icons.local_shipping_outlined
                          : Icons.directions_car,
                      color: colors.accent,
                      size: 22,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyles.t1.copyWith(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: colors.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          detail,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyles.t2.copyWith(
                            fontSize: 16,
                            color: colors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Icon(Icons.chevron_right, color: colors.textSecondary),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
