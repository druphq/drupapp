import 'dart:convert';
import 'package:flutter/rendering.dart';
import 'package:http/http.dart' as http;
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:flutter_polyline_points/flutter_polyline_points.dart';
import '../../core/constants/constants.dart';
import '../../features/passenger/model/location_model.dart';

class GoogleMapsService {
  final String _apiKey = AppConstants.googleMapsApiKey;

  static const _routesUrl =
      'https://routes.googleapis.com/directions/v2:computeRoutes';
  static const _placesBase = 'https://places.googleapis.com/v1';

  /// Fields we read from a Places API (New) place.
  static const _placeFields =
      'id,displayName,formattedAddress,addressComponents,location,types';

  Map<String, String> _headers(String fieldMask) => {
    'Content-Type': 'application/json',
    'X-Goog-Api-Key': _apiKey,
    'X-Goog-FieldMask': fieldMask,
  };

  /// Get driving directions between two locations (Routes API).
  ///
  /// [routingPreference] is sent only when given (the driver's route uses
  /// `TRAFFIC_AWARE`, spec 0006). [timeout] gives up and returns null, which
  /// callers treat as a failed fetch. Besides `distance` (km) and `duration`
  /// (minutes), the result carries the raw `distanceMeters` and
  /// `durationSeconds`.
  Future<Map<String, dynamic>?> getDirections(
    LocationModel origin,
    LocationModel destination, {
    String? routingPreference,
    Duration? timeout,
  }) async {
    try {
      Map<String, dynamic> waypoint(LocationModel l) => {
        'location': {
          'latLng': {'latitude': l.latitude, 'longitude': l.longitude},
        },
      };

      final request = http.post(
        Uri.parse(_routesUrl),
        headers: _headers(
          'routes.distanceMeters,routes.duration,routes.polyline.encodedPolyline',
        ),
        body: json.encode({
          'origin': waypoint(origin),
          'destination': waypoint(destination),
          'travelMode': 'DRIVE',
          'routingPreference': ?routingPreference,
        }),
      );
      final response = timeout == null
          ? await request
          : await request.timeout(timeout);

      if (response.statusCode != 200) {
        debugPrint('Routes API error ${response.statusCode}: ${response.body}');
        return null;
      }

      final routes = json.decode(response.body)['routes'] as List?;
      if (routes == null || routes.isEmpty) return null;
      final route = routes[0];

      // Duration comes back as a string like "1234s".
      final seconds =
          int.tryParse(
            (route['duration'] ?? '0s').toString().replaceAll('s', ''),
          ) ??
          0;

      final meters = (route['distanceMeters'] ?? 0) as num;
      return {
        'distance': meters / 1000, // km
        'duration': seconds / 60, // minutes
        'distanceMeters': meters.toInt(),
        'durationSeconds': seconds,
        'polylinePoints': route['polyline']?['encodedPolyline'],
      };
    } catch (e) {
      debugPrint('Error getting directions: $e');
      return null;
    }
  }

  /// Decode polyline to list of LatLng
  List<LatLng> decodePolyline(String encodedPolyline) {
    try {
      List<PointLatLng> result = PolylinePoints.decodePolyline(encodedPolyline);
      return result
          .map((point) => LatLng(point.latitude, point.longitude))
          .toList();
    } catch (e) {
      debugPrint('Error decoding polyline: $e');
      return [];
    }
  }

  /// Get address from coordinates (Reverse Geocoding)
  Future<String?> getAddressFromCoordinates(LocationModel location) async {
    try {
      final url = Uri.parse(
        'https://maps.googleapis.com/maps/api/geocode/json?'
        'latlng=${location.latitude},${location.longitude}&'
        'key=$_apiKey',
      );

      final response = await http.get(url);

      if (response.statusCode == 200) {
        final data = json.decode(response.body);

        if (data['status'] == 'OK' && data['results'].isNotEmpty) {
          return data['results'][0]['formatted_address'] as String;
        }
      }
      return null;
    } catch (e) {
      debugPrint('Error getting address: $e');
      return null;
    }
  }

