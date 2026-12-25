import 'package:drup/features/calls/model/call.dart';
import 'package:drup/features/calls/ui/widgets/call_button.dart';
import 'package:drup/features/chat/provider/chat_list_notifier.dart';
import 'package:drup/features/chat/ui/widgets/chat_button.dart';
import 'package:drup/core/widgets/custom_button.dart';
import 'package:drup/di/notifiers.dart';
import 'package:drup/features/passenger/model/rider_trip_status.dart';
import 'package:drup/features/passenger/model/ride_api_models.dart';
import 'package:drup/features/passenger/ui/widgets/driver_info_card.dart';
import 'package:drup/resources/app_dimen.dart';
import 'package:drup/router/app_routes.dart';
import 'package:drup/theme/app_colors.dart';
import 'package:drup/theme/app_style.dart';
import 'package:drup/utils/convert_util.dart';
import 'package:drup/utils/extension.dart';
import 'package:drup/utils/util_functions.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gap/gap.dart';
import 'package:go_router/go_router.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:drup/features/passenger/ui/widgets/booking_result_dialog.dart';
import 'package:intl/intl.dart';
import '../../../../di/providers.dart';
import 'package:drup/theme/map_style.dart';

class RideDetailsScreen extends ConsumerStatefulWidget {
  const RideDetailsScreen({
    super.key,
    required this.ride,
    this.justPaid = false,
  });
  final BookedRide ride;

  /// Opened straight from the payment page: say whether the payment went
  /// through once the ride loads.
  final bool justPaid;

  @override
  ConsumerState<RideDetailsScreen> createState() => _RideDetailsScreenState();
}

class _RideDetailsScreenState extends ConsumerState<RideDetailsScreen> {
  BookedRide? _ride;
  bool _isLoading = true;
  String? _error;
  bool _isCancelling = false;

  @override
  void initState() {
    super.initState();
    _fetchRide().then((_) => _sayIfPaid());
  }

  Future<void> _sayIfPaid() async {
    if (!widget.justPaid || !mounted || _ride == null) return;
    if (_isPending) {
      await showPaymentNotConfirmedDialog(context);
    } else {
      await showRidePaidDialog(context);
    }
  }

