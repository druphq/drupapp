import 'dart:convert';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import '../../features/chat/service/chat_push.dart';
import '../../router/app_routes.dart';

/// Ride requests ring and vibrate hard. The server sends these on this channel.
const rideRequestChannelId = 'drup_ride_requests';

/// A driver accepted the passenger's ride: rings and vibrates, once.
const driverFoundChannelId = 'drup_driver_found';

/// Every other ride update: the phone's normal sound and vibration.
const defaultChannelId = 'drup_default';

/// Name of the ring tone: res/raw/ride_request.wav on Android, and
/// ride_request.wav in the iOS app bundle. The server names it too.
const rideRequestSound = 'ride_request';

/// The push left when someone missed an in app call (spec 0009, AC-11).
const missedCallType = 'missed_call';

/// The Call back button on a missed call notification the app built itself.
const callBackActionId = 'call_back';

/// The push left when someone missed a group call (drupapp spec 0010, AC-10).
const missedGroupCallType = 'missed_group_call';

/// The Join button on a missed group call notification the app built itself.
const joinGroupActionId = 'join_group';

/// Push types that are a driver being offered a ride right now.
const _ringingTypes = {'ride_new', 'scheduled_ride_urgent'};

/// The channel a push belongs on, from the `type` the server puts in its data.
String channelIdFor(Map<String, dynamic> data) => switch (data['type']) {
  final String type when _ringingTypes.contains(type) => rideRequestChannelId,
  'ride_matched' => driverFoundChannelId,
  _ => defaultChannelId,
};

/// Rings for "driver found" once per ride, whether the push or the live
/// socket update gets there first.
class DriverFoundRing {
  DriverFoundRing._();

  static final _rung = <String>{};

  /// True the first time for [rideId], false after that.
  static bool firstFor(String? rideId) {
    if (rideId == null || rideId.isEmpty) return true;
    return _rung.add(rideId);
  }

  /// For tests.
  @visibleForTesting
  static void reset() => _rung.clear();
}

/// Whether a push that arrives while the app is open is shown as a
/// notification. Ride requests are not: their popup card rings instead.
bool shownWhileOpen(Map<String, dynamic> data) =>
    !_ringingTypes.contains(data['type']);

/// The screen a tap on a push opens, or null to just open the app.
String? routeFor(Map<String, dynamic> data) => switch (data['type']) {
  'ride_new' ||
  'ride_scheduled' ||
  'scheduled_ride_broadcast' ||
  'scheduled_ride_urgent' => AppRoutes.driverRideRequestsRoute,
  'driver_approved' => AppRoutes.driverHomeRoute,
  // A passenger cancelled: tell the driver on their home screen.
  'ride_cancelled' when data['cancelledBy'] == 'user' =>
    AppRoutes.driverHomeRoute,
  // The trip screen loads this exact ride, even one that has since ended.
  'ride_matched' || 'driver_arrived' || 'ride_started' =>
    data['rideId'] == null
        ? AppRoutes.rideStatusRoute
        : '${AppRoutes.rideStatusRoute}?rideId=${Uri.encodeQueryComponent(data['rideId'].toString())}',
  'ride_completed' ||
  'ride_cancelled' ||
  'payment_success' => AppRoutes.rideHistoryRoute,
  // A chat notification opens that chat (drupapp spec 0012, AC-26).
  chatPushType when (data['chatId']?.toString() ?? '').isNotEmpty => Uri(
    path: AppRoutes.chatRoute,
    queryParameters: {'chatId': data['chatId'].toString()},
  ).toString(),
  _ => null,
};

/// Holds the screen a tapped push wants until the app has finished starting.
///
/// A push tapped while the app is closed arrives before the splash has
/// decided where the person goes. Opening it then loses it: the splash replaces
/// it, or the login redirect wins while sign in loads. So it waits here, and
/// the splash opens it once the person is on their home screen (signed in only).
class PendingPush {
  PendingPush._();

  static String? _route;
  static void Function()? _action;
  static bool _ready = false;

  /// Open [route] now, or keep it until [settle] if the app is still starting.
  static void handle(String route, void Function(String route) open) {
    if (_ready) {
      open(route);
    } else {
      _route = route;
    }
  }

  /// Run [action] now, or keep it until [settle] if the app is still
  /// starting: for a tap that needs to know who is signed in, and in which
  /// mode, before it can decide what to open.
  static void run(void Function() action) {
    if (_ready) {
      action();
    } else {
      _action = action;
    }
  }

