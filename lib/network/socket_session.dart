import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/constants/constants.dart';
import '../di/providers.dart';
import '../features/auth/provider/auth_notifier.dart';
import '../di/notifiers.dart';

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

  if (role == UserType.rider) {
    final updates = socket.onRideUpdated.listen((rideId) {
      ref.read(rideNotifierProvider.notifier).refreshBookedRide(rideId);
    });
    // Follow the driver live while a ride has one (A46).
    final locations = socket.onDriverLocation.listen((p) {
      ref
          .read(rideNotifierProvider.notifier)
          .updateDriverLocation(p.latitude, p.longitude);
    });
    final booked = ref.listen(
      rideNotifierProvider.select(
        (s) => (s.bookedRide?.id, s.bookedRide?.status),
      ),
      (_, next) {
        final (rideId, status) = next;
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
    ref.onDispose(() {
      updates.cancel();
      locations.cancel();
      booked.close();
    });
  }
});
