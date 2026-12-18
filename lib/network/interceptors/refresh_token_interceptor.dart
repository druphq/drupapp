import 'dart:async';
import 'package:dio/dio.dart';
import 'package:drup/data/api/api_routes.dart';
import 'package:flutter/foundation.dart';
import 'package:drup/core/cache/cache_manager.dart';

/// What happened when asking the server for a new access token.
enum RefreshOutcome {
  /// A new token was issued and stored.
  refreshed,

  /// The server answered 401/403 (or there is no refresh token): the session
  /// is over.
  rejected,

  /// No usable answer (timeout, no connection, server fault): the session may
  /// still be fine, so nothing is cleared.
  failed,
}

/// Interceptor that handles token refresh when receiving 401 responses.
///
/// Tokens are cleared, and [onTokenExpired] called, only when the refresh call
/// itself is answered with 401 or 403. A timeout or lost connection keeps the
/// tokens and fails just that request.
class RefreshTokenInterceptor extends Interceptor {
  final Dio _dio;
  final CacheManager _cacheManager;
  final String _baseUrl;
  final VoidCallback? onTokenExpired;
  final Dio Function()? _refreshDioFactory;

  /// Storage keys for tokens
  static const String accessTokenKey = 'access_token';
  static const String refreshTokenKey = 'refresh_token';

  /// Marks a request that was already retried with a new token, so a second
  /// 401 on it does not start another refresh.
  static const String _retriedKey = 'authRetried';

  /// Shared by every request that hits 401 while one refresh is running.
  Completer<String?>? _refreshCompleter;

  RefreshTokenInterceptor({
    required Dio dio,
    required String baseUrl,
    CacheManager? cacheManager,
    this.onTokenExpired,
    Dio Function()? refreshDioFactory,
  }) : _dio = dio,
       _baseUrl = baseUrl,
       _cacheManager = cacheManager ?? CacheManager.instance,
       _refreshDioFactory = refreshDioFactory;

  @override
  void onError(DioException err, ErrorInterceptorHandler handler) async {
    if (err.response?.statusCode != 401 ||
        _isAuthEndpoint(err.requestOptions.path) ||
        err.requestOptions.extra[_retriedKey] == true) {
      return handler.next(err);
    }

    // A refresh is already running: wait for its answer.
    final running = _refreshCompleter;
    if (running != null && !running.isCompleted) {
      final token = await running.future;
      if (token == null) return handler.next(err);
      return _retry(err, token, handler);
    }

    final completer = _refreshCompleter = Completer<String?>();
    String? token;
    try {
      final (outcome, newToken) = await _refreshToken();
      switch (outcome) {
        case RefreshOutcome.refreshed:
          token = newToken;
        case RefreshOutcome.rejected:
          await _clearTokens();
          onTokenExpired?.call();
        case RefreshOutcome.failed:
          break;
      }
    } finally {
      completer.complete(token);
      _refreshCompleter = null;
    }

    if (token == null) return handler.next(err);
    return _retry(err, token, handler);
  }

  /// Send the original request again with the new token. Whatever it answers,
  /// including another 4xx, goes back to the caller as that request's own
  /// result; it never counts as a refresh failure.
  Future<void> _retry(
    DioException err,
    String token,
    ErrorInterceptorHandler handler,
  ) async {
    final options = err.requestOptions;
    options.extra[_retriedKey] = true;
    options.headers['Authorization'] = 'Bearer $token';
    try {
      handler.resolve(await _dio.fetch<dynamic>(options));
    } on DioException catch (e) {
      handler.next(e);
    } catch (_) {
      handler.next(err);
    }
  }

  /// Ask the server for a new access token using the stored refresh token.
  Future<(RefreshOutcome, String?)> _refreshToken() async {
    try {
      final refreshToken = await _cacheManager.getPref(refreshTokenKey);

      if (refreshToken == null || refreshToken.toString().isEmpty) {
        debugPrint('No refresh token available');
        return (RefreshOutcome.rejected, null);
      }

      // Create a new Dio instance to avoid interceptor loops
      final refreshDio =
          _refreshDioFactory?.call() ??
          Dio(
            BaseOptions(
              baseUrl: _baseUrl,
              connectTimeout: const Duration(seconds: 30),
              receiveTimeout: const Duration(seconds: 30),
            ),
          );

      final response = await refreshDio.post(
        ApiRoutes.refreshToken,
        data: {'refreshToken': refreshToken},
      );

      final body = response.data;
      final data = body is Map ? body['data'] : null;
      final newAccessToken = data is Map ? data['token'] as String? : null;
      final newRefreshToken =
          data is Map ? data['refreshToken'] as String? : null;

      if (newAccessToken == null) return (RefreshOutcome.failed, null);

      await _cacheManager.storePref(accessTokenKey, newAccessToken);
      if (newRefreshToken != null) {
        await _cacheManager.storePref(refreshTokenKey, newRefreshToken);
      }
      return (RefreshOutcome.refreshed, newAccessToken);
    } on DioException catch (e) {
      final status = e.response?.statusCode;
      debugPrint('Token refresh failed: ${e.type} $status');
      if (status == 401 || status == 403) {
        return (RefreshOutcome.rejected, null);
      }
      return (RefreshOutcome.failed, null);
    } catch (e) {
      debugPrint('Error refreshing token: $e');
      return (RefreshOutcome.failed, null);
    }
  }

  /// Clear stored tokens
  Future<void> _clearTokens() async {
    await _cacheManager.clearPref(accessTokenKey);
    await _cacheManager.clearPref(refreshTokenKey);
  }

  /// Sign in, code and refresh calls are never refreshed: a 401 there is the
  /// answer, not an expired session.
  bool _isAuthEndpoint(String path) => path.contains('/auth/');
}
