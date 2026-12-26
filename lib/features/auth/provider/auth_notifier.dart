import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../network/dio_client.dart';
import '../../passenger/model/user.dart';
import '../../../data/services/auth_service.dart';
import '../repository/auth_repository.dart';
import '../model/auth.dart';
import '../../../di/notifiers.dart';
import '../../../di/providers.dart';
import '../../drivers/provider/driver_notifier.dart';
import '../../drivers/provider/identity_notifier.dart';
import '../../chat/provider/chat_sync.dart';

/// Shown on the login screen after the server ended the session.
const sessionEndedMessage = 'Your session has ended. Please sign in again.';

/// Set when the session ended on its own; the login screen shows it once and
/// clears it.
final sessionEndedMessageProvider = StateProvider<String?>((ref) => null);

class AuthNotifier extends StateNotifier<AsyncValue<User?>> {
  final Ref ref;
  final AuthRepository _authRepo = AuthRepository();

  AuthNotifier(this.ref) : super(const AsyncValue.loading()) {
    DioClient.onSessionEnded = _handleSessionEnded;
    _initialize();
  }

  @override
  void dispose() {
    if (DioClient.onSessionEnded == _handleSessionEnded) {
      DioClient.onSessionEnded = null;
    }
    super.dispose();
  }

  /// The server refused the refresh token, so tokens are already cleared.
  /// Sign out here so the router sends the person to login, with a message.
  Future<void> _handleSessionEnded() async {
    if (state.value == null) return; // already signed out
    await _authRepo.clearLocalSession();
    _forgetSignedInPerson();
    ref.read(sessionEndedMessageProvider.notifier).state = sessionEndedMessage;
    state = const AsyncData(null);
    _wipeChats();
  }

  /// Sign out on this phone only, without asking the server (used after the
  /// account was deleted, when its sessions are already gone). The router then
  /// sends the person to the login screen.
  Future<void> signOutLocally() async {
    await _authRepo.clearLocalSession();
    _forgetSignedInPerson();
    state = const AsyncData(null);
    _wipeChats();
  }

  Future<void> _initialize() async {
    // Check for existing authentication
    final isAuth = await _authRepo.isAuthenticated();
    if (isAuth) {
      final user = await _authRepo.getCurrentUser();
      state = AsyncData(user);
      _registerRiderPushToken(user);
    } else {
      state = const AsyncData(null);
    }
  }

  /// Register this phone for pushes after any kind of sign in. Drivers do it
  /// from their home screen through the driver endpoint.
  void _registerRiderPushToken(User? user) {
    if (user == null || user.activeRole == 'driver') return;
    unawaited(_authRepo.registerDeviceToken());
  }

  /// Login with Google
  Future<GoogleSignInResult?> loginWithGoogle() async {
    state = const AsyncLoading();

    final authService = ref.read(authServiceProvider);

    try {
      final result = await authService.loginWithGoogle();

      if (result == null) {
        // User cancelled or failed
        state = const AsyncData(null);
        return null;
      }
      // Return the result for the UI to continue with phone
      // verification
      state = const AsyncData(null);
      return result;
    } catch (e, stack) {
      state = AsyncError(e, stack);
      print('error------>${e}. stackstrack ----> $stack');
      return null;
    }
  }

  /// Request OTP for phone login
  /// Returns true if OTP was sent successfully
  Future<bool> loginWithPhone(String phone) async {
    state = const AsyncLoading();

    try {
      final response = await _authRepo.signIn(
        SignInRequest(phoneNumber: phone),
      );

      if (response.success) {
        // OTP sent successfully, keep loading state
        // UI will navigate to OTP screen
        state = const AsyncData(null);
        return true;
      } else {
        state = AsyncError(
          response.message ?? 'Failed to send OTP',
          StackTrace.current,
        );
        return false;
      }
    } catch (e, stack) {
      state = AsyncError(e, stack);
      return false;
    }
  }

  /// Verify OTP and authenticate user
  Future<bool> verifyOTP(String phone, String otp) async {
    state = const AsyncLoading();

    try {
      final response = await _authRepo.verifyOtp(
        VerifyOtpRequest(phoneNumber: phone, otp: otp),
      );

      if (response.success && response.data != null) {
        // Tokens and user are automatically stored by repository
        state = AsyncData(response.data!.user);
        _registerRiderPushToken(response.data!.user);
        return true;
      } else {
        state = AsyncError(
          response.message ??
              "That code isn't right. Please check it and try again.",
          StackTrace.current,
        );
        return false;
      }
    } catch (e, stack) {
      state = AsyncError(e, stack);
      return false;
    }
  }

