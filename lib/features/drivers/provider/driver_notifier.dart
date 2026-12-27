import 'dart:async';
import 'dart:io';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../ads/provider/ads_notifier.dart';
import '../../../di/providers.dart';
import '../../auth/provider/auth_notifier.dart';
import '../../../network/api_exceptions.dart' show plainErrorMessage;
import '../model/ride_kind.dart';
import '../../../network/socket_models.dart';
import '../../../core/constants/constants.dart' show UserType;
import '../../passenger/model/location_model.dart';
import '../model/driver.dart';
import '../model/vehicle.dart';
import 'identity_notifier.dart';

// =============================================================================
// DRIVER STATE
// =============================================================================

class DriverState {
  final Driver? driver;

  /// Whether the driver is currently online (maps to Driver.isOnline)
  final bool isOnline;

  final LocationModel? currentLocation;

  /// Nearby ride-request data returned by the API
  final List<Map<String, dynamic>> nearbyRides;

  /// The current active ride (from API)
  final Map<String, dynamic>? activeRide;

  /// Rides accepted by the driver but not yet started
  final List<Map<String, dynamic>> acceptedRides;

  /// Upcoming scheduled rides
  final List<Map<String, dynamic>> scheduledRides;

  /// Ride history
  final List<Map<String, dynamic>> rideHistory;

  /// Earnings summary
  final Map<String, dynamic>? earnings;

  /// Bank account details
  final Map<String, dynamic>? bankAccount;

  /// List of supported banks
  final List<dynamic> bankList;

  /// Application status snapshot (from /driver/status)
  final Map<String, dynamic>? applicationStatus;

  /// Verification status snapshot
  final Map<String, dynamic>? verificationStatus;

  /// Documents returned by GET /drivers/documents
  final List<DriverDocument> documents;

  final bool isLoading;
  final String? errorMessage;

  /// The last Accept was refused because the driver used their free rides and
  /// has no approved BVN or NIN (spec 0005, AC-2). The UI offers the form.
  final bool identityRequired;

  DriverState({
    this.driver,
    this.isOnline = false,
    this.currentLocation,
    this.nearbyRides = const [],
    this.activeRide,
    this.acceptedRides = const [],
    this.scheduledRides = const [],
    this.rideHistory = const [],
    this.earnings,
    this.bankAccount,
    this.bankList = const [],
    this.applicationStatus,
    this.verificationStatus,
    this.documents = const [],
    this.isLoading = false,
    this.errorMessage,
    this.identityRequired = false,
  });

  /// Convenience alias so existing UI code that reads `isAvailable` keeps working.
  bool get isAvailable => isOnline;

  DriverState copyWith({
    Driver? driver,
    bool? isOnline,
    LocationModel? currentLocation,
    List<Map<String, dynamic>>? nearbyRides,
    Map<String, dynamic>? activeRide,
    bool clearActiveRide = false,
    List<Map<String, dynamic>>? acceptedRides,
    List<Map<String, dynamic>>? scheduledRides,
    List<Map<String, dynamic>>? rideHistory,
    Map<String, dynamic>? earnings,
    Map<String, dynamic>? bankAccount,
    bool clearBankAccount = false,
    List<dynamic>? bankList,
    Map<String, dynamic>? applicationStatus,
    Map<String, dynamic>? verificationStatus,
    List<DriverDocument>? documents,
    bool? isLoading,
    Object? errorMessage = _keep,
    bool? identityRequired,
  }) {
    return DriverState(
      driver: driver ?? this.driver,
      isOnline: isOnline ?? this.isOnline,
      currentLocation: currentLocation ?? this.currentLocation,
      nearbyRides: nearbyRides ?? this.nearbyRides,
      activeRide: clearActiveRide ? null : (activeRide ?? this.activeRide),
      acceptedRides: acceptedRides ?? this.acceptedRides,
      scheduledRides: scheduledRides ?? this.scheduledRides,
      rideHistory: rideHistory ?? this.rideHistory,
      earnings: earnings ?? this.earnings,
      bankAccount: clearBankAccount ? null : (bankAccount ?? this.bankAccount),
      bankList: bankList ?? this.bankList,
      applicationStatus: applicationStatus ?? this.applicationStatus,
      verificationStatus: verificationStatus ?? this.verificationStatus,
      documents: documents ?? this.documents,
      isLoading: isLoading ?? this.isLoading,
      // Leaving it out keeps the message; passing null clears it.
      errorMessage: identical(errorMessage, _keep)
          ? this.errorMessage
          : errorMessage as String?,
      identityRequired: identityRequired ?? this.identityRequired,
    );
  }

  static const Object _keep = Object();
}

/// The nearby rides left after taking out the ones the driver declined.
List<Map<String, dynamic>> withoutDeclinedRides(
  List<Map<String, dynamic>> rides,
  Set<String> declinedIds,
) => rides
    .where((r) => !declinedIds.contains((r['_id'] ?? r['id'])?.toString()))
    .toList();

// =============================================================================
// DRIVER NOTIFIER
// =============================================================================

class DriverNotifier extends StateNotifier<DriverState> {
  final Ref ref;
  StreamSubscription? _locationSubscription;
  Timer? _locationHeartbeat;
  StreamSubscription<RideNewEvent>? _rideNewSubscription;
  StreamSubscription<RideCancelledEvent>? _rideCancelledSubscription;
  StreamSubscription<String>? _passengerCancelledSubscription;
  StreamSubscription<String>? _rideUpdatedSubscription;
  Timer? _nearbyRidesTimer;

  /// Rides this driver declined this session. The server may still list them
  /// as nearby, so they are filtered out of every list that is shown.
  final Set<String> _declinedRideIds = {};

  DriverNotifier(this.ref) : super(DriverState());

  @override
  void dispose() {
    _locationSubscription?.cancel();
    _locationHeartbeat?.cancel();
    _rideNewSubscription?.cancel();
    _rideCancelledSubscription?.cancel();
    _passengerCancelledSubscription?.cancel();
    _rideUpdatedSubscription?.cancel();
    _nearbyRidesTimer?.cancel();
    super.dispose();
  }

  // ===========================================================================
  // 1. DRIVER APPLICATION
  // ===========================================================================

