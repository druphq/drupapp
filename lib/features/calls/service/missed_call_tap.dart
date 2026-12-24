import 'dart:async';

import 'package:drup/core/notifications/push_notifications.dart';
import 'package:drup/features/drivers/model/ride_kind.dart';
import 'package:drup/router/app_routes.dart';

/// Who to call back from a missed call notice: the original caller, on the
/// ride the call was saved on (spec 0009, AC-11). [rideType] picks the words
/// ("Sender" on a delivery, AC-27); empty from an older server.
typedef MissedCallBack = ({
  String rideId,
  String callerId,
  bool asDriver,
  String rideType,
});

/// A missed call notice was tapped, or its Call back button ([callBack])
/// (spec 0009, AC-11, AC-12).
///
/// Nothing happens until the app has started and someone is signed in
/// ([PendingPush.run]): a tap that opened a closed app arrives before sign
/// in has loaded, when the mode isn't known yet. Then that caller's badge
/// clears either way. Call back calls them on the same ride (the server says
/// if they have left it). A plain tap opens a rider's trip screen, or a
/// sender's delivery details for a delivery (AC-29); a driver's ride screen
/// needs the whole ride, so a driver just lands in the app.
void handleMissedCallTap(
  Map<String, dynamic> data, {
  required bool callBack,
  required bool Function() isDriver,
  required Future<void> Function(String rideId, String callerId) markSeen,
  required void Function(String route) openRoute,
  required void Function(MissedCallBack call) callBackTo,
}) {
  final rideId = data['rideId']?.toString() ?? '';
  final callerId = data['callerId']?.toString() ?? '';
  final rideType = data['rideType']?.toString() ?? '';
  if (rideId.isEmpty) return;

  PendingPush.run(() {
    final driver = isDriver();
    unawaited(markSeen(rideId, callerId));
    if (callBack) {
      callBackTo((
        rideId: rideId,
        callerId: callerId,
        asDriver: driver,
        rideType: rideType,
      ));
    } else if (!driver) {
      // A push without `rideType` (an older server) opens the trip screen.
      final screen = isDeliveryRideType(rideType)
          ? AppRoutes.deliveryDetailsRoute
          : AppRoutes.rideStatusRoute;
      openRoute('$screen?rideId=${Uri.encodeQueryComponent(rideId)}');
    }
  });
}
