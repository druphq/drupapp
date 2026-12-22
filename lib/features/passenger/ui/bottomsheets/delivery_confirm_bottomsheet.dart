import 'package:drup/core/animation/reduce_motion.dart';
import 'package:drup/core/widgets/custom_shimmer_widget.dart';
import 'package:drup/di/notifiers.dart';
import 'package:drup/features/passenger/model/delivery_api_models.dart';
import 'package:drup/features/passenger/provider/ride_notifier.dart';
import 'package:drup/features/passenger/ui/widgets/location_map_widget.dart';
import 'package:drup/features/passenger/ui/widgets/vehicle_type_chips.dart';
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

/// The delivery confirm sheet: the route, then the package size and the
/// vehicle, each priced for this route (spec 0002, AC-15 to AC-17, AC-20).
class DeliveryConfirmationBottomSheet extends ConsumerWidget {
  final String pickupLocation;
  final String destinationLocation;
  final VoidCallback? onScheduleRide;
  final VoidCallback? onEditRide;

  const DeliveryConfirmationBottomSheet({
    super.key,
    required this.pickupLocation,
    required this.destinationLocation,
    this.onScheduleRide,
    this.onEditRide,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ride = ref.watch(rideNotifierProvider);
    final notifier = ref.read(rideNotifierProvider.notifier);
    final estimate = ride.deliveryEstimate;
    final onPanel = context.colors.onBrandPanel;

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
            child: _PriceRow(estimate: estimate),
          ),
          Gap(20),

          LocationMapWidget(
            pickoffAddress: pickupLocation,
            dropoffAddress: destinationLocation,
          ),
          // Back to the route form with every stop kept, to add, remove or
          // change one (spec 0007, AC-2).
          if (onEditRide != null)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: onEditRide,
                style: TextButton.styleFrom(
                  minimumSize: const Size(48, 48),
                  foregroundColor: onPanel,
                ),
                icon: const Icon(Icons.edit_location_alt_outlined, size: 20),
                label: Text(
                  ride.isMultiStop ? 'Change stops' : 'Change route',
                  style: TextStyles.t2.copyWith(
                    fontSize: FontSizes.s16,
                    fontWeight: FontWeight.w600,
                    color: onPanel,
                  ),
                ),
              ),
            ),
          Gap(12),

          if (ride.isMultiStop && estimate != null) ...[
            _StopCharges(
              estimate: estimate,
              stops: ride.stopDrafts.length,
              manyPickups: ride.isManyPickups,
            ),
            Gap(16),
          ],

          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // With several drops the size prices the whole run, so it is
              // the largest parcel's (spec 0007, AC-6).
              _SectionLabel(
                ride.isMultiStop ? 'Largest package' : 'Package size',
              ),
              Gap(8),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (final size in deliveryPackageSizes.entries)
                    VehicleTypeChips.chip(
                      context,
                      text: size.value,
                      selected: size.key == ride.deliverySize,
                      onTap: () => notifier.setDeliverySize(size.key),
                      onPanel: true,
                    ),
                ],
              ),
              Gap(16),

              _SectionLabel('Vehicle'),
              Gap(8),
              _VehicleChoice(ride: ride, notifier: notifier),
            ],
          ),
          Gap(24),

          CustomButton(
            text: 'Continue',
            onPressed: estimate != null
                ? () => context.push(AppRoutes.registerDeliveryRoute)
                : null,
            backgroundColor: estimate != null
                ? onPanel
                : onPanel.withValues(alpha: 0.2),
            textStyle: TextStyles.btnStyle.copyWith(
              color: context.colors.brandPanel,
            ),
          ),
          Gap(MediaQuery.of(context).size.height * 0.06),
        ],
      ),
    );
  }
}

/// The selected vehicle's price, distance and time; shimmer until it has one.
class _PriceRow extends StatelessWidget {
  const _PriceRow({required this.estimate});

  final DeliveryEstimate? estimate;

  @override
  Widget build(BuildContext context) {
    final estimate = this.estimate;
    final onPanel = context.colors.onBrandPanel;
    Widget pill(double width) => CustomShimmerWidget(
      child: Container(
        width: width,
        height: 20,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          color: context.colors.brandPanel,
        ),
      ),
    );

