import 'dart:async';

import 'package:drup/features/ads/model/ad.dart';
import 'package:drup/features/ads/ui/ad_slot.dart';
import 'package:drup/di/notifiers.dart';
import 'package:drup/resources/app_assets.dart';
import 'package:drup/resources/app_dimen.dart';
import 'package:drup/router/app_routes.dart';
import 'package:drup/theme/app_colors.dart';
import 'package:drup/theme/app_style.dart';
import 'package:drup/utils/extension.dart';
import 'package:drup/utils/util_functions.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gap/gap.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import '../../model/ride_api_models.dart';
import '../../model/ride_history_filter.dart';
import '../../provider/ride_notifier.dart' show RideState;
import '../../../../di/providers.dart';

typedef _StatusFilter = RideHistoryFilter;

class RideHistoryScreen extends ConsumerStatefulWidget {
  const RideHistoryScreen({super.key});

  @override
  ConsumerState<RideHistoryScreen> createState() => _RideHistoryScreenState();
}

class _RideHistoryScreenState extends ConsumerState<RideHistoryScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;

  bool _isLoadingUpcoming = true;
  bool _isLoadingHistory = true;
  List<BookedRide> _upcomingRides = [];
  List<BookedRide> _historyRides = [];
  String? _upcomingError;
  String? _historyError;
  bool _hasMore = false;
  bool _isLoadingMore = false;
  int _page = 1;

  _StatusFilter _ridesFilter = _StatusFilter.upcoming;
  _StatusFilter _deliveryFilter = _StatusFilter.upcoming;

  /// Live changes to any of the person's rides or deliveries (matched, picked
  /// up, finished, cancelled), so the lists never show a stale status.
  StreamSubscription<String>? _updates;
  Timer? _refreshSoon;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _fetchAllData();
    });
    // One change can send a few events (the person's own and the ride
    // room's), so wait for them to settle and read once, without spinners.
    _updates = ref.read(socketClientProvider).onRideUpdated.listen((_) {
      _refreshSoon?.cancel();
      _refreshSoon = Timer(const Duration(milliseconds: 400), () {
        if (mounted) _fetchAllData(quiet: true);
      });
    });
  }

  /// Reads both lists. [quiet] keeps what is on screen while it loads, and
  /// keeps it (with no error) if the read fails.
  Future<void> _fetchAllData({bool quiet = false}) async {
    await Future.wait([
      _fetchUpcomingRides(quiet: quiet),
      _fetchRideHistory(quiet: quiet),
    ]);
  }

  Future<void> _fetchUpcomingRides({bool quiet = false}) async {
    if (!quiet) {
      setState(() {
        _isLoadingUpcoming = true;
        _upcomingError = null;
      });
    }

    try {
      final rideRepo = ref.read(rideRepositoryProvider);
      final response = await rideRepo.getActiveRideFromApi();
      final status = response.statusCode;
      // No active ride is an ordinary answer. Only a real fault is an error.
      final failed = !response.success && (status == null || status >= 500);
      if (!mounted || (quiet && failed)) return;
      setState(() {
        _upcomingRides = response.success && response.data?.ride != null
            ? [response.data!.ride!]
            : [];
        _upcomingError = failed ? _loadFailedMessage : null;
        _isLoadingUpcoming = false;
      });
    } catch (_) {
      // A reply the app could not read must not leave the spinner on.
      if (!mounted || quiet) return;
      setState(() {
        _upcomingRides = [];
        _upcomingError = _loadFailedMessage;
        _isLoadingUpcoming = false;
      });
    }
  }

  static const _loadFailedMessage =
      'We could not load your rides. Check your connection and try again.';

  Future<void> _fetchRideHistory({bool quiet = false}) async {
    if (!quiet) {
      setState(() {
        _isLoadingHistory = true;
        _historyError = null;
      });
    }

    final ok = await ref.read(rideNotifierProvider.notifier).fetchRideHistory();
    if (!mounted || (quiet && !ok)) return;
    final RideState rideState = ref.read(rideNotifierProvider);

    setState(() {
      _page = 1;
      _hasMore = ok && rideState.historyHasMore;
      _historyRides = ok ? rideState.rideHistory : _historyRides;
      _historyError = ok ? null : _loadFailedMessage;
      _isLoadingHistory = false;
    });
  }

  /// The next page of ride history, added under the ones already shown.
  Future<void> _loadMore() async {
    if (_isLoadingMore || !_hasMore || _isLoadingHistory) return;
    setState(() => _isLoadingMore = true);

    final ok = await ref
        .read(rideNotifierProvider.notifier)
        .fetchRideHistory(page: _page + 1);
    if (!mounted) return;
    final rideState = ref.read(rideNotifierProvider);

    setState(() {
      if (ok) {
        _page += 1;
        _historyRides = rideState.rideHistory;
        _hasMore = rideState.historyHasMore;
      }
      _isLoadingMore = false;
    });
    if (!ok) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text(_loadFailedMessage)));
    }
  }

  @override
  void dispose() {
    _updates?.cancel();
    _refreshSoon?.cancel();
    _tabController.dispose();
    super.dispose();
  }

  // ---------------------------------------------------------------------------
  // Helpers to partition data by category (ride vs delivery) and status chip
  // ---------------------------------------------------------------------------

  bool _isDelivery(BookedRide r) => r.rideType == 'delivery';

  List<BookedRide> _filterByStatus(
    List<BookedRide> all,
    _StatusFilter filter, {
    required bool delivery,
  }) => filterRides(
    history: all,
    active: _upcomingRides,
    filter: filter,
    delivery: delivery,
  );

  Future<void> Function() _refreshForFilter(_StatusFilter filter) {
    switch (filter) {
      case _StatusFilter.upcoming:
        return _fetchAllData;
      case _StatusFilter.completed:
      case _StatusFilter.cancelled:
        return _fetchRideHistory;
    }
  }

  String? _errorForFilter(_StatusFilter filter) =>
      filter == _StatusFilter.upcoming
      ? (_upcomingError ?? _historyError)
      : _historyError;

  bool _isLoadingForFilter(_StatusFilter filter) {
    switch (filter) {
      case _StatusFilter.upcoming:
        return _isLoadingUpcoming;
      case _StatusFilter.completed:
      case _StatusFilter.cancelled:
        return _isLoadingHistory;
    }
  }

  // ---------------------------------------------------------------------------
  // Build
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.colors.background,
      appBar: AppBar(
        elevation: 0,
        centerTitle: true,
        title: Text(
          'My Rides',
          style: TextStyles.t1.copyWith(
            fontSize: 20,
            fontWeight: FontWeight.w600,
          ),
        ),
        bottom: TabBar(
          controller: _tabController,
          labelColor: context.colors.accent,
          unselectedLabelColor: context.colors.textSecondary,
          indicatorColor: context.colors.accent,
          tabs: const [
            Tab(text: 'Rides'),
            Tab(text: 'Delivery'),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabController,
        children: [
          _buildCategoryTab(
            filter: _ridesFilter,
            onFilterChanged: (f) => setState(() => _ridesFilter = f),
            isDelivery: false,
          ),
          _buildCategoryTab(
            filter: _deliveryFilter,
            onFilterChanged: (f) => setState(() => _deliveryFilter = f),
            isDelivery: true,
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Category tab (Rides or Delivery) with status chips
  // ---------------------------------------------------------------------------

  Widget _buildCategoryTab({
    required _StatusFilter filter,
    required ValueChanged<_StatusFilter> onFilterChanged,
    required bool isDelivery,
  }) {
    final rides = _filterByStatus(_historyRides, filter, delivery: isDelivery);
    final loading = _isLoadingForFilter(filter);
    final onRefresh = _refreshForFilter(filter);

    final label = isDelivery ? 'deliveries' : 'rides';

    final emptyConfig = {
      _StatusFilter.upcoming: (
        icon: Icons.schedule,
        title: 'No upcoming $label',
        subtitle: 'Scheduled $label will appear here',
      ),
      _StatusFilter.completed: (
        icon: Icons.history,
        title: 'No completed $label yet',
        subtitle: 'Your $label history will appear here',
      ),
      _StatusFilter.cancelled: (
        icon: Icons.cancel_outlined,
        title: 'No cancelled $label',
        subtitle: 'Cancelled $label will appear here',
      ),
    }[filter]!;

    return Column(
      children: [
        // Status filter chips
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            children: _StatusFilter.values.map((f) {
              final selected = f == filter;
              return Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(
                  label: Text(f.name.capitalizeFirstChar()),
                  selected: selected,
                  onSelected: (_) => onFilterChanged(f),
                  selectedColor: context.colors.accent,
                  labelStyle: TextStyles.t2.copyWith(
                    fontSize: 13,
                    color: selected
                        ? context.colors.onAccent
                        : context.colors.textSecondary,
                  ),
                  backgroundColor: context.colors.surfaceMuted,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(20),
                    side: BorderSide.none,
                  ),
                  showCheckmark: false,
                ),
              );
            }).toList(),
          ),
        ),

        // Content
        Expanded(
          child: _buildTab(
            isLoading: loading,
            error: _errorForFilter(filter),
            rides: rides,
            emptyIcon: emptyConfig.icon,
            emptyTitle: emptyConfig.title,
            emptySubtitle: emptyConfig.subtitle,
            onRefresh: onRefresh,
            showAdWhenEmpty: !isDelivery,
          ),
        ),
      ],
    );
  }

  Widget _buildTab({
    required bool isLoading,
    String? error,
    required List<BookedRide> rides,
    required IconData emptyIcon,
    required String emptyTitle,
    required String emptySubtitle,
    required Future<void> Function() onRefresh,
    bool showAdWhenEmpty = false,
  }) {
    final height = MediaQuery.of(context).size.height;

    if (isLoading) {
      return Padding(
        padding: EdgeInsets.only(top: height * 0.2),
        child: const Align(
          alignment: Alignment.topCenter,
          child: SizedBox.square(
            dimension: 30,
            child: CircularProgressIndicator(),
          ),
        ),
      );
    }

    // A failed load is not an empty list: say so, and offer to try again.
    if (error != null && rides.isEmpty) {
      return _buildError(error, onRefresh);
    }

    return _buildRideList(
      rides: rides,
      emptyIcon: emptyIcon,
      emptyTitle: emptyTitle,
      emptySubtitle: emptySubtitle,
      onRefresh: onRefresh,
      showAdWhenEmpty: showAdWhenEmpty,
    );
  }

  Widget _buildError(String message, Future<void> Function() onRetry) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.wifi_off_rounded,
              size: 64,
              color: context.colors.textHint,
            ),
            const Gap(16),
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyles.t2.copyWith(
                fontSize: 16,
                color: context.colors.textSecondary,
              ),
            ),
            const Gap(16),
            SizedBox(
              height: 48,
              child: FilledButton(
                onPressed: onRetry,
                child: const Text('Try again'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRideList({
    required List<BookedRide> rides,
    required IconData emptyIcon,
    required String emptyTitle,
    required String emptySubtitle,
    required Future<void> Function() onRefresh,
    bool showAdWhenEmpty = false,
  }) {
    final height = MediaQuery.of(context).size.height;
    if (rides.isEmpty) {
      return Padding(
        padding: EdgeInsets.only(top: height * 0.05),
        child: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.start,
            children: [
              Icon(emptyIcon, size: 80, color: context.colors.textHint),
              const Gap(16),
              Text(
                emptyTitle,
                style: TextStyles.t2.copyWith(
                  fontSize: 16,
                  color: context.colors.textSecondary,
                ),
              ),
              const Gap(8),
              Text(
                emptySubtitle,
                style: TextStyles.t2.copyWith(
                  fontSize: 14,
                  color: context.colors.textHint,
                ),
              ),
              // Ad slot (spec 0010): Rides tab only, below the empty message.
              if (showAdWhenEmpty)
                const AdSlot(
                  placement: AdPlacement.ridesEmpty,
                  padding: EdgeInsets.fromLTRB(16, 24, 16, 0),
                ),
            ],
          ),
        ),
      );
    }

    // Group rides by month/year
    Map<String, List<BookedRide>> grouped = {};
    for (final ride in rides) {
      final key = DateFormat('MMMM yyyy').format(ride.createdAt);
      grouped.putIfAbsent(key, () => []).add(ride);
    }

    // Flatten to a list of headers and rides
    final List<dynamic> items = [];
    grouped.forEach((month, rides) {
      items.add(month);
      items.addAll(rides);
    });

    return RefreshIndicator(
      onRefresh: onRefresh,
      child: NotificationListener<ScrollNotification>(
        onNotification: (n) {
          if (n.metrics.extentAfter < 300) _loadMore();
          return false;
        },
        child: ListView.builder(
          padding: const EdgeInsets.all(16),
          physics: const AlwaysScrollableScrollPhysics(),
          itemCount: items.length + (_hasMore ? 1 : 0),
          itemBuilder: (context, index) {
            if (index == items.length) {
              // More rides wait on the server (scrolling here also loads them).
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Center(
                  child: _isLoadingMore
                      ? const SizedBox.square(
                          dimension: 28,
                          child: CircularProgressIndicator(),
                        )
                      : SizedBox(
                          height: 48,
                          child: TextButton(
                            onPressed: _loadMore,
                            child: const Text('Load more'),
                          ),
                        ),
                ),
              );
            }
            final item = items[index];
            if (item is String) {
              // Section header
              return Padding(
                padding: const EdgeInsets.only(top: 16, bottom: 8),
                child: Text(
                  item,
                  style: TextStyles.t1.copyWith(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: context.colors.textPrimary,
                  ),
                ),
              );
            } else if (item is BookedRide) {
              return _buildRideCard(item);
            } else {
              return const SizedBox.shrink();
            }
          },
        ),
      ),
    );
  }

  Widget _buildRideCard(BookedRide ride) {
    final formattedDate = DateFormat(
      'dd MMM yyyy  •  hh:mm a',
    ).format(ride.createdAt);
    final formattedFare = '₦${formatThousand(ride.fare.totalFare)}';
    final isDelivery = _isDelivery(ride);

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: context.colors.surface,
        borderRadius: BorderRadius.circular(Corners.c20),
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(Corners.c20),
        child: InkWell(
          borderRadius: BorderRadius.circular(Corners.c20),
          onTap: () {
            if (isDelivery) {
              context.push(AppRoutes.deliveryDetailsRoute, extra: ride.id);
            } else {
              context.push(AppRoutes.rideDetailsRoute, extra: ride);
            }
          },
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // ── Top row: status chip + fare ──
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: _statusBg(ride.status),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        ride.status.replaceAll('_', ' ').capitalizeFirstChar(),
                        style: TextStyles.t2.copyWith(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: _statusColor(ride.status),
                        ),
                      ),
                    ),
                    const Gap(8),
                    Icon(
                      isDelivery
                          ? Icons.local_shipping_outlined
                          : Icons.drive_eta,
                      size: 16,
                      color: context.colors.textSecondary,
                    ),
                    const Gap(4),
                    Text(
                      ride.vehicleType.capitalizeFirstChar(),
                      style: TextStyles.t2.copyWith(
                        fontSize: 12,
                        color: context.colors.textSecondary,
                      ),
                    ),
                    const Spacer(),
                    Text(
                      formattedFare,
                      style: TextStyles.t1.copyWith(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),

                const Gap(14),

                // ── Route: pickup → dropoff ──
                IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Column(
                        children: [
                          Container(
                            height: 14,
                            width: 14,
                            decoration: const BoxDecoration(
                              color: AppColors.pickupMarker,
                              shape: BoxShape.circle,
                            ),
                            child: Icon(
                              Icons.circle,
                              color: context.colors.onAccent,
                              size: 6,
                            ),
                          ),
                          Expanded(
                            child: Container(
                              width: 2,
                              color: context.colors.divider,
                            ),
                          ),
                          Icon(
                            Icons.location_on,
                            size: 18,
                            color: context.colors.error,
                          ),
                        ],
                      ),
                      const Gap(10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              ride.pickup.name.isNotEmpty
                                  ? ride.pickup.name
                                  : ride.pickup.address,
                              style: TextStyles.t2.copyWith(fontSize: 14),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            const Gap(14),
                            Text(
                              ride.dropoff.name.isNotEmpty
                                  ? ride.dropoff.name
                                  : ride.dropoff.address,
                              style: TextStyles.t2.copyWith(fontSize: 14),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),

                const Gap(12),

                // ── Bottom row: schedule info + date ──
                Row(
                  children: [
                    if (ride.scheduledTime != null) ...[
                      ImageIcon(
                        AssetImage(AppAssets.scheduleIcon),
                        size: 16,
                        color: context.colors.accent,
                      ),
                      const Gap(4),
                      Text(
                        '${formatDate(ride.scheduledTime!)}${ride.pickupWindow != null ? ' • ${formatTime(ride.pickupWindow!.start)}' : ''}',
                        style: TextStyles.t2.copyWith(
                          fontSize: 12,
                          color: context.colors.accent,
                        ),
                      ),
                      const Spacer(),
                    ] else ...[
                      const Spacer(),
                    ],
                    Text(
                      formattedDate,
                      style: TextStyles.t2.copyWith(
                        fontSize: 12,
                        color: context.colors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Status color helpers
  // ---------------------------------------------------------------------------

  Color _statusColor(String status) {
    switch (status.toLowerCase()) {
      case 'completed':
        return context.colors.success;
      case 'cancelled' || 'expired':
        return context.colors.error;
      case 'in_progress' || 'matched' || 'picked_up':
        return context.colors.accent;
      case 'confirmed':
        return context.colors.accent;
      default:
        return context.colors.attention;
    }
  }

  Color _statusBg(String status) {
    switch (status.toLowerCase()) {
      case 'completed':
        return context.colors.successSoft;
      case 'cancelled' || 'expired':
        return context.colors.errorSoft;
      case 'in_progress' || 'matched' || 'picked_up':
        return context.colors.accent.withValues(alpha: 0.1);
      case 'confirmed':
        return context.colors.accent.withValues(alpha: 0.1);
      default:
        return context.colors.warningSoft;
    }
  }
}
