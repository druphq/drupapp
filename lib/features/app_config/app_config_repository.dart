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
  Future<bool> multiStopDeliveries() async {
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
      return data is Map && data['multiStopDeliveries'] == true;
    } catch (e) {
      debugPrint('App config read failed: $e');
      return false;
    }
  }
}

final appConfigRepositoryProvider = Provider<AppConfigRepository>(
  (ref) => AppConfigRepository(),
);
