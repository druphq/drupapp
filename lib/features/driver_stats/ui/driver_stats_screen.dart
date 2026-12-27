import 'package:drup/core/widgets/custom_button.dart';
import 'package:drup/core/widgets/custom_shimmer_widget.dart';
import 'package:drup/features/driver_stats/model/driver_stats.dart';
import 'package:drup/features/driver_stats/provider/driver_stats_notifier.dart';
import 'package:drup/features/driver_stats/ui/widgets/earnings_chart.dart';
import 'package:drup/resources/app_dimen.dart';
import 'package:drup/theme/app_style.dart';
import 'package:drup/utils/extension.dart';
import 'package:drup/utils/util_functions.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gap/gap.dart';
import 'package:intl/intl.dart';

/// My Stats: the driver's earnings and trips for today, this week, this month
/// or all time (drupapp spec 0013).
class DriverStatsScreen extends ConsumerStatefulWidget {
  const DriverStatsScreen({super.key});

  @override
  ConsumerState<DriverStatsScreen> createState() => _DriverStatsScreenState();
}

class _DriverStatsScreenState extends ConsumerState<DriverStatsScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(
    length: StatsPeriod.values.length,
    vsync: this,
  )..addListener(_onTab);

  @override
  void initState() {
    super.initState();
    // Opens on Today (AC-4).
    WidgetsBinding.instance.addPostFrameCallback((_) => _load(_period));
  }

  StatsPeriod get _period => StatsPeriod.values[_tabs.index];

  /// Each time a tab is chosen it reads again, keeping its last numbers on
  /// screen while it does (AC-15).
  void _onTab() {
    if (!_tabs.indexIsChanging) _load(_period);
  }

  Future<void> _load(StatsPeriod period) =>
      ref.read(driverStatsProvider.notifier).load(period);

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(
        elevation: 0,
        centerTitle: true,
        title: Text(
          'My Stats',
          style: TextStyles.t1.copyWith(
            fontSize: 20,
            fontWeight: FontWeight.w600,
          ),
        ),
        bottom: TabBar(
          controller: _tabs,
          labelColor: colors.accent,
          unselectedLabelColor: colors.textSecondary,
          indicatorColor: colors.accent,
          labelStyle: TextStyles.t3.copyWith(fontWeight: FontWeight.w600),
          unselectedLabelStyle: TextStyles.t3,
          labelPadding: const EdgeInsets.symmetric(horizontal: 4),
          tabs: [
            for (final period in StatsPeriod.values)
              Tab(height: 48, text: period.label),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabs,
        children: [
          for (final period in StatsPeriod.values)
            _PeriodView(period: period, onRetry: () => _load(period)),
        ],
      ),
    );
  }
}

class _PeriodView extends ConsumerWidget {
  const _PeriodView({required this.period, required this.onRetry});

  final StatsPeriod period;
  final Future<void> Function() onRetry;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(driverStatsProvider);
    final stats = state.stats[period];
    final error = state.errors[period];

    if (stats == null) {
      if (error != null) {
        return _ErrorState(message: error, onRetry: onRetry);
      }
      return const _Skeleton();
    }

    return RefreshIndicator(
      color: context.colors.accent,
      onRefresh: onRetry,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
        children: [
          if (error != null) ...[
            _ErrorBanner(message: error, onRetry: onRetry),
            const Gap(12),
          ],
          _EarningsCard(stats: stats),
          const Gap(12),
          _PayoutCard(amount: stats.pendingPayout),
          const Gap(12),
          if (stats.bars.isNotEmpty) ...[
            _Section(
              title: stats.period == StatsPeriod.all
                  ? 'Earnings by month'
                  : 'Earnings by day',
              child: EarningsChart(period: stats.period, bars: stats.bars),
            ),
            const Gap(12),
          ],
          if (stats.hasTrips)
            _TripsCard(stats: stats)
          else
            const _NoTripsCard(),
          const Gap(12),
          _OffersCard(stats: stats),
          const Gap(12),
          _CancelsCard(stats: stats),
          const Gap(12),
          _RatingCard(stats: stats),
        ],
      ),
    );
  }
}

/// The period's start, in the words a driver would use.
String _since(StatsPeriod period) => switch (period) {
  StatsPeriod.today => 'Since midnight',
  StatsPeriod.week => 'Since Monday',
  StatsPeriod.month => 'Since the 1st of the month',
  StatsPeriod.all => 'Since you started driving',
};

