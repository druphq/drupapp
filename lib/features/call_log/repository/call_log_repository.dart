import 'dart:async';

import 'package:drup/data/api/api_routes.dart';
import 'package:drup/data/api/api_service.dart';
import 'package:drup/features/call_log/model/call_log_entry.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Reads the call log and its missed count (drupapp spec 0010, AC-18 to
/// AC-21).
class CallLogRepository {
  CallLogRepository({ApiService? apiService})
    : _apiService = apiService ?? ApiService();

  final ApiService _apiService;

  /// One page, newest first; [missed] for the Missed tab. Null when it could
  /// not be read, so the screen says so in plain words (AC-21).
  Future<CallLogPage?> page({bool missed = false, String? before}) async {
    try {
      final response = await _apiService.get<Map<String, dynamic>>(
        ApiRoutes.callLog,
        queryParameters: {
          'filter': missed ? 'missed' : 'all',
          'before': ?before,
          'limit': '20',
        },
        noCache: true,
      );
      final body = response.data;
      final data = response.success && body != null ? body['data'] : null;
      if (data is! Map) return null;
      return CallLogPage(
        ((data['calls'] as List?) ?? const [])
            .whereType<Map>()
            .map((c) => CallLogEntry.fromJson(Map<String, dynamic>.from(c)))
            .toList(),
        data['nextBefore']?.toString(),
      );
    } catch (e) {
      debugPrint('CallLogRepository: page: $e');
      return null;
    }
  }

  /// Unseen missed calls for the menu badge; zero on any failure.
  Future<int> missedCount() async {
    try {
      final response = await _apiService.get<Map<String, dynamic>>(
        ApiRoutes.callsMissedCount,
        noCache: true,
      );
      final data = response.data?['data'];
      return data is Map ? (data['count'] as num?)?.toInt() ?? 0 : 0;
    } catch (e) {
      debugPrint('CallLogRepository: missed count: $e');
      return 0;
    }
  }

  /// Opening the Calls screen marks every missed call seen (AC-18).
  Future<void> markAllSeen() async {
    try {
      await _apiService.post<Map<String, dynamic>>(ApiRoutes.callsSeen);
    } catch (e) {
      debugPrint('CallLogRepository: seen: $e');
    }
  }
}

final callLogRepositoryProvider = Provider<CallLogRepository>(
  (ref) => CallLogRepository(),
);
