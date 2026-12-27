/// API Routes for DRUP Application
class ApiRoutes {
  ApiRoutes._();

  // ============== AUTH ROUTES ==============
  static const String signIn = '/auth/user/sign-in';
  static const String verifyOtp = '/auth/user/verify-otp';
  static const String googleSignIn = '/auth/user/google';
  static const String googleComplete = '/auth/user/google/complete';
  static const String refreshToken = '/auth/user/refresh-token';
  static const String logout = '/auth/user/logout';

  // ============== ADS (spec 0010) ==============
  static const String ads = '/ads';
  static const String adEvents = '/ads/events';

  // ============== USER ROUTES ==============
  static const String userProfile = '/users/profile';
  static const String updateProfile = '/users/profile';
  static const String uploadProfilePhoto = '/users/profile/photo';
  static const String deviceToken = '/users/device-token';
  static const String deleteAccount = '/users/account';

  // ============== SAVED PLACES ==============
  static const String savedPlaces = '/users/places';
  static String savedPlace(String id) => '/users/places/$id';

  // ============== EMERGENCY CONTACTS ==============
  static const String emergencyContacts = '/users/emergency-contacts';
  static String emergencyContact(String id) => '/users/emergency-contacts/$id';

  // ============== NOTIFICATIONS ==============
  static const String notificationSettings = '/users/notifications';

  // ============== EMAIL VERIFICATION ==============
  static const String resendEmailVerification =
      '/users/email/resend-verification';
  static const String verifyEmail = '/users/email/verify';

  // ============== RIDE HISTORY ==============
  static const String userRides = '/users/rides';

  // ============== WALLET ==============
  static const String wallet = '/user/wallet';
  static const String addFunds = '/user/wallet/add-funds';

  // ============== RIDES ==============
  static const String requestRide = '/rides/request';
  static String ride(String id) => '/rides/$id';
  static const String rideHistory = '/rides/history';
  static String cancelRide(String id) => '/rides/$id/cancel';
  static String rateRide(String id) => '/rides/$id/rate';
  static const String fareEstimate = '/rides/estimate';
  static const String availableSlots = '/rides/available-slots';
  static const String bookRide = '/rides';
  static const String activeRide = '/rides/active';

  // ============== PAYMENTS ==============
  static const String initRidePayment = '/payments/ride';
  static const String payWithSavedCard = '/payments/ride/saved-card';
  static String verifyPayment(String reference) =>
      '/payments/verify/$reference';
  static const String savedCards = '/payments/cards';
  static String deleteCard(String cardId) => '/payments/cards/$cardId';
  static String setDefaultCard(String cardId) =>
      '/payments/cards/$cardId/default';
  static const String walletBalance = '/payments/wallet';
  static const String walletTopUp = '/payments/wallet/topup';
  static const String walletTransactions = '/payments/wallet/transactions';
  static const String paymentHistory = '/payments/history';

  // ============== DELIVERIES ==============
  static const String deliveryEstimate = '/deliveries/estimate';
  static const String bookDelivery = '/deliveries';
  static String pickupPackage(String rideId) =>
      '/deliveries/$rideId/pickup-package';
  static String deliverPackage(String rideId) => '/deliveries/$rideId/deliver';

  /// A per stop action on a multi stop delivery: arrive, collect or deliver
  /// (spec 0007).
  static String deliveryStopAction(
    String rideId,
    String stopId,
    String action,
  ) => '/deliveries/$rideId/stops/$stopId/$action';

  // ============== CHAT (drupapp spec 0012) ==============
  /// Open (or create) the one to one chat on a ride: the rider's own ride,
  /// or the passenger's ride for a driver.
  static String rideChat(String rideId) => '/rides/$rideId/chat';

  /// Open (or create) the group chat of a rider's shared trip, from their
  /// own ride (drupapp spec 0012, AC-3).
  static String rideGroupChat(String rideId) => '/rides/$rideId/group-chat';

  /// The Chats list, or every chat on some rides with `rideIds` (AC-28, AC-29).
  static const String chats = '/chats';
  static const String chatsUnread = '/chats/unread';
  static String chat(String chatId) => '/chats/$chatId';
  static String chatMessages(String chatId) => '/chats/$chatId/messages';
  static String chatDelivered(String chatId) => '/chats/$chatId/delivered';
  static String chatRead(String chatId) => '/chats/$chatId/read';
  static String chatMute(String chatId) => '/chats/$chatId/mute';
  static String chatReaction(String chatId, String messageId) =>
      '/chats/$chatId/messages/$messageId/reaction';
  static String chatReport(String chatId, String messageId) =>
      '/chats/$chatId/messages/$messageId/report';
  static String chatMedia(String chatId) => '/chats/$chatId/media';
  static String chatMessageMedia(String chatId, String messageId) =>
      '/chats/$chatId/messages/$messageId/media';