class _EarningsCard extends StatelessWidget {
  const _EarningsCard({required this.stats});

  final DriverStats stats;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Semantics(
      container: true,
      label:
          'Earned ${stats.period.label.toLowerCase()}: '
          '${formatThousand(stats.earningsTotal)} naira',
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: colors.brandPanel,
          borderRadius: BorderRadius.circular(Corners.c20),
          boxShadow: [
            BoxShadow(
              color: colors.shadow,
              blurRadius: 16,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Earned',
              style: TextStyles.t2.copyWith(
                color: colors.onBrandPanel.withValues(alpha: 0.85),
              ),
            ),
            const Gap(6),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                '₦${formatThousand(stats.earningsTotal)}',
                style: TextStyles.h1.copyWith(
                  fontSize: 36,
                  fontWeight: FontWeight.w700,
                  color: colors.onBrandPanel,
                ),
              ),
            ),
            const Gap(4),
            Text(
              _since(stats.period),
              style: TextStyles.t2.copyWith(
                color: colors.onBrandPanel.withValues(alpha: 0.85),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A plain surface card used by every section below the earnings.
class _Section extends StatelessWidget {
  const _Section({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(Corners.c20),
        border: Border.all(color: colors.divider),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Text(
              title,
              style: TextStyles.h4.copyWith(
                fontWeight: FontWeight.w600,
                color: colors.textPrimary,
              ),
            ),
          ),
          const Gap(12),
          child,
        ],
      ),
    );
  }
}

/// Money not yet paid to the driver's bank, on every tab (AC-7).
class _PayoutCard extends StatelessWidget {
  const _PayoutCard({required this.amount});