  /// Apply as a driver.
  ///
  /// On success the API returns a driver-scoped token (stored by the
  /// repository) so that `/drivers/*` endpoints become accessible.
  /// We also refresh [applicationStatus] and [documents] so the UI can
  /// immediately transition to the documents-upload phase.
  Future<bool> applyAsDriver({
    String? firstName,
    String? lastName,
    String? dateOfBirth,
    Map<String, dynamic>? vehicle,
  }) async {
    state = state.copyWith(isLoading: true, errorMessage: null);
    try {
      final repo = ref.read(driverRepositoryProvider);
      final response = await repo.applyAsDriver(
        firstName: firstName,
        lastName: lastName,
        dateOfBirth: dateOfBirth,
        vehicle: vehicle,
      );

      if (response.success && response.data != null) {
        final driverData = response.data!['driver'] as Map<String, dynamic>?;
        if (driverData != null) {
          state = state.copyWith(
            driver: Driver.fromJson(driverData),
            isLoading: false,
          );
        } else {
          state = state.copyWith(isLoading: false);
        }

        // Switch to driver role to obtain the driver-scoped token.
        // This makes `/drivers/*` endpoints (documents, etc.) accessible.
        await switchRole('driver');

        // Refresh application status so the verify screen shows updated info
        await fetchApplicationStatus();

        return true;
      }
      state = state.copyWith(
        errorMessage: response.message ?? 'Application failed',
        isLoading: false,
      );
      return false;
    } catch (e) {
      state = state.copyWith(
        errorMessage: plainErrorMessage(e),
        isLoading: false,
      );
      return false;
    }
  }

  /// Send the corrected details of an application the person already has
  /// (for example after a rejection). The server allows one application per
  /// person, so applying again always fails; the profile and vehicle are
  /// updated instead, and the rejected documents are uploaded again.
  Future<bool> updateApplication({
    String? firstName,
    String? lastName,
    String? dateOfBirth,
    required Map<String, dynamic> vehicle,
  }) async {
    final dob = dateOfBirth == null ? null : DateTime.tryParse(dateOfBirth);
    final profileOk = await updateDriverProfile(
      firstName: firstName,
      lastName: lastName,
      // The profile route wants a full date and time.
      dateOfBirth: dob == null
          ? null
          : DateTime.utc(dob.year, dob.month, dob.day).toIso8601String(),
    );
    if (!profileOk) return false;
    final vehicleOk = await updateVehicleInfo(
      type: vehicle['type'] as String?,
      make: vehicle['make'] as String?,
      model: vehicle['model'] as String?,
      year: vehicle['year'] as int?,
      color: vehicle['color'] as String?,
      licensePlate: vehicle['licensePlate'] as String?,
    );
    if (vehicleOk) await fetchApplicationStatus();
    return vehicleOk;
  }

  /// Check the current driver application status
  Future<void> fetchApplicationStatus() async {
    state = state.copyWith(isLoading: true, errorMessage: null);
    try {
      final repo = ref.read(driverRepositoryProvider);
      final response = await repo.getDriverApplicationStatus();

      if (response.success && response.data != null) {
        state = state.copyWith(
          applicationStatus: response.data,
          isLoading: false,
        );
      } else {
        state = state.copyWith(
          errorMessage: response.message ?? 'Failed to fetch status',
          isLoading: false,
        );
      }
    } catch (e) {
      state = state.copyWith(
        errorMessage: plainErrorMessage(e),
        isLoading: false,
      );
    }
  }

  /// Switch user role between 'driver' and 'passenger'
  /// Caches tokens & user, and sets driver state from the response
  Future<bool> switchRole(String role) async {
    state = state.copyWith(isLoading: true, errorMessage: null);
    lastSwitchRoleStatus = null;
    try {
      final repo = ref.read(driverRepositoryProvider);
      final response = await repo.switchRole(role);
      lastSwitchRoleStatus = response.statusCode;

      if (response.success && response.data != null) {
        final data = response.data!;
        state = state.copyWith(
          driver: data.driverProfile,
          isOnline: data.driverProfile?.isOnline ?? false,
          isLoading: false,
        );
        // Only the driver side tracks and polls.
        if (role == 'driver') {
          _syncOnlineWork();
        } else {
          _stopLocationTracking();
          _stopNearbyRidesPolling();
          _stopListeningForRides();
        }
        // The socket reads rider or driver from the token, so reconnect with
        // the new one.
        unawaited(
          ref
              .read(socketClientProvider)
              .connect(
                userType: role == 'driver' ? UserType.driver : UserType.rider,
              ),
        );
        // A push token Firebase replaced while in driver mode only reached the
        // driver endpoint. Tell the rider endpoint too, now that this session
        // may use it, or rider pushes keep going to the old token.
        if (role != 'driver') {
          unawaited(ref.read(authRepositoryProvider).registerDeviceToken());
        }
        // The new token sees the other mode's ads (spec 0010, AC-10).
        ref.read(adsProvider.notifier).onModeSwitched(data.user.activeRole);
        // Screens that read the mode from the signed in person, such as the
        // Chats screen's wording (drupapp spec 0012, AC-28), follow the
        // switch. Only the mode is copied: the switch answer carries part of
        // the person, so replacing them would drop saved places and settings.
        final me = ref.read(currentUserProvider);
        if (me != null) {
          ref
              .read(authNotifierProvider.notifier)
              .updateUser(me.copyWith(activeRole: data.user.activeRole ?? role));
        }
        return true;
      }

      // The server explains a refusal in plain words (not approved yet,
      // suspended). Anything else, such as no connection, gets a retry message.
      final refused =
          (response.statusCode ?? 0) >= 400 && (response.statusCode ?? 0) < 500;
      state = state.copyWith(
        errorMessage: refused && (response.message ?? '').isNotEmpty
            ? response.message
            : switchRoleRetryMessage,
        isLoading: false,
      );
      return false;
    } catch (e) {
      state = state.copyWith(
        errorMessage: switchRoleRetryMessage,
        isLoading: false,
      );
      return false;
    }
  }

  /// The server's status code for the last failed switch, or null when there
  /// was no answer (for example no connection).
  int? lastSwitchRoleStatus;

  static const switchRoleRetryMessage =
      "We couldn't switch modes right now. Please check your connection and try again.";

  // ===========================================================================
  // 2. DRIVER PROFILE
  // ===========================================================================

  /// Load full driver profile from API
  Future<void> loadDriverProfile() async {
    state = state.copyWith(isLoading: true, errorMessage: null);
    try {
      final repo = ref.read(driverRepositoryProvider);
      final response = await repo.getDriverProfile();

      if (response.success && response.data != null) {
        final driverData = response.data!['driver'] as Map<String, dynamic>?;
        if (driverData != null) {
          final driver = Driver.fromJson(driverData);
          state = state.copyWith(
            driver: driver,
            isOnline: driver.isOnline,
            isLoading: false,
          );
          // A driver restored as online after a relaunch needs tracking and
          // polling too, and a ride they may be in the middle of.
          if (_syncOnlineWork()) fetchActiveRide();
          // Tell the server what this (maybe updated) app can handle, as
          // going online does (spec 0007, AC-9). A failure changes nothing.
          if (driver.isOnline) {
            unawaited(
              repo.updateOnlineStatus(true).then((_) {}, onError: (_) {}),
            );
          }
          // Rides accepted for later only lived in memory; bring them back.
          restoreAcceptedRides();
          return;
        }
      }
      state = state.copyWith(
        errorMessage: response.message ?? 'Driver not found',
        isLoading: false,
      );
    } catch (e) {
      state = state.copyWith(
        errorMessage: plainErrorMessage(e),
        isLoading: false,
      );
    }
  }