  // ============== APP CONFIG ==============
  /// Server switches the app reads (spec 0007, AC-1).
  static const String appConfig = '/config/app';

  // ============== DRIVER APPLICATION (USER ROUTES) ==============
  static const String applyDriver = '/users/apply-driver';
  static const String driverStatus = '/users/driver-status';
  static const String switchRole = '/users/switch-role';

  // ============== DRIVER PROFILE ==============
  static const String driverProfile = '/drivers/profile';
  static const String driverProfilePhoto = '/drivers/profile/photo';
  static const String driverDeviceToken = '/drivers/device-token';

  // ============== DRIVER VEHICLE ==============
  static const String driverVehicle = '/drivers/vehicle';

  // ============== DRIVER DOCUMENTS ==============
  static const String driverDocuments = '/drivers/documents';

  // ============== DRIVER IDENTITY (spec 0005) ==============
  static const String driverIdentity = '/drivers/identity';

  // ============== DRIVER VERIFICATION ==============
  static const String driverVerificationStatus = '/drivers/verification-status';

  // ============== DRIVER STATUS & LOCATION ==============
  static const String driverOnlineStatus = '/drivers/status';
  static const String driverLocation = '/drivers/location';

  // ============== DRIVER RIDE OPERATIONS ==============
  static const String nearbyRides = '/rides/nearby';
  static String acceptRide(String rideId) => '/rides/$rideId/accept';
  static String declineRide(String rideId) => '/rides/$rideId/decline';
  static String arrivedAtPickup(String rideId) => '/rides/$rideId/arrived';
  static String startRide(String rideId) => '/rides/$rideId/start';
  static String completeRide(String rideId) => '/rides/$rideId/complete';
  static String driverCancelRide(String rideId) =>
      '/rides/$rideId/driver-cancel';
  static const String driverActiveRide = '/rides/driver/active';
  static const String driverScheduledRides = '/rides/driver/scheduled';
  static const String driverRideHistory = '/rides/driver/history';

  // ============== SHARED RIDE PASSENGER MANAGEMENT ==============
  static String ridePassengers(String rideId) => '/rides/$rideId/passengers';
  static String passengerArrived(String rideId, String passengerId) =>
      '/rides/$rideId/passengers/$passengerId/arrived';
  static String passengerPickedUp(String rideId, String passengerId) =>
      '/rides/$rideId/passengers/$passengerId/picked-up';
  static String passengerNoShow(String rideId, String passengerId) =>
      '/rides/$rideId/passengers/$passengerId/no-show';
  static String passengerArrivingDropoff(String rideId, String passengerId) =>
      '/rides/$rideId/passengers/$passengerId/arriving-dropoff';
  static String passengerDroppedOff(String rideId, String passengerId) =>
      '/rides/$rideId/passengers/$passengerId/dropped-off';

  // ============== DRIVER EARNINGS ==============
  static const String driverEarnings = '/drivers/earnings';
  // My Stats (drupapp spec 0013).
  static const String driverStats = '/drivers/stats';

  // ============== DRIVER BANK ACCOUNT ==============
  static const String driverBankAccount = '/drivers/bank-account';

  // ============== IN APP CALLS (spec 0009) ==============
  static String startCall(String rideId) => '/rides/$rideId/calls';
  static String call(String callId) => '/calls/$callId';
  static String acceptCall(String callId) => '/calls/$callId/accept';
  static String callRinging(String callId) => '/calls/$callId/ringing';
  static String declineCall(String callId) => '/calls/$callId/decline';
  static String endCall(String callId) => '/calls/$callId/end';
  static String missedCalls(String rideId) => '/rides/$rideId/calls/missed';
  static String missedCallsSeen(String rideId) =>
      '/rides/$rideId/calls/missed/seen';

  // ============== GROUP CALLS (drupapp spec 0010) ==============
  static String groupCalls(String rideId) => '/rides/$rideId/group-calls';
  static const String callLog = '/calls';
  static const String callsMissedCount = '/calls/missed-count';
  static const String callsSeen = '/calls/seen';

  // ============== BANK LIST & VERIFICATION ==============
  static const String bankList = '/payments/banks';
  static const String verifyBankAccount = '/payments/verify-bank';
}
