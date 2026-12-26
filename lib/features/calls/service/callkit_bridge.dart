import 'dart:async';

import 'package:dio/dio.dart';
import 'package:drup/features/calls/model/call.dart';
import 'package:equatable/equatable.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_callkit_incoming/entities/entities.dart';
import 'package:flutter_callkit_incoming/flutter_callkit_incoming.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The phone's own incoming call ring (spec 0009, Slice 3): the system
/// ringtone with Accept and Decline, full screen over the lock screen and a
/// heads up call notification otherwise, through `flutter_callkit_incoming`.
/// From Slice 3 on this is the only ring surface (AC-7).

/// Push types from drup-api's call push sender (`CALL_PUSH`).
const incomingCallPush = 'incoming_call';
const callCancelledPush = 'call_cancelled';

/// A group call ringing a rider on a shared trip (drupapp spec 0010, AC-6).
const incomingGroupCallPush = 'incoming_group_call';

/// One ring: who is calling and for how long it may ring.
class IncomingRing extends Equatable {
  const IncomingRing({
    required this.callId,
    required this.rideId,
    required this.callerId,
    this.callerName,
    this.photoUrl,
    required this.roleLabel,
    required this.ringSeconds,
    this.isGroup = false,
  });

  final String callId;
  final String rideId;
  final String callerId;
  final String? callerName;
  final String? photoUrl;

  /// "Your driver" or "Passenger" (AC-7).
  final String roleLabel;

  /// How long the phone rings, from the server's `ringSecondsLeft` (AC-8).
  final int ringSeconds;

  /// A group call between the riders of a shared trip (drupapp spec 0010).
  final bool isGroup;

  String get displayName {
    final name = callerName?.trim() ?? '';
    return name.isEmpty ? roleLabel : name;
  }

  /// From an `incoming_call` push. Null when it is not one, or too late to
  /// ring.
  static IncomingRing? fromPush(Map<String, dynamic> data) =>
      _fromPush(data, incomingCallPush);

  /// A group call's ring push (drupapp spec 0010); `rideId` is the rider's own
  /// ride. Null for anything else.
  static IncomingRing? fromGroupPush(Map<String, dynamic> data) =>
      _fromPush(data, incomingGroupCallPush);

  static IncomingRing? _fromPush(Map<String, dynamic> data, String type) {
    if (data['type'] != type) return null;
    final callId = data['callId']?.toString() ?? '';
    final seconds =
        int.tryParse(data['ringSecondsLeft']?.toString() ?? '') ?? 0;
    if (callId.isEmpty || seconds <= 0) return null;
    String? text(String key) {
      final value = data[key]?.toString().trim() ?? '';
      return value.isEmpty ? null : value;
    }

    return IncomingRing(
      callId: callId,
      rideId: data['rideId']?.toString() ?? '',
      callerId: data['callerId']?.toString() ?? '',
      callerName: text('callerName'),
      photoUrl: text('callerPhotoUrl'),
      roleLabel: text('roleLabel') ?? 'Drup call',
      ringSeconds: seconds,
      isGroup: type == incomingGroupCallPush,
    );
  }

  /// From a `call:incoming` socket event.
  factory IncomingRing.fromCall(
    CallInfo call,
    CallPeer peer, {
    bool isGroup = false,
  }) => IncomingRing(
    callId: call.id,
    rideId: call.rideId,
    callerId: call.callerId,
    callerName: peer.firstName,
    photoUrl: peer.photoUrl,
    roleLabel: peer.roleLabel,
    ringSeconds: call.ringSecondsLeft,
    isGroup: isGroup,
  );

  /// The caller as the call screen shows them.
  CallPeer get peer => CallPeer(
    userId: callerId,
    firstName: callerName,
    photoUrl: photoUrl,
    roleLabel: roleLabel,
  );

  /// The call as the notifier needs it before the server is asked.
  CallInfo get call => CallInfo(
    id: callId,
    rideId: rideId,
    status: 'ringing',
    callerRole: roleLabel == 'Your driver' ? 'driver' : 'rider',
    callerId: callerId,
    calleeId: '',
    ringSecondsLeft: ringSeconds,
  );

  @override
  List<Object?> get props => [
    callId,
    rideId,
    callerId,
    callerName,
    photoUrl,
    roleLabel,
    ringSeconds,
    isGroup,
  ];
}

/// What the person did with the ring or the ongoing call notification.
enum RingAction { accept, decline, timedOut, ended, callBack, hold, unhold }

class RingEvent {
  const RingEvent(this.action, this.callId, {this.isGroup = false});

  final RingAction action;
  final String callId;

  /// The ring was for a group call, from its `extra` (drupapp spec 0010). A
  /// ring the push isolate showed is one the running app never saw.
  final bool isGroup;
}

bool _isGroupRing(CallKitParams params) => params.extra?['kind'] == 'group';

/// The phone's call surface, behind an interface so the notifier can be
/// tested with a fake.
abstract class CallRinger {
  /// Accept, Decline, the ring running out, and Hang up on the ongoing
  /// notification.
  Stream<RingEvent> get events;

