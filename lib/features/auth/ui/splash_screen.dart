import 'package:drup/core/animation/drup_animation.dart';
import 'package:drup/core/notifications/push_notifications.dart';
import 'package:drup/data/api/api_service.dart';
import 'package:drup/di/notifiers.dart';
import 'package:drup/di/providers.dart';
import 'package:drup/features/drivers/model/driver.dart';
import 'package:drup/features/drivers/provider/driver_notifier.dart';
import 'package:drup/resources/app_assets.dart';
import 'package:drup/resources/app_strings.dart';
import 'package:drup/router/app_router.dart';
import 'package:drup/router/app_routes.dart';
import 'package:drup/theme/app_style.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../provider/auth_notifier.dart';
import 'package:drup/theme/fixed_colors.dart';

class SplashScreen extends ConsumerStatefulWidget {
  const SplashScreen({super.key});

  @override
  ConsumerState<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends ConsumerState<SplashScreen> {
  @override
  void initState() {
    super.initState();
    _initialize();
  }

  Future<void> _initialize() async {
    // Taken now: the splash is gone by the time it finishes.
    final container = ProviderScope.containerOf(context, listen: false);
    try {
      await _route();
    } finally {
      _openWaitingPush(container);
    }
  }

  /// A push tapped while the app was closed waits until the person is on their
  /// home screen, then opens on top of it (only when signed in).
  void _openWaitingPush(ProviderContainer container) {
    final router = container.read(routerProvider);
    final signedIn = container.read(isLoggedInProvider);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      PendingPush.settle(signedIn: signedIn, open: (r) => router.push(r));
    });
  }

  Future<void> _route() async {
    await Future.delayed(const Duration(seconds: 1));
    final currentUser = ref.read(currentUserProvider);
    final isLoggedIn = ref.read(isLoggedInProvider);

    // Not logged in → login screen
    if (!isLoggedIn || currentUser == null) {
      if (mounted) context.go(AppRoutes.loginRoute);
      return;
    }

    if (!mounted) return;
    // Already signed in: ask for notification permission without holding up launch.
    ApiService.requestNotificationPermission();
    final driverNotifier = ref.read(driverNotifierProvider.notifier);
    // Fetch driver application status
    await driverNotifier.fetchApplicationStatus();
    final userRepo = ref.read(userRepositoryProvider);
    final userMode = await userRepo.getUserMode();

    final appStatus = ref.read(driverNotifierProvider).applicationStatus;
    final rawStatus = appStatus?['status'] as String?;
    final status = DriverApplicationStatus.fromString(rawStatus);

    // Route based on stored user mode
    if (userMode == AppStrings.driverMode) {
      await _handleDriverNavigation(status);
    } else {
      await _handlePassengerNavigation(status);
    }
  }

  /// Passenger flow: switch role to 'user' and navigate home.
  Future<void> _handlePassengerNavigation(
    DriverApplicationStatus? status,
  ) async {
    final driverNotifier = ref.read(driverNotifierProvider.notifier);

    // Has an application — switch to driver mode
    final switched = await driverNotifier.switchRole(AppStrings.passengerRole);
    if (!mounted) return;

    if (switched) {
      // Load user profile
      await ref.read(userNotifierProvider.notifier).loadUserProfile();
      if (!mounted) return;

      // Check for incomplete profile, from the profile just loaded (the role
      // switch answer is a short summary of the person).
      final updatedUser =
          ref.read(userNotifierProvider).user ?? ref.read(currentUserProvider);
      if (updatedUser?.isEmailVerified == false ||
          updatedUser?.isPhoneVerified == false) {
        context.go(AppRoutes.completeProfileRoute);
        return;
      }
      if (mounted) context.go(AppRoutes.homeRoute);
      //////////////////
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            ref.read(driverNotifierProvider).errorMessage ??
                DriverNotifier.switchRoleRetryMessage,
          ),
        ),
      );
      // Only sign out when the server says the account is blocked or the
      // session is no longer valid. A dropped connection used to sign people out.
      final refusedStatus = driverNotifier.lastSwitchRoleStatus;
      if (refusedStatus == 401 || refusedStatus == 403) {
        await ref.read(authNotifierProvider.notifier).logout();
        if (mounted) context.go(AppRoutes.loginRoute);
      } else {
        context.go(AppRoutes.homeRoute);
      }
    }

    // final driverNotifier = ref.read(driverNotifierProvider.notifier);
    // if (status != null) {
    //   await driverNotifier.switchRole(AppStrings.passengerRole);
    // }
  }

  Future<void> _handleDriverNavigation(DriverApplicationStatus? status) async {
    final driverNotifier = ref.read(driverNotifierProvider.notifier);
    final userRepo = ref.read(userRepositoryProvider);

    if (!mounted) return;

    if (status == null) {
      final hasSeenOnboarding = await userRepo.getDriverOnboardingShown();
      if (!mounted) return;
      context.go(
        hasSeenOnboarding
            ? AppRoutes.verifyDriverRoute
            : AppRoutes.driverOnboardRoute,
      );
      return;
    }

    // Has an application — switch to driver mode
    final switched = await driverNotifier.switchRole(AppStrings.driverRole);
    if (!mounted) return;

    if (switched) {
      // Load driver profile early so drawer/UI has the name for all paths
      await driverNotifier.loadDriverProfile();
      if (!mounted) return;
      // If the driver is approved/active and hasn't seen the congrats screen,
      // route them to verify screen which shows the approval view.
      if (status == DriverApplicationStatus.approved ||
          status == DriverApplicationStatus.active) {
        final hasSeenApproval = await userRepo.getDriverApprovalSeen();
        if (!hasSeenApproval) {
          if (mounted) context.go(AppRoutes.verifyDriverRoute);
          return;
        }
        if (!mounted) return;
        context.go(AppRoutes.driverHomeRoute);
        return;
      }
      return context.go(AppRoutes.verifyDriverRoute);
      ////////////////
    } else {
      // Switch failed — say why, then fall back to passenger
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            ref.read(driverNotifierProvider).errorMessage ??
                DriverNotifier.switchRoleRetryMessage,
          ),
        ),
      );
      context.go(AppRoutes.homeRoute);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: FixedColors.splashNavy,
      body: AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.light,
        child: FutureBuilder(
          future: ref.watch(userRepositoryProvider).getUserMode(),
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return Container(
                decoration: const BoxDecoration(color: FixedColors.splashNavy),
              );
            } else {
              final userMode = snapshot.data;
              if (userMode == AppStrings.driverMode) {
                // Show driver splash
                return _buildDriverSplash();
              } else {
                // Show passenger splash
                return Container(
                  decoration: const BoxDecoration(
                    color: FixedColors.splashNavy,
                    // gradient: LinearGradient(
                    //   begin: Alignment.bottomCenter,
                    //   end: Alignment.topCenter,
                    //   colors: [Color(0xff253B80), Color(0xff5490D0)],
                    // ),
                  ),
                  child: Center(
                    child: Stack(
                      alignment: Alignment.center,
                      children: [DrupLogoAnimation()],
                    ),
                  ),
                );
              }
            }
          },
        ),
      ),
    );
  }

  Widget _buildDriverSplash() {
    return Container(
      decoration: const BoxDecoration(
        color: FixedColors.driverNavy,
        // gradient: LinearGradient(
        //   begin: Alignment.bottomCenter,
        //   end: Alignment.topCenter,
        //   colors: [
        //     Color(0xff253B80),
        //     Color(0xff253B80),
        //     Color(0xff5490D0),
        //     Color(0xff5C9EDC),
        //   ],
        // ),
      ),
      child: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                ImageIcon(
                  AssetImage(AppAssets.drupLogoIcon),
                  size: 70,
                  color: FixedColors.white,
                ),
                // Animated Drup text logo sliding out from the logo icon
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Image.asset(
                      AppAssets.drupTextIcon,
                      height: 50,
                      width: 120,
                      fit: BoxFit.fill,
                      color: FixedColors.white,
                    ),
                    Text(
                      'Driver',
                      style: TextStyles.appTitle1.copyWith(
                        color: FixedColors.white,
                        fontSize: 24,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
        
        
        //  Container(
        //   decoration: const BoxDecoration(color: FixedColors.splashNavy),
        //   child: Center(
        //     child: Stack(
        //       alignment: Alignment.center,
        //       children: [DrupLogoAnimation()],
        //     ),
        //   ),
        // ),
    //   ),
    // );
  // }
// }
