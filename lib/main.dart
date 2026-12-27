import 'dart:async';
import 'dart:io';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:drup/features/chat/provider/chat_sync.dart';
import 'package:drup/features/chat/service/chat_push.dart';
import 'package:drup/di/providers.dart';
import 'package:flutter/services.dart';
import 'package:flutter_callkit_incoming/flutter_callkit_incoming.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:shorebird_code_push/shorebird_code_push.dart';

import 'core/notifications/push_notifications.dart';
import 'di/notifiers.dart';
import 'router/app_routes.dart';
import 'features/auth/provider/auth_notifier.dart';
import 'features/drivers/provider/driver_notifier.dart';
import 'theme/app_theme.dart';
import 'theme/map_style.dart';
import 'theme/theme_choice.dart';
import 'router/app_router.dart';
import 'features/ads/provider/ad_events.dart';
import 'features/ads/provider/ads_notifier.dart';
import 'network/socket_session.dart';
import 'features/calls/service/callkit_bridge.dart';
import 'features/calls/ui/call_screen_opener.dart';
import 'features/calls/ui/widgets/call_button.dart';
import 'features/calls/ui/widgets/riding_with_card.dart';
import 'features/calls/model/call.dart';
import 'features/calls/repository/calls_repository.dart';
import 'features/calls/service/missed_call_tap.dart';

/// Pushes that arrive while the app is in the background or closed. Pushes
/// with a notification block are shown by Android itself; this only rings or
/// stops the ring for in app calls (spec 0009, Slice 3). Runs in its own
/// isolate, with none of the app's state.
@pragma('vm:entry-point')
Future<void> _onBackgroundPush(RemoteMessage message) async {
  await handleCallPushInBackground(message.data);
  // Chat messages: the notification with Reply and Mark as read, and the
  // delivered report (drupapp spec 0012, AC-26).
  await handleChatPushInBackground(message.data);
}

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await Firebase.initializeApp();
  FirebaseMessaging.onBackgroundMessage(_onBackgroundPush);
  if (Platform.isAndroid) {
    // Decline on the ring while the app is closed (spec 0009).
    unawaited(
      FlutterCallkitIncoming.onBackgroundMessage(
        onCallkitEventInBackground,
      ).catchError((Object e) => debugPrint('Call ring setup failed: $e')),
    );
  }

  // Load environment variables
  await dotenv.load(fileName: ".env");

  SystemChrome.setPreferredOrientations([
    DeviceOrientation.portraitUp,
    DeviceOrientation.portraitDown,
  ]);

  // Read the saved look first, so the first frame is already right (AC-4).
  final themeChoice = await readSavedThemeChoice();
  // And the dark map style, so a dark map is dark from its first frame (AC-8).
  final darkMapStyle = await loadDarkMapStyle();

  runApp(
    ProviderScope(
      overrides: [
        initialThemeChoiceProvider.overrideWithValue(themeChoice),
        darkMapStyleProvider.overrideWithValue(darkMapStyle),
      ],
      child: const DrupApp(),
    ),
  );

  // Shorebird: download any patch in the background so launch isn't delayed.
  // It applies the next time the app starts.
  _installShorebirdPatch();
}

/// Checks for a Shorebird patch and downloads + installs it automatically.
/// Runs in a try/catch so a failed check never crashes the app.
Future<void> _installShorebirdPatch() async {
  try {
    final updater = ShorebirdUpdater();

    if (!updater.isAvailable) return;

    final status = await updater.checkForUpdate();

    if (status == UpdateStatus.outdated) {
      await updater.update();
      // The patch will take effect on the next app restart.
    }
  } catch (_) {
    // Non-fatal — the app should launch normally even if the check fails
    // (e.g. no network, not a Shorebird-built binary, etc.).
  }
}

class DrupApp extends ConsumerStatefulWidget {
  const DrupApp({super.key});

  @override
  ConsumerState<DrupApp> createState() => _DrupAppState();
}

