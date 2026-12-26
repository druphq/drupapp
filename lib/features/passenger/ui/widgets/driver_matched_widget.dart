import 'package:drup/features/passenger/model/ride_api_models.dart';
import 'package:drup/features/passenger/ui/widgets/driver_vehicle_row.dart';
import 'package:drup/theme/app_style.dart';
import 'package:flutter/material.dart';
import 'package:gap/gap.dart';
import 'package:drup/utils/extension.dart';

/// A driver took the ride: who is coming and in which car, from the ride.
class DriverMatchedWidget extends StatelessWidget {
  const DriverMatchedWidget({super.key, this.ride});
  final BookedRide? ride;

  @override
  Widget build(BuildContext context) {
    final driver = ride?.driver;

    return Padding(
      padding: const EdgeInsets.only(left: 24.0, right: 24.0, bottom: 40.0),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Driver found',
            style: TextStyles.t1.copyWith(
              fontSize: FontSizes.s18,
              fontWeight: FontWeight.w600,
              color: context.colors.textPrimary,
            ),
          ),
          const Gap(4.0),
          Text(
            driver != null
                ? 'Check the plate before you get in.'
                : 'Getting your driver\'s details…',
            style: TextStyles.t2.copyWith(
              fontSize: FontSizes.s16,
              color: context.colors.textSecondary,
            ),
          ),
          if (driver != null) ...[
            const Gap(24.0),
            DriverVehicleRow(
              name: driver.firstName,
              photoUrl: driver.profilePhoto,
              vehicle: driver.vehicle?.displayName,
              plate: driver.vehicle?.licensePlate,
            ),
          ],
        ],
      ),
    );
  }
}
