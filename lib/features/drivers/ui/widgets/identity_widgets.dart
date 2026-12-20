import 'package:drup/features/drivers/model/driver_identity.dart';
import 'package:drup/features/drivers/provider/identity_notifier.dart';
import 'package:drup/resources/app_dimen.dart';
import 'package:drup/router/app_routes.dart';
import 'package:drup/theme/app_style.dart';
import 'package:drup/utils/extension.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gap/gap.dart';
import 'package:go_router/go_router.dart';
import '../../../../core/animation/reduce_motion.dart';

/// Opens the BVN or NIN form, then reloads the status when the driver is back.
/// With [closeFirst] it closes the sheet or dialog [context] belongs to before
/// opening the form. Everything it needs is read before anything closes.
Future<void> openIdentityForm(
  BuildContext context,
  WidgetRef ref, {
  bool closeFirst = false,
}) async {
  final router = GoRouter.of(context);
  final notifier = ref.read(identityNotifierProvider.notifier);
  if (closeFirst) Navigator.of(context).pop();
  await router.push(AppRoutes.driverIdentityRoute);
  await notifier.refresh();
}

/// The "BVN or NIN" item on the Documents page (spec 0005): its own card, so
/// it never counts toward the application's required documents.
class IdentityDocumentCard extends ConsumerWidget {
  const IdentityDocumentCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final identity =
        ref.watch(identityNotifierProvider.select((s) => s.identity)) ??
        const DriverIdentity();

    final Color color = switch (identity.status) {
      IdentityStatus.approved => context.colors.success,
      IdentityStatus.rejected => context.colors.errorText,
      IdentityStatus.pending => context.colors.accent,
      IdentityStatus.none => context.colors.textSecondary,
    };
    final canOpen = identity.canSubmit;

    return Material(
      color: context.colors.surface,
      borderRadius: BorderRadius.circular(Corners.c20),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: canOpen ? () => openIdentityForm(context, ref) : null,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'BVN or NIN',
                      style: TextStyles.t1.copyWith(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: context.colors.textPrimary,
                      ),
                    ),
                    const Gap(4),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: color.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(Corners.c4),
                      ),
                      child: Text(
                        identity.chipLabel,
                        style: TextStyles.t2.copyWith(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: color,
                        ),
                      ),
                    ),
                    if (identity.maskedLabel != null) ...[
                      const Gap(4),
                      Text(
                        identity.maskedLabel!,
                        style: TextStyles.t2.copyWith(
                          fontSize: 14,
                          color: context.colors.textSecondary,
                        ),
                      ),
                    ],
                    if (identity.isRejected &&
                        identity.rejectionReason != null) ...[
                      const Gap(4),
                      Text(
                        identity.rejectionReason!,
                        style: TextStyles.t2.copyWith(
                          fontSize: 14,
                          color: context.colors.textSecondary,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const Gap(8),
              if (canOpen)
                TextButton(
                  onPressed: () => openIdentityForm(context, ref),
                  style: TextButton.styleFrom(
                    minimumSize: const Size(72, 48),
                    foregroundColor: context.colors.accent,
                    textStyle: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  child: Text(identity.isRejected ? 'Send again' : 'Add'),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The driver home banner (spec 0005, AC-4): free rides used, checking, not
/// approved, or the grace end date. Gone once approved, or before the first
/// load. Tapping opens the form, except while the number is being checked.
class IdentityBanner extends ConsumerWidget {
  const IdentityBanner({super.key, this.bottomGap = 0});

  /// Space under the banner while it shows, none while it is hidden.
  final double bottomGap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final identity = ref.watch(
      identityNotifierProvider.select((s) => s.identity),
    );
    final text = identity?.bannerText;

    return AnimatedSwitcher(
      // Honour the phone's reduce motion setting.
      duration: prefersLessMotion(context)
          ? Duration.zero
          : const Duration(milliseconds: 200),
      switchInCurve: Curves.easeOut,
      switchOutCurve: Curves.easeIn,
      child: text == null
          ? const SizedBox.shrink(key: ValueKey('none'))
          : Padding(
              key: ValueKey(text),
              padding: EdgeInsets.only(bottom: bottomGap),
              child: _banner(context, ref, identity!, text),
            ),
    );
  }

  Widget _banner(
    BuildContext context,
    WidgetRef ref,
    DriverIdentity identity,
    String text,
  ) {
    // Red only when the driver must act: rejected, or blocked with nothing
    // sent yet. While it is being checked there is nothing to do.
    final urgent =
        identity.isRejected ||
        (!identity.isPending && identity.left == 0 && !identity.inGrace);
    final color = urgent ? context.colors.errorText : context.colors.attention;
    final canOpen = identity.canSubmit;

    return Semantics(
      button: canOpen,
      liveRegion: true,
      child: Material(
        color: context.colors.surface,
        elevation: 0,
        borderRadius: BorderRadius.circular(Corners.c10),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: canOpen ? () => openIdentityForm(context, ref) : null,
          child: Container(
            constraints: const BoxConstraints(minHeight: 48),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              border: Border(left: BorderSide(color: color, width: 4)),
              boxShadow: [
                BoxShadow(
                  color: context.colors.shadow.withValues(alpha: 0.08),
                  blurRadius: 12,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Row(
              children: [
                Icon(
                  identity.isPending
                      ? Icons.hourglass_top_rounded
                      : Icons.badge_outlined,
                  size: 22,
                  color: color,
                ),
                const Gap(10),
                Expanded(
                  child: Text(
                    text,
                    style: TextStyles.t2.copyWith(
                      fontSize: FontSizes.s16,
                      color: context.colors.textPrimary,
                    ),
                  ),
                ),
                if (canOpen) ...[
                  const Gap(6),
                  Icon(
                    Icons.chevron_right_rounded,
                    color: context.colors.textSecondary,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
