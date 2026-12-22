import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/constants/constants.dart';
import '../core/notifications/push_notifications.dart';
import '../di/providers.dart';
import '../features/auth/provider/auth_notifier.dart';
import '../features/drivers/provider/driver_notifier.dart';
import '../di/notifiers.dart';
import '../features/passenger/provider/rider_location_sharer.dart';
import 'socket_events.dart';

/// Keeps the live socket connected while someone is signed in: as a driver in
/// driver mode, otherwise as a rider. Signing out disconnects it. Watched once
/// from the app root.
///
/// For riders, a live update about one of their rides reloads it, so the ride
/// screens move on (driver matched, arrived, started, finished, cancelled)
/// without waiting for a push. The server only sends a rider their own rides.
final socketSessionProvider = Provider<void>((ref) {
  final socket = ref.watch(socketClientProvider);
  final user = ref.watch(currentUserProvider);

  if (user == null) {
    unawaited(socket.disconnect());
    return;
  }

  final role = user.activeRole == 'driver' ? UserType.driver : UserType.rider;
  unawaited(socket.connect(userType: role));

  if (role == UserType.driver) {
    // The driver's job room carries changes made elsewhere to a multi stop
    // job (an admin closing a return stop, the same job on a second phone),
    // so the job list follows them (spec 0007, AC-10). The server lets in
    // only the ride's own driver.
    String? joined;
    final job = ref.listen<String?>(
      driverNotifierProvider.select(
        (s) => (s.activeRide?['_id'] ?? s.activeRide?['id'])?.toString(),
      ),
      (_, rideId) {
        final previous = joined;
        if (previous != null && previous != rideId) socket.leaveRide(previous);
        if (rideId != null) socket.joinRide(rideId);
        joined = rideId;
      },
      fireImmediately: true,
    );
    ref.onDispose(() {
      job.close();
      final previous = joined;
      if (previous != null) socket.leaveRide(previous);
    });
  }

  if (role == UserType.rider) {
    final updates = socket.onRideUpdated.listen((rideId) {
      ref.read(rideNotifierProvider.notifier).refreshBookedRide(rideId);
    });
    // A driver accepted: ring and vibrate with the app open. In the
    // background the push rings instead, on the driver found channel.
    final matched = socket.onRideMatched.listen((event) {
      if (WidgetsBinding.instance.lifecycleState !=
          AppLifecycleState.resumed) {
        return;
      }
      final name = event.driver.firstName.trim();
      PushNotifications.ringDriverFound(
        rideId: event.rideId,
        body: name.isEmpty
            ? 'Your driver is on the way.'
            : '$name is on the way to pick you up.',
      );
    });
    // Follow the driver live while a ride has one (A46).
    final locations = socket.onDriverLocation.listen((p) {
      ref
          .read(rideNotifierProvider.notifier)
          .updateDriverLocation(p.latitude, p.longitude);
    });
    // The rider's live spot goes to their driver until pickup (spec 0004).
    final sharer = RiderLocationSharer(
      locate: ref.read(locationServiceProvider).currentCoordinates,
      send: (rideId, latitude, longitude) => socket.emit(
        SocketEvents.userLocationUpdate,
        {'rideId': rideId, 'latitude': latitude, 'longitude': longitude},
      ),
    );
    final lifecycle = AppLifecycleListener(
      onResume: () => sharer.updateForeground(true),
      onHide: () => sharer.updateForeground(false),
      onShow: () => sharer.updateForeground(true),
      onPause: () => sharer.updateForeground(false),
    );
    final booked = ref.listen(
      rideNotifierProvider.select(
        (s) => (s.bookedRide?.id, s.bookedRide?.status),
      ),
      (_, next) {
        final (rideId, status) = next;
        sharer.updateRide(rideId, status);
        if (rideId == null) return;
        const live = {'matched', 'driver_arriving', 'in_progress'};
        if (live.contains(status)) {
          socket.joinRide(rideId);
        } else {
          socket.leaveRide(rideId);
        }
      },
      fireImmediately: true,
    );
    // After a relaunch the app has forgotten the ride; fetch it so sharing
    // and the ride room pick up where they left off.
    unawaited(ref.read(rideNotifierProvider.notifier).restoreActiveRide());
    ref.onDispose(() {
      updates.cancel();
      matched.cancel();
      locations.cancel();
      booked.close();
      lifecycle.dispose();
      sharer.dispose();
    });
  }
});
