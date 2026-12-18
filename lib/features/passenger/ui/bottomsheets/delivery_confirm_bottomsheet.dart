import 'package:drup/core/widgets/custom_shimmer_widget.dart';
import 'package:drup/features/passenger/model/delivery_api_models.dart';
import 'package:drup/features/passenger/ui/widgets/location_map_widget.dart';
import 'package:drup/resources/app_dimen.dart';
import 'package:drup/router/app_routes.dart';
import 'package:drup/theme/app_style.dart';
import 'package:drup/core/widgets/custom_button.dart';
import 'package:drup/utils/util_functions.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gap/gap.dart';
import 'package:go_router/go_router.dart';
import 'package:shimmer/shimmer.dart';
import 'package:drup/utils/extension.dart';

class DeliveryConfirmationBottomSheet extends ConsumerWidget {
  final String pickupLocation;
  final String destinationLocation;
  final DeliveryEstimate? deliveryEstimate;
  final bool isLoading;
  final VoidCallback? onScheduleRide;
  final VoidCallback? onEditRide;

  const DeliveryConfirmationBottomSheet({
    super.key,
    required this.pickupLocation,
    required this.destinationLocation,
    this.deliveryEstimate,
    this.isLoading = false,
    this.onScheduleRide,
    this.onEditRide,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.vertical(top: Radius.circular(Corners.c20)),
        color: context.colors.brandPanel,
      ),
      padding: const EdgeInsets.symmetric(horizontal: 16.0),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Gap(30),
          Padding(
            padding: const EdgeInsets.only(left: 16.0, right: 16.0),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                isLoading && deliveryEstimate == null
                    ? Shimmer.fromColors(
                        baseColor: context.colors.textHint.withValues(alpha: 0.5),
                        highlightColor: context.colors.textHint.withValues(alpha: 0.8),
                        child: Container(
                          width: 100,
                          height: 30,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(20),
                            color: context.colors.brandPanel,
                          ),
                        ),
                      )
                    : Text(
                        '₦${formatThousand(deliveryEstimate?.fare.totalFare ?? 0)}',
                        style: TextStyles.t1.copyWith(
                          fontSize: FontSizes.s24,
                          fontWeight: FontWeight.w700,
                          color: context.colors.onBrandPanel,
                        ),
                      ),

                if (deliveryEstimate != null) ...[
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '${formatDistance((deliveryEstimate?.estimatedDistance ?? 0).toDouble())}, ${formatDuration(deliveryEstimate?.estimatedDuration ?? 0)}',
                        style: TextStyles.t1.copyWith(
                          fontSize: FontSizes.s18,
                          fontWeight: FontWeight.w700,
                          color: context.colors.onBrandPanel,
                        ),
                      ),
                    ],
                  ),
                ] else ...[
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      CustomShimmerWidget(
                        child: Container(
                          width: 50,
                          height: 20,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(20),
                            color: context.colors.brandPanel,
                          ),
                        ),
                      ),
                      Gap(5),
                      CustomShimmerWidget(
                        child: Container(
                          width: 50,
                          height: 20,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(20),
                            color: context.colors.brandPanel,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          Gap(20),

          LocationMapWidget(
            pickoffAddress: pickupLocation,
            dropoffAddress: destinationLocation,
          ),

          // Pickup Location
          // Row(
          //   crossAxisAlignment: CrossAxisAlignment.start,
          //   children: [
          //     LocationDotWidget(bgColor: AppColors.green400, isActive: true),
          //     Gap(16),
          //     Expanded(
          //       child: Column(
          //         crossAxisAlignment: CrossAxisAlignment.start,
          //         children: [
          //           Text(
          //             'Pickup',
          //             style: TextStyles.t2.copyWith(
          //               fontSize: FontSizes.s14,
          //               color: AppColors.surface,
          //             ),
          //           ),
          //           Gap(4),
          //           Text(
          //             pickupLocation,
          //             style: TextStyles.t2.copyWith(
          //               fontSize: FontSizes.s18,
          //               fontWeight: FontWeight.w700,
          //               color: AppColors.white,
          //             ),
          //           ),
          //         ],
          //       ),
          //     ),
          //   ],
          // ),
          // Gap(16),

          // // Drop-off Location
          // Row(
          //   crossAxisAlignment: CrossAxisAlignment.start,
          //   children: [
          //     LocationDotWidget(bgColor: AppColors.accentLight, isActive: true),
          //     Gap(16),
          //     Expanded(
          //       child: Column(
          //         crossAxisAlignment: CrossAxisAlignment.start,
          //         children: [
          //           Text(
          //             'Drop-off',
          //             style: TextStyles.t2.copyWith(
          //               fontSize: FontSizes.s14,
          //               color: AppColors.surface,
          //             ),
          //           ),
          //           Gap(4),
          //           Text(
          //             destinationLocation,
          //             style: TextStyles.t2.copyWith(
          //               fontSize: FontSizes.s18,
          //               fontWeight: FontWeight.w700,
          //               color: AppColors.white,
          //             ),
          //           ),
          //         ],
          //       ),
          //     ),
          //   ],
          // ),
          Gap(30),

          // Schedule Ride Button
          CustomButton(
            text: 'Continue',
            onPressed: deliveryEstimate != null
                ? () {
                    context.push(AppRoutes.registerDeliveryRoute);
                  }
                : null,
            backgroundColor: deliveryEstimate != null
                ? context.colors.onBrandPanel
                : context.colors.onBrandPanel.withValues(alpha: 0.2),
            textStyle: TextStyles.btnStyle.copyWith(color: context.colors.brandPanel),
          ),
          Gap(MediaQuery.of(context).size.height * 0.06),
        ],
      ),
    );
  }
}