  /// Ring once for this call; a second ring for the same call is ignored.
  Future<void> ring(IncomingRing ring);

  /// Stop the ring, or the ongoing call notification, for this call. True
  /// when one was showing (the plugin then reports it back as declined or
  /// ended; nothing comes back for a call that wasn't showing).
  Future<bool> stop(String callId);

  /// The caller's ongoing call notification, once the call screen shows
  /// (AC-19). The callee's starts when they tap Accept.
  Future<void> showOngoing(String callId, CallPeer peer);

  /// The call this phone accepted from the ring while the app was closed,
  /// read when the app starts.
  Future<String?> acceptedCallId();

  /// Clear every ring and ongoing notification (on launch, after a crash or
  /// a swipe away).
  Future<void> stopAll();
}

/// Does nothing: the default where no phone ring exists (tests).
class SilentRinger implements CallRinger {
  const SilentRinger();

  @override
  Stream<RingEvent> get events => const Stream.empty();
  @override
  Future<void> ring(IncomingRing ring) async {}
  @override
  Future<bool> stop(String callId) async => false;
  @override
  Future<void> showOngoing(String callId, CallPeer peer) async {}
  @override
  Future<String?> acceptedCallId() async => null;
  @override
  Future<void> stopAll() async {}
}

/// The real ring through `flutter_callkit_incoming`.
class CallkitBridge implements CallRinger {
  CallkitBridge();

  @override
  late final Stream<RingEvent> events = FlutterCallkitIncoming.onEvent
      .map(ringEventFrom)
      .where((event) => event != null)
      .cast<RingEvent>()
      .asBroadcastStream();

  @override
  Future<void> ring(IncomingRing ring) async {
    try {
      // The background push and the open app can both try: one ring per call.
      if (await _isShowing(ring.callId)) return;
      await FlutterCallkitIncoming.showCallkitIncoming(_params(ring));
    } catch (e) {
      debugPrint('CallkitBridge: ring failed: $e');
    }
  }

  @override
  Future<bool> stop(String callId) async {
    try {
      if (!await _isShowing(callId)) return false;
      await FlutterCallkitIncoming.endCall(callId);
      return true;
    } catch (e) {
      debugPrint('CallkitBridge: stop failed: $e');
      return false;
    }
  }

  @override
  Future<void> showOngoing(String callId, CallPeer peer) async {
    try {
      if (await _isShowing(callId)) return;
      await FlutterCallkitIncoming.startCall(
        _params(
          IncomingRing(
            callId: callId,
            rideId: '',
            callerId: peer.userId,
            callerName: peer.firstName,
            photoUrl: peer.photoUrl,
            roleLabel: peer.roleLabel,
            ringSeconds: 0,
          ),
        ),
      );
    } catch (e) {
      debugPrint('CallkitBridge: ongoing notification failed: $e');
    }
  }

  @override
  Future<String?> acceptedCallId() async {
    try {
      final calls = await FlutterCallkitIncoming.activeCalls();
      for (final call in calls) {
        if (call.isAccepted) return call.id;
      }
    } catch (e) {
      debugPrint('CallkitBridge: reading active calls failed: $e');
    }
    return null;
  }

  @override
  Future<void> stopAll() async {
    try {
      await FlutterCallkitIncoming.endAllCalls();
    } catch (e) {
      debugPrint('CallkitBridge: clearing calls failed: $e');
    }
  }

  static Future<bool> _isShowing(String callId) async {
    final calls = await FlutterCallkitIncoming.activeCalls();
    return calls.any((call) => call.id == callId);
  }
}

/// The plugin's event as a [RingEvent]; other events are dropped.
@visibleForTesting
RingEvent? ringEventFrom(CallEvent? event) => switch (event) {
  CallEventActionCallAccept(:final callKitParams) => RingEvent(
    RingAction.accept,
    callKitParams.id,
    isGroup: _isGroupRing(callKitParams),
  ),
  CallEventActionCallDecline(:final callKitParams) => RingEvent(
    RingAction.decline,
    callKitParams.id,
    isGroup: _isGroupRing(callKitParams),
  ),
  CallEventActionCallEnded(:final callKitParams) => RingEvent(
    RingAction.ended,
    callKitParams.id,
    isGroup: _isGroupRing(callKitParams),
  ),
  CallEventActionCallTimeout(:final id) => RingEvent(RingAction.timedOut, id),
  CallEventActionCallCallback(:final id) => RingEvent(RingAction.callBack, id),
  // Android's call system holds the call when a normal phone call is
  // answered, and lets it go after (AC-19).
  CallEventActionCallToggleHold(:final id, :final isOnHold) => RingEvent(
    isOnHold ? RingAction.hold : RingAction.unhold,
    id,
  ),
  _ => null,
};

