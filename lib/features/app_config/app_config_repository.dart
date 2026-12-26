import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/api/api_routes.dart';
import '../../data/api/api_service.dart';

/// Reads the server switches the app may act on (spec 0007, AC-1).
class AppConfigRepository {
  AppConfigRepository({ApiService? apiService})
    : _apiService = apiService ?? ApiService();

  final ApiService _apiService;

  /// Whether senders may add stops. Read fresh each time, never cached, so an
  /// admin's change shows the next time the screen opens. False while it
  /// can't be read, so a sender is never offered what the server refuses.
  Future<bool> multiStopDeliveries() => _flag('multiStopDeliveries');

  /// Whether the in app Call button may show (spec 0009, AC-1). Read fresh
  /// and false while loading or on any error, like [multiStopDeliveries].
  Future<bool> audioCalls() => _flag('audioCalls');

  /// Whether group calls on shared rides may show (drupapp spec 0010, AC-1).
  /// They also need [audioCalls]. Read fresh, false while loading or on error.
  Future<bool> groupCalls() => _flag('groupCalls');

  /// Whether in app chat may show (drupapp spec 0012, AC-1). Read fresh and
  /// false while loading or on any error, like [audioCalls].
  Future<bool> chat() => _flag('chat');

  /// Whether group chat on shared rides may show (drupapp spec 0012, AC-1).
  /// It also needs [chat]. Read fresh, false while loading or on error.
  Future<bool> groupChat() => _flag('groupChat');

  Future<bool> _flag(String field) async {
    try {
      final response = await _apiService.get<Map<String, dynamic>>(
        ApiRoutes.appConfig,
        noCache: true,
      );
      final body = response.data;
      if (!response.success || body == null || body['success'] != true) {
        return false;
      }
      final data = body['data'];
      return data is Map && data[field] == true;
    } catch (e) {
      debugPrint('App config read failed: $e');
      return false;
    }
  }
}

final appConfigRepositoryProvider = Provider<AppConfigRepository>(
  (ref) => AppConfigRepository(),
);

/// The calls switch, read once each time a ride screen with a Call button
/// opens: it is dropped when the last such screen closes, so the next one
/// reads it again (spec 0009, AC-1).
final audioCallsEnabledProvider = FutureProvider.autoDispose<bool>(
  (ref) => ref.watch(appConfigRepositoryProvider).audioCalls(),
);

/// Both switches group calls need, read each time the trip screen opens
/// (drupapp spec 0010, AC-1): false while either loads, fails or is off.
final groupCallsEnabledProvider = FutureProvider.autoDispose<bool>((ref) async {
  final repository = ref.watch(appConfigRepositoryProvider);
  final results = await Future.wait([
    repository.audioCalls(),
    repository.groupCalls(),
  ]);
  return results.every((on) => on);
});

/// The chat switch, read once each time a ride screen with a Chat button or
/// a chat opens: it is dropped when the last such screen closes, so the next
/// one reads it again (drupapp spec 0012, AC-1). False while it loads, fails
/// or is off.
final chatEnabledProvider = FutureProvider.autoDispose<bool>(
  (ref) => ref.watch(appConfigRepositoryProvider).chat(),
);

/// Both switches group chat needs, read each time the trip screen or a chat
/// opens (drupapp spec 0012, AC-1): false while either loads, fails or is
/// off.
final groupChatEnabledProvider = FutureProvider.autoDispose<bool>((ref) async {
  final repository = ref.watch(appConfigRepositoryProvider);
  final results = await Future.wait([
    repository.chat(),
    repository.groupChat(),
  ]);
  return results.every((on) => on);
});