  /// Complete Google Sign-In with phone verification
  /// Call after user verifies OTP with Google data
  Future<bool> completeGoogleSignIn({
    required String phone,
    required String otp,
    required GoogleData googleData,
  }) async {
    state = const AsyncLoading();

    try {
      final response = await _authRepo.googleComplete(
        GoogleCompleteRequest(
          phoneNumber: phone,
          otp: otp,
          googleData: googleData,
        ),
      );

      if (response.success && response.data != null) {
        // Tokens and user are automatically stored by repository
        state = AsyncData(response.data!.user);
        _registerRiderPushToken(response.data!.user);
        return true;
      } else {
        state = AsyncError(
          response.message ?? 'Google sign-in completion failed',
          StackTrace.current,
        );
        return false;
      }
    } catch (e, stack) {
      state = AsyncError(e, stack);
      return false;
    }
  }

  /// Logout user and clear all auth data
  Future<void> logout() async {
    try {
      // Logout from API and clear tokens
      await _authRepo.logout();

      // Also sign out from Google
      final authService = ref.read(authServiceProvider);
      await authService.signOutGoogle();

      _forgetSignedInPerson();
      state = const AsyncData(null);
    } catch (e) {
      // Even if API call fails, clear local state
      _forgetSignedInPerson();
      state = const AsyncData(null);
    }
    _wipeChats();
  }

  /// Every chat, message and chat notification leaves the phone with the
  /// person (drupapp spec 0012, AC-7). Runs once they are signed out here.
  void _wipeChats() => unawaited(ref.read(chatWipeProvider)());

  /// Drop everything kept in memory for the person signing out. Otherwise the
  /// next person to sign in saw it, such as the last driver's name in the
  /// driver menu, the last driver's location and ride polling kept running, and
  /// their BVN or NIN status showed.
  void _forgetSignedInPerson() {
    ref.invalidate(userNotifierProvider);
    ref.invalidate(rideNotifierProvider);
    ref.invalidate(driverNotifierProvider);
    // The last driver's BVN or NIN status: last 4 digits, rejection reason
    // and banner (spec 0005).
    ref.invalidate(identityNotifierProvider);
  }

  /// Save the profile. Returns true when the server already emailed a verification
  /// code for a new or changed email. Throws [ProfileUpdateException] with a message a
  /// person can read when the save fails, keeping the signed in user as it was.
  Future<bool> updateProfile(User updatedUser) async {
    final previous = state;
    state = const AsyncLoading();

    final response = await _authRepo.updateProfile(updatedUser);
    if (response.success && response.data != null) {
      state = AsyncData(response.data);
      return response.meta?['emailVerificationSent'] == true;
    }

    state = previous;
    throw ProfileUpdateException(
      response.message ?? "We couldn't save your profile. Please try again.",
    );
  }

  /// Update user state (e.g., after email verification)
  void updateUser(User user) {
    state = AsyncData(user);
  }
}

/// A profile save that failed, with a message a person can read.
class ProfileUpdateException implements Exception {
  /// Creates the exception with the message to show.
  const ProfileUpdateException(this.message);

  /// What went wrong and what to do next, in plain words.
  final String message;

  @override
  String toString() => message;
}

final isDriverMode = Provider<bool>((ref) {
  final authState = ref.watch(authNotifierProvider);
  return authState.maybeWhen(
    data: (user) => user?.isDriver ?? false,
    orElse: () => false,
  );
});

/// The app is in driver mode now: the stored `activeRole`, which flips when
/// the person switches modes. Not [isDriverMode], which is true for anyone
/// whose account can drive, even while they ride as a passenger.
final isInDriverModeProvider = Provider<bool>((ref) {
  final authState = ref.watch(authNotifierProvider);
  return authState.maybeWhen(
    data: (user) => user?.activeRole == 'driver',
    orElse: () => false,
  );
});

// Provider instance
final authNotifierProvider =
    StateNotifierProvider<AuthNotifier, AsyncValue<User?>>((ref) {
      return AuthNotifier(ref);
    });

// Computed providers for convenience
final isLoggedInProvider = Provider<bool>((ref) {
  final authState = ref.watch(authNotifierProvider);
  return authState.maybeWhen(data: (user) => user != null, orElse: () => false);
});

final isDriverProvider = Provider<bool>((ref) {
  final authState = ref.watch(authNotifierProvider);
  return authState.maybeWhen(
    data: (user) => user?.isDriver ?? false,
    orElse: () => false,
  );
});

final currentUserProvider = Provider<User?>((ref) {
  return ref.watch(authNotifierProvider).value;
});
