// Provider instance
import 'package:drup/di/providers.dart';
import 'package:drup/features/calls/provider/call_notifier.dart';
import 'package:drup/features/calls/model/group_call.dart';
import 'package:drup/features/calls/provider/group_call_notifier.dart';
import 'package:drup/features/calls/provider/live_group_call_notifier.dart';
import 'package:drup/features/calls/service/call_mesh.dart';
import 'package:drup/features/calls/provider/missed_calls_notifier.dart';
import 'package:drup/features/calls/model/call.dart';
import 'package:drup/features/calls/repository/calls_repository.dart';
import 'package:drup/features/calls/service/call_media.dart';
import 'package:drup/features/calls/service/callkit_bridge.dart';
import 'package:drup/features/calls/service/live_call_store.dart';
import 'package:drup/features/passenger/provider/ride_notifier.dart';
import 'package:drup/features/passenger/provider/user_notifier.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

// User notifier
final userNotifierProvider = StateNotifierProvider<UserNotifier, UserState>((
  ref,
) {
  return UserNotifier(ref);
});

// Ride notifier
final rideNotifierProvider = StateNotifierProvider<RideNotifier, RideState>((
  ref,
) {
  return RideNotifier(ref);
});

/// The phone's incoming call ring (spec 0009, Slice 3).
final callRingerProvider = Provider<CallRinger>((ref) => CallkitBridge());

// In app calls (spec 0009): one call at a time, listening to call events on
// this person's socket in either mode.
final callNotifierProvider = StateNotifierProvider<CallNotifier, CallState>((
  ref,
) {
  final socket = ref.watch(socketClientProvider);
  return CallNotifier(
    repository: ref.watch(callsRepositoryProvider),
    events: socket.onCallEvent,
    // Signals wait for the socket: a phone woken by a call answers early.
    emit: socket.emitWhenConnected,
    mediaFactory: WebRtcCallMedia.new,
    ringer: ref.watch(callRingerProvider),
    liveStore: PrefsLiveCallStore(),
    onLiveChanged: setCallLiveOnAndroid,
    // Slice 4: "On hold", and a quick socket reconnect on a network change.
    holdChanges: androidHoldChanges(),
    bluetoothAudio: bluetoothAudioOnAndroid,
    callSystemRoute: setCallRouteOnAndroid,
    screenOffNearEar: setScreenOffNearEarOnAndroid,
    ringback: setRingbackOnAndroid,
    networkChanges: Connectivity().onConnectivityChanged.map((_) {}),
    reconnectSocket: socket.reconnectNow,
    // A group call's ring is the group call's (drupapp spec 0010).
    isGroupCall: (callId) =>
        ref.read(groupCallNotifierProvider.notifier).owns(callId),
  );
});

/// Group calls between the riders of a shared trip (drupapp spec 0010), on
/// the same socket and ring as one to one calls.
final groupCallNotifierProvider =
    StateNotifierProvider<GroupCallNotifier, GroupCallState>((ref) {
      final socket = ref.watch(socketClientProvider);
      return GroupCallNotifier(
        repository: ref.watch(callsRepositoryProvider),
        events: socket.onCallEvent,
        emit: socket.emitWhenConnected,
        meshFactory: WebRtcCallMesh.new,
        ringer: ref.watch(callRingerProvider),
        ringback: setRingbackOnAndroid,
        // Slice 3: rejoin after the socket comes back, the launch cleanup
        // after a swipe away, and Android's call task (AC-16).
        connectionChanges: socket.onConnectionChange,
        liveStore: PrefsLiveCallStore(key: 'live_group_call_id'),
        onLiveChanged: setCallLiveOnAndroid,
        // The same audio rules as one to one calls (AC-12).
        bluetoothAudio: bluetoothAudioOnAndroid,
        callSystemRoute: setCallRouteOnAndroid,
        screenOffNearEar: setScreenOffNearEarOnAndroid,
        // The app knows who it is from the trip's group, else the profile.
        myUserId: () {
          final group = ref.read(rideNotifierProvider).bookedRide?.group;
          final me = group?.members.where((m) => m.isYou).firstOrNull;
          return me?.userId ?? ref.read(userNotifierProvider).user?.id;
        },
      );
    });

/// The trip group's live call, for the banner on the "Riding with" card
/// (drupapp spec 0010, AC-14).
final liveGroupCallProvider = StateNotifierProvider.autoDispose
    .family<LiveGroupCallNotifier, LiveGroupCall?, RideGroup>((ref, group) {
      return LiveGroupCallNotifier(
        group: group,
        events: ref.watch(socketClientProvider).onCallEvent,
      );
    });

/// The missed call badges for one ride, while a screen shows it (spec 0009,
/// AC-12).
final missedCallsProvider = StateNotifierProvider.autoDispose
    .family<MissedCallsNotifier, MissedCalls, String>((ref, rideId) {
      return MissedCallsNotifier(
        repository: ref.watch(callsRepositoryProvider),
        events: ref.watch(socketClientProvider).onCallEvent,
        rideId: rideId,
      );
    });