  /// The app has started. Opens the waiting screen, or runs the waiting
  /// action, only when [signedIn].
  static void settle({
    required bool signedIn,
    required void Function(String route) open,
  }) {
    _ready = true;
    final route = _route;
    final action = _action;
    _route = null;
    _action = null;
    if (!signedIn) return;
    if (route != null) open(route);
    action?.call();
  }

  /// For tests.
  static void reset() {
    _route = null;
    _action = null;
    _ready = false;
  }
}

/// Shows pushes with sound and vibration, in every app state, for both
/// passenger and driver mode.
///
/// - App closed or in the background: the phone shows the push itself, on the
///   channel the server names. The channels below give it its sound and
///   vibration.
/// - App open: Firebase does not show pushes. On Android this shows it as a
///   local notification on the same channel. On iOS Firebase is told to show
///   it, so it is never shown twice.
/// - Tap: opens the screen from [routeFor].
class PushNotifications {
  PushNotifications._();

  static final _local = FlutterLocalNotificationsPlugin();

  /// Long buzz, pause, repeated, so a ride request is felt in a pocket.
  static final _ringVibration = Int64List.fromList([
    0,
    800,
    400,
    800,
    400,
    800,
    400,
    800,
  ]);

  /// Android FLAG_INSISTENT: repeat the sound until the driver looks.
  static final _insistent = Int32List.fromList([4]);

  static final _rideRequestChannel = AndroidNotificationChannel(
    rideRequestChannelId,
    'Ride requests',
    description: 'Rings when a ride is offered to you as a driver.',
    importance: Importance.max,
    sound: const RawResourceAndroidNotificationSound(rideRequestSound),
    audioAttributesUsage: AudioAttributesUsage.notificationRingtone,
    vibrationPattern: _ringVibration,
  );

  static final _driverFoundChannel = AndroidNotificationChannel(
    driverFoundChannelId,
    'Driver found',
    description: 'Rings when a driver accepts your ride.',
    importance: Importance.max,
    sound: const RawResourceAndroidNotificationSound(rideRequestSound),
    audioAttributesUsage: AudioAttributesUsage.notificationRingtone,
    vibrationPattern: _ringVibration,
  );

  static const _defaultChannel = AndroidNotificationChannel(
    defaultChannelId,
    'Ride updates',
    description: 'Driver found, driver arrived, trip and payment updates.',
    importance: Importance.high,
  );

  /// Call once after Firebase starts. [open] goes to a screen by route.
  /// In app call pushes (spec 0009) that reach the open app go here.
  static void Function(Map<String, dynamic> data)? _onCallPush;

  /// A missed call push reached the open app: the badges reload (AC-12).
  static void Function(Map<String, dynamic> data)? _onMissedCall;

  /// A missed call notification was tapped, or its Call back button
  /// ([callBack]) (AC-11, AC-12).
  static void Function(Map<String, dynamic> data, {required bool callBack})?
  _onMissedCallTap;

  /// A missed group call notification was tapped, or its Join button
  /// ([join]) (drupapp spec 0010, AC-10).
  static void Function(Map<String, dynamic> data, {required bool join})?
  _onMissedGroupCallTap;

  /// A chat push reached the open app (drupapp spec 0012, AC-26).
  static void Function(Map<String, dynamic> data)? _onChatPush;

