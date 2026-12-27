import 'package:drup/features/driver_stats/model/driver_stats.dart';
import 'package:drup/features/driver_stats/repository/driver_stats_repository.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// What the stats screen knows, per tab. A tab keeps its last numbers while it
/// reads again, and a failed read keeps them too (drupapp spec 0013, AC-15).
class DriverStatsState {
  const DriverStatsState({
    this.stats = const {},
    this.loading = const {},
    this.errors = const {},
  });

  final Map<StatsPeriod, DriverStats> stats;
  final Set<StatsPeriod> loading;

  /// A plain words message per tab whose last read failed.
  final Map<StatsPeriod, String> errors;

  DriverStatsState copyWith({
    Map<StatsPeriod, DriverStats>? stats,
    Set<StatsPeriod>? loading,
    Map<StatsPeriod, String>? errors,
  }) => DriverStatsState(
    stats: stats ?? this.stats,
    loading: loading ?? this.loading,
    errors: errors ?? this.errors,
  );
}

class DriverStatsNotifier extends StateNotifier<DriverStatsState> {
  DriverStatsNotifier(this._repository) : super(const DriverStatsState());

  final DriverStatsRepository _repository;

  /// Read [period] again; the newest read of a tab wins.
  Future<void> load(StatsPeriod period) async {
    final read = ++_reads[period.index];
    state = state.copyWith(
      loading: {...state.loading, period},
      errors: {...state.errors}..remove(period),
    );
    try {
      final stats = await _repository.fetch(period);
      if (!mounted || read != _reads[period.index]) return;
      state = state.copyWith(
        stats: {...state.stats, period: stats},
        loading: {...state.loading}..remove(period),
      );
    } catch (e) {
      if (!mounted || read != _reads[period.index]) return;
      state = state.copyWith(
        loading: {...state.loading}..remove(period),
        errors: {
          ...state.errors,
          period: e is DriverStatsException
              ? e.message
              : DriverStatsRepository.couldNotLoad,
        },
      );
    }
  }

  final _reads = List.filled(StatsPeriod.values.length, 0);
}

/// Lives while the stats screen is open, so switching tabs keeps each tab's
/// last numbers; leaving the screen drops them.
final driverStatsProvider =
    StateNotifierProvider.autoDispose<DriverStatsNotifier, DriverStatsState>(
      (ref) => DriverStatsNotifier(ref.watch(driverStatsRepositoryProvider)),
    );
