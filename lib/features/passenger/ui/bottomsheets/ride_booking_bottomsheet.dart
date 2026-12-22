import 'package:drup/features/passenger/ui/widgets/nearby_booking_dialog.dart';
import 'package:drup/core/widgets/custom_button.dart';
import 'package:drup/core/widgets/permission_explainer_sheet.dart';
import 'package:drup/di/providers.dart';
import 'package:drup/di/notifiers.dart';
import 'package:drup/features/passenger/model/ride_api_models.dart';
import 'package:drup/features/passenger/provider/ride_notifier.dart';
import 'package:drup/features/passenger/ui/bottomsheets/delivery_confirm_bottomsheet.dart';
import 'package:drup/features/passenger/ui/bottomsheets/ride_confirmation_bottomsheet.dart';
import 'package:drup/features/passenger/ui/bottomsheets/ride_detail_bottomsheet.dart';
import 'package:drup/features/passenger/ui/widgets/connect_driver_widget.dart';
import 'package:drup/features/passenger/ui/widgets/driver_matched_widget.dart';
import 'package:drup/features/passenger/ui/widgets/home_content_widget.dart';
import 'package:drup/features/passenger/ui/widgets/ride_card_widget.dart';
import 'package:drup/features/passenger/ui/widgets/search_ride_widget.dart';
import 'package:drup/features/passenger/ui/widgets/vehicle_type_chips.dart';
import 'package:drup/features/passenger/ui/screens/pick_delivery_location_screen.dart';
import 'package:drup/resources/app_dimen.dart';
import 'package:drup/router/app_routes.dart';
import 'package:drup/theme/app_style.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gap/gap.dart';
import 'package:go_router/go_router.dart';
import 'package:drup/utils/extension.dart';

class RideBookingBottomsheet extends ConsumerStatefulWidget {
  const RideBookingBottomsheet({
    super.key,
    this.onClose,
    this.onWhereToTap,
    this.onScheduleRide,
    this.onEditRide,
  });
  final VoidCallback? onWhereToTap;
  final VoidCallback? onScheduleRide;
  final VoidCallback? onEditRide;
  final VoidCallback? onClose;

  @override
  ConsumerState<RideBookingBottomsheet> createState() =>
      _RideBookingBottomsheetState();
}

