import 'package:drup/features/passenger/model/ride_api_models.dart';
import 'package:drup/theme/app_style.dart';
import 'package:drup/utils/extension.dart';
import 'package:flutter/material.dart';

/// What the home screen's trip card says for a ride happening now, or null
/// when the ride isn't one (booked, finished, cancelled).
String? currentTripTitle(String status) => switch (status) {
  'matched' => 'Your driver is matched',
  'driver_arriving' => 'Your driver is on the way',
  'in_progress' => "You're on your trip",
  _ => null,
};

/// "Your trip" on the rider's home screen: the way back to a trip happening
/// now, so a rider who left the trip screen (or reopened the app) can reach
/// the driver, the Call and Chat buttons and the shared trip's group again.
/// The whole card is one 64 px tap target.
class CurrentTripCard extends StatelessWidget {
  const CurrentTripCard({super.key, required this.ride, required this.onOpen});

  final BookedRide ride;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final title = currentTripTitle(ride.status) ?? 'Your trip';
    final driver = ride.driver?.firstName.trim();
    final detail = driver == null || driver.isEmpty
        ? 'See your trip'
        : '$driver · See your trip';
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
                      Icons.directions_car,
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