class _DrupAppState extends ConsumerState<DrupApp> {
  CallScreenOpener? _callOpener;
  CallScreenOpener? _groupCallOpener;
  StreamSubscription<String>? _tokenRefresh;

  /// Back in the foreground: refetch ads if the cache is 15 minutes old
  /// (spec 0010, AC-10). Into the background: send waiting ad views and taps.
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    PushNotifications.init(
      open: (route) =>
          PendingPush.handle(route, (r) => ref.read(routerProvider).push(r)),
      // Call pushes go to the call notifier, which rings once per call.
      onCallPush: (data) {
        ref.read(callNotifierProvider.notifier).onPush(data);
        // Group call rings and their stops (drupapp spec 0010).
        ref.read(groupCallNotifierProvider.notifier).onPush(data);
      },
      // A missed call: the badges reload, and a tap clears that caller's
      // badge or calls them back (spec 0009, AC-11, AC-12).
      onMissedCall: (_) => ref.read(callsRepositoryProvider).missedChanged(),
      onMissedCallTap: _openMissedCall,
      onMissedGroupCallTap: _openMissedGroupCall,
      // With the app in front and the socket live, the open chat and the
      // badges cover a new message; otherwise it shows (drupapp spec 0012,
      // AC-26).
      onChatPush: (data) {
        final inFront =
            WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
        if (inFront && ref.read(socketClientProvider).isConnected) return;
        unawaited(
          ChatPushHandler.standard().then((handler) => handler.onPush(data)),
        );
      },
    );
    // A call accepted from the ring while the app was closed, or one the app
    // was swiped away from (spec 0009, AC-5, AC-19).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_recoverCallOnLaunch());
    });
    _lifecycle = AppLifecycleListener(
      onResume: () {
        ref.read(adsProvider.notifier).refreshIfStale();
        // A missed call push may have come in while the app was away.
        ref.read(callsRepositoryProvider).missedChanged();
      },
      // Going to the background: send the waiting ad views and taps
      // (spec 0010, AC-18).
      onHide: () => ref.read(adEventsProvider).flush(),
    );

    // Firebase can replace the push token at any time. Send the new one, or
    // pushes stop reaching this phone until the next sign in. The server takes
    // it only on the endpoint for the mode the app is in, so follow that mode,
    // not whether the account can drive.
    _tokenRefresh = FirebaseMessaging.instance.onTokenRefresh.listen((token) {
      final deviceType = Platform.isIOS ? 'ios' : 'android';
      if (ref.read(isInDriverModeProvider)) {
        ref
            .read(driverNotifierProvider.notifier)
            .updateDeviceToken(token, deviceType: deviceType);
      } else {
        ref
            .read(userNotifierProvider.notifier)
            .updateDeviceToken(token, deviceType);
      }
    });
  }

  /// A ring accepted while the app was closed: a group call's goes to the
  /// group call code (drupapp spec 0010), anything else to the one to one.
  Future<void> _recoverCallOnLaunch() async {
    final group = ref.read(groupCallNotifierProvider.notifier);
    if (await group.recoverOnLaunch()) return;
    if (!mounted) return;
    await ref.read(callNotifierProvider.notifier).recoverOnLaunch();
  }

  /// A missed group call notification was tapped, or its Join button
  /// (drupapp spec 0010, AC-10). Waits for sign in like a missed call tap;
  /// the Call group badge clears either way.
  void _openMissedGroupCall(Map<String, dynamic> data, {required bool join}) {
    final rideId = data['rideId']?.toString() ?? '';
    final callId = data['callId']?.toString() ?? '';
    if (rideId.isEmpty) return;
    PendingPush.run(() {
      if (ref.read(isInDriverModeProvider)) return;
      unawaited(ref.read(callsRepositoryProvider).markGroupMissedSeen(rideId));
      final context = rootNavigator.currentContext;
      if (join && callId.isNotEmpty && context != null) {
        unawaited(joinGroupCall(context, ref, rideId: rideId, callId: callId));
        return;
      }
      ref
          .read(routerProvider)
          .push(
            '${AppRoutes.rideStatusRoute}?rideId=${Uri.encodeQueryComponent(rideId)}',
          );
    });
  }

  /// A missed call notification was tapped (spec 0009, AC-11, AC-12).
  void _openMissedCall(Map<String, dynamic> data, {required bool callBack}) {
    handleMissedCallTap(
      data,
      callBack: callBack,
      isDriver: () => ref.read(isInDriverModeProvider),
      markSeen: ref.read(callsRepositoryProvider).markMissedSeen,
      openRoute: (route) => ref.read(routerProvider).push(route),
      callBackTo: (call) {
        final context = rootNavigator.currentContext;
        if (context == null) return;
        unawaited(
          placeCall(
            context,
            ref,
            rideId: call.rideId,
            calleeId: call.callerId.isEmpty ? null : call.callerId,
            // The push has no name; the server's answer fills it in. A
            // driver's caller is the sender on a delivery (AC-27).
            peer: CallPeer(
              userId: call.callerId,
              roleLabel: call.asDriver
                  ? riderRoleLabel(call.rideType)
                  : 'Your driver',
            ),
            otherPerson: otherPersonFor(
              call.asDriver ? riderRoleLabel(call.rideType) : 'Your driver',
            ),
          ),
        );
      },
    );
  }

  @override
  void dispose() {
    _tokenRefresh?.cancel();
    _callOpener?.dispose();
    _groupCallOpener?.dispose();
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final router = ref.watch(routerProvider);
    // Start the ads cache with the app, so it fetches as soon as a signed in
    // session exists (spec 0010, AC-10). Slots read it; nothing rebuilds here.
    ref.listen(adsProvider, (_, _) {});
    // Keep the live socket connected while someone is signed in (A20).
    ref.listen(socketSessionProvider, (_, _) {});
    // In app chat (drupapp spec 0012): save live messages and send waiting
    // ones while someone is signed in.
    ref.listen(chatSyncProvider, (_, _) {});
    // In app calls (spec 0009): listen for calls from the start. The phone's
    // own ring is the only ring (AC-7); the call screen opens once Accept is
    // tapped there, or to say the call was missed. Outgoing calls open it
    // from the Call button.
    // The opener also brings the screen back when a navigation replaced it,
    // such as the splash moving on after answering from a closed app.
    if (_callOpener?.router != router) {
      _callOpener?.dispose();
      _callOpener = CallScreenOpener(
        router,
        () => ref.read(callNotifierProvider),
      );
    }
    ref.listen(callNotifierProvider, (_, _) => _callOpener?.check());
    // Group calls (drupapp spec 0010): Accept on the phone's ring opens the
    // group call screen, which checks the microphone and answers, and brings
    // it back if a navigation (the splash moving on) took it away.
    if (_groupCallOpener?.router != router) {
      _groupCallOpener?.dispose();
      _groupCallOpener = CallScreenOpener.group(
        router,
        () => ref.read(groupCallNotifierProvider),
      );
    }
    ref.listen(groupCallNotifierProvider, (_, _) => _groupCallOpener?.check());

    // Switching looks fades over 200 ms, or is instant when the phone asks
    // for reduced motion (AC-5).
    // iOS Reduce Motion arrives as reduceMotion, Android's as disableAnimations.
    final features =
        WidgetsBinding.instance.platformDispatcher.accessibilityFeatures;
    final reduceMotion = features.disableAnimations || features.reduceMotion;

    return MaterialApp.router(
      title: 'Drup',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      themeMode: ref.watch(themeModeProvider),
      themeAnimationDuration: themeFadeDuration(reduceMotion: reduceMotion),
      themeAnimationCurve: Curves.easeInOut,
      routerConfig: router,
    );
  }
}
