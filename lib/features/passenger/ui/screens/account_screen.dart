import 'package:drup/core/widgets/appearance_sheet.dart';
import 'package:drup/di/notifiers.dart';
import 'package:drup/resources/app_assets.dart';
import 'package:drup/router/app_router.dart';
import 'package:drup/router/app_routes.dart';
import 'package:drup/theme/app_style.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gap/gap.dart';
import 'package:go_router/go_router.dart';
import '../../../../utils/extension.dart';
import '../../../auth/provider/auth_notifier.dart';

class AccountScreen extends ConsumerWidget {
  const AccountScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final userState = ref.watch(userNotifierProvider);
    final user = userState.user;
    final colors = context.colors;

    return Scaffold(
      appBar: AppBar(
        elevation: 0,
        centerTitle: true,
        scrolledUnderElevation: 0.0,
        title: Text('My Account', style: TextStyles.t1),
      ),
      body: SingleChildScrollView(
        child: Column(
          children: [
            // Profile Header
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(20),
              child: Column(
                children: [
                  // Profile Image
                  Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Container(
                        width: 70,
                        height: 70,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: colors.accent.withValues(alpha: 0.1),
                          image: user?.profileImage != null
                              ? DecorationImage(
                                  image: NetworkImage(user!.profileImage!),
                                  fit: BoxFit.cover,
                                )
                              : null,
                        ),
                        child: user?.profileImage == null
                            ? Icon(
                                Icons.person,
                                size: 35,
                                color: colors.textSecondary,
                              )
                            : null,
                      ),
                      Positioned(
                        bottom: -2,
                        right: -2,
                        child: GestureDetector(
                          onTap: () {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text('Change photo coming soon!'),
                              ),
                            );
                          },
                          child: Container(
                            padding: const EdgeInsets.all(6),
                            decoration: BoxDecoration(
                              color: colors.accent,
                              shape: BoxShape.circle,
                            ),
                            child: Icon(
                              Icons.add_a_photo,
                              size: 14,
                              color: colors.onAccent,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const Gap(16),

                  // Name
                  Text(
                    user?.fullName ?? 'Guest User',
                    style: TextStyles.t1.copyWith(
                      fontSize: 24,
                      fontWeight: FontWeight.w600,
                    ),
                  ),

                  const Gap(4),

                  // Rating
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.star, size: 20, color: colors.accent),
                      const Gap(4),
                      Text(
                        '4.5',
                        style: TextStyles.h2.copyWith(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const Gap(4),
                      Text(
                        'Rating',
                        style: TextStyles.t2.copyWith(fontSize: FontSizes.s14),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const Gap(16),

            // Menu Items
            Column(
              children: [
                _buildMenuItem(
                  context,
                  iconImage: AppAssets.personIcon,
                  title: 'Personal Info',
                  onTap: () => context.push(AppRoutes.personalInfoRoute),
                ),
                _buildDivider(context),
                _buildMenuItem(
                  context,
                  iconImage: AppAssets.privacyIcon,
                  title: 'Privacy Policy',
                  onTap: () => context.push(AppRoutes.privacyPolicyRoute),
                ),

                const AppearanceRow(),

                _buildDivider(context),

                _buildMenuItem(
                  context,
                  iconImage: AppAssets.exitIcon,
                  title: 'Logout',
                  onTap: () => _handleLogout(
                    context,
                    ref.read(authNotifierProvider.notifier),
                  ),
                ),

                _buildDivider(context),

                _buildMenuItem(
                  context,
                  iconImage: AppAssets.deleteIcon,
                  title: 'Delete Account',
                  onTap: () => context.push(AppRoutes.deleteAccountRoute),
                ),
              ],
            ),
            const Gap(32),
          ],
        ),
      ),
    );
  }

  Widget _buildMenuItem(
    BuildContext context, {
    required String iconImage,
    required String title,
    required VoidCallback onTap,
    Color? iconColor,
    Color? textColor,
  }) {
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 20),
      leading: ImageIcon(
        AssetImage(iconImage),
        color: iconColor ?? context.colors.accent,
        size: 18,
      ),
      title: Text(
        title,
        style: TextStyles.h3.copyWith(
          fontSize: 16,
          color: textColor ?? context.colors.textPrimary,
        ),
      ),
      onTap: onTap,
    );
  }

  Widget _buildDivider(BuildContext context) {
    return Divider(
      height: 1,
      indent: 20,
      endIndent: 20,
      color: context.colors.divider,
    );
  }

  void _handleLogout(BuildContext context, AuthNotifier authNotifier) async {
    // Show confirmation dialog
    final shouldLogout = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(
          'Logout',
          style: TextStyles.t3.copyWith(
            fontSize: FontSizes.s20,
            fontWeight: FontWeight.w600,
          ),
        ),
        content: Text(
          'Are you sure you want to logout?',
          style: TextStyles.h3.copyWith(
            fontSize: FontSizes.s14,
            color: context.colors.textSecondary,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(
              'Cancel',
              style: TextStyles.t2.copyWith(
                fontSize: FontSizes.s16,
                color: context.colors.accent,
              ),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(
              'Logout',
              style: TextStyles.t2.copyWith(
                fontSize: FontSizes.s16,
                color: context.colors.accent,
              ),
            ),
          ),
        ],
      ),
    );

    // Check if user confirmed logout
    if (shouldLogout == true) {
      // Perform logout using the captured notifier
      authNotifier.logout();

      // Use root navigator context for navigation
      final navigatorContext = rootNavigator.currentContext;
      if (navigatorContext != null && navigatorContext.mounted) {
        // Navigate to login screen
        Navigator.popUntil(navigatorContext, (route) => route.isFirst);
      }
    }
  }
}