  /// Update driver profile fields
  Future<bool> updateDriverProfile({
    String? firstName,
    String? lastName,
    String? email,
    String? dateOfBirth,
  }) async {
    state = state.copyWith(isLoading: true, errorMessage: null);
    try {
      final repo = ref.read(driverRepositoryProvider);
      final response = await repo.updateDriverProfile(
        firstName: firstName,
        lastName: lastName,
        email: email,
        dateOfBirth: dateOfBirth,
      );

      if (response.success && response.data != null) {
        final driverData = response.data!['driver'] as Map<String, dynamic>?;
        if (driverData != null) {
          state = state.copyWith(
            driver: Driver.fromJson(driverData),
            isLoading: false,
          );
        } else {
          state = state.copyWith(isLoading: false);
        }
        return true;
      }
      state = state.copyWith(
        errorMessage: response.message ?? 'Failed to update profile',
        isLoading: false,
      );
      return false;
    } catch (e) {
      state = state.copyWith(
        errorMessage: plainErrorMessage(e),
        isLoading: false,
      );
      return false;
    }
  }

  /// Upload profile photo
  Future<bool> uploadProfilePhoto(File photo) async {
    state = state.copyWith(isLoading: true, errorMessage: null);
    try {
      final repo = ref.read(driverRepositoryProvider);
      final response = await repo.uploadDriverProfilePhoto(photo);

      if (response.success && response.data != null) {
        final photoUrl = response.data!['profilePhoto'] as String?;
        if (photoUrl != null && state.driver != null) {
          state = state.copyWith(
            driver: state.driver!.copyWith(profilePhoto: photoUrl),
            isLoading: false,
          );
        } else {
          state = state.copyWith(isLoading: false);
        }
        return true;
      }
      state = state.copyWith(
        errorMessage: response.message ?? 'Failed to upload photo',
        isLoading: false,
      );
      return false;
    } catch (e) {
      state = state.copyWith(
        errorMessage: plainErrorMessage(e),
        isLoading: false,
      );
      return false;
    }
  }

  /// Update device token for push notifications
  Future<void> updateDeviceToken(
    String token, {
    String deviceType = 'ios',
  }) async {
    try {
      final repo = ref.read(driverRepositoryProvider);
      await repo.updateDriverDeviceToken(token, deviceType);
    } catch (_) {
      // Silent — non-critical
    }
  }

  /// Convenience: fetch the FCM token from Firebase and register it
  /// with the driver device-token endpoint.
  Future<void> registerDeviceToken() async {
    try {
      final token = await FirebaseMessaging.instance.getToken();
      if (token != null) {
        final deviceType = defaultTargetPlatform == TargetPlatform.iOS
            ? 'ios'
            : 'android';
        await updateDeviceToken(token, deviceType: deviceType);
      }
    } catch (_) {
      // Silent — non-critical
    }
  }

  // ===========================================================================
  // 3. VEHICLE MANAGEMENT
  // ===========================================================================

  /// Get current vehicle info and update driver state
  Future<void> fetchVehicleInfo() async {
    state = state.copyWith(isLoading: true, errorMessage: null);
    try {
      final repo = ref.read(driverRepositoryProvider);
      final response = await repo.getVehicleInfo();

      if (response.success && response.data != null) {
        final vehicleData = response.data!['vehicle'] as Map<String, dynamic>?;
        if (vehicleData != null && state.driver != null) {
          state = state.copyWith(
            driver: state.driver!.copyWith(
              vehicle: Vehicle.fromJson(vehicleData),
            ),
            isLoading: false,
          );
          return;
        }
      }
      state = state.copyWith(isLoading: false);
    } catch (e) {
      state = state.copyWith(
        errorMessage: plainErrorMessage(e),
        isLoading: false,
      );
    }
  }

  /// Update vehicle information
  Future<bool> updateVehicleInfo({
    String? type,
    String? make,
    String? model,
    int? year,
    String? color,
    String? licensePlate,
  }) async {
    state = state.copyWith(isLoading: true, errorMessage: null);
    try {
      final repo = ref.read(driverRepositoryProvider);
      final response = await repo.updateVehicleInfo(
        type: type,
        make: make,
        model: model,
        year: year,
        color: color,
        licensePlate: licensePlate,
      );

      if (response.success && response.data != null) {
        final vehicleData = response.data!['vehicle'] as Map<String, dynamic>?;
        if (vehicleData != null && state.driver != null) {
          state = state.copyWith(
            driver: state.driver!.copyWith(
              vehicle: Vehicle.fromJson(vehicleData),
            ),
            isLoading: false,
          );
        } else {
          state = state.copyWith(isLoading: false);
        }
        return true;
      }
      state = state.copyWith(
        errorMessage: response.message ?? 'Failed to update vehicle',
        isLoading: false,
      );
      return false;
    } catch (e) {
      state = state.copyWith(
        errorMessage: plainErrorMessage(e),
        isLoading: false,
      );
      return false;
    }
  }

  // ===========================================================================
  // 4. DOCUMENT MANAGEMENT
  // ===========================================================================

  /// Upload a single document immediately, then refresh the list.
  Future<bool> uploadDocument({
    required File documentFile,
    required String type,
    String? expiryDate,
  }) async {
    state = state.copyWith(errorMessage: null);
    try {
      final repo = ref.read(driverRepositoryProvider);
      final response = await repo.uploadDocument(
        documentFile: documentFile,
        type: type,
        expiryDate: expiryDate,
      );

      if (response.success) {
        // Refresh the documents list so status is up-to-date
        await fetchDocuments();
        return true;
      }
      state = state.copyWith(
        errorMessage: response.message ?? 'Failed to upload document',
      );
      return false;
    } catch (e) {
      state = state.copyWith(errorMessage: plainErrorMessage(e));
      return false;
    }
  }

  /// Fetch documents from GET /drivers/documents and store typed list in state.
  ///
  /// Returns false when the list could not be loaded, so screens that unlock
  /// something once every required document is in can fail closed (an empty
  /// list would otherwise look complete).
  Future<bool> fetchDocuments() async {
    try {
      final repo = ref.read(driverRepositoryProvider);
      final response = await repo.getDocuments();

      if (response.success && response.data != null) {
        final rawDocs = response.data!['documents'] as List<dynamic>? ?? [];
        final docs = rawDocs
            .map((e) => DriverDocument.fromJson(e as Map<String, dynamic>))
            .toList();
        state = state.copyWith(documents: docs);
        return true;
      }
      return false;
    } catch (_) {
      return false;
    }
  }

  // ===========================================================================
  // 5. VERIFICATION STATUS
  // ===========================================================================

  /// Fetch full verification status
  Future<void> fetchVerificationStatus() async {
    state = state.copyWith(isLoading: true, errorMessage: null);
    try {
      final repo = ref.read(driverRepositoryProvider);
      final response = await repo.getVerificationStatus();

      if (response.success && response.data != null) {
        state = state.copyWith(
          verificationStatus: response.data,
          isLoading: false,
        );
      } else {
        state = state.copyWith(
          errorMessage: response.message ?? 'Failed to get verification status',
          isLoading: false,
        );
      }
    } catch (e) {
      state = state.copyWith(
        errorMessage: plainErrorMessage(e),
        isLoading: false,
      );
    }
  }