  final int amount;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Semantics(
      container: true,
      label: 'Waiting to be paid to your bank: ${formatThousand(amount)} naira',
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          color: colors.surface,
          borderRadius: BorderRadius.circular(Corners.c20),
          border: Border.all(color: colors.divider),
        ),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: colors.accentSoft,
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.account_balance_outlined,
                color: colors.accent,
                size: 20,
              ),
            ),
            const Gap(12),
            Expanded(
              child: Text(
                'Waiting to be paid to your bank',
                style: TextStyles.t2.copyWith(color: colors.textSecondary),
              ),
            ),
            const Gap(8),
            Text(
              '₦${formatThousand(amount)}',
              style: TextStyles.t2.copyWith(
                fontWeight: FontWeight.w700,
                color: colors.textPrimary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// "about 10.5 km" from meters, one decimal (AC-9).
String formatDistance(int meters) {
  final km = meters / 1000;
  return 'about ${km.toStringAsFixed(1)} km';
}

/// "6 h 20 min", or "40 min" under an hour (AC-9).
String formatDuration(int seconds) {
  final minutes = (seconds / 60).round();
  final hours = minutes ~/ 60;
  final rest = minutes % 60;
  if (hours == 0) return '$rest min';
  return rest == 0 ? '$hours h' : '$hours h $rest min';
}

class _TripsCard extends StatelessWidget {
  const _TripsCard({required this.stats});

  final DriverStats stats;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final trips = stats.tripsTotal;
    String count(int n, String one, String many) => '$n ${n == 1 ? one : many}';
    return _Section(
      title: 'Trips',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${count(trips, 'trip', 'trips')} finished',
            style: TextStyles.t1.copyWith(
              fontWeight: FontWeight.w600,
              color: colors.textPrimary,
            ),
          ),
          const Gap(4),
          Text(
            '${count(stats.rides, 'ride', 'rides')} · '
            '${count(stats.deliveries, 'delivery', 'deliveries')}',
            style: TextStyles.t2.copyWith(color: colors.textSecondary),
          ),
          const Gap(16),
          Row(
            children: [
              Expanded(
                child: _Figure(
                  icon: Icons.route_outlined,
                  value: formatDistance(stats.distanceMeters),
                  label: 'driven',
                ),
              ),
              const Gap(12),
              Expanded(
                child: _Figure(
                  icon: Icons.schedule_outlined,
                  value: formatDuration(stats.durationSeconds),
                  label: 'on trips',
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// How often the driver took the ride offers they got (AC-10).
class _OffersCard extends StatelessWidget {
  const _OffersCard({required this.stats});

  final DriverStats stats;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    if (!stats.hasOffers) {
      return _Section(
        title: 'Ride offers',
        child: Text(
          'No ride offers in this period',
          style: TextStyles.t2.copyWith(color: colors.textSecondary),
        ),
      );
    }
    return _Section(
      title: 'Ride offers',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${stats.acceptanceRate ?? 0}% accepted',
            style: TextStyles.t1.copyWith(
              fontWeight: FontWeight.w600,
              color: colors.textPrimary,
            ),
          ),
          const Gap(16),
          Row(
            children: [
              Expanded(
                child: _Count(value: stats.offersAccepted, label: 'accepted'),
              ),
              const Gap(8),
              Expanded(
                child: _Count(value: stats.offersDeclined, label: 'declined'),
              ),
              const Gap(8),
              Expanded(
                child: _Count(value: stats.offersMissed, label: 'missed'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// How often the driver handed back a trip they took (AC-12).
class _CancelsCard extends StatelessWidget {
  const _CancelsCard({required this.stats});

  final DriverStats stats;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    if (!stats.hasTripsOrCancels) {
      return _Section(
        title: 'Cancellations',
        child: Text(
          'No trips in this period',
          style: TextStyles.t2.copyWith(color: colors.textSecondary),
        ),
      );
    }
    final finished = stats.tripsTotal;
    return _Section(
      title: 'Cancellations',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${stats.cancellationRate ?? 0}% of trips cancelled',
            style: TextStyles.t1.copyWith(
              fontWeight: FontWeight.w600,
              color: colors.textPrimary,
            ),
          ),
          const Gap(4),
          Text(
            '${stats.cancelled} cancelled by you · $finished finished',
            style: TextStyles.t2.copyWith(color: colors.textSecondary),
          ),
        ],
      ),
    );
  }
}

/// A count tile: a number and what it counts.
class _Count extends StatelessWidget {
  const _Count({required this.value, required this.label});

  final int value;
  final String label;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Semantics(
      container: true,
      label: '$value $label',
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
        decoration: BoxDecoration(
          color: colors.surfaceMuted,
          borderRadius: BorderRadius.circular(Corners.c10),
        ),
        child: Column(
          children: [
            Text(
              '$value',
              style: TextStyles.t1.copyWith(
                fontWeight: FontWeight.w600,
                color: colors.textPrimary,
              ),
            ),
            Text(
              label,
              style: TextStyles.t3.copyWith(color: colors.textSecondary),
            ),
          ],
        ),
      ),
    );
  }
}

/// A small figure tile inside a section: an icon, a value and what it is.
class _Figure extends StatelessWidget {
  const _Figure({required this.icon, required this.value, required this.label});

  final IconData icon;
  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Semantics(
      label: '$value $label',
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: colors.surfaceMuted,
          borderRadius: BorderRadius.circular(Corners.c10),
        ),
        child: Row(
          children: [
            Icon(icon, size: 20, color: colors.accent),
            const Gap(8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    value,
                    style: TextStyles.t2.copyWith(
                      fontWeight: FontWeight.w600,
                      color: colors.textPrimary,
                    ),
                  ),
                  Text(
                    label,
                    style: TextStyles.t3.copyWith(color: colors.textSecondary),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Five stars filled to [rating], to the nearest half.
class _Stars extends StatelessWidget {
  const _Stars({required this.rating, this.size = 18});

  final double rating;
  final double size;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final halves = (rating * 2).round();
    return ExcludeSemantics(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 1; i <= 5; i++)
            Icon(
              halves >= i * 2
                  ? Icons.star_rounded
                  : halves == i * 2 - 1
                  ? Icons.star_half_rounded
                  : Icons.star_outline_rounded,
              size: size,
              color: colors.attention,
            ),
        ],
      ),
    );
  }
}

/// The all time rating and the newest reviews, on every tab (AC-13, AC-14).
class _RatingCard extends StatelessWidget {
  const _RatingCard({required this.stats});

  final DriverStats stats;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    if (stats.ratingCount == 0) {
      return _Section(
        title: 'Rating',
        child: Row(
          children: [
            Icon(Icons.star_outline_rounded, size: 32, color: colors.textHint),
            const Gap(12),
            Expanded(
              child: Text(
                'No ratings yet',
                style: TextStyles.t2.copyWith(
                  fontWeight: FontWeight.w600,
                  color: colors.textPrimary,
                ),
              ),
            ),
          ],
        ),
      );
    }
    final count = stats.ratingCount;
    final average = stats.ratingAverage.toStringAsFixed(1);
    return _Section(
      title: 'Rating',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            label:
                'Rated $average out of 5 from $count '
                '${count == 1 ? 'rating' : 'ratings'}',
            excludeSemantics: true,
            child: Row(
              children: [
                Text(
                  average,
                  style: TextStyles.h1.copyWith(
                    fontWeight: FontWeight.w700,
                    color: colors.textPrimary,
                  ),
                ),
                const Gap(12),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _Stars(rating: stats.ratingAverage, size: 20),
                    const Gap(2),
                    Text(
                      'from $count ${count == 1 ? 'rating' : 'ratings'}',
                      style: TextStyles.t3.copyWith(
                        color: colors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (stats.reviews.isNotEmpty) ...[
            const Gap(16),
            Text(
              'Latest reviews',
              style: TextStyles.t2.copyWith(
                fontWeight: FontWeight.w600,
                color: colors.textPrimary,
              ),
            ),
            for (final review in stats.reviews) ...[
              Divider(height: 24, color: colors.divider),
              _ReviewTile(review: review),
            ],
          ],
        ],
      ),
    );
  }
}

class _ReviewTile extends StatelessWidget {
  const _ReviewTile({required this.review});

  final DriverReview review;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final date = review.ratedAt == null
        ? null
        : DateFormat('d MMM yyyy').format(review.ratedAt!);
    return Semantics(
      label: [
        '${review.rating} out of 5 stars',
        ?date,
        ?review.comment,
      ].join(', '),
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _Stars(rating: review.rating.toDouble()),
              const Spacer(),
              if (date != null)
                Text(
                  date,
                  style: TextStyles.t3.copyWith(color: colors.textSecondary),
                ),
            ],
          ),
          if (review.comment != null) ...[
            const Gap(6),
            Text(
              review.comment!,
              style: TextStyles.t2.copyWith(color: colors.textPrimary),
            ),
          ],
        ],
      ),
    );
  }
}

/// A period with no finished trips (AC-16).
class _NoTripsCard extends StatelessWidget {
  const _NoTripsCard();

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return _Section(
      title: 'Trips',
      child: Row(
        children: [
          Icon(Icons.local_taxi_outlined, size: 32, color: colors.textHint),
          const Gap(12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'No trips in this period yet',
                  style: TextStyles.t2.copyWith(
                    fontWeight: FontWeight.w600,
                    color: colors.textPrimary,
                  ),
                ),
                const Gap(2),
                Text(
                  'Go online to get ride requests',
                  style: TextStyles.t2.copyWith(color: colors.textSecondary),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// First open of a tab (AC-15).
class _Skeleton extends StatelessWidget {
  const _Skeleton();

  @override
  Widget build(BuildContext context) {
    Widget block(double height) => Container(
      height: height,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(Corners.c20),
      ),
    );
    return Semantics(
      label: 'Loading your stats',
      liveRegion: true,
      child: ExcludeSemantics(
        child: CustomShimmerWidget(
          child: ListView(
            physics: const NeverScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
            children: [
              block(140),
              const Gap(12),
              block(68),
              const Gap(12),
              block(220),
            ],
          ),
        ),
      ),
    );
  }
}

/// A failed first read: what happened and Try again (AC-15).
class _ErrorState extends StatelessWidget {
  const _ErrorState({required this.message, required this.onRetry});

  final String message;
  final Future<void> Function() onRetry;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.bar_chart_rounded, size: 56, color: colors.textHint),
            const Gap(12),
            Semantics(
              liveRegion: true,
              child: Text(
                message,
                textAlign: TextAlign.center,
                style: TextStyles.t2.copyWith(color: colors.textPrimary),
              ),
            ),
            const Gap(20),
            CustomButton(text: 'Try again', height: 48, onPressed: onRetry),
          ],
        ),
      ),
    );
  }
}

/// A failed refresh while older numbers stay on screen (AC-15).
class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({required this.message, required this.onRetry});

  final String message;
  final Future<void> Function() onRetry;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
      decoration: BoxDecoration(
        color: colors.errorSoft,
        borderRadius: BorderRadius.circular(Corners.c10),
      ),
      child: Row(
        children: [
          Icon(Icons.error_outline, color: colors.errorText, size: 20),
          const Gap(8),
          Expanded(
            child: Semantics(
              liveRegion: true,
              child: Text(
                message,
                style: TextStyles.t3.copyWith(color: colors.errorText),
              ),
            ),
          ),
          TextButton(
            onPressed: onRetry,
            style: TextButton.styleFrom(
              foregroundColor: colors.errorText,
              minimumSize: const Size(48, 48),
            ),
            child: const Text('Try again'),
          ),
        ],
      ),
    );
  }
}
