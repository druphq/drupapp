import 'package:drup/core/animation/page_route_animation.dart';
import 'package:drup/features/passenger/ui/screens/register_delivery_screen.dart';
import 'package:drup/features/passenger/ui/screens/pick_delivery_location_screen.dart';
import 'package:drup/router/app_router.dart';
import 'package:drup/features/drivers/ui/screens/driver_main_screen.dart';
import 'package:drup/features/drivers/ui/screens/driver_home_screen.dart';
import 'package:drup/features/drivers/ui/screens/verify_driver_screen.dart';
import 'package:drup/features/drivers/ui/screens/apply_driver_screen.dart';
import 'package:drup/features/drivers/ui/screens/driver_account_screen.dart';
import 'package:drup/features/drivers/ui/screens/vehicle_info_screen.dart';
import 'package:drup/features/drivers/ui/screens/documents_screen.dart';
import 'package:drup/features/drivers/ui/screens/identity_form_screen.dart';
import 'package:drup/features/drivers/ui/screens/bank_detail_screen.dart';
import 'package:drup/features/drivers/ui/screens/driver_ride_history_screen.dart';
import 'package:drup/features/driver_stats/ui/driver_stats_screen.dart';
import 'package:drup/features/drivers/ui/screens/driver_ride_detail_screen.dart';
import 'package:drup/features/drivers/ui/screens/ride_request_screen.dart'
    as driver_requests;
import 'package:drup/features/drivers/ui/screens/ride_request_detail_screen.dart';
import 'package:drup/features/passenger/ui/screens/home_screen.dart';
import 'package:drup/features/passenger/ui/screens/pick_ride_location_screen.dart';
import 'package:drup/features/auth/ui/login_screen.dart';
import 'package:drup/features/auth/ui/otp_screen.dart';
import 'package:drup/features/auth/ui/email_verification_screen.dart';
import 'package:drup/features/auth/ui/complete_profile_screen.dart';
import 'package:drup/features/passenger/ui/screens/ride_request_screen.dart';
import 'package:drup/features/passenger/ui/screens/ride_status_screen.dart';
import 'package:drup/features/calls/ui/call_screen.dart';
import 'package:drup/features/calls/ui/group_call_screen.dart';
import 'package:drup/features/call_log/ui/call_log_screen.dart';
import 'package:drup/features/chat/ui/chat_screen.dart';
import 'package:drup/features/chat/ui/chats_screen.dart';
import 'package:drup/features/auth/ui/splash_screen.dart';
import 'package:drup/features/passenger/ui/screens/user_tracking_screen.dart';
import 'package:drup/features/passenger/ui/screens/main_screen.dart';
import 'package:drup/features/passenger/ui/screens/nigeria_airports_screen.dart';
import 'package:drup/features/passenger/ui/screens/ride_history_screen.dart';
import 'package:drup/features/passenger/ui/screens/messages_screen.dart';
import 'package:drup/features/passenger/ui/screens/support_screen.dart';
import 'package:drup/features/passenger/ui/screens/about_screen.dart';
import 'package:drup/features/passenger/ui/screens/account_screen.dart';
import 'package:drup/features/passenger/ui/screens/personal_info_screen.dart';
import 'package:drup/features/passenger/ui/screens/reviews_screen.dart';
import 'package:drup/features/passenger/ui/screens/privacy_policy_screen.dart';
import 'package:drup/features/passenger/ui/screens/delete_account_screen.dart';
import 'package:drup/features/passenger/ui/screens/ride_details_screen.dart';
import 'package:drup/features/passenger/ui/screens/delivery_details_screen.dart';
import 'package:drup/features/passenger/ui/screens/payment_webview_screen.dart';
import 'package:drup/features/passenger/ui/screens/payments_screen.dart';
import 'package:drup/features/passenger/model/ride_api_models.dart';
import 'package:go_router/go_router.dart';
import 'package:drup/features/auth/model/auth.dart';
import 'package:drup/features/passenger/ui/screens/payment_detail_screen.dart';
import 'package:drup/features/passenger/ui/screens/payment_receipt_screen.dart';

