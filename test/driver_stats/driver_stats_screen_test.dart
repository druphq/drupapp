import 'dart:async';

import 'package:dio/dio.dart';
import 'package:drup/data/api/api_service.dart';
import 'package:drup/features/driver_stats/model/driver_stats.dart';
import 'package:drup/features/driver_stats/repository/driver_stats_repository.dart';
import 'package:drup/features/driver_stats/ui/driver_stats_screen.dart';
import 'package:drup/features/driver_stats/ui/widgets/earnings_chart.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// My Stats (drupapp spec 0013, slice 1): tabs, earnings and trips, and the
/// loading, empty and error states.
class _FakeRepo extends DriverStatsRepository {
  _FakeRepo() : super(apiService: ApiService.withDio(Dio()));

  final asked = <StatsPeriod>[];

  /// What the next read of each period answers; an Exception is thrown.
  final answers = <StatsPeriod, List<Object>>{};

  Completer<void>? hold;

  @override
  Future<DriverStats> fetch(StatsPeriod period) async {
    asked.add(period);
    if (hold != null) await hold!.future;
    final queue = answers[period];
    final next = (queue == null || queue.isEmpty)
        ? _stats(period)
        : queue.removeAt(0);
    if (next is Exception) throw next;
    return next as DriverStats;
  }
}

DriverStats _stats(
  StatsPeriod period, {
  int earned = 12500,
  int trips = 4,
  int payout = 3000,
  int ratings = 3,
  bool offers = true,
  int cancelled = 1,
}) => DriverStats(
  period: period,
  earningsTotal: earned,
  tripsTotal: trips,
  pendingPayout: payout,
  rides: trips == 0 ? 0 : trips - 1,
  deliveries: trips == 0 ? 0 : 1,
  distanceMeters: 10500,
  durationSeconds: 22800,
  ratingAverage: 4.5,
  ratingCount: ratings,
  reviews: ratings == 0
      ? const []
      : [
          DriverReview(
            rating: 5,
            comment: 'Smooth ride, thank you',
            ratedAt: DateTime(2026, 12, 24, 10),
          ),
          DriverReview(rating: 4, ratedAt: DateTime(2026, 12, 20, 10)),
        ],
  bars: period == StatsPeriod.today ? const [] : _week,
  offersAccepted: offers ? 6 : 0,
  offersDeclined: offers ? 1 : 0,
  offersMissed: offers ? 1 : 0,
  acceptanceRate: offers ? 75 : null,
  cancelled: cancelled,
  cancellationRate: trips + cancelled == 0
      ? null
      : (cancelled * 100 / (trips + cancelled)).round(),
);

// Monday 28 Dec 2026 in Lagos is 27 Dec 23:00 UTC.
final _week = [
  for (var i = 0; i < 7; i++)
    EarningsBar(
      start: DateTime.utc(2026, 12, 27, 23).add(Duration(days: i)),
      label: const ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'][i],
      amount: i == 1 ? 2000 : 0,
    ),
];

Future<_FakeRepo> _open(
  WidgetTester tester, [
  _FakeRepo? repo,
  bool lessMotion = false,
]) async {
  final fake = repo ?? _FakeRepo();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [driverStatsRepositoryProvider.overrideWithValue(fake)],
      child: MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: lessMotion),
          child: const DriverStatsScreen(),
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump();
  return fake;
}

