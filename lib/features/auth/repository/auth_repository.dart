import 'dart:async';

import 'package:drup/core/cache/cache_manager.dart';
import 'package:drup/data/api/api_routes.dart';
import 'package:drup/features/auth/model/auth.dart';
import 'package:drup/features/auth/services/sms_code_reader.dart';
import 'package:drup/features/passenger/model/user.dart';
import 'package:drup/data/api/api_service.dart';
import 'package:flutter/foundation.dart';

/// Repository handling all authentication operations
class AuthRepository {
  final ApiService _apiService;
  final CacheManager _cacheManager;
  final SmsCodeReader _smsReader;

  /// Storage keys
  static const String accessTokenKey = 'access_token';
  static const String refreshTokenKey = 'refresh_token';
  static const String userKey = 'current_user';

  /// The unsent driver application (spec 0003). It holds personal details,
  /// so it goes with the rest of the signed in data.
  static const String applicationDraftKey = 'driver_application_draft';

  AuthRepository({
    ApiService? apiService,
    CacheManager? cacheManager,
    SmsCodeReader? smsReader,
  }) : _apiService = apiService ?? ApiService(),
       _cacheManager = cacheManager ?? CacheManager.instance,
       _smsReader = smsReader ?? SmsCodeReader.instance;

  /// Request a sign in code by SMS. Every caller (sign in, Resend) comes
  /// through here, so this also starts reading the code from the text on
  /// Android (spec 0008): zero tap when the server adds our hash, else the
  /// one tap prompt.
  Future<ApiResponse<SignInResponse>> signIn(SignInRequest request) async {
    final hash = await _smsReader.appHash();
    if (hash != null) _smsReader.startZeroTap();

    final response = await _apiService.post<Map<String, dynamic>>(
      ApiRoutes.signIn,
      data: request.withAppHash(hash).toJson(),
    );

    if (response.success && response.data != null) {
      final data = response.data!['data'] as Map<String, dynamic>?;
      if (data != null) {
        final signIn = SignInResponse.fromJson(data);
        if (!signIn.smsAutofill) _smsReader.useOneTap();
        return ApiResponse.success(
          data: signIn,
          message: response.message,
          statusCode: response.statusCode,
        );
      }
    }

    // No code was sent, so there's nothing to read.
    unawaited(_smsReader.stop());
    return ApiResponse.failure(
      message: response.message ?? 'Failed to send OTP',
      statusCode: response.statusCode,
    );
  }

  /// Verify OTP and get auth tokens
  Future<ApiResponse<VerifyOtpResponse>> verifyOtp(
    VerifyOtpRequest request,
  ) async {
    final fcmToken = await _apiService.getFcmToken();

    final response = await _apiService.post<Map<String, dynamic>>(
      ApiRoutes.verifyOtp,
      data: request.toJson()
        ..addAll({if (fcmToken != null) 'deviceToken': fcmToken}),
    );

    if (response.success && response.data != null) {
      final data = response.data!['data'] as Map<String, dynamic>?;
      if (data != null) {
        final verifyResponse = VerifyOtpResponse.fromJson(data);

        // Store tokens and user
        await storeAuthData(
          accessToken: verifyResponse.token,
          refreshToken: verifyResponse.refreshToken,
          user: verifyResponse.user,
        );

        return ApiResponse.success(
          data: verifyResponse,
          message: response.message,
          statusCode: response.statusCode,
        );
      }
    }

    return ApiResponse.failure(
      message: response.message ?? 'Failed to verify OTP',
      statusCode: response.statusCode,
    );
  }

  /// Tell the server which phone to send this rider's pushes to. Sign in
  /// replies already carry the token, so this covers a missing permission at
  /// that moment and sessions restored on relaunch. Never throws.
  Future<void> registerDeviceToken() async {
    try {
      final token = await _apiService.getFcmToken();
      if (token == null || token.isEmpty) return;
      await _apiService.patch(
        ApiRoutes.deviceToken,
        data: {
          'deviceToken': token,
          'deviceType': defaultTargetPlatform == TargetPlatform.iOS
              ? 'ios'
              : 'android',
        },
      );
    } catch (e) {
      debugPrint('Could not register the push token: $e');
    }
  }

