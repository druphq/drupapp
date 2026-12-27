import 'dart:math' as math;

import 'package:drup/core/animation/reduce_motion.dart';
import 'package:drup/features/driver_stats/model/driver_stats.dart';
import 'package:drup/resources/app_dimen.dart';
import 'package:drup/theme/app_style.dart';
import 'package:drup/utils/extension.dart';
import 'package:drup/utils/util_functions.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

/// Earnings as a bar per day (week, month) or per month (all time), drupapp
/// spec 0013, AC-6. Tapping a bar shows its date and amount.
class EarningsChart extends StatefulWidget {
  const EarningsChart({super.key, required this.period, required this.bars});

  final StatsPeriod period;
  final List<EarningsBar> bars;

  /// The tooltip's date: `Tue 29 Dec`, `29 Dec` or `Dec 2026`.
  static String barDate(StatsPeriod period, EarningsBar bar) =>
      switch (period) {
        StatsPeriod.week => DateFormat('EEE d MMM').format(bar.lagosDate),
        StatsPeriod.all => DateFormat('MMM yyyy').format(bar.lagosDate),
        _ => DateFormat('d MMM').format(bar.lagosDate),
      };

  @override
  State<EarningsChart> createState() => _EarningsChartState();
}

class _EarningsChartState extends State<EarningsChart> {
  /// The bar whose date and amount show; a tap picks it, a second tap on it
  /// hides it.
  int? _selected;

  StatsPeriod get period => widget.period;
  List<EarningsBar> get bars => widget.bars;
  String barDate(StatsPeriod p, EarningsBar bar) =>
      EarningsChart.barDate(p, bar);

  @override
  void didUpdateWidget(EarningsChart old) {
    super.didUpdateWidget(old);
    if (old.bars.length != bars.length) _selected = null;
  }

  /// A month's 28 to 31 labels would crowd, so only every 7th day shows.
  bool _showLabel(int index) => period != StatsPeriod.month || index % 7 == 0;

  double get _barWidth => switch (period) {
    StatsPeriod.week => 22,
    StatsPeriod.month => 6,
    _ => 14,
  };

  String get _summary {
    final earning = bars.where((b) => b.amount > 0).toList();
    final unit = period == StatsPeriod.all ? 'months' : 'days';
    if (earning.isEmpty) return 'Earnings chart: no earnings in these $unit.';
    final best = earning.reduce((a, b) => b.amount > a.amount ? b : a);
    return 'Earnings chart: ${earning.length} $unit with earnings. '
        'Best ${barDate(period, best)}, ${formatThousand(best.amount)} naira.';
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final highest = bars.fold<int>(0, (top, b) => math.max(top, b.amount));
    final maxY = highest == 0 ? 1.0 : highest * 1.2;

    return Semantics(
      label: _summary,
      child: SizedBox(
        height: 180,
        child: BarChart(
          BarChartData(
            maxY: maxY,
            minY: 0,
            alignment: BarChartAlignment.spaceAround,
            borderData: FlBorderData(show: false),
            gridData: FlGridData(
              drawVerticalLine: false,
              horizontalInterval: maxY / 4,
              getDrawingHorizontalLine: (_) =>
                  FlLine(color: colors.divider, strokeWidth: 1),
            ),
            titlesData: FlTitlesData(
              leftTitles: const AxisTitles(),
              rightTitles: const AxisTitles(),
              topTitles: const AxisTitles(),
              bottomTitles: AxisTitles(
                sideTitles: SideTitles(
                  showTitles: true,
                  reservedSize: 28,
                  getTitlesWidget: (value, meta) {
                    final i = value.toInt();
                    if (i < 0 || i >= bars.length || !_showLabel(i)) {
                      return const SizedBox.shrink();
                    }
                    return SideTitleWidget(
                      meta: meta,
                      child: Text(
                        bars[i].label,
                        style: TextStyles.body2.copyWith(
                          color: colors.textSecondary,
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
            barTouchData: BarTouchData(
              handleBuiltInTouches: false,
              touchCallback: (event, response) {
                if (event is! FlTapUpEvent) return;
                final i = response?.spot?.touchedBarGroupIndex;
                setState(
                  () => _selected = (i == null || i == _selected) ? null : i,
                );
              },
              touchTooltipData: BarTouchTooltipData(
                getTooltipColor: (_) => colors.textPrimary,
                tooltipBorderRadius: BorderRadius.circular(Corners.c8),
                fitInsideHorizontally: true,
                fitInsideVertically: true,
                getTooltipItem: (group, _, __, ___) {
                  final bar = bars[group.x];
                  return BarTooltipItem(
                    '${barDate(period, bar)}\n',
                    TextStyles.body2.copyWith(color: colors.background),
                    children: [
                      TextSpan(
                        text: '₦${formatThousand(bar.amount)}',
                        style: TextStyles.t3.copyWith(
                          color: colors.background,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
            barGroups: [
              for (var i = 0; i < bars.length; i++)
                BarChartGroupData(
                  x: i,
                  showingTooltipIndicators: [if (i == _selected) 0],
                  barRods: [
                    BarChartRodData(
                      toY: bars[i].amount.toDouble(),
                      width: _barWidth,
                      color: _selected == null || _selected == i
                          ? colors.accent
                          : colors.accent.withValues(alpha: 0.55),
                      borderRadius: const BorderRadius.vertical(
                        top: Radius.circular(Corners.c4),
                      ),
                      backDrawRodData: BackgroundBarChartRodData(
                        show: true,
                        toY: maxY,
                        color: colors.accentSoft,
                      ),
                    ),
                  ],
                ),
            ],
          ),
          // The bars grow between tabs; reduced motion skips it (AC-18).
          duration: prefersLessMotion(context)
              ? Duration.zero
              : DurationsConfig.medium,
          curve: Curves.easeOutCubic,
        ),
      ),
    );
  }
}
