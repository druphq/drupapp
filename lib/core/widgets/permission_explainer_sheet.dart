import 'package:drup/core/widgets/custom_button.dart';
import 'package:drup/data/api/api_service.dart';
import 'package:drup/features/passenger/repository/user_repository.dart';
import 'package:drup/resources/app_assets.dart';
import 'package:drup/theme/app_style.dart';
import 'package:drup/utils/extension.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:gap/gap.dart';
import '../animation/reduce_motion.dart';

/// A short "why we ask" sheet shown right before the phone's own permission
/// prompt (spec 0005). Returns true when the person taps Allow; Not now,
/// a swipe down or a tap outside return false.
Future<bool> showPermissionExplainer(
  BuildContext context, {
  required String icon,
  required String title,
  required String line,
}) async {
  final reduceMotion = prefersLessMotion(context);
  final allowed = await showModalBottomSheet<bool>(
    context: context,
    backgroundColor: Colors.transparent,
    sheetAnimationStyle: AnimationStyle(
      curve: Curves.easeOut,
      reverseCurve: Curves.easeIn,
      duration: reduceMotion
          ? Duration.zero
          : const Duration(milliseconds: 220),
      reverseDuration: reduceMotion
          ? Duration.zero
          : const Duration(milliseconds: 180),
    ),
    builder: (ctx) =>
        PermissionExplainerSheet(icon: icon, title: title, line: line),
  );
  return allowed == true;
}

class PermissionExplainerSheet extends StatelessWidget {
  const PermissionExplainerSheet({
    super.key,
    required this.icon,
    required this.title,
    required this.line,
  });

  final String icon;
  final String title;
  final String line;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(24, 12, 24, 16),
      decoration: BoxDecoration(
        color: context.colors.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: context.colors.divider,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const Gap(24),
            Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: context.colors.accent.withValues(alpha: 0.1),
              ),
              alignment: Alignment.center,
              child: ImageIcon(
                AssetImage(icon),
                size: 32,
                color: context.colors.accent,
              ),
            ),
            const Gap(20),
            Semantics(
              header: true,
              child: Text(
                title,
                textAlign: TextAlign.center,
                style: TextStyles.h2.copyWith(
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                  color: context.colors.textPrimary,
                ),
              ),
            ),
            const Gap(8),
            Text(
              line,
              textAlign: TextAlign.center,
              style: TextStyles.t2.copyWith(
                fontSize: 16,
                height: 1.45,
                color: context.colors.textSecondary,
              ),
            ),
            const Gap(24),
            CustomButton(
              text: 'Allow',
              onPressed: () => Navigator.of(context).pop(true),
            ),
            const Gap(4),
            SizedBox(
              width: double.infinity,
              height: 48,
              child: TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: Text(
                  'Not now',
                  style: TextStyles.t2.copyWith(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: context.colors.textSecondary,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Shows the notification explainer once per phone, then the phone's own
/// prompt if the person taps Allow (spec 0005). [onAllowed] runs after the
/// prompt, to send the push token again in case none was given before.
Future<void> maybeAskForNotifications(
  BuildContext context,
  UserRepository userRepo, {
  required String title,
  required String line,
  Future<void> Function()? onAllowed,
}) async {
  if (await userRepo.getFlag(UserRepository.notificationExplainerShownKey)) {
    return;
  }
  // Already allowed (on an older Android, or in Settings): nothing to ask.
  if (await _notificationsAllowed()) return;
  if (!context.mounted) return;
  // Marked as shown whatever the answer: never shown twice on this phone.
  await userRepo.storeFlag(UserRepository.notificationExplainerShownKey);
  if (!context.mounted) return;
  final allowed = await showPermissionExplainer(
    context,
    icon: AppAssets.messageIcon,
    title: title,
    line: line,
  );
  if (!allowed) return;
  await ApiService.requestNotificationPermission();
  await onAllowed?.call();
}

/// Whether the phone already shows this app's notifications. False when it
/// can't tell (no Firebase, as in tests), so the explainer still shows.
Future<bool> _notificationsAllowed() async {
  try {
    final settings = await FirebaseMessaging.instance.getNotificationSettings();
    return settings.authorizationStatus == AuthorizationStatus.authorized ||
        settings.authorizationStatus == AuthorizationStatus.provisional;
  } catch (_) {
    return false;
  }
}
