import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../router/app_router.dart';
import '../../../router/app_routes.dart';
import '../model/ad.dart';

/// The app screens a rider ad may open (spec 0010, *Screen actions*).
abstract final class AdScreen {
  static const schedule = 'schedule';
  static const delivery = 'delivery';
  static const myRides = 'my_rides';
  static const payments = 'payments';
}

/// A one time request for the rider home screen, such as opening its schedule
/// ride sheet. Home reads it and clears it, so no screen calls another
/// screen's private method.
final pendingHomeActionProvider = StateProvider<String?>((ref) => null);

/// Takes the request an ad left for home and clears it, so it runs once even
/// when home both starts and hears about it.
String? takePendingHomeAction(WidgetRef ref) {
  final pending = ref.read(pendingHomeActionProvider.notifier);
  final action = pending.state;
  pending.state = null;
  return action;
}

/// True when tapping [ad] does something, so the banner reads as a button.
/// With [screens] false (a slot where leaving the screen would interrupt
/// something, such as a live search), only links count.
bool adHasAction(Ad ad, {bool screens = true}) => switch (ad.actionType) {
  AdActionType.link => _httpsUri(ad.actionUrl) != null,
  AdActionType.screen =>
    screens &&
        const {
          AdScreen.schedule,
          AdScreen.delivery,
          AdScreen.myRides,
          AdScreen.payments,
        }.contains(ad.actionScreen),
  _ => false,
};

/// Runs what a tap on [ad] does (spec 0010, AC-14). A link opens in the in app
/// browser, never a web view with the app's cookies, and nothing happens when
/// it cannot open. A screen action runs [beforeScreen] first (the Trip
/// Completed dialog closes itself there), then opens the same flow as the
/// app's own entry for that screen.
Future<void> runAdAction(
  WidgetRef ref,
  Ad ad, {
  VoidCallback? beforeScreen,
  bool screens = true,
}) async {
  if (!adHasAction(ad, screens: screens)) return;
  if (ad.actionType == AdActionType.link) {
    try {
      await launchUrl(
        _httpsUri(ad.actionUrl)!,
        mode: LaunchMode.inAppBrowserView,
      );
    } catch (e) {
      debugPrint('Ad link did not open: $e');
    }
    return;
  }

  // Read before closing anything: the slot's context may go with the dialog.
  final router = ref.read(routerProvider);
  final pending = ref.read(pendingHomeActionProvider.notifier);
  beforeScreen?.call();
  switch (ad.actionScreen) {
    case AdScreen.schedule:
      router.go(AppRoutes.homeRoute);
      pending.state = AdScreen.schedule;
    case AdScreen.delivery:
      router.push(AppRoutes.pickDeliveryLocationRoute);
    case AdScreen.myRides:
      router.push(AppRoutes.rideHistoryRoute);
    case AdScreen.payments:
      router.push(AppRoutes.paymentsRoute);
  }
}

Uri? _httpsUri(String? url) {
  final uri = Uri.tryParse(url ?? '');
  return uri != null && uri.scheme == 'https' && uri.host.isNotEmpty
      ? uri
      : null;
}