  /// Authenticates Google account. Phone verification still required.
  Future<ApiResponse<GoogleSignInResponse>> googleSignIn(
    GoogleSignInRequest request,
  ) async {
    final fcmToken = await _apiService.getFcmToken();

    final response = await _apiService.post<Map<String, dynamic>>(
      ApiRoutes.googleSignIn,
      data: request.toJson()
        ..addAll({if (fcmToken != null) 'deviceToken': fcmToken}),
    );

    if (response.success && response.data != null) {
      final data = response.data!['data'] as Map<String, dynamic>?;
      if (data != null) {
        return ApiResponse.success(
          data: GoogleSignInResponse.fromJson(data),
          message: response.message,
          statusCode: response.statusCode,
        );
      }
    }

    return ApiResponse.failure(
      message: response.message ?? 'Google sign-in failed',
      statusCode: response.statusCode,
    );
  }

  /// Call after Google Step 1 + Phone OTP verification.
  Future<ApiResponse<GoogleCompleteResponse>> googleComplete(
    GoogleCompleteRequest request,
  ) async {
    final fcmToken = await _apiService.getFcmToken();

    final response = await _apiService.post<Map<String, dynamic>>(
      ApiRoutes.googleComplete,
      data: request.toJson()
        ..addAll({if (fcmToken != null) 'deviceToken': fcmToken}),
    );

    if (response.success && response.data != null) {
      final data = response.data!['data'] as Map<String, dynamic>?;
      if (data != null) {
        final completeResponse = GoogleCompleteResponse.fromJson(data);

        // Store tokens and user
        await storeAuthData(
          accessToken: completeResponse.token,
          refreshToken: completeResponse.refreshToken,
          user: completeResponse.user,
        );

        return ApiResponse.success(
          data: completeResponse,
          message: response.message,
          statusCode: response.statusCode,
        );
      }
    }

    return ApiResponse.failure(
      message: response.message ?? 'Google sign-in completion failed',
      statusCode: response.statusCode,
    );
  }

  /// Used when access token expires.
  Future<ApiResponse<RefreshTokenResponse>> refreshToken() async {
    final storedRefreshToken = await _cacheManager.getPref(refreshTokenKey);

    if (storedRefreshToken == null) {
      return ApiResponse.failure(
        message: 'No refresh token available',
        statusCode: 401,
      );
    }

    final request = RefreshTokenRequest(
      refreshToken: storedRefreshToken.toString(),
    );

    final response = await _apiService.post<Map<String, dynamic>>(
      ApiRoutes.refreshToken,
      data: request.toJson(),
    );

    if (response.success && response.data != null) {
      final data = response.data!['data'] as Map<String, dynamic>?;
      if (data != null) {
        final refreshResponse = RefreshTokenResponse.fromJson(data);

        // Store new tokens
        await _cacheManager.storePref(accessTokenKey, refreshResponse.token);
        await _cacheManager.storePref(
          refreshTokenKey,
          refreshResponse.refreshToken,
        );

        return ApiResponse.success(
          data: refreshResponse,
          message: response.message,
          statusCode: response.statusCode,
        );
      }
    }

    return ApiResponse.failure(
      message: response.message ?? 'Failed to refresh token',
      statusCode: response.statusCode,
    );
  }

  /// Logout and invalidate refresh token
  Future<ApiResponse<void>> logout() async {
    final storedRefreshToken = await _cacheManager.getPref(refreshTokenKey);

    if (storedRefreshToken != null) {
      String? pushToken;
      try {
        pushToken = await _apiService.getFcmToken().timeout(
          const Duration(seconds: 3),
        );
      } catch (_) {
        // No token in time: sign out anyway.
      }
      final request = LogoutRequest(
        refreshToken: storedRefreshToken.toString(),
        deviceToken: pushToken,
      );

      await _apiService.post(ApiRoutes.logout, data: request.toJson());
    }

    // Clear local auth data
    await _clearAuthData();

    return ApiResponse.success(message: 'Logged out successfully');
  }