  /// Get detailed location info (name + address) from coordinates
  Future<Map<String, String?>> getLocationDetails(
    LocationModel location,
  ) async {
    try {
      final url = Uri.parse(
        'https://maps.googleapis.com/maps/api/geocode/json?'
        'latlng=${location.latitude},${location.longitude}&'
        'key=$_apiKey',
      );

      final response = await http.get(url);

      if (response.statusCode == 200) {
        final data = json.decode(response.body);

        if (data['status'] == 'OK' && data['results'].isNotEmpty) {
          return placeNameFromGeocode(data['results'] as List);
        }
      }
      return {'name': null, 'address': null};
    } catch (e) {
      debugPrint('Error getting location details: $e');
      return {'name': null, 'address': null};
    }
  }

  /// Text Search (Places API New). Returns raw place objects.
  Future<List<Map<String, dynamic>>> _textSearch(
    String query, {
    String? includedType,
    int pageSize = 20,
  }) async {
    final response = await http.post(
      Uri.parse('$_placesBase/places:searchText'),
      headers: _headers(
        _placeFields.split(',').map((f) => 'places.$f').join(','),
      ),
      body: json.encode({
        'textQuery': query,
        'regionCode': 'ng',
        'pageSize': pageSize,
        if (includedType != null) ...{
          'includedType': includedType,
          'strictTypeFiltering': true,
        },
      }),
    );

    if (response.statusCode != 200) {
      debugPrint(
        'Places text search error ${response.statusCode}: ${response.body}',
      );
      return [];
    }
    final places = json.decode(response.body)['places'] as List?;
    return places?.cast<Map<String, dynamic>>() ?? [];
  }

  /// Convert a Places API (New) place into the map shape the app uses.
  Map<String, dynamic> _toResult(Map<String, dynamic> place) {
    final types = (place['types'] as List?) ?? const [];
    return {
      'name': place['displayName']?['text'],
      'address': normalizeAddressComponents(
        (place['addressComponents'] as List?) ?? const [],
      ),
      'latitude': place['location']?['latitude'],
      'longitude': place['location']?['longitude'],
      'placeId': place['id'],
      'type': types.contains('airport') ? 'airport' : 'address',
    };
  }

  /// Search places by query
  Future<List<Map<String, dynamic>>> searchPlaces(String query) async {
    try {
      final places = await _textSearch(query);
      return places
          .map(
            (place) => {
              'name': place['displayName']?['text'],
              'address': place['formattedAddress'],
              'latitude': place['location']?['latitude'],
              'longitude': place['location']?['longitude'],
            },
          )
          .toList();
    } catch (e) {
      debugPrint('Error searching places: $e');
      return [];
    }
  }

  /// Search for places in Nigeria using Autocomplete (Places API New)
  Future<List<Map<String, dynamic>>> searchNigerianAddresses(
    String query, {
    LocationModel? userLocation,
  }) async {
    try {
      if (query.trim().isEmpty) return [];

      final body = <String, dynamic>{
        'input': query,
        'includedRegionCodes': ['ng'],
        // Bias results within 50km of the user (improves relevance)
        if (userLocation != null)
          'locationBias': {
            'circle': {
              'center': {
                'latitude': userLocation.latitude,
                'longitude': userLocation.longitude,
              },
              'radius': 50000.0,
            },
          },
      };

      final response = await http.post(
        Uri.parse('$_placesBase/places:autocomplete'),
        headers: _headers('suggestions.placePrediction.placeId'),
        body: json.encode(body),
      );

      if (response.statusCode != 200) {
        debugPrint(
          'Places autocomplete error ${response.statusCode}: ${response.body}',
        );
        return [];
      }

      final suggestions =
          (json.decode(response.body)['suggestions'] as List?) ?? const [];
      final placeIds = suggestions
          .map((s) => s['placePrediction']?['placeId'] as String?)
          .whereType<String>();

      // Fetch place details for all predictions concurrently
      final detailsResults = await Future.wait(placeIds.map(_getPlaceDetails));
      return detailsResults.whereType<Map<String, dynamic>>().toList();
    } catch (e, stackTrace) {
      debugPrint('Error searching Nigerian addresses: $e\n$stackTrace');
      return [];
    }
  }

