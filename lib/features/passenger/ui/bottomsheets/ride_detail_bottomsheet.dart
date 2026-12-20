import 'package:drup/core/widgets/custom_button.dart';
import 'package:drup/di/notifiers.dart';
import 'package:drup/features/passenger/model/ride_api_models.dart';
import 'package:drup/features/passenger/ui/widgets/booking_result_dialog.dart';
import 'package:drup/features/passenger/ui/widgets/driver_info_card.dart';
import 'package:drup/resources/app_dimen.dart';
import 'package:drup/router/app_routes.dart';
import 'package:drup/theme/app_colors.dart';
import 'package:drup/theme/app_style.dart';
import 'package:drup/utils/extension.dart';
import 'package:drup/utils/util_functions.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gap/gap.dart';
import 'package:go_router/go_router.dart';

class RideDetailBottomsheet extends ConsumerWidget {
  const RideDetailBottomsheet({
    super.key,
    required this.bookedRide,
    this.canBookAnotherCar = false,
  });
  final BookedRide? bookedRide;

  /// Shows **Book another car**: only right after the rider booked this ride
  /// themselves, not a seat on someone else's shared trip (spec 0003, AC-6).
  final bool canBookAnotherCar;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (bookedRide == null) {
      return const SizedBox.shrink();
    }

    final ride = bookedRide!;
    final rideState = ref.watch(rideNotifierProvider);