  /// Update user profile. On success, `meta['emailVerificationSent']` says whether the
  /// server already emailed a verification code, so callers never ask for a second one.
  Future<ApiResponse<User>> updateProfile(User user) async {
    final response = await _apiService.patch<Map<String, dynamic>>(
      ApiRoutes.updateProfile,
      data: {
        'firstName': user.firstName,
        'lastName': user.lastName,
        if (user.email != null) 'email': user.email,
        if (user.phone != null) 'phone': user.phone,
      },
    );

    if (response.success && response.data != null) {
      final data = response.data!['data'] as Map<String, dynamic>?;
      if (data != null) {
        final userData = data['user'] as Map<String, dynamic>?;
        if (userData != null) {
          final updatedUser = User.fromJson(userData);
          // Update cached user
          await updateCachedUser(updatedUser);

          return ApiResponse.success(
            data: updatedUser,
            message: response.message,
            statusCode: response.statusCode,
            // The server already emailed a code when this save added or changed the email
            meta: {
              'emailVerificationSent': data['emailVerificationSent'] == true,
            },
          );
        }
      }
    }

    return ApiResponse.failure(
      message: response.message ?? 'Failed to update profile',
      statusCode: response.statusCode,
    );
  }

  /// Resend email verification OTP
  Future<ApiResponse<void>> resendEmailVerification() async {
    final response = await _apiService.post(ApiRoutes.resendEmailVerification);

    return ApiResponse(
      success: response.success,
      message: response.message ?? 'Email verification sent',
      statusCode: response.statusCode,
    );
  }

  /// Verify email with OTP
  Future<ApiResponse<User>> verifyEmail(VerifyEmailRequest request) async {
    final response = await _apiService.post<Map<String, dynamic>>(
      ApiRoutes.verifyEmail,
      data: request.toJson(),
    );

    if (response.success && response.data != null) {
      final data = response.data!['data'] as Map<String, dynamic>?;
      final userData = data?['user'] as Map<String, dynamic>?;
      if (userData != null) {
        final user = User.fromJson(userData);
        // Update cached user with verified email status
        await updateCachedUser(user);

        return ApiResponse.success(
          data: user,
          message: response.message,
          statusCode: response.statusCode,
        );
      }
    }

    return ApiResponse.failure(
      message: response.message ?? 'Failed to verify email',
      statusCode: response.statusCode,
    );
  }

  /// Store authentication data locally

  Future<void> storeAuthData({
    required String accessToken,
    required String refreshToken,
    required User user,
  }) async {
    await _cacheManager.storePref(accessTokenKey, accessToken);
    await _cacheManager.storePref(refreshTokenKey, refreshToken);
    await _cacheManager.storeObject(userKey, user.toJson());

    debugPrint('Auth data stored successfully');
  }

  /// Forget the signed in session on this phone (tokens and cached user).
  Future<void> clearLocalSession() => _clearAuthData();

  /// Clear authentication data
  Future<void> _clearAuthData() async {
    await _cacheManager.clearPref(accessTokenKey);
    await _cacheManager.clearPref(refreshTokenKey);
    await _cacheManager.clearPref(userKey);
    await _cacheManager.clearPref(applicationDraftKey);

    debugPrint('Auth data cleared');
  }

  /// Get stored access token
  Future<String?> getAccessToken() async {
    final token = await _cacheManager.getPref(accessTokenKey);
    return token?.toString();
  }

  /// Get stored refresh token
  Future<String?> getRefreshToken() async {
    final token = await _cacheManager.getPref(refreshTokenKey);
    return token?.toString();
  }

  /// Get current user from cache
  Future<User?> getCurrentUser() async {
    final userData = await _cacheManager.getObject(userKey);
    if (userData != null) {
      try {
        return User.fromJson(userData);
      } catch (e) {
        debugPrint('Error parsing cached user: $e');
        return null;
      }
    }
    return null;
  }

  /// Check if user is authenticated
  Future<bool> isAuthenticated() async {
    final token = await getAccessToken();
    return token != null && token.isNotEmpty;
  }

  /// Update cached user
  Future<void> updateCachedUser(User user) async {
    await _cacheManager.storeObject(userKey, user.toJson());
  }
}
