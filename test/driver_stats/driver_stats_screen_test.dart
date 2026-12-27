import 'dart:async';

import 'package:dio/dio.dart';
import 'package:drup/data/api/api_service.dart';
import 'package:drup/features/driver_stats/model/driver_stats.dart';
import 'package:drup/features/driver_stats/repository/driver_stats_repository.dart';
import 'package:drup/features/driver_stats/ui/driver_stats_screen.dart';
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

DriverStats _stats(StatsPeriod period, {int earned = 12500, int trips = 4}) =>
    DriverStats(period: period, earningsTotal: earned, tripsTotal: trips);

Future<_FakeRepo> _open(WidgetTester tester, [_FakeRepo? repo]) async {
  final fake = repo ?? _FakeRepo();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [driverStatsRepositoryProvider.overrideWithValue(fake)],
      child: const MaterialApp(home: DriverStatsScreen()),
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
}