  /// Whether the driver can go online (based on fetched verification data)
  bool get canGoOnline =>
      state.verificationStatus?['canGoOnline'] as bool? ?? false;

  // ===========================================================================
  // 6. GO ONLINE / OFFLINE
  // ===========================================================================

  /// Toggle driver online/offline status
  Future<void> toggleAvailability() async {
    state = state.copyWith(isLoading: true, errorMessage: null);
    try {
      final newStatus = !state.isOnline;
      final repo = ref.read(driverRepositoryProvider);

      final response = await repo.updateOnlineStatus(newStatus);

      if (response.success) {
        state = state.copyWith(isOnline: newStatus, isLoading: false);

        if (newStatus) {
          _syncOnlineWork();
          fetchActiveRide();
        } else {
          _syncOnlineWork();
          state = state.copyWith(nearbyRides: [], clearActiveRide: true);
        }
      } else {
        state = state.copyWith(
          errorMessage: response.message ?? 'Failed to update status',
          isLoading: false,
        );
      }
    } catch (e) {
      state = state.copyWith(
        errorMessage: plainErrorMessage(e),
        isLoading: false,
      );
    }
  }

  /// Take the driver offline before they leave driver mode, so the server
  /// stops offering them rides. Does nothing when already offline, and never
  /// blocks leaving: a failed call is dropped.
  Future<void> goOfflineBeforeLeaving() async {
    if (!state.isOnline) return;
    try {
      final repo = ref.read(driverRepositoryProvider);
      await repo.updateOnlineStatus(false);
    } catch (_) {
      // Leaving matters more than this call.
    }
    state = state.copyWith(
      isOnline: false,
      nearbyRides: [],
      clearActiveRide: true,
    );
    _syncOnlineWork();
  }

  /// Make location tracking, ride polling and the ride socket match
  /// [DriverState.isOnline]: start whatever is missing when online, stop all
  /// when offline. Safe to call any time, so a driver restored as online after
  /// a relaunch works the same as one who just tapped Go online. Returns true
  /// when it had to start something.
  bool _syncOnlineWork() {
    if (!state.isOnline) {
      _stopLocationTracking();
      _stopNearbyRidesPolling();
      _stopListeningForRides();
      return false;
    }
    var started = false;
    if (_locationSubscription == null) {
      _startLocationTracking();
      started = true;
    }
    if (_nearbyRidesTimer == null) {
      _startNearbyRidesPolling();
      started = true;
    }
    if (_rideNewSubscription == null) {
      _startListeningForRides();
      started = true;
    }
    return started;
  }

  // ===========================================================================
  // 7. LOCATION UPDATES
  // ===========================================================================

  /// Push a location update to the API and update local state
  Future<void> updateLocation(LocationModel location) async {
    state = state.copyWith(currentLocation: location);

    if (state.driver != null && state.isOnline) {
      try {
        final repo = ref.read(driverRepositoryProvider);
        await repo.updateLocation(
          latitude: location.latitude,
          longitude: location.longitude,
        );
      } catch (_) {
        // Silent — avoid UI disruption for background location pings
      }
    }
  }

  void _startLocationTracking() {
    _locationSubscription?.cancel();
    final locationService = ref.read(locationServiceProvider);
    final stream = locationService.startLocationTracking();
    _locationSubscription = stream.listen((location) {
      updateLocation(location);
    });
    // The stream only reports a move of 10 m or more, so a driver standing at
    // a stop would go quiet. The server needs a fix under 2 minutes old to
    // accept Arrive and treats 20 silent minutes as a stall (spec 0007,
    // AC-12, AC-23), so send one at least every minute while online.
    _locationHeartbeat?.cancel();
    _locationHeartbeat = Timer.periodic(
      locationHeartbeatInterval,
      (_) => unawaited(sendFreshLocation()),
    );
  }

  void _stopLocationTracking() {
    _locationSubscription?.cancel();
    _locationSubscription = null;
    _locationHeartbeat?.cancel();
    _locationHeartbeat = null;
  }

  /// How often a still driver's position is sent anyway (spec 0007, AC-12).
  static const locationHeartbeatInterval = Duration(minutes: 1);

  /// Read the phone's position now and send it. A missing fix changes nothing.
  Future<void> sendFreshLocation() async {
    final location = await ref
        .read(locationServiceProvider)
        .currentCoordinates();
    if (location != null) await updateLocation(location);
  }

  // ===========================================================================
  // 8. NEARBY RIDE REQUESTS
  // ===========================================================================

  /// Fetch nearby rides once (manual refresh)
  Future<void> fetchNearbyRides() async {
    if (state.currentLocation == null) return;

    try {
      final repo = ref.read(driverRepositoryProvider);
      final response = await repo.getNearbyRides(
        latitude: state.currentLocation!.latitude,
        longitude: state.currentLocation!.longitude,
      );

      if (response.success && response.data != null) {
        final rides =
            (response.data!['rides'] as List<dynamic>?)
                ?.cast<Map<String, dynamic>>() ??
            [];
        state = state.copyWith(
          nearbyRides: withoutDeclinedRides(rides, _declinedRideIds),
        );
      }
    } catch (_) {
      // Silent — will retry on next poll
    }
  }

  /// Start polling for nearby rides every [intervalSeconds] while online
  void _startNearbyRidesPolling({int intervalSeconds = 15}) {
    _nearbyRidesTimer?.cancel();
    fetchNearbyRides(); // immediate first fetch
    _nearbyRidesTimer = Timer.periodic(
      Duration(seconds: intervalSeconds),
      (_) => fetchNearbyRides(),
    );
  }

  void _stopNearbyRidesPolling() {
    _nearbyRidesTimer?.cancel();
    _nearbyRidesTimer = null;
  }

  // ===========================================================================
  // 8b. SOCKET — REAL-TIME RIDE REQUESTS
  // ===========================================================================