class AppRoutes {
  // Routes
  static const String splashRoute = '/';
  static const String loginRoute = '/login';
  static const String otpRoute = '/otp';
  static const String pickRideLocationRoute = '/pick-locations';
  static const String pickDeliveryLocationRoute = '/pick-delivery-locations';
  static const String emailVerificationRoute = '/email-verification';
  static const String completeProfileRoute = '/complete-profile';
  static const String homeRoute = '/home';
  static const String rideRequestRoute = '/ride-request';
  static const String driverHomeRoute = '/driver-home';
  static const String verifyDriverRoute = '/verify-driver';
  static const String applyDriverRoute = '/apply-driver';
  static const String driverAccountRoute = '/driver-account';
  static const String userTrackingRoute = '/user-tracking';
  static const String rideStatusRoute = '/ride-status';
  static const String callRoute = '/call';
  static const String groupCallRoute = '/group-call';
  static const String callsRoute = '/calls';

  /// The Chats screen (drupapp spec 0012, AC-28).
  static const String chatsRoute = '/chats';

  /// One chat, as `/chat?chatId=<id>` (drupapp spec 0012).
  static const String chatRoute = '/chat';
  static const String nigeriaAirportsRoute = '/nigeria-airports';
  static const String rideHistoryRoute = '/ride-history';
  static const String registerDeliveryRoute = '/delivery-recipient';
  static const String messagesRoute = '/messages';
  static const String supportRoute = '/support';
  static const String aboutRoute = '/about';
  static const String accountRoute = '/account';
  static const String personalInfoRoute = '/personal-info';
  static const String reviewsRoute = '/reviews';
  static const String privacyPolicyRoute = '/privacy-policy';
  static const String deleteAccountRoute = '/delete-account';
  static const String paymentsRoute = '/payments';
  static const String rideDetailsRoute = '/ride-details';
  static const String deliveryDetailsRoute = '/delivery-details';
  static const String paymentDetailRoute = '/payment-detail';
  static const String paymentWebViewRoute = '/payment-webview';
  static const String vehicleInfoRoute = '/vehicle-info';
  static const String documentsRoute = '/documents';
  // Starts with /driver, so the profile redirect lets it through (spec 0005).
  static const String driverIdentityRoute = '/driver-identity';
  static const String bankDetailRoute = '/bank-detail';
  static const String paymentReceiptRoute = '/payment-receipt';
  static const String driverRideHistoryRoute = '/driver-ride-history';
  static const String driverStatsRoute = '/driver-stats';
  static const String driverRideDetailRoute = '/driver-ride-detail';
  static const String driverRideRequestsRoute = '/driver-ride-requests';
  static const String rideRequestDetailRoute = '/ride-request-detail';
}

class AppScreens {
  static final splashRoute = GoRoute(
    parentNavigatorKey: rootNavigator,
    path: AppRoutes.splashRoute,
    pageBuilder: (context, state) =>
        fadeTransitionPage(key: state.pageKey, child: const SplashScreen()),
  );

  static final loginRoute = GoRoute(
    parentNavigatorKey: rootNavigator,
    path: AppRoutes.loginRoute,
    pageBuilder: (context, state) => slideRightTransitionPage(
      key: state.pageKey,
      child: const LoginScreen(),
    ),
  );

  static final otpRoute = GoRoute(
    parentNavigatorKey: rootNavigator,
    path: AppRoutes.otpRoute,
    pageBuilder: (context, state) {
      final extra = state.extra as Map<String, dynamic>?;
      final phoneNumber = extra?['phoneNumber'] as String? ?? '';
      final isGoogleSignIn = extra?['isGoogleSignIn'] as bool? ?? false;
      final googleDataMap = extra?['googleData'] as Map<String, dynamic>?;

      GoogleData? googleData;
      if (googleDataMap != null) {
        googleData = GoogleData(
          googleId: googleDataMap['googleId'] as String? ?? '',
          email: googleDataMap['email'] as String? ?? '',
          firstName: googleDataMap['firstName'] as String?,
          lastName: googleDataMap['lastName'] as String?,
          profileImage: googleDataMap['profileImage'] as String?,
          idToken: googleDataMap['idToken'] as String?,
        );
      }

      return slideRightTransitionPage(
        key: state.pageKey,
        child: OTPScreen(
          phoneNumber: phoneNumber,
          googleData: googleData,
          isGoogleSignIn: isGoogleSignIn,
        ),
      );
    },
  );