class _RideBookingBottomsheetState
    extends ConsumerState<RideBookingBottomsheet> {
  @override
  void dispose() {
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return _buildContent();
  }

  Widget _buildContent() {
    final rideState = ref.watch(rideNotifierProvider);

    // Say each new error once, and only while this sheet is on screen: the
    // screen in front (the stop details form, say) shows its own. Showing it
    // on every rebuild brought old errors back on later screens.
    ref.listen<String?>(rideNotifierProvider.select((s) => s.errorMessage), (
      before,
      now,
    ) {
      if (now == null || now == before) return;
      if (!(ModalRoute.of(context)?.isCurrent ?? true)) return;
      showErrorSnackbar(now);
    });

    switch (rideState.rideScheduleState) {
      case RideScheduleState.idle:
        return HomeContentWidget(
          onRideTapped: () {
            context.push(AppRoutes.pickRideLocationRoute);
          },
          onDeliveryTapped: () {
            context.push(AppRoutes.pickDeliveryLocationRoute);
          },
        );

      case RideScheduleState.showRideConfirmRoutes:
        return RideConfirmationBottomSheet(
          pickupLocation: rideState.pickupLocation?.name ?? '',
          destinationLocation: rideState.dropoffLocation?.name ?? '',
          isLoading: rideState.isLoading,
          estimate: rideState.fareEstimates.isNotEmpty
              ? rideState.fareEstimates[0]
              : null,
          onScheduleRide: widget.onScheduleRide,
          onEditRide: () {
            widget.onEditRide?.call();
          },
        );

      case RideScheduleState.showDeliveryConfirmRoutes:
        return DeliveryConfirmationBottomSheet(
          pickupLocation: rideState.pickupLocation?.name ?? '',
          destinationLocation: rideState.dropoffLocation?.name ?? '',
          onScheduleRide: widget.onScheduleRide,
          onEditRide: () => openDeliveryRouteToEdit(context),
        );

      case RideScheduleState.showSearchingRide:
        final notifier = ref.read(rideNotifierProvider.notifier);
        return SearchRideWidget(
          isSlotSelected: rideState.selectedRideSlot != null,
          failed: rideState.searchFailed,
          onRetry: notifier.getAvailableSlots,
          onCancel: notifier.cancelSlotSearch,
        );

      case RideScheduleState.showAvailableRides:
        return _buildAvailableRidesState(
          ride: rideState,
          selectedRideSlot: rideState.selectedRideSlot,
          rideSlots: rideState.rideSlots,
        );

      case RideScheduleState
          .showConnectingDriver: // connectingDriver and driverMatched are not used
        return ConnectDriverWidget();

      case RideScheduleState.showDriverMatched:
        return DriverMatchedWidget(ride: rideState.bookedRide);
    }
  }

  Widget _buildAvailableRidesState({
    required RideState ride,
    RideSlot? selectedRideSlot,
    List<RideSlot> rideSlots = const [],
  }) {
    return Container(
      alignment: Alignment.topCenter,
      decoration: BoxDecoration(
        color: context.colors.surface,
        borderRadius: BorderRadius.only(
          topLeft: Radius.circular(Corners.c20),
          topRight: Radius.circular(Corners.c20),
        ),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 16.0),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          Gap(20.0),

          // Vehicle first, then the options priced for it (spec 0002).
          VehicleTypeChips(
            types: ride.offeredVehicleTypes,
            selected: ride.selectedVehicleType,
            enabled: !ride.isLoading,
            onSelected: ref
                .read(rideNotifierProvider.notifier)
                .selectVehicleType,
          ),
          Gap(8.0),
          SizedBox(
            height: 3,
            child: ride.isLoading ? const LinearProgressIndicator() : null,
          ),
          if (!ride.isLoading && rideSlots.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 24),
              child: Text(
                'No prices for this vehicle right now. Pick another one.',
                textAlign: TextAlign.center,
                style: TextStyles.t2.copyWith(fontSize: 16),
              ),
            ),

          ListView.separated(
            padding: EdgeInsets.zero,
            shrinkWrap: true,
            primary: false,
            physics: NeverScrollableScrollPhysics(),
            itemBuilder: (context, index) {
              final rideSlot = rideSlots[index];
              return RideCardWidget(
                isIndividual: index == 0,
                isSelected: selectedRideSlot?.rideType == rideSlot.rideType,
                rideSlot: rideSlot,
                requestedTime: ride.scheduleTime,
                onTap: () {
                  ref
                      .read(rideNotifierProvider.notifier)
                      .setSelectedRideSlot(rideSlot);
                },
              );
            },
            separatorBuilder: (context, index) => Divider(
              height: 1,
              color: context.colors.divider.withValues(alpha: 0.2),
              thickness: 0.5,
            ),
            itemCount: rideSlots.length,
          ),

          Gap(20.0),

          // Schedule Ride Button
          CustomButton(
            text: 'Continue',
            onPressed: () async {
              if (selectedRideSlot == null) {
                showErrorSnackbar('Please select a ride');
                return;
              }

              final result = await ref
                  .read(rideNotifierProvider.notifier)
                  .bookRide(
                    rideType: selectedRideSlot.rideType!,
                    joinRideId: selectedRideSlot
                        .joinTarget(ride.scheduleTime)
                        ?.rideId,
                    confirmNearby: (question) =>
                        showNearbyBookingDialog(context, question),
                  );

              if (result != null) {
                // First booking: say why notifications help (spec 0005),
                // before the details sheet, which can lead on to payment.
                await maybeAskForNotifications(
                  context,
                  ref.read(userRepositoryProvider),
                  title: 'Know when your driver arrives',
                  line:
                      "We'll tell you when a driver accepts, arrives, and when your trip ends.",
                  onAllowed: ref
                      .read(authRepositoryProvider)
                      .registerDeviceToken,
                );
                if (!context.mounted) return;
                _showBookDetailBottomsheet(result);
              }
            },
            isLoading: ride.isLoading,
            progressColor: context.colors.accent,
            backgroundColor: selectedRideSlot != null
                ? context.colors.accent
                : context.colors.surfaceMuted,
            textStyle: TextStyles.btnStyle.copyWith(
              color: context.colors.onAccent,
            ),
          ),
          Gap(MediaQuery.of(context).size.height * 0.06),
        ],
      ),
    );
  }

  void _showBookDetailBottomsheet(BookedRide bookedRide) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => RideDetailBottomsheet(
        bookedRide: bookedRide,
        canBookAnotherCar:
            ref
                .read(rideNotifierProvider.notifier)
                .lastRideBookingFor(bookedRide.id) !=
            null,
      ),
    );
  }

  // show action snackbar for errors
  void showErrorSnackbar(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          message,
          style: TextStyles.body2.copyWith(fontSize: 14.0),
        ),
      ),
    );
  }
}