  /// Start listening for `ride:new` socket events and merge them into
  /// [nearbyRides] so the driver sees them instantly.
  void _startListeningForRides() {
    _rideNewSubscription?.cancel();
    final socket = ref.read(socketClientProvider);
    // A passenger cancel arrives live: refetch so the ride leaves the screen.
    // One rider on a shared trip cancelled: refetch so the route moves on
    // to the next stop (spec 0006, AC-3).
    _passengerCancelledSubscription?.cancel();
    _passengerCancelledSubscription = socket.onRidePassengerCancelled.listen(
      refreshActiveRide,
    );
    // A multi stop delivery changed (an admin closed a return stop, say):
    // read the active job again so its stops are current (spec 0007, AC-10).
    _rideUpdatedSubscription?.cancel();
    _rideUpdatedSubscription = socket.onRideUpdated.listen((rideId) {
      final active = state.activeRide;
      final activeId = (active?['_id'] ?? active?['id'])?.toString();
      final stops = active?['deliveryStops'];
      if (activeId == rideId && stops is List && stops.isNotEmpty) {
        refreshActiveRide(rideId);
      }
    });
    _rideCancelledSubscription?.cancel();
    _rideCancelledSubscription = socket.onRideCancelled.listen((event) {
      final active = state.activeRide;
      final activeId = active?['_id'] ?? active?['id'];
      if (activeId == null || activeId.toString() == event.rideId) {
        fetchActiveRide();
      }
    });
    _rideNewSubscription = socket.onRideNew.listen((event) {
      // Convert socket event to the same Map shape the nearby-rides API uses
      final rideMap = <String, dynamic>{
        '_id': event.rideId,
        'rideNumber': event.rideNumber,
        'rideType': event.rideType,
        'vehicleType': event.vehicleType,
        'pickup': event.pickup.toJson(),
        'dropoff': event.dropoff.toJson(),
        'fare': event.fare.toJson(),
        'estimatedDistance': event.estimatedDistance,
        'estimatedDuration': event.estimatedDuration,
        'isScheduled': event.isScheduled,
        'status': 'confirmed',
        if (event.package != null) 'package': event.package!.toJson(),
        if (event.scheduledTime != null) 'scheduledTime': event.scheduledTime,
        if (event.paymentMethod != null) 'paymentMethod': event.paymentMethod,
        if (event.createdAt != null) 'createdAt': event.createdAt,
        if (event.user != null) 'user': event.user,
        if (event.deliveryShape != null) 'deliveryShape': event.deliveryShape,
        if (event.stopCount != null) 'stopCount': event.stopCount,
        if (event.stopPackages != null) 'stopPackages': event.stopPackages,
      };

      // Avoid duplicates by rideId
      if (_declinedRideIds.contains(event.rideId)) return;
      final current = List<Map<String, dynamic>>.from(state.nearbyRides);
      if (!current.any((r) => (r['_id'] ?? r['id']) == event.rideId)) {
        current.insert(0, rideMap);
        state = state.copyWith(nearbyRides: current);
      }
    });
  }

  void _stopListeningForRides() {
    _rideNewSubscription?.cancel();
    _rideNewSubscription = null;
    _rideCancelledSubscription?.cancel();
    _rideCancelledSubscription = null;
    _passengerCancelledSubscription?.cancel();
    _passengerCancelledSubscription = null;
    _rideUpdatedSubscription?.cancel();
    _rideUpdatedSubscription = null;
  }

  // ===========================================================================
  // 9. ACCEPT / DECLINE RIDE
  // ===========================================================================

  /// Accept and every ride step (arrive, start, pick up, drop off) reply
  /// `{ride: {...}}`. Storing the wrapper as the ride left it with no id,
  /// pickup, dropoff or fare, so accepted rides showed "Pickup", "Dropoff" and
  /// a zero fare and could not be started.
  static Map<String, dynamic> _rideFrom(Map<String, dynamic> reply) =>
      reply['ride'] is Map
      ? Map<String, dynamic>.from(reply['ride'] as Map)
      : reply;

  /// Accept a ride request — adds it to [acceptedRides] queue
  Future<bool> acceptRide(String rideId) async {
    state = state.copyWith(
      isLoading: true,
      errorMessage: null,
      identityRequired: false,
    );
    try {
      final repo = ref.read(driverRepositoryProvider);
      final response = await repo.acceptRide(rideId);

      if (response.success && response.data != null) {
        final ride = _rideFrom(response.data!);

        // Add to accepted queue and remove from nearby list
        final updated = List<Map<String, dynamic>>.from(state.acceptedRides)
          ..add(ride);
        state = state.copyWith(
          acceptedRides: updated,
          nearbyRides: state.nearbyRides
              .where((r) => r['_id'] != rideId && r['id'] != rideId)
              .toList(),
          isLoading: false,
        );
        return true;
      }
      final identityRequired = response.errorCode == identityRequiredCode;
      state = state.copyWith(
        errorMessage: response.message ?? 'Failed to accept ride',
        isLoading: false,
        identityRequired: identityRequired,
      );
      // The banner and Documents item show the latest count (spec 0005).
      if (identityRequired) {
        unawaited(ref.read(identityNotifierProvider.notifier).refresh());
      }
      return false;
    } catch (e) {
      state = state.copyWith(
        errorMessage: plainErrorMessage(e),
        isLoading: false,
      );
      return false;
    }
  }

  /// Move an accepted ride to `activeRide` so the driver can start it.
  void startAcceptedRide(String rideId) {
    final ride = state.acceptedRides.firstWhere(
      (r) => (r['_id'] ?? r['id']).toString() == rideId,
      orElse: () => <String, dynamic>{},
    );
    if (ride.isEmpty) return;

    final remaining = state.acceptedRides
        .where((r) => (r['_id'] ?? r['id']).toString() != rideId)
        .toList();
    state = state.copyWith(activeRide: ride, acceptedRides: remaining);
  }

  /// Decline a ride request
  Future<bool> declineRide(String rideId, {String? reason}) async {
    state = state.copyWith(isLoading: true, errorMessage: null);
    try {
      final repo = ref.read(driverRepositoryProvider);
      final response = await repo.declineRide(rideId, reason: reason);

      if (response.success) {
        _declinedRideIds.add(rideId);
        state = state.copyWith(
          nearbyRides: state.nearbyRides
              .where((r) => r['_id'] != rideId && r['id'] != rideId)
              .toList(),
          isLoading: false,
        );
        return true;
      }
      state = state.copyWith(
        errorMessage: response.message ?? 'Failed to decline ride',
        isLoading: false,
      );
      return false;
    } catch (e) {
      state = state.copyWith(
        errorMessage: plainErrorMessage(e),
        isLoading: false,
      );
      return false;
    }
  }

  // ===========================================================================
  // 10. RIDE LIFECYCLE — INDIVIDUAL RIDES
  // ===========================================================================

  /// Mark arrival at pickup location
  Future<bool> arrivedAtPickup(String rideId) async {
    state = state.copyWith(isLoading: true, errorMessage: null);
    try {
      final repo = ref.read(driverRepositoryProvider);
      final response = await repo.arrivedAtPickup(rideId);

      if (response.success && response.data != null) {
        state = state.copyWith(
          activeRide: _rideFrom(response.data!),
          isLoading: false,
        );
        return true;
      }
      state = state.copyWith(
        errorMessage: response.message ?? 'Failed to mark arrival',
        isLoading: false,
      );
      return false;
    } catch (e) {
      state = state.copyWith(
        errorMessage: plainErrorMessage(e),
        isLoading: false,
      );
      return false;
    }
  }

