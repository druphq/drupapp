// Provider instance
import 'package:drup/di/providers.dart';
import 'package:drup/features/calls/provider/call_notifier.dart';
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