  Future<void> _fetchRide() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    final repo = ref.read(rideRepositoryProvider);
    final response = await repo.getRideById(widget.ride.id);
    if (!mounted) return;
    if (response.success && response.data != null) {
      setState(() {
        _ride = response.data;
        _isLoading = false;
      });
    } else {
      setState(() {
        _error = response.message ?? 'Failed to load ride details';
        _isLoading = false;
      });
    }
  }

  // ---------------------------------------------------------------------------
  // Status helpers
  // ---------------------------------------------------------------------------

  bool get _isPending =>
      _ride != null &&
      isAwaitingPayment(_ride!.status, _ride!.paymentStatus);

  bool get _isExpired =>
      _ride != null && _ride!.status.toLowerCase() == 'expired';

  bool get _canCancel {
    if (_ride == null) return false;
    final s = _ride!.status.toLowerCase();
    return s == 'booked' || s == 'pending';
  }

  // ---------------------------------------------------------------------------
  // Build
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return Scaffold(
        appBar: _buildAppBar(),
        body: const Center(child: CircularProgressIndicator()),
      );
    }

    if (_error != null || _ride == null) {
      return Scaffold(
        appBar: _buildAppBar(),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.error_outline, size: 80, color: context.colors.textHint),
                const Gap(16),
                Text(
                  _error ?? 'Something went wrong',
                  textAlign: TextAlign.center,
                  style: TextStyles.t2.copyWith(color: context.colors.textSecondary),
                ),
                const Gap(12),
                TextButton(
                  onPressed: _fetchRide,
                  child: Text(
                    'Retry',
                    style: TextStyles.btnStyle.copyWith(fontSize: 16),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final ride = _ride!;

    return Scaffold(
      backgroundColor: context.colors.background,
      appBar: _buildAppBar(),
      bottomNavigationBar: _buildBottomActions(),
      body: ListView(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        children: [
          _buildHeaderCard(ride),
          const Gap(12),
          _buildMapPreview(ride),
          const Gap(12),
          _buildRouteCard(ride),
          const Gap(12),
          _buildDriverCard(ride),
          const Gap(12),
          if (ride.isScheduled) ...[_buildScheduleCard(ride), const Gap(12)],
          _buildFareCard(ride),
          const Gap(12),
          _buildHelpCard(),
          const Gap(24),
        ],
      ),
    );
  }

  PreferredSizeWidget _buildAppBar() {
    return AppBar(
      backgroundColor: context.colors.surface,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: true,
      title: Text(
        'Ride Details',
        style: TextStyles.t1.copyWith(
          fontSize: FontSizes.s18,
          fontWeight: FontWeight.w700,
        ),
      ),
      leading: IconButton(
        icon: Icon(Icons.close, color: context.colors.textPrimary),
        onPressed: () => Navigator.of(context).pop(),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Header card – status badge, ride type, ref, date
  // ---------------------------------------------------------------------------

  Widget _buildHeaderCard(BookedRide ride) {
    final dateStr = DateFormat(
      'dd MMM yyyy  •  hh:mm a',
    ).format(ride.createdAt);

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
              // Status chip
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: statusBg(context, ride.status),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  ride.status.replaceAll('_', ' ').capitalizeFirstChar(),
                  style: TextStyles.t2.copyWith(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: statusColor(context, ride.status),
                  ),
                ),
              ),
              const Spacer(),
              // Vehicle type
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

          // Reference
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
          const Gap(4),
          Text(
            dateStr,
            style: TextStyles.t2.copyWith(
              fontSize: 13,
              color: context.colors.textSecondary,
            ),
          ),

          // Ride type badge
          const Gap(10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: context.colors.accent.withValues(alpha: 0.06),
              borderRadius: BorderRadius.circular(Corners.c8),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.directions_car, size: 18, color: context.colors.accent),
                const Gap(6),
                Text(
                  'Ride Type: ${ride.rideType.capitalizeFirstChar()}',
                  style: TextStyles.t2.copyWith(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: context.colors.accent,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Map preview
  // ---------------------------------------------------------------------------

  Widget _buildMapPreview(BookedRide ride) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(Corners.c20),
      child: SizedBox(
        height: 150,
        child: Stack(
          children: [
            GoogleMap(
              style: ref.mapStyle(context),
              mapType: MapType.normal,
              initialCameraPosition: CameraPosition(
                target: LatLng(
                  ride.pickup.coordinates.latitude,
                  ride.pickup.coordinates.longitude,
                ),
                zoom: 13,
              ),
              myLocationButtonEnabled: false,
              zoomControlsEnabled: false,
              liteModeEnabled: true,
            ),
            // Distance / duration badge
            Positioned(
              left: 12,
              top: 8,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: context.colors.surface,
                  borderRadius: BorderRadius.circular(Corners.c20),
                  boxShadow: [
                    BoxShadow(
                      color: context.colors.shadow.withValues(alpha: 0.08),
                      blurRadius: 4,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.call_split, size: 18, color: context.colors.accent),
                    const Gap(4),
                    Text(
                      '${formatDistance(ride.estimatedDistance.toDouble())}, ${formatDuration(ride.estimatedDuration)}',
                      style: TextStyles.t2.copyWith(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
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
  // Route card – pickup & dropoff
  // ---------------------------------------------------------------------------

  Widget _buildRouteCard(BookedRide ride) {
    return _card(
      title: 'Route',
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Dots + line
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
                  // Pickup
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
                  const Gap(16),
                  // Dropoff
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
  // Driver card
  // ---------------------------------------------------------------------------

  Widget _buildDriverCard(BookedRide ride) {
    if (ride.driver case final driver?) {
      return _card(
        title: 'Driver',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            DriverInfoCard(bookedRide: ride),
            // After the trip the rider can still call for 15 minutes, for a
            // forgotten bag (spec 0009, AC-3, AC-20). Chat sits beside it on
            // the same window, and stays to read an earlier chat once it has
            // closed (drupapp spec 0012, AC-29). Each hides itself otherwise,
            // and the row only takes space when one of them may show.
            if (ride.calling.isOpenAt(DateTime.now()) ||
                ref.watch(rideChatsProvider(ride.id))?.isNotEmpty == true)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (ride.calling.isOpenAt(DateTime.now()))
                      CallButton(
                        rideId: ride.id,
                        otherPerson: 'your driver',
                        calling: ride.calling,
                        peer: CallPeer(
                          userId: '',
                          firstName: driver.firstName,
                          photoUrl: driver.profilePhoto,
                          roleLabel: 'Your driver',
                        ),
                      ),
                    ChatButton(
                      rideId: ride.id,
                      calling: ride.calling,
                      otherPerson: 'your driver',
                    ),
                  ],
                ),
              ),
          ],
        ),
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
  // Schedule card – only for scheduled rides
  // ---------------------------------------------------------------------------

  Widget _buildScheduleCard(BookedRide ride) {
    return _card(
      title: 'Schedule',
      child: Column(
        children: [
          _infoRow(
            Icons.calendar_today_outlined,
            'Date',
            DateFormat(
              'dd MMM yyyy',
            ).format(ride.scheduledTime ?? ride.createdAt),
          ),
          const Gap(10),
          _infoRow(
            Icons.access_time_outlined,
            'Time',
            DateFormat('hh:mm a').format(ride.scheduledTime ?? ride.createdAt),
          ),
          if (ride.pickupWindow != null) ...[
            const Gap(10),
            _infoRow(
              Icons.timelapse_outlined,
              'Window',
              '${DateFormat('hh:mm a').format(ride.pickupWindow!.start)} – ${DateFormat('hh:mm a').format(ride.pickupWindow!.end)}',
            ),
          ],
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Fare card
  // ---------------------------------------------------------------------------

  Widget _buildFareCard(BookedRide ride) {
    final fare = ride.fare;
    return _card(
      title: 'Fare Breakdown',
      child: Column(
        children: [
          // Every part and what the rate rule adds after them (rounding
          // up to ₦50, the minimum fare), so the rows add up to the total.
          for (final row in fare.rows)
            _fareRow(row.label, row.amount, isDiscount: row.amount < 0),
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
              Icon(
                _isExpired
                    ? Icons.error_outline
                    : _isPending
                    ? Icons.schedule
                    : Icons.check_circle_outline,
                size: 16,
                color: _isExpired
                    ? context.colors.error
                    : _isPending
                    ? context.colors.attention
                    : context.colors.success,
              ),
              const Gap(4),
              Text(
                _isExpired
                    ? 'Payment Expired'
                    : 'Payment: ${ride.paymentStatus.capitalizeFirstChar()}',
                style: TextStyles.t2.copyWith(
                  fontSize: 13,
                  color: _isExpired
                      ? context.colors.errorText
                      : _isPending
                      ? context.colors.warningText
                      : context.colors.successText,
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
          if (_isPending && ride.paymentDeadline != null) ...[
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
  // Help card
  // ---------------------------------------------------------------------------

  Widget _buildHelpCard() {
    return Container(
      decoration: BoxDecoration(
        color: context.colors.surface,
        borderRadius: BorderRadius.circular(Corners.c20),
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(Corners.c20),
        child: InkWell(
          borderRadius: BorderRadius.circular(Corners.c20),
          onTap: () {},
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Icon(
                  Icons.help_outline,
                  size: 22,
                  color: context.colors.textSecondary,
                ),
                const Gap(12),
                Text(
                  'Get help with ride',
                  style: TextStyles.t2.copyWith(
                    fontSize: FontSizes.s14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const Spacer(),
                Icon(
                  Icons.chevron_right,
                  size: 22,
                  color: context.colors.textSecondary,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Bottom action bar
  // ---------------------------------------------------------------------------

  Widget? _buildBottomActions() {
    if (!_isPending && !_canCancel && !_isExpired) return null;

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.only(left: 16, right: 16, bottom: 16, top: 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_isExpired)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                decoration: BoxDecoration(
                  color: context.colors.errorSoft,
                  borderRadius: BorderRadius.circular(Corners.c8),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.error_outline,
                      size: 20,
                      color: context.colors.error,
                    ),
                    const Gap(8),
                    Expanded(
                      child: Text(
                        'This ride has expired. Payment is no longer available.',
                        style: TextStyles.t2.copyWith(
                          fontSize: 13,
                          color: context.colors.errorText,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            if (_isExpired && kDebugMode) ...[
              const Gap(10),
              CustomButton(
                text: 'Cancel Expired Ride (DEV)',
                isLoading: _isCancelling,
                backgroundColor: context.colors.errorSoft,
                textStyle: TextStyles.t2.copyWith(
                  fontSize: FontSizes.s16,
                  fontWeight: FontWeight.w600,
                  color: context.colors.errorText,
                ),
                onPressed: _handleCancel,
              ),
            ],
            if (!_isExpired && _isPending)
              CustomButton(text: 'Make Payment', onPressed: _handlePayment),
            if (!_isExpired && _isPending && _canCancel) const Gap(10),
            if (_canCancel)
              CustomButton(
                text: 'Cancel Ride',
                isLoading: _isCancelling,
                backgroundColor: context.colors.errorSoft,
                textStyle: TextStyles.t2.copyWith(
                  fontSize: FontSizes.s16,
                  fontWeight: FontWeight.w600,
                  color: context.colors.errorText,
                ),
                onPressed: _handleCancel,
              ),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Actions
  // ---------------------------------------------------------------------------

  Future<void> _handlePayment() async {
    final result = await ref
        .read(rideNotifierProvider.notifier)
        .initializePayment(rideId: _ride!.id, paymentMethod: 'card');

    if (result?.authorizationUrl != null && mounted) {
      await context.push(
        AppRoutes.paymentWebViewRoute,
        extra: {
          'authorizationUrl': result!.authorizationUrl!,
          'onPaymentComplete': () {
            if (mounted) context.pop(); // close the payment page
          },
        },
      );
      // However the payment page closed (paid, X, back), reload: the payment
      // may have gone through even if the page never reported it.
      if (mounted) await _fetchRide();
    } else if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Failed to initialize payment. Please try again.'),
        ),
      );
    }
  }

  Future<void> _handleCancel() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Cancel Ride'),
        content: const Text('Are you sure you want to cancel this ride?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('No'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(
              'Yes, Cancel',
              style: TextStyle(color: context.colors.errorText),
            ),
          ),
        ],
      ),
    );

    if (confirm != true) return;

    setState(() => _isCancelling = true);

    final success = await ref
        .read(rideNotifierProvider.notifier)
        .cancelRide(_ride!.id, reason: 'User cancelled ride');

    setState(() => _isCancelling = false);

    if (mounted) {
      if (success) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Ride cancelled successfully.')),
        );
        Navigator.of(context).pop();
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Failed to cancel ride. Please try again.'),
          ),
        );
      }
    }
  }

  // ---------------------------------------------------------------------------
  // Reusable widgets
  // ---------------------------------------------------------------------------

  Widget _card({required String title, required Widget child}) {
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

  Widget _infoRow(IconData icon, String label, String value) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 18, color: context.colors.textSecondary),
        const Gap(10),
        SizedBox(
          width: 80,
          child: Text(
            label,
            style: TextStyles.t2.copyWith(
              fontSize: 13,
              color: context.colors.textSecondary,
            ),
          ),
        ),
        Expanded(
          child: Text(value, style: TextStyles.t2.copyWith(fontSize: 14)),
        ),
      ],
    );
  }

  Widget _fareRow(String label, double amount, {bool isDiscount = false}) {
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
}