  /// Start the ride (optionally with OTP verification)
  Future<bool> startRide(String rideId, {String? otp}) async {
    state = state.copyWith(isLoading: true, errorMessage: null);
    try {
      final repo = ref.read(driverRepositoryProvider);
      final response = await repo.startRide(rideId, otp: otp);

      if (response.success && response.data != null) {
        state = state.copyWith(
          activeRide: _rideFrom(response.data!),
          isLoading: false,
        );
        return true;
      }
      state = state.copyWith(
        errorMessage: response.message ?? 'Failed to start ride',
        isLoading: false,
      );
      return false;
    } catch (e) {
      state = state.copyWith(
        errorMessage: plainErrorMessage(e),
        isLoading: false,
      );
      return false;
    }
  }

  /// Complete the ride (reached destination)
  Future<bool> completeRide(String rideId) async {
    state = state.copyWith(isLoading: true, errorMessage: null);
    try {
      final repo = ref.read(driverRepositoryProvider);
      final response = await repo.completeRide(rideId);

      if (response.success) {
        state = state.copyWith(clearActiveRide: true, isLoading: false);
        return true;
      }
      state = state.copyWith(
        errorMessage: response.message ?? 'Failed to complete ride',
        isLoading: false,
      );
      return false;
    } catch (e) {
      state = state.copyWith(
        errorMessage: plainErrorMessage(e),
        isLoading: false,
      );
      return false;
    }
  }

  /// Delivery: the driver has the package from the sender.
  Future<bool> pickupPackage(String rideId) async {
    state = state.copyWith(isLoading: true, errorMessage: null);
    try {
      final repo = ref.read(driverRepositoryProvider);
      final response = await repo.pickupPackage(rideId);

      if (response.success && response.data != null) {
        final reply = response.data!;
        final delivery = reply['delivery'] is Map
            ? Map<String, dynamic>.from(reply['delivery'] as Map)
            : _rideFrom(reply);
        state = state.copyWith(activeRide: delivery, isLoading: false);
        return true;
      }
      state = state.copyWith(
        errorMessage: deliveryFailureMessage(
          response.message,
          statusCode: response.statusCode,
        ),
        isLoading: false,
      );
      return false;
    } catch (e) {
      state = state.copyWith(
        errorMessage: plainErrorMessage(e),
        isLoading: false,
      );
      return false;
    }
  }

  /// Delivery: hand over with the recipient's 6-digit code. Paying the driver
  /// happens on the server; the active ride is cleared like a completed ride.
  Future<bool> deliverPackage(
    String rideId, {
    required String code,
    required String receivedBy,
  }) async {
    state = state.copyWith(isLoading: true, errorMessage: null);
    try {
      final repo = ref.read(driverRepositoryProvider);
      final response = await repo.deliverPackage(
        rideId,
        code: code,
        receivedBy: receivedBy,
      );

      if (response.success) {
        state = state.copyWith(clearActiveRide: true, isLoading: false);
        return true;
      }
      state = state.copyWith(
        errorMessage: deliveryFailureMessage(
          response.message,
          statusCode: response.statusCode,
        ),
        isLoading: false,
      );
      return false;
    } catch (e) {
      state = state.copyWith(
        errorMessage: plainErrorMessage(e),
        isLoading: false,
      );
      return false;
    }
  }

  // ===========================================================================
  // 11. SHARED RIDE PASSENGER MANAGEMENT
  // ===========================================================================

  /// Get the passenger list for a shared ride
  Future<List<Map<String, dynamic>>> getPassengers(String rideId) async {
    try {
      final repo = ref.read(driverRepositoryProvider);
      final response = await repo.getPassengers(rideId);

      if (response.success && response.data != null) {
        return (response.data!['passengers'] as List<dynamic>?)
                ?.cast<Map<String, dynamic>>() ??
            [];
      }
      return [];
    } catch (_) {
      return [];
    }
  }

  /// Work the current stop of a multi stop delivery (spec 0007, AC-11):
  /// `arrive`, `collect`, or `deliver` with the recipient's [code]. On
  /// success the active job takes the answer's stops and status, so the
  /// next stop (and its route) follows at once (AC-10, AC-13).
  Future<bool> workDeliveryStop(
    String rideId,
    String stopId,
    String action, {
    String? code,
    String? receivedBy,
    // `fail` only: why, and a note when the reason is `other` (AC-12).
    String? reason,
    String? note,
  }) async {
    state = state.copyWith(isLoading: true, errorMessage: null);
    try {
      // Arrive is checked against where the server last saw the driver, so
      // send where the phone is now, even if it hasn't moved (AC-12).
      if (action == 'arrive') await sendFreshLocation();
      final repo = ref.read(driverRepositoryProvider);
      final response = await repo.workDeliveryStop(
        rideId,
        stopId,
        action,
        body: {
          if (code != null) 'code': code.trim(),
          if (receivedBy != null) 'receivedBy': receivedBy.trim(),
          if (reason != null) 'reason': reason,
          if (note != null && note.trim().isNotEmpty) 'note': note.trim(),
        },
      );
      if (response.success && response.data != null) {
        final data = response.data!;
        _lastStopAnswer = data;
        final active = state.activeRide;
        final sameRide =
            active != null &&
            (active['_id'] ?? active['id'] ?? '').toString() == rideId;
        // The last stop finished the job: the home screen moves on, as
        // after a single delivery.
        if (data['status'] == 'completed' && sameRide) {
          state = state.copyWith(clearActiveRide: true, isLoading: false);
          return true;
        }
        state = state.copyWith(
          activeRide: sameRide
              ? {
                  ...active,
                  if (data['status'] != null) 'status': data['status'],
                  if (data['deliveryStops'] is List)
                    'deliveryStops': data['deliveryStops'],
                }
              : active,
          isLoading: false,
        );
        return true;
      }
      state = state.copyWith(
        errorMessage:
            response.message ??
            "We couldn't complete that step. Please try again.",
        isLoading: false,
      );
      return false;
    } catch (e) {
      state = state.copyWith(
        errorMessage: plainErrorMessage(e),
        isLoading: false,
      );
      return false;
    }
  }

  /// The last stop action's answer: the stop, every stop and the status.
  Map<String, dynamic>? get lastStopAnswer => _lastStopAnswer;
  Map<String, dynamic>? _lastStopAnswer;

  /// Mark arrival at a specific passenger's pickup
  Future<bool> arrivedAtPassengerPickup(
    String rideId,
    String passengerId,
  ) async {
    state = state.copyWith(isLoading: true, errorMessage: null);
    try {
      final repo = ref.read(driverRepositoryProvider);
      final response = await repo.arrivedAtPassengerPickup(rideId, passengerId);

      if (response.success && response.data != null) {
        state = state.copyWith(
          activeRide: _rideFrom(response.data!),
          isLoading: false,
        );
        return true;
      }
      state = state.copyWith(
        errorMessage: response.message ?? 'Failed to mark arrival',
        isLoading: false,
      );
      return false;
    } catch (e) {
      state = state.copyWith(
        errorMessage: plainErrorMessage(e),
        isLoading: false,
      );
      return false;
    }
  }