  static Future<void> init({
    required void Function(String route) open,
    void Function(Map<String, dynamic> data)? onCallPush,
    void Function(Map<String, dynamic> data)? onMissedCall,
    void Function(Map<String, dynamic> data, {required bool callBack})?
    onMissedCallTap,
    void Function(Map<String, dynamic> data, {required bool join})?
    onMissedGroupCallTap,
    void Function(Map<String, dynamic> data)? onChatPush,
  }) async {
    _onChatPush = onChatPush;
    _onCallPush = onCallPush;
    _onMissedCall = onMissedCall;
    _onMissedCallTap = onMissedCallTap;
    _onMissedGroupCallTap = onMissedGroupCallTap;
    try {
      await _local.initialize(
        settings: const InitializationSettings(
          android: AndroidInitializationSettings('@mipmap/launcher_icon'),
          // Firebase asks for permission; don't ask twice.
          iOS: DarwinInitializationSettings(
            requestAlertPermission: false,
            requestBadgePermission: false,
            requestSoundPermission: false,
          ),
        ),
        onDidReceiveNotificationResponse: (response) async {
          // Reply and Mark as read on a chat notification (AC-26).
          if (await handleChatNotificationAction(response)) return;
          _openFrom(
            _decode(response.payload),
            open,
            callBack: response.actionId == callBackActionId,
            join: response.actionId == joinGroupActionId,
          );
        },
        // The same actions while the app is closed or in the background.
        onDidReceiveBackgroundNotificationResponse:
            chatNotificationResponseInBackground,
      );
      PluginChatNotifications.markReady();

      final android = _local
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();
      await android?.createNotificationChannel(_rideRequestChannel);
      await android?.createNotificationChannel(_driverFoundChannel);
      await android?.createNotificationChannel(_defaultChannel);
      await android?.createNotificationChannel(chatChannel);

      final messaging = FirebaseMessaging.instance;
      // App open: this class shows pushes itself on both platforms, so a ride
      // request can be left to the popup card instead (spec 0002, AC-11).
      await messaging.setForegroundNotificationPresentationOptions(
        alert: false,
        badge: true,
        sound: false,
      );

      FirebaseMessaging.onMessage.listen(_showWhileOpen);
      FirebaseMessaging.onMessageOpenedApp.listen(
        (message) => _openFrom(message.data, open),
      );
      final launchedFrom = await messaging.getInitialMessage();
      if (launchedFrom != null) _openFrom(launchedFrom.data, open);
      // A missed call notice the app showed itself, tapped after it closed.
      final launch = await _local.getNotificationAppLaunchDetails();
      final tapped = _decode(launch?.notificationResponse?.payload);
      if (launch?.didNotificationLaunchApp == true &&
          (tapped['type'] == missedCallType ||
              tapped['type'] == missedGroupCallType ||
              tapped['type'] == chatPushType)) {
        _openFrom(
          tapped,
          open,
          callBack: launch?.notificationResponse?.actionId == callBackActionId,
          join: launch?.notificationResponse?.actionId == joinGroupActionId,
        );
      }
    } catch (e) {
      // Notifications must never stop the app from starting.
      debugPrint('Push notifications could not start: $e');
    }
  }

