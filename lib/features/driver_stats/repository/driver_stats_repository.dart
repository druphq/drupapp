import 'package:drup/data/api/api_routes.dart';
import 'package:drup/data/api/api_service.dart';
import 'package:drup/features/driver_stats/model/driver_stats.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Why stats could not be read, in plain words ready to show.
class DriverStatsException implements Exception {
  const DriverStatsException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// Reads the signed in driver's own stats (drupapp spec 0013).
class DriverStatsRepository {
  DriverStatsRepository({ApiService? apiService})
    : _apiService = apiService ?? ApiService();

  final ApiService _apiService;

  /// An older server has no stats endpoint and answers 404 (AC-3).
  static const notAvailableYet =
      "Your stats aren't available yet. Please try again later.";
  static const couldNotLoad =
      "We couldn't load your stats. Please check your connection and try again.";

  /// The stats for [period], or a [DriverStatsException] with a plain message.
  Future<DriverStats> fetch(StatsPeriod period) async {
    final response = await _apiService.get<Map<String, dynamic>>(
      ApiRoutes.driverStats,
      queryParameters: {'period': period.apiValue},
      noCache: true,
    );
    if (response.statusCode == 404) {
      throw const DriverStatsException(notAvailableYet);
    }
    final data = response.data?['data'];
    if (!response.success || data is! Map) {
      // A refusal (4xx) keeps the server's own plain sentence; a server
      // failure, no connection or an answer we can't read gets ours.
      final status = response.statusCode ?? 0;
      final refused = !response.success && status >= 400 && status < 500;
      throw DriverStatsException(
        refused
            ? plainServerMessage(response.message, couldNotLoad)
            : couldNotLoad,
      );
    }
    return DriverStats.fromJson(Map<String, dynamic>.from(data), period);
  }
}

final driverStatsRepositoryProvider = Provider<DriverStatsRepository>(
  (ref) => DriverStatsRepository(),
);