CallKitParams _params(IncomingRing ring) => CallKitParams(
  id: ring.callId,
  nameCaller: ring.displayName,
  appName: 'Drup',
  avatar: ring.photoUrl,
  handle: ring.roleLabel,
  type: 0, // audio
  duration: ring.ringSeconds * 1000,
  // drup-api sends its own missed call notice (AC-11), so the plugin's is off.
  missedCallNotification: const NotificationParams(showNotification: false),
  callingNotification: const NotificationParams(
    showNotification: true,
    subtitle: 'Call in progress',
    callbackText: 'Hang up',
    isShowCallback: true,
  ),
  extra: {
    'callId': ring.callId,
    'rideId': ring.rideId,
    'callerId': ring.callerId,
    // A group call's ring, so the app picks it up as one after Accept from a
    // closed app (drupapp spec 0010).
    'kind': ring.isGroup ? 'group' : 'direct',
  },
  android: const AndroidParams(
    isCustomNotification: true,
    isShowLogo: false,
    // The handle carries the role line ("Your driver", "Passenger", "Shared
    // ride call"): shown under the name on the ring, full screen and heads up
    // (spec 0009 AC-7, drupapp spec 0010 AC-6). It is never a phone number.
    isShowCallID: true,
    isShowFullLockedScreen: true,
    // Drup's own ring, so people know the call is from Drup, not the phone
    // (AC-7). The file is res/raw/drup_call_ring.wav; it plays on the ring
    // volume and follows silent mode.
    ringtonePath: 'drup_call_ring',
    backgroundColor: '#14171C',
    actionColor: '#2E7D32',
    textColor: '#FFFFFF',
    incomingCallNotificationChannelName: 'Incoming calls',
    missedCallNotificationChannelName: 'Missed calls',
    textAccept: 'Accept',
    textDecline: 'Decline',
  ),
);

// ── Background isolates ──────────────────────────────────────────────────

/// An `incoming_call` or `call_cancelled` push that arrived while the app was
/// in the background or closed: show or stop the ring, nothing else. Runs in
/// a fresh isolate with no app state (spec 0009, App push handling).
Future<void> handleCallPushInBackground(Map<String, dynamic> data) async {
  final bridge = CallkitBridge();
  final ring = IncomingRing.fromPush(data) ?? IncomingRing.fromGroupPush(data);
  if (ring != null) {
    // The plugin only hands ring actions to Dart once a handler is registered
    // in this process; after the app was killed that is this isolate, so
    // Decline still reaches the server.
    if (defaultTargetPlatform == TargetPlatform.android) {
      try {
        await FlutterCallkitIncoming.onBackgroundMessage(
          onCallkitEventInBackground,
        );
      } catch (e) {
        debugPrint('Call ring background handler failed: $e');
      }
    }
    await bridge.ring(ring);
    // The caller's screen moves to "Ringing…" (AC-6).
    await reportRingingFromBackground(ring.callId);
  } else if (data['type'] == callCancelledPush) {
    final callId = data['callId']?.toString() ?? '';
    if (callId.isNotEmpty) await bridge.stop(callId);
  }
}

/// The plugin calls this when the person acts on the ring while the app is
/// closed. Only Decline needs the server: it is sent once with the stored
/// token, without a refresh (the refresh lock lives in the app's isolate);
/// if that fails the call simply becomes missed. Accept opens the app, which
/// picks the call up through [CallRinger.acceptedCallId].
@pragma('vm:entry-point')
Future<void> onCallkitEventInBackground(CallEvent event) async {
  if (event is! CallEventActionCallDecline) return;
  await declineFromBackground(event.callKitParams.id);
}

@visibleForTesting
Future<void> declineFromBackground(String callId, {Dio? dio}) =>
    _postFromBackground('/calls/$callId/decline', dio: dio);

/// Tells the server this phone shows the ring, from the push isolate when
/// the app is closed (AC-6). Sent once; if it fails the caller keeps
/// "Calling…" until the call is answered or missed.
@visibleForTesting
Future<void> reportRingingFromBackground(String callId, {Dio? dio}) =>
    _postFromBackground('/calls/$callId/ringing', dio: dio);

/// One POST with the stored token, without a refresh (the refresh lock lives
/// in the app's isolate). Never throws.
Future<void> _postFromBackground(String path, {Dio? dio}) async {
  try {
    if (!dotenv.isInitialized) await dotenv.load(fileName: '.env');
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload(); // the app's isolate may have refreshed the token
    final token = prefs.getString('access_token');
    final baseUrl = dotenv.env['API_BASE_URL'] ?? '';
    if (token == null || token.isEmpty || baseUrl.isEmpty) return;
    final client =
        dio ??
        Dio(
          BaseOptions(
            baseUrl: baseUrl,
            connectTimeout: const Duration(seconds: 10),
            receiveTimeout: const Duration(seconds: 10),
          ),
        );
    await client.post<dynamic>(
      path,
      options: Options(headers: {'Authorization': 'Bearer $token'}),
    );
  } catch (e) {
    debugPrint('Call request $path from the background failed: $e');
  }
}