  static Future<void> _showWhileOpen(RemoteMessage message) async {
    // A call ring or its stop: data only, handled by the call notifier.
    final type = message.data['type'];
    if (type == 'incoming_call' ||
        type == 'call_cancelled' ||
        type == 'incoming_group_call') {
      _onCallPush?.call(message.data);
      return;
    }
    // A chat message: data only; the app decides whether to show it.
    if (type == chatPushType) {
      _onChatPush?.call(message.data);
      return;
    }
    final notification = message.notification;
    if (notification == null) return;
    if (type == missedCallType) {
      _onMissedCall?.call(message.data);
      await _showMissedCall(message, notification);
      return;
    }
    if (type == missedGroupCallType) {
      _onMissedCall?.call(message.data);
      await _showMissedCall(
        message,
        notification,
        action: const AndroidNotificationAction(
          joinGroupActionId,
          'Join',
          showsUserInterface: true,
        ),
      );
      return;
    }
    // The app is in front: a ride request shows as a popup card, which rings
    // itself ([ringNewRide]), so the push would only ring a second time.
    if (!shownWhileOpen(message.data)) return;

    if (channelIdFor(message.data) == driverFoundChannelId) {
      await ringDriverFound(
        rideId: message.data['rideId']?.toString(),
        title: notification.title ?? 'Driver found',
        body: notification.body ?? 'Your driver is on the way.',
        payload: jsonEncode(message.data),
      );
      return;
    }

    final rings = channelIdFor(message.data) == rideRequestChannelId;
    final channel = rings ? _rideRequestChannel : _defaultChannel;

    await _local.show(
      id: message.messageId?.hashCode ?? notification.hashCode,
      title: notification.title,
      body: notification.body,
      payload: jsonEncode(message.data),
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          channel.id,
          channel.name,
          channelDescription: channel.description,
          importance: channel.importance,
          priority: rings ? Priority.max : Priority.high,
          sound: channel.sound,
          audioAttributesUsage: channel.audioAttributesUsage,
          vibrationPattern: channel.vibrationPattern,
          additionalFlags: rings ? _insistent : null,
          category: rings ? AndroidNotificationCategory.call : null,
        ),
        iOS: const DarwinNotificationDetails(
          presentAlert: true,
          presentSound: true,
          presentBanner: true,
        ),
      ),
    );
  }

  /// "Missed call from your driver", with Call back (AC-11). Only a
  /// notification the app builds itself can carry the button; with the app
  /// closed, Android shows the push as it came.
  static Future<void> _showMissedCall(
    RemoteMessage message,
    RemoteNotification notification, {
    // Opens the app, so the microphone can be asked for (AC-5).
    AndroidNotificationAction action = const AndroidNotificationAction(
      callBackActionId,
      'Call back',
      showsUserInterface: true,
    ),
  }) async {
    await _local.show(
      id:
          (message.data['callId'] ?? message.messageId)?.hashCode ??
          notification.hashCode,
      title: notification.title,
      body: notification.body,
      payload: jsonEncode(message.data),
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          _defaultChannel.id,
          _defaultChannel.name,
          channelDescription: _defaultChannel.description,
          importance: _defaultChannel.importance,
          priority: Priority.high,
          category: AndroidNotificationCategory.missedCall,
          actions: [action],
        ),
        iOS: const DarwinNotificationDetails(
          presentAlert: true,
          presentSound: true,
          presentBanner: true,
        ),
      ),
    );
  }

  /// One local notification at a time rings for new ride cards.
  static const _ringId = 7001;

  /// Ring and vibrate once for new ride requests shown while the app is open
  /// (spec 0002, AC-10). It uses the ride request channel, so the phone's
  /// silent and vibrate modes apply. Clears itself after [timeout].
  static Future<void> ringNewRide({
    required String body,
    Duration timeout = const Duration(seconds: 30),
  }) async {
    try {
      await _local.show(
        id: _ringId,
        title: 'New ride request',
        body: body,
        notificationDetails: NotificationDetails(
          android: AndroidNotificationDetails(
            _rideRequestChannel.id,
            _rideRequestChannel.name,
            channelDescription: _rideRequestChannel.description,
            importance: _rideRequestChannel.importance,
            priority: Priority.max,
            sound: _rideRequestChannel.sound,
            audioAttributesUsage: _rideRequestChannel.audioAttributesUsage,
            vibrationPattern: _ringVibration,
            category: AndroidNotificationCategory.call,
            timeoutAfter: timeout.inMilliseconds,
          ),
          iOS: const DarwinNotificationDetails(
            presentAlert: true,
            presentBanner: true,
            presentSound: true,
            sound: '$rideRequestSound.wav',
          ),
        ),
      );
    } catch (e) {
      debugPrint('Could not ring for a new ride: $e');
    }
  }

  /// The "driver found" notification; one at a time.
  static const _driverFoundId = 7002;

  /// Ring and vibrate on the passenger's phone when a driver accepts their
  /// ride, with the app open. Called by the push and by the live socket
  /// update; it rings once per ride ([DriverFoundRing]). The phone's silent
  /// and vibrate modes apply, through the channel.
  static Future<void> ringDriverFound({
    required String? rideId,
    String title = 'Driver found',
    required String body,
    String? payload,
  }) async {
    if (!DriverFoundRing.firstFor(rideId)) return;
    try {
      await _local.show(
        id: _driverFoundId,
        title: title,
        body: body,
        payload:
            payload ??
            (rideId == null
                ? null
                : jsonEncode({'type': 'ride_matched', 'rideId': rideId})),
        notificationDetails: NotificationDetails(
          android: AndroidNotificationDetails(
            _driverFoundChannel.id,
            _driverFoundChannel.name,
            channelDescription: _driverFoundChannel.description,
            importance: _driverFoundChannel.importance,
            priority: Priority.max,
            sound: _driverFoundChannel.sound,
            audioAttributesUsage: _driverFoundChannel.audioAttributesUsage,
            vibrationPattern: _ringVibration,
          ),
          iOS: const DarwinNotificationDetails(
            presentAlert: true,
            presentBanner: true,
            presentSound: true,
            sound: '$rideRequestSound.wav',
          ),
        ),
      );
    } catch (e) {
      debugPrint('Could not ring for a found driver: $e');
    }
  }

  /// Stop the ring: the driver opened, swiped away, or ran out every card.
  static Future<void> stopRing() async {
    try {
      await _local.cancel(id: _ringId);
    } catch (_) {}
  }

  static void _openFrom(
    Map<String, dynamic> data,
    void Function(String) open, {
    bool callBack = false,
    bool join = false,
  }) {
    if (data['type'] == missedCallType) {
      _onMissedCallTap?.call(data, callBack: callBack);
      return;
    }
    if (data['type'] == missedGroupCallType) {
      _onMissedGroupCallTap?.call(data, join: join);
      return;
    }
    final route = routeFor(data);
    if (route != null) open(route);
  }

  static Map<String, dynamic> _decode(String? payload) {
    if (payload == null || payload.isEmpty) return const {};
    try {
      return Map<String, dynamic>.from(jsonDecode(payload) as Map);
    } catch (_) {
      return const {};
    }
  }
}
