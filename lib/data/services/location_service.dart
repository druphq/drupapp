import 'package:flutter/widgets.dart';
import 'package:geolocator/geolocator.dart';
import 'package:geocoding/geocoding.dart';
import 'dart:async';
import '../../features/passenger/model/location_model.dart';

/// Location permission status enum
enum LocationPermissionStatus {
  /// Permission granted (always or while in use)
  granted,

  /// Permission denied but can be requested again
  denied,

  /// Permission denied forever - user must go to settings
  deniedForever,

  /// Location services are disabled on the device
  serviceDisabled,

  /// Permission has never been requested
  notDetermined,
}

class LocationService {
  StreamController<LocationModel>? _locationController;
  StreamSubscription<Position>? _positionSubscription;

  /// How long to wait for a fresh GPS fix before falling back to the last known one.
  /// Without a limit, iOS never answers when it cannot find a location.
  static const fixTimeLimit = Duration(seconds: 15);

  /// How long to wait for the address of a position before going on without it.
  static const geocodeTimeLimit = Duration(seconds: 5);

  /// A fresh fix within [fixTimeLimit], else the last known position, else null.
  Future<Position?> _currentOrLastKnownPosition() async {
    try {
      return await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: fixTimeLimit,
        ),
      );
    } on TimeoutException {
      debugPrint(
        'No location fix within $fixTimeLimit, trying the last known one',
      );
      return Geolocator.getLastKnownPosition();
    }
  }

  /// Get detailed location permission status
  Future<LocationPermissionStatus> checkPermissionStatus() async {
    // First check if location services are enabled
    bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      return LocationPermissionStatus.serviceDisabled;
    }

    // Then check permission
    LocationPermission permission = await Geolocator.checkPermission();

    switch (permission) {
      case LocationPermission.always:
      case LocationPermission.whileInUse:
        return LocationPermissionStatus.granted;
      case LocationPermission.denied:
        return LocationPermissionStatus.denied;
      case LocationPermission.deniedForever:
        return LocationPermissionStatus.deniedForever;
      case LocationPermission.unableToDetermine:
        return LocationPermissionStatus.notDetermined;
    }
  }

  /// Get location permission status
  Future<bool> hasPermission() async {
    LocationPermission permission = await Geolocator.checkPermission();
    return permission == LocationPermission.always ||
        permission == LocationPermission.whileInUse;
  }

  /// Request location permission
  Future<bool> requestPermission() async {
    LocationPermission permission = await Geolocator.checkPermission();

    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }

    return permission == LocationPermission.always ||
        permission == LocationPermission.whileInUse;
  }

  /// Whether the phone's own Location setting is on (separate from this
  /// app's permission).
  Future<bool> isServiceEnabled() => Geolocator.isLocationServiceEnabled();

  /// Emits whenever the phone's Location setting is switched on (true) or off
  /// (false).
  Stream<bool> serviceEnabledChanges() => Geolocator.getServiceStatusStream()
      .map((status) => status == ServiceStatus.enabled);

  /// Open device location settings
  Future<bool> openLocationSettings() async {
    return await Geolocator.openLocationSettings();
  }

  /// Open app settings (for permission denied forever)
  Future<bool> openAppSettings() async {
    return await Geolocator.openAppSettings();
  }

  /// Just the phone's coordinates, with no address lookup: cheap enough to
  /// call every few seconds. Never asks for permission; null without it, with
  /// location services off, or when no fix comes.
  Future<LocationModel?> currentCoordinates() async {
    try {
      if (!await hasPermission()) return null;
      if (!await Geolocator.isLocationServiceEnabled()) return null;
      final position = await _currentOrLastKnownPosition();
      if (position == null) return null;
      return LocationModel(
        latitude: position.latitude,
        longitude: position.longitude,
      );
    } catch (e) {
      debugPrint('Error getting coordinates: $e');
      return null;
    }
  }

  /// Get current location. Never asks for permission itself: without it,
  /// returns null, and the screen shows its own explainer first (spec 0005).
  Future<LocationModel?> getCurrentLocation() async {
    try {
      if (!await hasPermission()) return null;

      bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        return null;
      }

      final position = await _currentOrLastKnownPosition();
      if (position == null) return null;

      // Get location details (name + address). A slow geocoder never blocks: the
      // coordinates are enough to carry on.
      final details =
          await _getLocationDetails(
            position.latitude,
            position.longitude,
          ).timeout(
            geocodeTimeLimit,
            onTimeout: () => {'name': null, 'address': null},
          );

      return LocationModel(
        latitude: position.latitude,
        longitude: position.longitude,
        name: details['name'],
        address: details['address'],
      );
    } catch (e) {
      debugPrint('Error getting current location: $e');
      return null;
    }
  }

  /// Start location tracking stream
  Stream<LocationModel> startLocationTracking() {
    // Starting again must not leave the first GPS listener running.
    stopLocationTracking();
    _locationController = StreamController<LocationModel>.broadcast();

    const LocationSettings locationSettings = LocationSettings(
      accuracy: LocationAccuracy.high,
      distanceFilter: 10, // Update every 10 meters
    );

    _positionSubscription =
        Geolocator.getPositionStream(locationSettings: locationSettings).listen(
          (Position position) {
            // Heading, speed and accuracy feed the driver's follow camera and
            // off route check (spec 0006). Geolocator reports -1 or 0 when unknown.
            final location = LocationModel(
              latitude: position.latitude,
              longitude: position.longitude,
              heading: position.heading >= 0 ? position.heading : null,
              speed: position.speed >= 0 ? position.speed : null,
              accuracy: position.accuracy > 0 ? position.accuracy : null,
            );
            _locationController?.add(location);
          },
          onError: (error) {
            print('Location tracking error: $error');
          },
        );

    return _locationController!.stream;
  }

  /// Stop location tracking
  void stopLocationTracking() {
    _positionSubscription?.cancel();
    _positionSubscription = null;
    _locationController?.close();
    _locationController = null;
  }

  /// Get location stream (if active)
  Stream<LocationModel>? get locationStream => _locationController?.stream;

  /// Calculate distance between two locations (in kilometers)
  double calculateDistance(LocationModel from, LocationModel to) {
    return Geolocator.distanceBetween(
          from.latitude,
          from.longitude,
          to.latitude,
          to.longitude,
        ) /
        1000;
  }

  /// Calculate bearing between two locations
  double calculateBearing(LocationModel from, LocationModel to) {
    return Geolocator.bearingBetween(
      from.latitude,
      from.longitude,
      to.latitude,
      to.longitude,
    );
  }

  /// Get location details (name + address) from coordinates
  Future<Map<String, String?>> _getLocationDetails(
    double lat,
    double lng,
  ) async {
    try {
      List<Placemark> placemarks = await placemarkFromCoordinates(lat, lng);

      if (placemarks.isNotEmpty) {
        final place = placemarks.first;

        return placeLabelFromPlacemark(place);
      }
      return {'name': null, 'address': null};
    } catch (e) {
      print('Error getting location details: $e');
      return {'name': null, 'address': null};
    }
  }

  void dispose() {
    stopLocationTracking();
  }
}

/// A plus code such as `C47F+26X`: a grid reference, not a name people know.
bool _isPlusCode(String? value) =>
    value != null &&
    RegExp(
      r'^[23456789CFGHJMPQRVWX]{4,8}\+[23456789CFGHJMPQRVWX]{0,3}$',
    ).hasMatch(value.trim());

/// The name and address for the phone's own geocoder answer. On Android
/// `name` and `street` are often a plus code while `thoroughfare` holds the
/// real street, so the street comes first and plus codes are skipped.
Map<String, String?> placeLabelFromPlacemark(Placemark place) {
  String? usable(String? v) =>
      (v == null || v.trim().isEmpty || _isPlusCode(v)) ? null : v.trim();

  final street = usable(place.thoroughfare) ?? usable(place.street);
  final name = street ?? usable(place.name) ?? usable(place.subLocality);
  final address = [
    street,
    usable(place.subLocality),
    usable(place.locality),
    usable(place.country),
  ].whereType<String>().toSet().join(', ');
  return {'name': name, 'address': address.isNotEmpty ? address : null};
}