  /// Pick up a specific passenger
  Future<bool> pickUpPassenger(String rideId, String passengerId) async {
    state = state.copyWith(isLoading: true, errorMessage: null);
    try {
      final repo = ref.read(driverRepositoryProvider);
      final response = await repo.pickUpPassenger(rideId, passengerId);

      if (response.success && response.data != null) {
        state = state.copyWith(
          activeRide: _rideFrom(response.data!),
          isLoading: false,
        );
        return true;
      }
      state = state.copyWith(
        errorMessage: response.message ?? 'Failed to pick up passenger',
        isLoading: false,
      );
      return false;
    } catch (e) {
      state = state.copyWith(
        errorMessage: plainErrorMessage(e),
        isLoading: false,
      );
      return false;
    }
  }

  /// Mark passenger as no-show
  Future<bool> markPassengerNoShow(String rideId, String passengerId) async {
    state = state.copyWith(isLoading: true, errorMessage: null);
    try {
      final repo = ref.read(driverRepositoryProvider);
      final response = await repo.markPassengerNoShow(rideId, passengerId);

      if (response.success && response.data != null) {
        state = state.copyWith(
          activeRide: _rideFrom(response.data!),
          isLoading: false,
        );
        return true;
      }
      state = state.copyWith(
        errorMessage: response.message ?? 'Failed to mark no-show',
        isLoading: false,
      );
      return false;
    } catch (e) {
      state = state.copyWith(
        errorMessage: plainErrorMessage(e),
        isLoading: false,
      );
      return false;
    }
  }

  /// Mark arrival at a specific passenger's dropoff
  Future<bool> arrivedAtPassengerDropoff(
    String rideId,
    String passengerId,
  ) async {
    state = state.copyWith(isLoading: true, errorMessage: null);
    try {
      final repo = ref.read(driverRepositoryProvider);
      final response = await repo.arrivedAtPassengerDropoff(
        rideId,
        passengerId,
      );

      if (response.success && response.data != null) {
        state = state.copyWith(
          activeRide: _rideFrom(response.data!),
          isLoading: false,
        );
        return true;
      }
      state = state.copyWith(
        errorMessage: response.message ?? 'Failed to mark arrival at dropoff',
        isLoading: false,
      );
      return false;
    } catch (e) {
      state = state.copyWith(
        errorMessage: plainErrorMessage(e),
        isLoading: false,
      );
      return false;
    }
  }

  /// Drop off a specific passenger
  Future<bool> dropOffPassenger(String rideId, String passengerId) async {
    state = state.copyWith(isLoading: true, errorMessage: null);
    try {
      final repo = ref.read(driverRepositoryProvider);
      final response = await repo.dropOffPassenger(rideId, passengerId);

      if (response.success && response.data != null) {
        state = state.copyWith(
          activeRide: _rideFrom(response.data!),
          isLoading: false,
        );
        return true;
      }
      state = state.copyWith(
        errorMessage: response.message ?? 'Failed to drop off passenger',
        isLoading: false,
      );
      return false;
    } catch (e) {
      state = state.copyWith(
        errorMessage: plainErrorMessage(e),
        isLoading: false,
      );
      return false;
    }
  }

  // ===========================================================================
  // 12. CANCEL RIDE (DRIVER)
  // ===========================================================================

  /// Cancel a ride as the driver (reason is required by API)
  Future<bool> cancelRide(String rideId, {required String reason}) async {
    state = state.copyWith(isLoading: true, errorMessage: null);
    try {
      final repo = ref.read(driverRepositoryProvider);
      final response = await repo.cancelRide(rideId, reason: reason);

      if (response.success) {
        state = state.copyWith(clearActiveRide: true, isLoading: false);
        return true;
      }
      state = state.copyWith(
        errorMessage: response.message ?? 'Failed to cancel ride',
        isLoading: false,
      );
      return false;
    } catch (e) {
      state = state.copyWith(
        errorMessage: plainErrorMessage(e),
        isLoading: false,
      );
      return false;
    }
  }

  // ===========================================================================
  // 13. ACTIVE RIDE
  // ===========================================================================

  /// Reload the active job's live statuses (shared passengers, a promoted
  /// job's full details) without ever dropping it: the answer replaces the
  /// active job only when it is the same ride (spec 0006, AC-1, AC-3).
  Future<void> refreshActiveRide(String rideId) async {
    String? idOf(Map<String, dynamic>? r) =>
        (r?['_id'] ?? r?['id'])?.toString();
    if (idOf(state.activeRide) != rideId) return;
    try {
      final response = await ref.read(driverRepositoryProvider).getActiveRide();
      final data = response.success ? response.data : null;
      final ride = data?['ride'] as Map<String, dynamic>?;
      if (ride != null &&
          idOf(ride) == rideId &&
          idOf(state.activeRide) == rideId) {
        state = state.copyWith(activeRide: ride);
      } else if (response.success &&
          ride == null &&
          idOf(state.activeRide) == rideId) {
        // The server has no job for this driver any more: it was finished or
        // cancelled elsewhere (an admin closed its last stop, say), so stop
        // showing it (spec 0007, AC-10, AC-11).
        state = state.copyWith(clearActiveRide: true);
      }
    } catch (_) {
      // Keep what is shown; the next refresh tries again.
    }
  }

  /// Check if driver has an active ride and load it
  Future<void> fetchActiveRide() async {
    state = state.copyWith(isLoading: true, errorMessage: null);
    try {
      final repo = ref.read(driverRepositoryProvider);
      final response = await repo.getActiveRide();

      if (response.success && response.data != null) {
        final rideData = response.data!['ride'] as Map<String, dynamic>?;
        // The server answers with no ride once it was cancelled or finished.
        // copyWith(activeRide: null) would keep the old one, so clear it.
        state = rideData == null
            ? state.copyWith(clearActiveRide: true, isLoading: false)
            : state.copyWith(activeRide: rideData, isLoading: false);
      } else {
        // No answer is not "no ride": keep what we have.
        state = state.copyWith(isLoading: false);
      }
    } catch (e) {
      state = state.copyWith(
        errorMessage: plainErrorMessage(e),
        isLoading: false,
      );
    }
  }

  // ===========================================================================
  // 14. SCHEDULED RIDES
  // ===========================================================================

  /// Put the rides this driver accepted for later back in [acceptedRides]
  /// after a relaunch. Only the ride happening now comes back as the active
  /// ride, so without this a ride accepted for tomorrow would vanish.
  Future<void> restoreAcceptedRides() async {
    try {
      final repo = ref.read(driverRepositoryProvider);
      final response = await repo.getScheduledRides(
        page: 1,
        limit: 50,
        status: 'upcoming',
      );
      if (!response.success || response.data == null) return;
      final rides =
          (response.data!['rides'] as List<dynamic>?)
              ?.whereType<Map<String, dynamic>>()
              .where((r) => r['status'] == 'matched')
              .toList() ??
          [];
      String? idOf(Map<String, dynamic>? r) =>
          (r?['_id'] ?? r?['id'])?.toString();
      final activeId = idOf(state.activeRide);
      final known = {for (final r in state.acceptedRides) idOf(r), activeId};
      final restored = [
        ...state.acceptedRides,
        for (final r in rides)
          if (!known.contains(idOf(r))) r,
      ];
      state = state.copyWith(acceptedRides: restored);
    } catch (_) {
      // Keep what is shown; the next launch tries again.
    }
  }