void main() {
  testWidgets('opens on Today with the earnings and trips (AC-4, AC-5, AC-8)', (
    tester,
  ) async {
    final repo = await _open(tester);

    expect(repo.asked, [StatsPeriod.today]);
    expect(find.text('Today'), findsOneWidget);
    expect(find.text('₦12,500'), findsOneWidget);
    expect(find.text('Since midnight'), findsOneWidget);
    expect(find.text('4 trips finished'), findsOneWidget);
  });

  testWidgets('each tab reads its own period (AC-4)', (tester) async {
    final repo = _FakeRepo()
      ..answers[StatsPeriod.week] = [_stats(StatsPeriod.week, earned: 40000)];
    await _open(tester, repo);

    await tester.tap(find.text('This week'));
    await tester.pumpAndSettle();

    expect(repo.asked, [StatsPeriod.today, StatsPeriod.week]);
    expect(find.text('₦40,000'), findsOneWidget);
    expect(find.text('Since Monday'), findsOneWidget);
  });

  testWidgets('a tab shown again keeps its numbers while it reads again '
      '(AC-15)', (tester) async {
    final repo = await _open(tester);
    await tester.tap(find.text('This week'));
    await tester.pumpAndSettle();

    repo.hold = Completer<void>();
    await tester.tap(find.text('Today'));
    await tester.pumpAndSettle();

    expect(repo.asked.last, StatsPeriod.today);
    expect(find.text('₦12,500'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    repo.hold!.complete();
    await tester.pumpAndSettle();
  });

  testWidgets('a period with no trips says so (AC-16)', (tester) async {
    final repo = _FakeRepo()
      ..answers[StatsPeriod.today] = [
        _stats(StatsPeriod.today, earned: 0, trips: 0),
      ];
    await _open(tester, repo);

    expect(find.text('No trips in this period yet'), findsOneWidget);
    expect(find.text('Go online to get ride requests'), findsOneWidget);
    expect(find.text('0 trips finished'), findsNothing);
  });

  testWidgets('a failed first read shows plain words and Try again (AC-3, '
      'AC-15)', (tester) async {
    final repo = _FakeRepo()
      ..answers[StatsPeriod.today] = [
        const DriverStatsException(DriverStatsRepository.notAvailableYet),
      ];
    await _open(tester, repo);

    expect(
      find.text("Your stats aren't available yet. Please try again later."),
      findsOneWidget,
    );

    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();

    expect(repo.asked, [StatsPeriod.today, StatsPeriod.today]);
    expect(find.text('₦12,500'), findsOneWidget);
  });

  testWidgets('a failed refresh keeps the last numbers (AC-15)', (
    tester,
  ) async {
    final repo = _FakeRepo()
      ..answers[StatsPeriod.today] = [
        _stats(StatsPeriod.today),
        const DriverStatsException(DriverStatsRepository.couldNotLoad),
      ];
    await _open(tester, repo);
    await tester.tap(find.text('This week'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Today'));
    await tester.pumpAndSettle();

    expect(find.text('₦12,500'), findsOneWidget);
    expect(find.text(DriverStatsRepository.couldNotLoad), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);
  });

  testWidgets('tabs are at least 48 high (AC-18)', (tester) async {
    await _open(tester);

    final tab = tester.getSize(find.widgetWithText(Tab, 'Today'));
    expect(tab.height, greaterThanOrEqualTo(48));
  });

  testWidgets('every tab shows money waiting for the bank (AC-7)', (
    tester,
  ) async {
    final repo = _FakeRepo()
      ..answers[StatsPeriod.today] = [
        _stats(StatsPeriod.today, trips: 0, earned: 0, payout: 7300),
      ];
    await _open(tester, repo);

    expect(find.text('Waiting to be paid to your bank'), findsOneWidget);
    expect(find.text('₦7,300'), findsOneWidget);
  });

  testWidgets('today has no chart; the week has a bar per day (AC-6)', (
    tester,
  ) async {
    await _open(tester);
    expect(find.byType(EarningsChart), findsNothing);

    await tester.tap(find.text('This week'));
    await tester.pumpAndSettle();

    expect(find.text('Earnings by day'), findsOneWidget);
    final chart = tester.widget<BarChart>(find.byType(BarChart));
    expect(chart.data.barGroups, hasLength(7));
    expect(chart.data.barGroups[1].barRods.single.toY, 2000);
    expect(find.text('Mon'), findsOneWidget);
    expect(find.text('Sun'), findsOneWidget);
  });

  testWidgets('reduced motion stops the bars growing (AC-18)', (tester) async {
    await _open(tester, null, true);
    await tester.tap(find.text('This week'));
    await tester.pumpAndSettle();

    expect(
      tester.widget<BarChart>(find.byType(BarChart)).duration,
      Duration.zero,
    );
  });

  test('a bar shows its own Lagos date (AC-6)', () {
    final tuesday = _week[1];
    expect(EarningsChart.barDate(StatsPeriod.week, tuesday), 'Tue 29 Dec');
    expect(EarningsChart.barDate(StatsPeriod.month, tuesday), '29 Dec');
    final december = EarningsBar(
      start: DateTime.utc(2026, 11, 30, 23),
      label: 'Dec',
      amount: 0,
    );
    expect(EarningsChart.barDate(StatsPeriod.all, december), 'Dec 2026');
  });

  testWidgets('trips show rides and deliveries apart, distance and time '
      '(AC-8, AC-9)', (tester) async {
    await _open(tester);

    expect(find.text('4 trips finished'), findsOneWidget);
    expect(find.text('3 rides · 1 delivery'), findsOneWidget);
    expect(find.text('about 10.5 km'), findsOneWidget);
    expect(find.text('6 h 20 min'), findsOneWidget);
  });

  test('time and distance read naturally (AC-9)', () {
    expect(formatDuration(0), '0 min');
    expect(formatDuration(40 * 60), '40 min');
    expect(formatDuration(2 * 3600), '2 h');
    expect(formatDuration(22800), '6 h 20 min');
    expect(formatDistance(0), 'about 0.0 km');
    expect(formatDistance(10549), 'about 10.5 km');
  });

  testWidgets('the rating and newest reviews show, riders unnamed (AC-13, '
      'AC-14)', (tester) async {
    await tester.binding.setSurfaceSize(const Size(400, 1600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await _open(tester);

    expect(find.text('4.5'), findsOneWidget);
    expect(find.text('from 3 ratings'), findsOneWidget);
    expect(find.text('Latest reviews'), findsOneWidget);
    expect(find.text('Smooth ride, thank you'), findsOneWidget);
    expect(find.text('24 Dec 2026'), findsOneWidget);
    expect(find.text('20 Dec 2026'), findsOneWidget);
  });

  testWidgets('no ratings yet says so, even with no trips (AC-13, AC-16)', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(400, 1600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final repo = _FakeRepo()
      ..answers[StatsPeriod.today] = [
        _stats(StatsPeriod.today, trips: 0, earned: 0, ratings: 0),
      ];
    await _open(tester, repo);

    expect(find.text('No ratings yet'), findsOneWidget);
    expect(find.text('Latest reviews'), findsNothing);
  });

  testWidgets('ride offers show the rate and the three counts (AC-10)', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(400, 2000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final semantics = tester.ensureSemantics();
    await _open(tester);

    expect(find.text('Ride offers'), findsOneWidget);
    expect(find.text('75% accepted'), findsOneWidget);
    expect(find.bySemanticsLabel('6 accepted'), findsOneWidget);
    expect(find.bySemanticsLabel('1 declined'), findsOneWidget);
    expect(find.bySemanticsLabel('1 missed'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('no ride offers says so (AC-10)', (tester) async {
    await tester.binding.setSurfaceSize(const Size(400, 2000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final repo = _FakeRepo()
      ..answers[StatsPeriod.today] = [_stats(StatsPeriod.today, offers: false)];
    await _open(tester, repo);

    expect(find.text('No ride offers in this period'), findsOneWidget);
    expect(find.textContaining('% accepted'), findsNothing);
  });

  testWidgets('cancellations show the rate and the counts (AC-12)', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(400, 2200));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await _open(tester);

    expect(find.text('Cancellations'), findsOneWidget);
    expect(find.text('20% of trips cancelled'), findsOneWidget);
    expect(find.text('1 cancelled by you · 4 finished'), findsOneWidget);
  });

  testWidgets('no trips and no cancels says so (AC-12)', (tester) async {
    await tester.binding.setSurfaceSize(const Size(400, 2200));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final repo = _FakeRepo()
      ..answers[StatsPeriod.today] = [
        _stats(StatsPeriod.today, trips: 0, earned: 0, cancelled: 0),
      ];
    await _open(tester, repo);

    expect(find.text('No trips in this period'), findsOneWidget);
    expect(find.textContaining('of trips cancelled'), findsNothing);
  });

  testWidgets('cancels with no finished trips still show the rate (AC-12)', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(400, 2200));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final repo = _FakeRepo()
      ..answers[StatsPeriod.today] = [
        _stats(StatsPeriod.today, trips: 0, earned: 0, cancelled: 2),
      ];
    await _open(tester, repo);

    expect(find.text('100% of trips cancelled'), findsOneWidget);
    expect(find.text('2 cancelled by you · 0 finished'), findsOneWidget);
  });
}