  /// Search for airports in Nigeria only
  Future<List<Map<String, dynamic>>> searchNigerianAirports(
    String query,
  ) async {
    try {
      final searchQuery = query.isEmpty
          ? 'airport Nigeria'
          : '$query airport Nigeria';
      final places = await _textSearch(
        searchQuery,
        includedType: 'airport',
        pageSize: 5,
      );
      return places.map(_toResult).toList();
    } catch (e, stackTrace) {
      debugPrint('Error searching Nigerian airports: $e\n$stackTrace');
      return [];
    }
  }

  /// Load all Nigerian airports
  Future<List<Map<String, dynamic>>> loadNigerianAirports() async {
    try {
      final places = await _textSearch(
        'airport Nigeria',
        includedType: 'airport',
      );
      return places.map(_toResult).toList();
    } catch (e, stackTrace) {
      debugPrint('Error loading Nigerian airports: $e\n$stackTrace');
      return [];
    }
  }

  /// Get detailed information for a place (Place Details, Places API New)
  Future<Map<String, dynamic>?> _getPlaceDetails(String placeId) async {
    try {
      final response = await http.get(
        Uri.parse('$_placesBase/places/$placeId'),
        headers: _headers(_placeFields),
      );

      if (response.statusCode != 200) {
        debugPrint(
          'Place details error ${response.statusCode}: ${response.body}',
        );
        return null;
      }
      return _toResult(json.decode(response.body) as Map<String, dynamic>);
    } catch (e) {
      debugPrint('Error fetching place details for $placeId: $e');
      return null;
    }
  }

  /// Normalize address components to a clean format
  String normalizeAddressComponents(List components) {
    String? city;
    String? state;
    String? country;

    for (final c in components) {
      final types = List<String>.from(c['types'] ?? const []);
      // Places API (New) uses longText; Geocoding uses long_name.
      final name = (c['longText'] ?? c['long_name']) as String?;

      if (types.contains('locality')) {
        city = name;
      } else if (types.contains('administrative_area_level_1')) {
        state = name;
      } else if (types.contains('country')) {
        country = name;
      }
    }

    // Priority order:
    // City, Country
    if (city != null && country != null) {
      return '$city, $country';
    }

    // State, Country
    if (state != null && country != null) {
      return '$state, $country';
    }

    // City only
    if (city != null) return city;

    // State only
    if (state != null) return state;

    // Country only
    if (country != null) return country;

    return '';
  }

  /// Get route polyline points between two locations
  Future<List<LatLng>> getRoutePolyline(
    LocationModel origin,
    LocationModel destination,
  ) async {
    try {
      final directions = await getDirections(origin, destination);
      if (directions != null && directions['polylinePoints'] != null) {
        return decodePolyline(directions['polylinePoints']);
      }
      return [];
    } catch (e) {
      debugPrint('Error getting route polyline: $e');
      return [];
    }
  }
}

/// The name and address for a reverse geocode reply. Google's first result is
/// often a building with no street in it (only a plus code and an area), so
/// the street comes from the first result that names a `route`. With none,
/// the first result's first part that isn't a number or code is used.
Map<String, String?> placeNameFromGeocode(List results) {
  List components(dynamic result) =>
      (result is Map ? result['address_components'] : null) as List? ?? [];
  List<String> typesOf(dynamic c) =>
      List<String>.from((c is Map ? c['types'] : null) ?? []);

  for (final result in results) {
    for (final c in components(result)) {
      if (typesOf(c).contains('route')) {
        return {
          'name': c['long_name'] as String?,
          'address': _withoutPlusCode(result['formatted_address'] as String?),
        };
      }
    }
  }

  if (results.isEmpty) return {'name': null, 'address': null};
  final first = results.first;
  String? name;
  for (final c in components(first)) {
    final types = typesOf(c);
    if (types.contains('street_number') ||
        types.contains('postal_code') ||
        types.contains('plus_code')) {
      continue;
    }
    name = c['long_name'] as String?;
    break;
  }
  final all = components(first);
  name ??= all.isNotEmpty ? all.first['long_name'] as String? : null;
  return {
    'name': name,
    'address': _withoutPlusCode(first['formatted_address'] as String?),
  };
}

/// Drops a leading plus code ("49M9+V59, ") from a Google address.
String? _withoutPlusCode(String? address) => address?.replaceFirst(
  RegExp(r'^[23456789CFGHJMPQRVWX]{4,8}\+[23456789CFGHJMPQRVWX]{0,3},\s*'),
  '',
);
