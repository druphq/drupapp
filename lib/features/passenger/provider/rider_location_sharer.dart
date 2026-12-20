import 'dart:async';

import '../model/location_model.dart';

/// Sends the rider's live phone location to their driver from the moment a
/// driver is assigned until the trip starts (spec 0004, AC-4): every 10
/// seconds, only while the app is in front. It stops the moment the ride is
/// in progress, finished or cancelled, or the app goes to the background.
/// The server forwards it to that ride's driver only and never stores it.
class RiderLocationSharer {
  RiderLocationSharer({
    required this.locate,
    required this.send,
    this.interval = const Duration(seconds: 10),
  });

  /// Ride statuses that mean "a driver is coming to pick you up".
  static const sharingStatuses = {'matched', 'driver_arriving'};

  /// The phone's coordinates, or null without permission or a fix.
  final Future<LocationModel?> Function() locate;

  /// Emits `user:location:update`.
  final void Function(String rideId, double latitude, double longitude) send;
  final Duration interval;

  Timer? _timer;
  String? _rideId;
  String? _status;
  bool _inFront = true;

  bool get isSharing => _timer != null;

  /// The rider's current booked ride changed.
  void updateRide(String? rideId, String? status) {
    _rideId = rideId;
    _status = status;
    _sync();
  }

  /// The app came to the front or went to the background.
  void updateForeground(bool inFront) {
    _inFront = inFront;
    _sync();
  }

  void _sync() {
    final rideId = _rideId;
    final share =
        _inFront && rideId != null && sharingStatuses.contains(_status);
    if (!share) {
      _timer?.cancel();
      _timer = null;
      return;
    }
    if (_timer != null) return;
    _timer = Timer.periodic(interval, (_) => _sendOnce());
    _sendOnce();
  }

  Future<void> _sendOnce() async {
    final rideId = _rideId;
    if (rideId == null) return;
    final at = await locate();
    // The ride may have moved on while the phone was finding itself.
    if (at == null || !isSharing || rideId != _rideId) return;
    send(rideId, at.latitude, at.longitude);
  }

  void dispose() {
    _timer?.cancel();
    _timer = null;
  }
}