  /// Fetch upcoming scheduled rides
  Future<void> fetchScheduledRides({
    int page = 1,
    int limit = 20,
    String status = 'upcoming',
  }) async {
    state = state.copyWith(isLoading: true, errorMessage: null);
    try {
      final repo = ref.read(driverRepositoryProvider);
      final response = await repo.getScheduledRides(
        page: page,
        limit: limit,
        status: status,
      );

      if (response.success && response.data != null) {
        final rides =
            (response.data!['rides'] as List<dynamic>?)
                ?.cast<Map<String, dynamic>>() ??
            [];
        state = state.copyWith(scheduledRides: rides, isLoading: false);
      } else {
        state = state.copyWith(isLoading: false);
      }
    } catch (e) {
      state = state.copyWith(
        errorMessage: plainErrorMessage(e),
        isLoading: false,
      );
    }
  }

  // ===========================================================================
  // 15. RIDE HISTORY
  // ===========================================================================

  /// Fetch driver ride history
  Future<void> fetchRideHistory({
    int page = 1,
    int limit = 20,
    String? status,
    DateTime? startDate,
    DateTime? endDate,
  }) async {
    state = state.copyWith(isLoading: true, errorMessage: null);
    try {
      final repo = ref.read(driverRepositoryProvider);
      final response = await repo.getDriverRideHistory(
        page: page,
        limit: limit,
        status: status,
        startDate: startDate,
        endDate: endDate,
      );

      if (response.success && response.data != null) {
        final rides =
            (response.data!['rides'] as List<dynamic>?)
                ?.cast<Map<String, dynamic>>() ??
            [];
        state = state.copyWith(rideHistory: rides, isLoading: false);
      } else {
        state = state.copyWith(isLoading: false);
      }
    } catch (e) {
      state = state.copyWith(
        errorMessage: plainErrorMessage(e),
        isLoading: false,
      );
    }
  }

  // ===========================================================================
  // 16. EARNINGS
  // ===========================================================================

  /// Fetch driver earnings summary
  Future<void> fetchEarnings({DateTime? startDate, DateTime? endDate}) async {
    state = state.copyWith(isLoading: true, errorMessage: null);
    try {
      final repo = ref.read(driverRepositoryProvider);
      final response = await repo.getEarnings(
        startDate: startDate,
        endDate: endDate,
      );

      if (response.success && response.data != null) {
        state = state.copyWith(earnings: response.data, isLoading: false);
      } else {
        state = state.copyWith(
          errorMessage: response.message,
          isLoading: false,
        );
      }
    } catch (e) {
      state = state.copyWith(
        errorMessage: plainErrorMessage(e),
        isLoading: false,
      );
    }
  }

  // ===========================================================================
  // 17. BANK ACCOUNT
  // ===========================================================================

  /// Fetch driver bank account details.
  ///
  /// Returns true when the server answered, with or without an account (no
  /// account leaves [DriverState.bankAccount] null). Returns false when the
  /// fetch failed, so callers can tell "none saved" from "couldn't check".
  Future<bool> fetchBankAccount() async {
    state = state.copyWith(isLoading: true, errorMessage: null);
    try {
      final repo = ref.read(driverRepositoryProvider);
      final response = await repo.getBankAccount();

      if (response.success) {
        state = state.copyWith(
          bankAccount: response.data,
          clearBankAccount: response.data == null,
          isLoading: false,
        );
        return true;
      }
      state = state.copyWith(isLoading: false);
      return false;
    } catch (e) {
      state = state.copyWith(
        errorMessage: plainErrorMessage(e),
        isLoading: false,
      );
      return false;
    }
  }

  /// Update driver bank account
  Future<bool> updateBankAccount({
    required String bankName,
    required String bankCode,
    required String accountNumber,
    required String accountName,
  }) async {
    state = state.copyWith(isLoading: true, errorMessage: null);
    try {
      final repo = ref.read(driverRepositoryProvider);
      final response = await repo.updateBankAccount(
        bankName: bankName,
        bankCode: bankCode,
        accountNumber: accountNumber,
        accountName: accountName,
      );

      if (response.success && response.data != null) {
        state = state.copyWith(bankAccount: response.data, isLoading: false);
        return true;
      } else {
        state = state.copyWith(
          errorMessage: response.message,
          isLoading: false,
        );
        return false;
      }
    } catch (e) {
      state = state.copyWith(
        errorMessage: plainErrorMessage(e),
        isLoading: false,
      );
      return false;
    }
  }

  /// Fetch list of supported banks
  Future<void> fetchBankList() async {
    try {
      final repo = ref.read(driverRepositoryProvider);
      final response = await repo.getBankList();

      if (response.success && response.data != null) {
        state = state.copyWith(bankList: response.data);
      }
    } catch (e) {
      debugPrint('Error fetching bank list: $e');
    }
  }

  /// Verify bank account number
  Future<Map<String, dynamic>?> verifyBankAccount({
    required String bankCode,
    required String accountNumber,
  }) async {
    try {
      final repo = ref.read(driverRepositoryProvider);
      final response = await repo.verifyBankAccount(
        bankCode: bankCode,
        accountNumber: accountNumber,
      );

      if (response.success && response.data != null) {
        return response.data;
      }
      return null;
    } catch (e) {
      debugPrint('Error verifying bank account: $e');
      return null;
    }
  }

  // ===========================================================================
  // UTILITY
  // ===========================================================================

  /// Clear all state and stop background work
  void clearState() {
    _stopLocationTracking();
    _stopNearbyRidesPolling();
    state = DriverState();
  }

  /// Clear any error message
  void clearError() {
    state = state.copyWith(errorMessage: null);
  }

  /// Delete driver account
  Future<bool> deleteAccount({String? reason}) async {
    state = state.copyWith(isLoading: true, errorMessage: null);

    try {
      final repo = ref.read(driverRepositoryProvider);
      final response = await repo.deleteAccount(reason: reason);

      if (response.success) {
        clearState();
        return true;
      } else {
        state = state.copyWith(
          errorMessage: response.message ?? 'Failed to delete account',
          isLoading: false,
        );
        return false;
      }
    } catch (e) {
      state = state.copyWith(
        errorMessage: plainErrorMessage(e),
        isLoading: false,
      );
      return false;
    }
  }
}

// =============================================================================
// PROVIDER
// =============================================================================

final driverNotifierProvider =
    StateNotifierProvider<DriverNotifier, DriverState>((ref) {
      return DriverNotifier(ref);
    });
