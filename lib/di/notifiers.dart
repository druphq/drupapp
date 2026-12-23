// Provider instance
import 'package:drup/di/providers.dart';
import 'package:drup/features/calls/provider/call_notifier.dart';
import 'package:drup/features/calls/repository/calls_repository.dart';
import 'package:drup/features/calls/service/call_media.dart';
import 'package:drup/features/passenger/provider/ride_notifier.dart';
import 'package:drup/features/passenger/provider/user_notifier.dart';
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

// In app calls (spec 0009): one call at a time, listening to call events on
// this person's socket in either mode.
final callNotifierProvider = StateNotifierProvider<CallNotifier, CallState>((
  ref,
) {
  final socket = ref.watch(socketClientProvider);
  return CallNotifier(
    repository: ref.watch(callsRepositoryProvider),
    events: socket.onCallEvent,
    emit: socket.emit,
    mediaFactory: WebRtcCallMedia.new,
  );
});