    return SafeArea(
      top: true,
      bottom: false,
      child: Container(
        decoration: BoxDecoration(
          color: context.colors.surfaceMuted,
          borderRadius: const BorderRadius.only(
            topLeft: Radius.circular(Corners.c20),
            topRight: Radius.circular(Corners.c20),
          ),
        ),
        child: Column(
          children: [
            // ── Header bar ──
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
              decoration: BoxDecoration(
                color: context.colors.surface,
                borderRadius: BorderRadius.only(
                  topLeft: Radius.circular(Corners.c20),
                  topRight: Radius.circular(Corners.c20),
                ),
              ),
              child: Column(
                children: [
                  // Drag handle
                  Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: context.colors.divider,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  const Gap(16),
                  Text(
                    'Ride Booked',
                    textAlign: TextAlign.center,
                    style: TextStyles.t1.copyWith(
                      fontSize: FontSizes.s24,
                      fontWeight: FontWeight.w700,
                      color: context.colors.textPrimary,
                    ),
                  ),
                  const Gap(4),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: context.colors.warningSoft,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      'Pending Payment',
                      style: TextStyles.t2.copyWith(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: context.colors.warningText,
                      ),
                    ),
                  ),
                ],
              ),
            ),

            // ── Scrollable content ──
            Expanded(
              child: ListView(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                children: [
                  _buildHeaderCard(context, ride),
                  const Gap(12),
                  _buildDriverCard(context, ride),
                  const Gap(12),
                  _buildRouteCard(context, ride),
                  const Gap(12),
                  _buildFareCard(context, ride),
                  const Gap(24),
                ],
              ),
            ),

            // ── Bottom actions ──
            Container(
              color: context.colors.surface,
              padding: const EdgeInsets.only(
                left: 16,
                right: 16,
                bottom: 16,
                top: 8,
              ),
              child: SafeArea(
                top: false,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    CustomButton(
                      text: 'Make Payment',
                      isLoading: rideState.isLoading,
                      onPressed: () async {
                        final result = await ref
                            .read(rideNotifierProvider.notifier)
                            .initializePayment(
                              rideId: ride.id,
                              paymentMethod: 'card',
                            );

                        if (!context.mounted) return;

                        if (result?.authorizationUrl != null) {
                          context.push(
                            AppRoutes.paymentWebViewRoute,
                            extra: {
                              'authorizationUrl': result!.authorizationUrl!,
                              'onPaymentComplete': () async {
                                // Close the payment page and this sheet, or
                                // backing out of ride details lands on this
                                // stale sheet still asking for payment. The
                                // sheet lives in the home ShellRoute's own
                                // navigator, which go_router's pop() never
                                // reaches, so close it through that navigator.
                                // Grab what we need first: closing the sheet
                                // disposes its context and ref.
                                final router = GoRouter.of(context);
                                final sheetNavigator = Navigator.of(context);
                                final rideNotifier = ref.read(
                                  rideNotifierProvider.notifier,
                                );
                                router.pop(); // payment page (root navigator)
                                sheetNavigator.pop(); // this sheet
                                await router.push(
                                  AppRoutes.rideDetailsRoute,
                                  extra: {'ride': ride, 'justPaid': true},
                                );
                                rideNotifier.clearRoute();
                              },
                            },
                          );
                        } else {
                          showPaymentStartFailedDialog(context);
                        }
                      },
                    ),
                    if (canBookAnotherCar)
                      TextButton.icon(
                        onPressed: rideState.isLoading
                            ? null
                            : () => _bookAnotherCar(context, ref),
                        style: TextButton.styleFrom(
                          minimumSize: const Size.fromHeight(48),
                        ),
                        icon: Icon(
                          Icons.add,
                          size: 20,
                          color: context.colors.accent,
                        ),
                        label: Text(
                          'Book another car',
                          style: TextStyles.btnStyle.copyWith(
                            fontSize: 16.0,
                            color: context.colors.accent,
                          ),
                        ),
                      ),
                    TextButton(
                      onPressed: () => _showPayLaterDialog(context, ref),
                      child: Text(
                        'Pay later',
                        style: TextStyles.btnStyle.copyWith(
                          fontSize: 16.0,
                          color: context.colors.textSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Header card – ride type, ref, vehicle
  // ---------------------------------------------------------------------------

  Widget _buildHeaderCard(BuildContext context, BookedRide ride) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: context.colors.surface,
        borderRadius: BorderRadius.circular(Corners.c20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: context.colors.accent.withValues(alpha: 0.06),
                  borderRadius: BorderRadius.circular(Corners.c8),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.directions_car,
                      size: 18,
                      color: context.colors.accent,
                    ),
                    const Gap(6),
                    Text(
                      ride.rideType.capitalizeFirstChar(),
                      style: TextStyles.t2.copyWith(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: context.colors.accent,
                      ),
                    ),
                  ],
                ),
              ),
              const Spacer(),
              Icon(Icons.drive_eta, size: 20, color: context.colors.textSecondary),
              const Gap(4),
              Text(
                ride.vehicleType.capitalizeFirstChar(),
                style: TextStyles.t2.copyWith(
                  fontSize: 13,
                  color: context.colors.textSecondary,
                ),
              ),
            ],
          ),
          const Gap(12),
          GestureDetector(
            onTap: () {
              Clipboard.setData(ClipboardData(text: ride.rideNumber));
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Copied to clipboard')),
              );
            },
            child: Row(
              children: [
                Text(
                  'Ref: ${ride.rideNumber}',
                  style: TextStyles.t2.copyWith(
                    fontSize: FontSizes.s14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const Gap(4),
                Icon(Icons.copy, size: 14, color: context.colors.textSecondary),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Driver card
  // ---------------------------------------------------------------------------

  Widget _buildDriverCard(BuildContext context, BookedRide ride) {
    if (ride.driver != null) {
      return _card(context,
        title: 'Driver',
        child: DriverInfoCard(bookedRide: ride),
      );
    }

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: context.colors.surface,
        borderRadius: BorderRadius.circular(Corners.c20),
      ),
      child: Row(
        children: [
          Container(
            height: 40,
            width: 40,
            decoration: BoxDecoration(
              color: context.colors.surfaceMuted,
              shape: BoxShape.circle,
            ),
            child: Icon(
              Icons.person_outline,
              size: 22,
              color: context.colors.textSecondary,
            ),
          ),
          const Gap(12),
          Expanded(
            child: Text(
              'Driver\'s detail will appear once a driver is assigned to your ride.',
              style: TextStyles.t2.copyWith(
                fontSize: FontSizes.s14,
                color: context.colors.textSecondary,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Route card – pickup & dropoff
  // ---------------------------------------------------------------------------

  Widget _buildRouteCard(BuildContext context, BookedRide ride) {
    return _card(context,
      title: 'Route',
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Column(
              children: [
                Container(
                  height: 18,
                  width: 18,
                  decoration: const BoxDecoration(
                    color: AppColors.pickupMarker,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(Icons.circle, color: context.colors.onAccent, size: 8),
                ),
                Expanded(child: Container(width: 2, color: context.colors.divider)),
                Icon(
                  Icons.location_on,
                  size: 22,
                  color: context.colors.error,
                ),
              ],
            ),
            const Gap(12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Pickup',
                    style: TextStyles.t2.copyWith(
                      fontSize: 12,
                      color: context.colors.textSecondary,
                    ),
                  ),
                  const Gap(2),
                  Text(
                    ride.pickup.name.isNotEmpty
                        ? ride.pickup.name
                        : ride.pickup.address,
                    style: TextStyles.t2.copyWith(fontSize: 14),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  if (ride.scheduledTime != null) ...[
                    const Gap(2),
                    Text(
                      'Pickup: ${formatDate(ride.scheduledTime!)}',
                      style: TextStyles.t2.copyWith(
                        fontSize: 12,
                        color: context.colors.textSecondary,
                      ),
                    ),
                  ],
                  const Gap(16),
                  Text(
                    'Dropoff',
                    style: TextStyles.t2.copyWith(
                      fontSize: 12,
                      color: context.colors.textSecondary,
                    ),
                  ),
                  const Gap(2),
                  Text(
                    ride.dropoff.name.isNotEmpty
                        ? ride.dropoff.name
                        : ride.dropoff.address,
                    style: TextStyles.t2.copyWith(fontSize: 14),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Fare card
  // ---------------------------------------------------------------------------

  Widget _buildFareCard(BuildContext context, BookedRide ride) {
    final fare = ride.fare;
    return _card(context,
      title: 'Fare Breakdown',
      child: Column(
        children: [
          _fareRow(context, 'Base fare', fare.baseFare),
          _fareRow(context, 'Distance fare', fare.distanceFare),
          _fareRow(context, 'Time fare', fare.timeFare),
          if (fare.surgePricing > 0)
            _fareRow(context, 'Surge pricing', fare.surgePricing),
          _fareRow(context, 'Service fee', fare.serviceFee),
          if (fare.tax > 0) _fareRow(context, 'Tax', fare.tax),
          if (fare.discount > 0)
            _fareRow(context, 'Discount', -fare.discount, isDiscount: true),
          const Divider(height: 20),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Total',
                style: TextStyles.t1.copyWith(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
              Text(
                '₦${formatThousand(fare.totalFare)}',
                style: TextStyles.t1.copyWith(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const Gap(8),
          Row(
            children: [
              Icon(Icons.schedule, size: 16, color: context.colors.attention),
              const Gap(4),
              Text(
                'Payment: Pending',
                style: TextStyles.t2.copyWith(
                  fontSize: 13,
                  color: context.colors.warningText,
                ),
              ),
              const Spacer(),
              Text(
                ride.paymentMethod.capitalizeFirstChar(),
                style: TextStyles.t2.copyWith(
                  fontSize: 13,
                  color: context.colors.textSecondary,
                ),
              ),
            ],
          ),
          if (ride.paymentDeadline != null) ...[
            const Gap(8),
            Text(
              'Kindly make payment before ${formatDateTime(ride.paymentDeadline!)} to avoid cancellation.',
              style: TextStyles.t2.copyWith(
                fontSize: 13,
                color: context.colors.warningText,
              ),
            ),
          ],
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Reusable widgets
  // ---------------------------------------------------------------------------

  Widget _card(BuildContext context, {required String title, required Widget child}) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: context.colors.surface,
        borderRadius: BorderRadius.circular(Corners.c20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyles.t1.copyWith(
              fontSize: 15,
              fontWeight: FontWeight.w700,
            ),
          ),
          const Gap(12),
          child,
        ],
      ),
    );
  }

  Widget _fareRow(BuildContext context, String label, double amount, {bool isDiscount = false}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: TextStyles.t2.copyWith(
              fontSize: 14,
              color: context.colors.textSecondary,
            ),
          ),
          Text(
            '${isDiscount ? "- " : ""}₦${formatThousand(amount.abs())}',
            style: TextStyles.t2.copyWith(
              fontSize: 14,
              color: isDiscount ? context.colors.successText : context.colors.textPrimary,
            ),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Book another car (spec 0003, AC-6)
  // ---------------------------------------------------------------------------

  /// Closes this sheet and opens the ride options for the same trip. This
  /// ride stays booked, waiting for payment under Upcoming.
  void _bookAnotherCar(BuildContext context, WidgetRef ref) {
    // Closing the sheet disposes its context and ref, so grab these first.
    final notifier = ref.read(rideNotifierProvider.notifier);
    final messenger = ScaffoldMessenger.of(context);
    Navigator.pop(context);
    messenger.showSnackBar(
      const SnackBar(
        content: Text(
          'Your first ride is saved under Upcoming. Pay for it before the deadline.',
        ),
      ),
    );
    notifier.bookAnotherCar();
  }

  // ---------------------------------------------------------------------------
  // Pay later dialog
  // ---------------------------------------------------------------------------

  void _showPayLaterDialog(BuildContext context, WidgetRef ref) {
    // The dialog opens on the root navigator and this sheet on the home
    // shell's, so popping with the dialog's context alone left the sheet
    // open. Grab the sheet's navigator first: closing it disposes its ref.
    final sheetNavigator = Navigator.of(context);
    final rideNotifier = ref.read(rideNotifierProvider.notifier);
    showDialog(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(
          'Pay Later',
          style: TextStyles.t3.copyWith(
            fontSize: FontSizes.s20,
            fontWeight: FontWeight.w600,
          ),
        ),
        content: Text(
          'Are you sure you want to pay later? Your ride will be cancelled if payment is not made before the deadline.',
          style: TextStyles.h3.copyWith(
            fontSize: FontSizes.s14,
            color: context.colors.textSecondary,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(
              'Cancel',
              style: TextStyles.t2.copyWith(
                fontSize: FontSizes.s16,
                color: context.colors.textSecondary,
              ),
            ),
          ),
          TextButton(
            onPressed: () {
              Navigator.pop(dialogContext); // the dialog
              sheetNavigator.pop(); // this sheet
              rideNotifier.clearRoute();
              showReservedDialog(
                sheetNavigator.context,
                what: 'ride',
                deadline: bookedRide?.paymentDeadline,
              );
            },
            child: Text(
              'Confirm',
              style: TextStyles.t1.copyWith(
                fontSize: FontSizes.s16,
                color: context.colors.accent,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