  static final emailVerificationRoute = GoRoute(
    parentNavigatorKey: rootNavigator,
    path: AppRoutes.emailVerificationRoute,
    pageBuilder: (context, state) {
      final extra = state.extra as Map<String, dynamic>?;
      final email = extra?['email'] as String? ?? '';

      return slideRightTransitionPage(
        key: state.pageKey,
        child: EmailVerificationScreen(email: email),
      );
    },
  );

  static final completeProfileRoute = GoRoute(
    parentNavigatorKey: rootNavigator,
    path: AppRoutes.completeProfileRoute,
    pageBuilder: (context, state) => slideRightTransitionPage(
      key: state.pageKey,
      child: const CompleteProfileScreen(),
    ),
  );

  //! User routes
  static final mainRoute = ShellRoute(
    navigatorKey: mainShellNavigator,
    pageBuilder: (context, state, child) {
      return slideRightTransitionPage(
        key: state.pageKey,
        child: MainScreen(child: child),
      );
    },
    routes: [homeRoute],
  );

  // user home route
  static final homeRoute = GoRoute(
    path: AppRoutes.homeRoute,
    builder: (context, state) => const HomeScreen(),
  );

  //! Driver routes
  static final driverMainRoute = ShellRoute(
    navigatorKey: driverShellNavigator,
    pageBuilder: (context, state, child) {
      return slideRightTransitionPage(
        key: state.pageKey,
        child: DriverMainScreen(child: child),
      );
    },
    routes: [driverHomeScreen],
  );

  // driver map route
  static final driverHomeScreen = GoRoute(
    path: AppRoutes.driverHomeRoute,
    builder: (context, state) => const DriverHomeScreen(),
  );

  // other user's routes
  static final rideRequestRoute = GoRoute(
    parentNavigatorKey: rootNavigator,
    path: AppRoutes.rideRequestRoute,
    pageBuilder: (context, state) => slideRightTransitionPage(
      key: state.pageKey,
      child: const RideRequestScreen(),
    ),
  );

  // other driver's routes
  static final userTrackingRoute = GoRoute(
    parentNavigatorKey: rootNavigator,
    path: AppRoutes.userTrackingRoute,
    pageBuilder: (context, state) => slideRightTransitionPage(
      key: state.pageKey,
      child: const UserTrackingScreen(),
    ),
  );

  /// The in app call screen (spec 0009), over everything else.
  static final callRoute = GoRoute(
    parentNavigatorKey: rootNavigator,
    path: AppRoutes.callRoute,
    pageBuilder: (context, state) =>
        fadeTransitionPage(key: state.pageKey, child: const CallScreen()),
  );

  /// The group call screen (drupapp spec 0010), over everything else.
  static final groupCallRoute = GoRoute(
    parentNavigatorKey: rootNavigator,
    path: AppRoutes.groupCallRoute,
    pageBuilder: (context, state) =>
        fadeTransitionPage(key: state.pageKey, child: const GroupCallScreen()),
  );

  /// The call log (drupapp spec 0010, AC-18).
  static final callsRoute = GoRoute(
    parentNavigatorKey: rootNavigator,
    path: AppRoutes.callsRoute,
    pageBuilder: (context, state) => slideRightTransitionPage(
      key: state.pageKey,
      child: const CallLogScreen(),
    ),
  );

