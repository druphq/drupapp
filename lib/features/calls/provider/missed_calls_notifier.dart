import 'dart:async';

import 'package:drup/features/calls/model/call.dart';
import 'package:drup/features/calls/repository/calls_repository.dart';
import 'package:drup/network/socket_events.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The missed call badges for one ride (spec 0009, AC-12).
///
/// Loads when the ride screen opens, and again on `call:missed` and
/// `call:cancelled` from the socket and whenever [CallsRepository.missedChanges]
/// fires (the `missed_call` push, a badge cleared elsewhere, the app coming
/// back to the front).
class MissedCallsNotifier extends StateNotifier<MissedCalls> {
  MissedCallsNotifier({
    required CallsRepository repository,
    required Stream<CallSocketEvent> events,
    required this.rideId,
  }) : _repository = repository,
       super(MissedCalls.none) {
    _events = events
        .where(
          (e) =>
              e.type == SocketEvents.callMissed ||
              e.type == SocketEvents.callCancelled,
        )
        .listen((_) => refresh());
    _changes = repository.missedChanges.listen((_) => refresh());
    refresh();
  }

  final CallsRepository _repository;
  final String rideId;
  late final StreamSubscription<CallSocketEvent> _events;
  late final StreamSubscription<void> _changes;

  /// Only the newest read lands, so a slow one never undoes a newer one.
  int _reads = 0;

  Future<void> refresh() async {
    final read = ++_reads;
    final missed = await _repository.missed(rideId);
    if (mounted && read == _reads) state = missed;
  }

  /// The person tapped Call (or Call back) for [callerId]: clear that badge
  /// now and tell the server (AC-12). An empty id clears every caller's, as
  /// [MissedCalls.countFrom] counts them.
  Future<void> markSeen(String? callerId) async {
    final callers = state.callersFor(callerId);
    if (callers.isEmpty) return;
    _reads++; // a read already out may predate this
    state = state.without(callers);
    await Future.wait(
      callers.map((id) => _repository.markMissedSeen(rideId, id)),
    );
  }

  /// Call group, Join or the missed notice was tapped: clear the Call group
  /// badge now and tell the server (drupapp spec 0010, AC-10).
  Future<void> markGroupSeen() async {
    if (state.groupCount == 0) return;
    _reads++;
    state = state.withoutGroup();
    await _repository.markGroupMissedSeen(rideId);
  }

  @override
  void dispose() {
    _events.cancel();
    _changes.cancel();
    super.dispose();
  }
}