    if (estimate == null) {
      return Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Shimmer.fromColors(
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
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [pill(50), Gap(5), pill(50)],
          ),
        ],
      );
    }

    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          '₦${formatThousand(estimate.fare.totalFare)}',
          style: TextStyles.t1.copyWith(
            fontSize: FontSizes.s24,
            fontWeight: FontWeight.w700,
            color: onPanel,
          ),
        ),
        const Gap(12),
        Flexible(
          child: Text(
            '${formatDistance(estimate.estimatedDistance.toDouble())}, ${formatDuration(estimate.estimatedDuration)}',
            textAlign: TextAlign.end,
            style: TextStyles.t1.copyWith(
              fontSize: FontSizes.s18,
              fontWeight: FontWeight.w700,
              color: onPanel,
            ),
          ),
        ),
      ],
    );
  }
}

/// What a multi stop delivery adds to the price: a fee for each stop
/// beyond two, and what bringing parcels back would cost if a stop fails
/// (spec 0007, AC-3, AC-15).
class _StopCharges extends StatelessWidget {
  const _StopCharges({
    required this.estimate,
    required this.stops,
    required this.manyPickups,
  });

  final DeliveryEstimate estimate;
  final int stops;

  /// Parcels from several pickups go back to their shops, not the sender.
  final bool manyPickups;

  @override
  Widget build(BuildContext context) {
    final onPanel = context.colors.onBrandPanel;
    final style = TextStyles.t2.copyWith(fontSize: 16, color: onPanel);
    final extra = stops - 2;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  extra == 1 ? '1 extra stop' : '$extra extra stops',
                  style: style,
                ),
              ),
              Text(
                estimate.fare.stopFees > 0
                    ? '₦${formatThousand(estimate.fare.stopFees)} included'
                    : 'No stop fee',
                style: style.copyWith(fontWeight: FontWeight.w700),
              ),
            ],
          ),
          if (estimate.returnFare > 0) ...[
            const Gap(6),
            Text(
              manyPickups
                  ? 'If parcels go back to the pickups: ₦${formatThousand(estimate.returnFare)} more'
                  : 'If a parcel comes back to you: ₦${formatThousand(estimate.returnFare)} more',
              style: style,
            ),
          ],
        ],
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: TextStyles.t2.copyWith(
      fontSize: 16,
      fontWeight: FontWeight.w600,
      color: context.colors.onBrandPanel,
    ),
  );
}

/// The vehicle chips with their prices, or why there are none (AC-16, AC-20).
class _VehicleChoice extends StatelessWidget {
  const _VehicleChoice({required this.ride, required this.notifier});

  final RideState ride;
  final RideNotifier notifier;

  @override
  Widget build(BuildContext context) {
    final onPanel = context.colors.onBrandPanel;
    final offered = ride.offeredDeliveryEstimates;
    final loading =
        ride.deliveryPricesLoading ||
        (!ride.deliveryPricesFailed && ride.deliveryEstimates.isEmpty);
    final message = TextStyles.t2.copyWith(fontSize: 16, color: onPanel);

    final Widget body;
    if (ride.deliveryPricesFailed && !ride.deliveryPricesLoading) {
      body = Semantics(
        key: const ValueKey('failed'),
        liveRegion: true,
        child: Row(
          children: [
            Icon(Icons.error_outline, color: onPanel),
            const Gap(8),
            Expanded(
              child: Text(
                ride.deliveryPricesError ?? "Couldn't load prices. Try again.",
                style: message,
              ),
            ),
            TextButton(
              onPressed: notifier.calculateDeliveryFare,
              style: TextButton.styleFrom(
                minimumSize: const Size(48, 48),
                foregroundColor: onPanel,
                textStyle: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
              child: const Text('Try again'),
            ),
          ],
        ),
      );
    } else if (!loading && offered.isEmpty) {
      body = Semantics(
        key: const ValueKey('none'),
        liveRegion: true,
        child: Text(
          'No vehicle can carry a package this size on this route yet.',
          style: message,
        ),
      );
    } else {
      body = Column(
        key: const ValueKey('chips'),
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (offered.isNotEmpty)
            VehicleTypeChips(
              types: [for (final e in offered) e.vehicleType],
              selected: ride.deliveryVehicle,
              enabled: !ride.deliveryPricesLoading,
              onSelected: notifier.selectDeliveryVehicle,
              onPanel: true,
              priceOf: (type) {
                final e = offered.firstWhere((e) => e.vehicleType == type);
                return '₦${formatThousand(e.fare.totalFare)}';
              },
            )
          else
            const SizedBox(height: 48),
          const Gap(4),
          SizedBox(
            height: 3,
            child: loading ? const LinearProgressIndicator() : null,
          ),
        ],
      );
    }

    return AnimatedSwitcher(
      duration: prefersLessMotion(context)
          ? Duration.zero
          : const Duration(milliseconds: 200),
      switchInCurve: Curves.easeOut,
      switchOutCurve: Curves.easeIn,
      child: body,
    );
  }
}