  /// The Chats screen (drupapp spec 0012, AC-28).
  static final chatsRoute = GoRoute(
    parentNavigatorKey: rootNavigator,
    path: AppRoutes.chatsRoute,
    pageBuilder: (context, state) => slideRightTransitionPage(
      key: state.pageKey,
      child: const ChatsScreen(),
    ),
  );

  /// One chat (drupapp spec 0012).
  static final chatRoute = GoRoute(
    parentNavigatorKey: rootNavigator,
    path: AppRoutes.chatRoute,
    pageBuilder: (context, state) => slideRightTransitionPage(
      key: state.pageKey,
      child: ChatScreen(chatId: state.uri.queryParameters['chatId'] ?? ''),
    ),
  );

  static final riderStatusRoute = GoRoute(
    parentNavigatorKey: rootNavigator,
    path: AppRoutes.rideStatusRoute,
    pageBuilder: (context, state) => slideRightTransitionPage(
      key: state.pageKey,
      child: RideStatusScreen(rideId: state.uri.queryParameters['rideId']),
    ),
  );

  static final pickRideLocationRoute = GoRoute(
    parentNavigatorKey: rootNavigator,
    path: AppRoutes.pickRideLocationRoute,
    pageBuilder: (context, state) => slideUpTransitionPage(
      key: state.pageKey,
      child: const PickRideLocationScreen(),
    ),
  );

  static final pickDeliveryLocationRoute = GoRoute(
    parentNavigatorKey: rootNavigator,
    path: AppRoutes.pickDeliveryLocationRoute,
    pageBuilder: (context, state) => slideUpTransitionPage(
      key: state.pageKey,
      // `extra: true` opens it on the stops already chosen, to edit them.
      child: PickDeliveryLocationScreen(editing: state.extra == true),
    ),
  );

  static final registerDeliveryRoute = GoRoute(
    parentNavigatorKey: rootNavigator,
    path: AppRoutes.registerDeliveryRoute,
    pageBuilder: (context, state) {
      return slideUpTransitionPage(
        key: state.pageKey,
        child: const RegisterDeliveryScreen(),
      );
    },
  );

  static final nigeriaAirportsRoute = GoRoute(
    parentNavigatorKey: rootNavigator,
    path: AppRoutes.nigeriaAirportsRoute,
    pageBuilder: (context, state) {
      final isPickupLocation = state.uri.queryParameters['isPickup'] == 'true';
      return slideRightTransitionPage(
        key: state.pageKey,
        child: NigeriaAirportsScreen(isPickupLocation: isPickupLocation),
      );
    },
  );

  static final rideHistoryRoute = GoRoute(
    parentNavigatorKey: rootNavigator,
    path: AppRoutes.rideHistoryRoute,
    pageBuilder: (context, state) => slideRightTransitionPage(
      key: state.pageKey,
      child: const RideHistoryScreen(),
    ),
  );

  static final messagesRoute = GoRoute(
    parentNavigatorKey: rootNavigator,
    path: AppRoutes.messagesRoute,
    pageBuilder: (context, state) => slideRightTransitionPage(
      key: state.pageKey,
      child: const MessagesScreen(),
    ),
  );

  static final supportRoute = GoRoute(
    parentNavigatorKey: rootNavigator,
    path: AppRoutes.supportRoute,
    pageBuilder: (context, state) => slideRightTransitionPage(
      key: state.pageKey,
      child: const SupportScreen(),
    ),
  );

  static final aboutRoute = GoRoute(
    parentNavigatorKey: rootNavigator,
    path: AppRoutes.aboutRoute,
    pageBuilder: (context, state) => slideRightTransitionPage(
      key: state.pageKey,
      child: const AboutScreen(),
    ),
  );

  static final accountRoute = GoRoute(
    parentNavigatorKey: rootNavigator,
    path: AppRoutes.accountRoute,
    pageBuilder: (context, state) => slideRightTransitionPage(
      key: state.pageKey,
      child: const AccountScreen(),
    ),
  );

