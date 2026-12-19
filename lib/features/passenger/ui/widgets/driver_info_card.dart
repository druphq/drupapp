import 'package:drup/features/passenger/model/model.dart';
import 'package:drup/resources/app_dimen.dart';
import 'package:drup/theme/app_style.dart';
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
    final rawPhoto = driverInfo?.profilePhoto?.trim();
    final photo = (rawPhoto == null || rawPhoto.isEmpty) ? null : rawPhoto;

    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(Corners.c20),
        border: Border.all(color: context.colors.divider),
      ),
      padding: EdgeInsets.all(16.0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CircleAvatar(
            radius: 25,
            backgroundColor: context.colors.textPrimary.withValues(alpha: 0.1),
            backgroundImage: photo != null ? NetworkImage(photo) : null,
            child: photo == null
                ? Icon(Icons.person, color: context.colors.textSecondary)
                : null,
          ),
          Gap(12.0),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    driverInfo != null
                        ? Text(
                            driverInfo.firstName,
                            style: TextStyles.t1.copyWith(
                              fontSize: FontSizes.s16,
                              fontWeight: FontWeight.w700,
                              color: context.colors.textPrimary,
                            ),
                          )
                        : _buildBlurWidget(context),
                    driverInfo != null
                        ? Container(
                            padding: EdgeInsets.symmetric(
                              horizontal: 6.0,
                              vertical: 2.0,
                            ),
                            decoration: BoxDecoration(
                              border: Border.all(color: context.colors.accent),
                              borderRadius: BorderRadius.circular(Corners.c4),
                              color: context.colors.surfaceMuted,
                            ),
                            child: Text(
                              'ABC-123-XY',
                              style: TextStyles.t2.copyWith(
                                fontSize: FontSizes.s11,
                                color: context.colors.accent,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          )
                        : _buildBlurWidget(context),
                  ],
                ),
                Gap(4.0),

                Text(
                  'Arriving in ${formatRelativeDateTime(bookedRide?.scheduledTime ?? DateTime.now())}',
                  textAlign: TextAlign.center,
                  style: TextStyles.t2.copyWith(
                    fontSize: FontSizes.s14,
                    color: context.colors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBlurWidget(BuildContext context, {double? width}) {
    return Container(
      height: 18,
      width: width ?? 80,
      decoration: BoxDecoration(
        color: context.colors.textPrimary.withOpacity(0.1),
        borderRadius: BorderRadius.circular(8),
      ),
    );
  }
}
