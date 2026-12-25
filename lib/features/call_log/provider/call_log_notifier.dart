import 'dart:async';

import 'package:drup/di/providers.dart';
import 'package:drup/features/call_log/model/call_log_entry.dart';
import 'package:drup/features/call_log/repository/call_log_repository.dart';
import 'package:drup/features/calls/model/call.dart';
import 'package:drup/features/calls/repository/calls_repository.dart';
import 'package:drup/network/socket_events.dart';
import 'package:equatable/equatable.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// One tab of the Calls screen (drupapp spec 0010, AC-19, AC-21).
class CallLogState extends Equatable {
  const CallLogState({
    this.entries = const [],
    this.loading = true,
    this.loadingMore = false,
    this.failed = false,
    this.nextBefore,
  });

  final List<CallLogEntry> entries;

  /// The first page is loading: placeholder rows.
  final bool loading;
  final bool loadingMore;

  /// The last load failed: "We couldn't load your calls." with Try again.
  final bool failed;

  /// Where the next page starts; null at the end.
  final String? nextBefore;

  bool get hasMore => nextBefore != null;

  CallLogState copyWith({
    List<CallLogEntry>? entries,
    bool? loading,
    bool? loadingMore,
    bool? failed,
    String? Function()? nextBefore,
  }) => CallLogState(
    entries: entries ?? this.entries,
    loading: loading ?? this.loading,
    loadingMore: loadingMore ?? this.loadingMore,
    failed: failed ?? this.failed,
    nextBefore: nextBefore != null ? nextBefore() : this.nextBefore,
  );

  @override
  List<Object?> get props => [
    entries,
    loading,
    loadingMore,
    failed,
    nextBefore,
  ];
}

class CallLogNotifier extends StateNotifier<CallLogState> {
  CallLogNotifier({required CallLogRepository repository, required this.missed})
    : _repository = repository,
      super(const CallLogState()) {
    refresh();
  }

  final CallLogRepository _repository;

  /// The Missed tab.
  final bool missed;

  /// Only the newest load lands.
  int _loads = 0;

  /// Load the first page again (pull to refresh, Try again).
  Future<void> refresh() async {
    final load = ++_loads;
    state = state.copyWith(loading: state.entries.isEmpty, failed: false);
    final page = await _repository.page(missed: missed);
    if (!mounted || load != _loads) return;
    if (page == null) {
      state = state.copyWith(loading: false, failed: true);
      return;
    }
    state = CallLogState(
      entries: page.calls,
      loading: false,
      nextBefore: page.nextBefore,
    );
  }

  /// The next 20, as the list nears its end.
  Future<void> loadMore() async {
    final before = state.nextBefore;
    if (before == null || state.loadingMore || state.loading) return;
    final load = _loads;
    state = state.copyWith(loadingMore: true);
    final page = await _repository.page(missed: missed, before: before);
    if (!mounted || load != _loads) return;
    if (page == null) {
      state = state.copyWith(loadingMore: false);
      return;
    }
    state = state.copyWith(
      entries: [...state.entries, ...page.calls],
      loadingMore: false,
      nextBefore: () => page.nextBefore,
    );
  }
}

/// The All tab (false) and the Missed tab (true), while the screen shows.
final callLogProvider = StateNotifierProvider.autoDispose
    .family<CallLogNotifier, CallLogState, bool>(
      (ref, missed) => CallLogNotifier(
        repository: ref.watch(callLogRepositoryProvider),
        missed: missed,
      ),
    );

/// The red count on the Calls menu item (AC-18): read when a menu opens, and
/// again on `call:missed`, `call:cancelled`, a group call change, and the
/// missed call pushes ([CallsRepository.missedChanges]).
class MissedCallCountNotifier extends StateNotifier<int> {
  MissedCallCountNotifier({
    required CallLogRepository repository,
    required Stream<CallSocketEvent> events,
    required Stream<void> changes,
  }) : _repository = repository,
       super(0) {
    _events = events
        .where(
          (e) =>
              e.type == SocketEvents.callMissed ||
              e.type == SocketEvents.callCancelled ||
              e.type == SocketEvents.callGroup,
        )
        .listen((_) => refresh());
    _changes = changes.listen((_) => refresh());
    refresh();
  }

  final CallLogRepository _repository;
  late final StreamSubscription<CallSocketEvent> _events;
  late final StreamSubscription<void> _changes;
  int _reads = 0;

  Future<void> refresh() async {
    final read = ++_reads;
    final count = await _repository.missedCount();
    if (mounted && read == _reads) state = count;
  }

  /// The Calls screen opened: everything is seen.
  void clear() {
    _reads++;
    state = 0;
  }

  @override
  void dispose() {
    _events.cancel();
    _changes.cancel();
    super.dispose();
  }
}

final missedCallCountProvider =
    StateNotifierProvider.autoDispose<MissedCallCountNotifier, int>(
      (ref) => MissedCallCountNotifier(
        repository: ref.watch(callLogRepositoryProvider),
        events: ref.watch(socketClientProvider).onCallEvent,
        changes: ref.watch(callsRepositoryProvider).missedChanges,
      ),
    );