  static final personalInfoRoute = GoRoute(
    parentNavigatorKey: rootNavigator,
    path: AppRoutes.personalInfoRoute,
    pageBuilder: (context, state) => slideRightTransitionPage(
      key: state.pageKey,
      child: const PersonalInfoScreen(),
    ),
  );

  static final reviewsRoute = GoRoute(
    parentNavigatorKey: rootNavigator,
    path: AppRoutes.reviewsRoute,
    pageBuilder: (context, state) => slideRightTransitionPage(
      key: state.pageKey,
      child: const ReviewsScreen(),
    ),
  );

  static final privacyPolicyRoute = GoRoute(
    parentNavigatorKey: rootNavigator,
    path: AppRoutes.privacyPolicyRoute,
    pageBuilder: (context, state) => slideRightTransitionPage(
      key: state.pageKey,
      child: const PrivacyPolicyScreen(),
    ),
  );

  static final deleteAccountRoute = GoRoute(
    parentNavigatorKey: rootNavigator,
    path: AppRoutes.deleteAccountRoute,
    pageBuilder: (context, state) => slideRightTransitionPage(
      key: state.pageKey,
      child: const DeleteAccountScreen(),
    ),
  );

  static final verifyDriverRoute = GoRoute(
    parentNavigatorKey: rootNavigator,
    path: AppRoutes.verifyDriverRoute,
    pageBuilder: (context, state) => slideRightTransitionPage(
      key: state.pageKey,
      child: const VerifyDriverScreen(),
    ),
  );

  static final applyDriverRoute = GoRoute(
    parentNavigatorKey: rootNavigator,
    path: AppRoutes.applyDriverRoute,
    pageBuilder: (context, state) => slideRightTransitionPage(
      key: state.pageKey,
      child: ApplyDriverScreen(
        initialStep: ApplyStep.fromName(state.uri.queryParameters['step']),
      ),
    ),
  );

  static final driverAccountRoute = GoRoute(
    parentNavigatorKey: rootNavigator,
    path: AppRoutes.driverAccountRoute,
    pageBuilder: (context, state) => slideRightTransitionPage(
      key: state.pageKey,
      child: const DriverAccountScreen(),
    ),
  );

  static final paymentsRoute = GoRoute(
    parentNavigatorKey: rootNavigator,
    path: AppRoutes.paymentsRoute,
    pageBuilder: (context, state) => slideRightTransitionPage(
      key: state.pageKey,
      child: const PaymentsScreen(),
    ),
  );

  static final rideDetailsRoute = GoRoute(
    parentNavigatorKey: rootNavigator,
    path: AppRoutes.rideDetailsRoute,
    pageBuilder: (context, state) {
      // A BookedRide, or {'ride': BookedRide, 'justPaid': true} from payment.
      final extra = state.extra;
      final ride = extra is Map
          ? extra['ride'] as BookedRide
          : extra as BookedRide;
      final justPaid = extra is Map && extra['justPaid'] == true;
      return slideRightTransitionPage(
        key: state.pageKey,
        child: RideDetailsScreen(ride: ride, justPaid: justPaid),
      );
    },
  );

  static final deliveryDetailsRoute = GoRoute(
    parentNavigatorKey: rootNavigator,
    path: AppRoutes.deliveryDetailsRoute,
    pageBuilder: (context, state) {
      // From the app's own screens the id comes as `extra`; from a missed call
      // notification, as `?rideId=` (spec 0009, AC-29).
      final deliveryId =
          state.extra as String? ?? state.uri.queryParameters['rideId'] ?? '';
      return slideRightTransitionPage(
        key: state.pageKey,
        child: DeliveryDetailsScreen(deliveryId: deliveryId),
      );
    },
  );

  static final paymentDetailRoute = GoRoute(
    parentNavigatorKey: rootNavigator,
    path: AppRoutes.paymentDetailRoute,
    pageBuilder: (context, state) {
      final paymentInfo = state.extra as PaymentHistoryItem;
      return slideRightTransitionPage(
        key: state.pageKey,
        child: PaymentDetailScreen(paymentInfo: paymentInfo),
      );
    },
  );

