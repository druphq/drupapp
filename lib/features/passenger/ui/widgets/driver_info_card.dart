import 'package:drup/features/passenger/model/model.dart';
import 'package:drup/features/passenger/ui/widgets/driver_vehicle_row.dart';
import 'package:drup/resources/app_dimen.dart';
import 'package:drup/utils/extension.dart';
import 'package:drup/utils/util_functions.dart';
import 'package:flutter/material.dart';
import 'package:gap/gap.dart';

class DriverInfoCard extends StatelessWidget {
  const DriverInfoCard({super.key, this.bookedRide});
  final BookedRide? bookedRide;

  @override
  Widget build(BuildContext context) {
    final driverInfo = bookedRide?.driver;
    final scheduledTime = bookedRide?.scheduledTime;

    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(Corners.c20),
        border: Border.all(color: context.colors.divider),
      ),
      padding: const EdgeInsets.all(16.0),
      child: driverInfo != null
          ? DriverVehicleRow(
              name: driverInfo.firstName,
              photoUrl: driverInfo.profilePhoto,
              vehicle: driverInfo.vehicle?.displayName,
              plate: driverInfo.vehicle?.licensePlate,
              subtitle: scheduledTime != null
                  ? 'Arriving in ${formatRelativeDateTime(scheduledTime)}'
                  : null,
            )
          : _buildWaiting(context),
    );
  }

  /// No driver yet: grey bars where the driver and car will show.
  Widget _buildWaiting(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        CircleAvatar(
          radius: 24,
          backgroundColor: context.colors.textPrimary.withValues(alpha: 0.1),
          child: Icon(Icons.person, color: context.colors.textSecondary),
        ),
        const Gap(12.0),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildBlurWidget(context, width: 120),
            const Gap(8.0),
            _buildBlurWidget(context),
          ],
        ),
      ],
    );
  }

  Widget _buildBlurWidget(BuildContext context, {double? width}) {
    return Container(
      height: 18,
      width: width ?? 80,
      decoration: BoxDecoration(
        color: context.colors.textPrimary.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(8),
      ),
    );
  }
}
