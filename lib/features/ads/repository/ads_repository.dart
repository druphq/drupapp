import 'package:flutter/foundation.dart';

import '../../../data/api/api_routes.dart';
import '../../../data/api/api_service.dart';
import '../model/ad.dart';

/// Reads the live ads for the signed in person's mode (spec 0010, AC-9).
class AdsRepository {
  AdsRepository({ApiService? apiService})
    : _apiService = apiService ?? ApiService();

  final ApiService _apiService;

  /// The live ads, an empty list when there are none or ads are switched
  /// off, or null when the fetch failed (offline, a server error, or an answer
  /// we do not understand). A failure never reaches the person: the caller
  /// keeps what it had and tries again later (spec 0010, AC-16).
  Future<List<Ad>?> fetchLiveAds() async {
    try {
      final response = await _apiService.get<Map<String, dynamic>>(
        ApiRoutes.ads,
        noCache: true,
      );
      final body = response.data;
      // The API layer reports any 4xx as a success, so read the envelope here.
      if (!response.success || body == null || body['success'] != true) {
        return null;
      }
      final data = body['data'];
      if (data is! Map<String, dynamic>) return null;
      if (data['enabled'] != true) return const [];
      final ads = data['ads'];
      if (ads is! List) return null;
      return ads.map(Ad.tryParse).whereType<Ad>().toList(growable: false);
    } catch (e) {
      debugPrint('Ads fetch failed: $e');
      return null;
    }
  }

  /// Send one batch of view and tap events (spec 0010, AC-18). True only when
  /// the server took it; a refused batch (malformed, or too many this minute)
  /// or a network failure is false, so the caller can retry once.
  Future<bool> sendEvents(List<Map<String, dynamic>> events) async {
    try {
      final response = await _apiService.post<Map<String, dynamic>>(
        ApiRoutes.adEvents,
        data: {'events': events},
      );
      // The API layer reports any 4xx as a success, so read the envelope here.
      return response.success && response.data?['success'] == true;
    } catch (e) {
      debugPrint('Ad events send failed: $e');
      return false;
    }
  }
}