  static final paymentReceiptRoute = GoRoute(
    parentNavigatorKey: rootNavigator,
    path: AppRoutes.paymentReceiptRoute,
    pageBuilder: (context, state) {
      final payment = state.extra as PaymentHistoryItem;
      return slideRightTransitionPage(
        key: state.pageKey,
        child: PaymentReceiptScreen(payment: payment),
      );
    },
  );

  static final paymentWebViewRoute = GoRoute(
    parentNavigatorKey: rootNavigator,
    path: AppRoutes.paymentWebViewRoute,
    pageBuilder: (context, state) {
      final extra = state.extra as Map<String, dynamic>;
      final authorizationUrl = extra['authorizationUrl'] as String;
      final onPaymentComplete = extra['onPaymentComplete'] as void Function();
      return slideRightTransitionPage(
        key: state.pageKey,
        child: PaymentWebViewScreen(
          authorizationUrl: authorizationUrl,
          onPaymentComplete: onPaymentComplete,
        ),
      );
    },
  );

  static final vehicleInfoRoute = GoRoute(
    parentNavigatorKey: rootNavigator,
    path: AppRoutes.vehicleInfoRoute,
    pageBuilder: (context, state) => slideRightTransitionPage(
      key: state.pageKey,
      child: const VehicleInfoScreen(),
    ),
  );

  static final documentsRoute = GoRoute(
    parentNavigatorKey: rootNavigator,
    path: AppRoutes.documentsRoute,
    pageBuilder: (context, state) => slideRightTransitionPage(
      key: state.pageKey,
      child: const DocumentsScreen(),
    ),
  );

  static final driverIdentityRoute = GoRoute(
    parentNavigatorKey: rootNavigator,
    path: AppRoutes.driverIdentityRoute,
    pageBuilder: (context, state) => slideRightTransitionPage(
      key: state.pageKey,
      child: const IdentityFormScreen(),
    ),
  );

  static final bankDetailRoute = GoRoute(
    parentNavigatorKey: rootNavigator,
    path: AppRoutes.bankDetailRoute,
    pageBuilder: (context, state) => slideRightTransitionPage(
      key: state.pageKey,
      child: const BankDetailScreen(),
    ),
  );

  static final driverRideHistoryRoute = GoRoute(
    parentNavigatorKey: rootNavigator,
    path: AppRoutes.driverRideHistoryRoute,
    pageBuilder: (context, state) => slideRightTransitionPage(
      key: state.pageKey,
      child: const DriverRideHistoryScreen(),
    ),
  );

  static final driverStatsRoute = GoRoute(
    parentNavigatorKey: rootNavigator,
    path: AppRoutes.driverStatsRoute,
    pageBuilder: (context, state) => slideRightTransitionPage(
      key: state.pageKey,
      child: const DriverStatsScreen(),
    ),
  );

  static final driverRideDetailRoute = GoRoute(
    parentNavigatorKey: rootNavigator,
    path: AppRoutes.driverRideDetailRoute,
    pageBuilder: (context, state) {
      final ride = state.extra as Map<String, dynamic>;
      return slideRightTransitionPage(
        key: state.pageKey,
        child: DriverRideDetailScreen(ride: ride),
      );
    },
  );

  static final driverRideRequestsRoute = GoRoute(
    parentNavigatorKey: rootNavigator,
    path: AppRoutes.driverRideRequestsRoute,
    pageBuilder: (context, state) => slideRightTransitionPage(
      key: state.pageKey,
      child: const driver_requests.DriverRideRequestScreen(),
    ),
  );

  static final rideRequestDetailRoute = GoRoute(
    parentNavigatorKey: rootNavigator,
    path: AppRoutes.rideRequestDetailRoute,
    pageBuilder: (context, state) {
      final ride = state.extra as Map<String, dynamic>;
      return slideRightTransitionPage(
        key: state.pageKey,
        child: RideRequestDetailScreen(ride: ride),
      );
    },
  );
}
