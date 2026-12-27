import 'package:drup/features/call_log/ui/calls_menu_item.dart';
import 'package:drup/features/chat/ui/chats_menu_item.dart';
import 'package:drup/core/widgets/custom_button.dart';
import 'package:drup/di/providers.dart';
import 'package:drup/features/drivers/model/driver.dart';
import 'package:drup/resources/app_assets.dart';
import 'package:drup/resources/app_strings.dart';
import 'package:drup/router/app_routes.dart';
import 'package:drup/theme/app_style.dart';
import 'package:drup/utils/extension.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gap/gap.dart';
import 'package:go_router/go_router.dart';
import '../../provider/driver_notifier.dart';

class DriverAppDrawer extends ConsumerWidget {
  const DriverAppDrawer({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final driverState = ref.watch(driverNotifierProvider);
    final driver = driverState.driver;
    // final userState = ref.watch(userNotifierProvider);
    // final user = userState.user;
    final profilePhoto = driver?.profilePhoto;
    final String fullName = driver?.fullName ?? 'Driver';

    final appStatus = ref.read(driverNotifierProvider).applicationStatus;
    final rawStatus = appStatus?['status'] as String?;
    final status = DriverApplicationStatus.fromString(rawStatus);

    // Check verification from driver object OR from application status
    final bool isVerified =
        status == DriverApplicationStatus.approved ||
        status == DriverApplicationStatus.active;

    return Drawer(
      backgroundColor: context.colors.background,
      child: SafeArea(
        top: false,
        bottom: false,
        child: Column(
          children: [
            // Drawer Header
            Container(
              clipBehavior: Clip.hardEdge,
              padding: const EdgeInsets.all(24.0),
              decoration: BoxDecoration(
                color: context.colors.surface,
                borderRadius: BorderRadius.vertical(
                  bottom: Radius.circular(15.0),
                ),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  //Driver Profile Section
                  Stack(
                    children: [
                      ///////////////
                      Padding(
                        padding: const EdgeInsets.only(top: 70),
                        child: GestureDetector(
                          onTap: isVerified
                              ? () {
                                  Navigator.pop(context);
                                  context.push(AppRoutes.driverAccountRoute);
                                }
                              : null,
                          child: Row(
                            children: [
                              // Profile Image with status indicator
                              Stack(
                                children: [
                                  Container(
                                    width: 56,
                                    height: 56,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: context.colors.accent.withValues(
                                        alpha: 0.1,
                                      ),
                                      image: profilePhoto != null
                                          ? DecorationImage(
                                              image: NetworkImage(profilePhoto),
                                              fit: BoxFit.cover,
                                            )
                                          : null,
                                    ),
                                    child: profilePhoto == null
                                        ? Icon(
                                            Icons.person,
                                            size: 28,
                                            color: context.colors.accent,
                                          )
                                        : null,
                                  ),
                                  // Online/Verification indicator
                                  Positioned(
                                    bottom: 0,
                                    right: 0,
                                    child: Container(
                                      width: 18,
                                      height: 18,
                                      decoration: BoxDecoration(
                                        color: isVerified
                                            ? context.colors.success
                                            : context.colors.warning,
                                        shape: BoxShape.circle,
                                        border: Border.all(
                                          color: context.colors.surface,
                                          width: 2,
                                        ),
                                      ),
                                      child: Icon(
                                        isVerified
                                            ? Icons.verified
                                            : Icons.priority_high,
                                        size: 10,
                                        color: context.colors.onAccent,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const Gap(14),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      fullName.takeFirst,
                                      overflow: TextOverflow.ellipsis,
                                      maxLines: 1,
                                      style: TextStyles.t1.copyWith(
                                        fontSize: 18,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    const Gap(2),
                                    Row(
                                      children: [
                                        Icon(
                                          Icons.star,
                                          size: 16,
                                          color: context.colors.attention,
                                        ),
                                        const Gap(4),
                                        Text(
                                          '0.0',
                                          style: TextStyles.t1.copyWith(
                                            fontSize: 14,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                        const Gap(4),
                                        Text(
                                          '(0 trip)',
                                          style: TextStyles.t2.copyWith(
                                            fontSize: 12,
                                            color: context.colors.textSecondary,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),

                      // Subtle overlay when not verified
                      if (!isVerified)
                        Positioned.fill(
                          child: IgnorePointer(
                            child: Container(
                              color: context.colors.surface.withValues(alpha: 0.5),
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            const Gap(10.0),
            // Menu Items
            Expanded(
              child: Container(
                clipBehavior: Clip.hardEdge,
                decoration: BoxDecoration(
                  color: context.colors.surface,
                  borderRadius: BorderRadius.vertical(
                    top: Radius.circular(15.0),
                  ),
                ),
                child: Column(
                  children: [
                    Expanded(
                      child: Stack(
                        children: [
                          Container(
                            padding: EdgeInsets.only(top: 16.0, left: 24),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                // Pending-verification banner
                                if (!isVerified)
                                  Padding(
                                    padding: const EdgeInsets.only(
                                      right: 24,
                                      bottom: 8,
                                    ),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 14,
                                        vertical: 10,
                                      ),
                                      decoration: BoxDecoration(
                                        color: context.colors.warning.withValues(
                                          alpha: 0.1,
                                        ),
                                        borderRadius: BorderRadius.circular(10),
                                        border: Border.all(
                                          color: context.colors.warning.withValues(
                                            alpha: 0.4,
                                          ),
                                        ),
                                      ),
                                      child: Row(
                                        children: [
                                          Icon(
                                            Icons.info_outline_rounded,
                                            size: 18,
                                            color: context.colors.warning,
                                          ),
                                          const Gap(10),
                                          Expanded(
                                            child: Text(
                                              'Your account is pending verification. '
                                              'Features will unlock once approved.',
                                              style: TextStyles.t2.copyWith(
                                                fontSize: 12,
                                                color: context.colors.textSecondary,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                Expanded(
                                  child: ListView(
                                    padding: EdgeInsets.zero,
                                    children: [
                                      _buildDrawerItem(
                                        context,
                                        icon: AppAssets.scheduleIcon,
                                        title: 'Ride Requests',
                                        enabled: isVerified,
                                        onTap: () {
                                          Navigator.pop(context);
                                          context.push(
                                            AppRoutes.driverRideRequestsRoute,
                                          );
                                        },
                                      ),
                                      _buildDrawerItem(
                                        context,
                                        icon: AppAssets.historyIcon,
                                        title: 'Ride History',
                                        enabled: isVerified,
                                        onTap: () {
                                          Navigator.pop(context);
                                          context.push(
                                            AppRoutes.driverRideHistoryRoute,
                                          );
                                        },
                                      ),
                                      // Earnings, trips, rates and reviews
                                      // (drupapp spec 0013, AC-2).
                                      _buildDrawerItem(
                                        context,
                                        iconData: Icons.bar_chart_rounded,
                                        title: 'My Stats',
                                        onTap: () {
                                          Navigator.pop(context);
                                          context.push(
                                            AppRoutes.driverStatsRoute,
                                          );
                                        },
                                      ),
                                      _buildDrawerItem(
                                        context,
                                        icon: AppAssets.messageIcon,
                                        title: 'Messages',
                                        enabled: isVerified,
                                        onTap: () {
                                          Navigator.pop(context);
                                          context.push(AppRoutes.messagesRoute);
                                        },
                                      ),
                                      // Every in app call, with the missed
                                      // count (drupapp spec 0010, AC-18).
                                      CallsMenuItem(
                                        enabled: isVerified,
                                        contentPadding: EdgeInsets.zero,
                                        titleStyle: TextStyles.h3.copyWith(
                                          color: context.colors.accent,
                                        ),
                                        onTap: () {
                                          Navigator.pop(context);
                                          context.push(AppRoutes.callsRoute);
                                        },
                                      ),
                                      // Chats with riders, with the
                                      // unread count (drupapp spec 0012,
                                      // AC-28).
                                      ChatsMenuItem(
                                        enabled: isVerified,
                                        contentPadding: EdgeInsets.zero,
                                        titleStyle: TextStyles.h3.copyWith(
                                          color: context.colors.accent,
                                        ),
                                        onTap: () {
                                          Navigator.pop(context);
                                          context.push(AppRoutes.chatsRoute);
                                        },
                                      ),
                                      _buildDrawerItem(
                                        context,
                                        icon: AppAssets.supportIcon,
                                        title: 'Support',
                                        enabled: isVerified,
                                        onTap: () {
                                          Navigator.pop(context);
                                          context.push(AppRoutes.supportRoute);
                                        },
                                      ),
                                      _buildDrawerItem(
                                        context,
                                        icon: AppAssets.infoIcon,
                                        title: 'About',
                                        enabled: isVerified,
                                        onTap: () {
                                          Navigator.pop(context);
                                          context.push(AppRoutes.aboutRoute);
                                        },
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                          // Subtle overlay when not verified
                          if (!isVerified)
                            Positioned.fill(
                              child: IgnorePointer(
                                child: Container(
                                  color: context.colors.surface.withValues(alpha: 0.05),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 24.0),
                      child: CustomButton(
                        text: 'Passenger Mode',
                        onPressed: () async {
                          final userRepo = ref.read(userRepositoryProvider);
                          // Offline first, so no rides are offered in
                          // passenger mode.
                          await ref
                              .read(driverNotifierProvider.notifier)
                              .goOfflineBeforeLeaving();
                          userRepo.storeUserMode(AppStrings.passengerMode);
                          if (!context.mounted) return;

                          context.go(AppRoutes.splashRoute);
                        },
                      ),
                    ),
                    Gap(50.0),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDrawerItem(BuildContext context, {
    String? icon,
    IconData? iconData,
    required String title,
    required VoidCallback onTap,
    bool enabled = true,
    Color? color,
  }) {
    final colors = context.colors;
    final effectiveColor = enabled
        ? (color ?? colors.accent)
        : colors.textSecondary.withValues(alpha: 0.8);
    final textColor = effectiveColor;

    return ListTile(
      leading: iconData != null
          ? Icon(iconData, color: effectiveColor, size: 20)
          : ImageIcon(AssetImage(icon!), color: effectiveColor, size: 18),
      contentPadding: EdgeInsets.zero,
      title: Text(
        title,
        style: TextStyles.h3.copyWith(
          fontSize: 16,
          fontWeight: FontWeight.w400,
          color: textColor,
        ),
      ),
      onTap: onTap,
    );
  }
}
