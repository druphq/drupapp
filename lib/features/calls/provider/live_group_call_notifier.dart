import 'dart:async';

import 'package:drup/features/calls/model/call.dart';
import 'package:drup/features/calls/model/group_call.dart';
import 'package:drup/network/socket_events.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The trip group's live call, for the "Group call · N in call" banner
/// (drupapp spec 0010, AC-14): seeded from the ride read's `group.liveCall`,
/// then kept current by `call:group` events for this group, and gone when the
/// call ends.
class LiveGroupCallNotifier extends StateNotifier<LiveGroupCall?> {
  LiveGroupCallNotifier({
    required RideGroup group,
    required Stream<CallSocketEvent> events,
  }) : _groupId = group.id,
       super(group.liveCall) {
    _events = events
        .where(
          (e) =>
              e.type == SocketEvents.callGroup &&
              e.data['groupId']?.toString() == _groupId,
        )
        .listen((e) => _apply(GroupCallUpdate.fromJson(e.data)));
  }

  final String _groupId;
  late final StreamSubscription<CallSocketEvent> _events;

  void _apply(GroupCallUpdate update) {
    if (!mounted || update.callId.isEmpty) return;
    state = update.isFinal
        ? null
        : LiveGroupCall(id: update.callId, inCall: update.inCall);
  }

  @override
  void dispose() {
    _events.cancel();
    super.dispose();
  }
}
