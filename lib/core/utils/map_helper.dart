import 'package:flutter/services.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:flutter/material.dart';
import '../../resources/app_assets.dart';
import '../../theme/app_colors.dart';

/// The live map icons (spec 0004): the top view car and the rider's person
/// pin. [isCustom] is false while the image files are not in the app yet, and
/// the default markers stand in.
class LiveMapIcon {
  const LiveMapIcon(this.descriptor, {required this.isCustom});
  final BitmapDescriptor descriptor;
  final bool isCustom;
}

class MapHelper {
  /// Create custom marker for pickup location
  static Marker createPickupMarker(LatLng position, {String? id}) {
    return Marker(
      markerId: MarkerId(id ?? 'pickup'),
      position: position,
      icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueGreen),
      infoWindow: const InfoWindow(title: 'Pickup Address'),
    );
  }

  /// Create custom marker for destination
  static Marker createDestinationMarker(LatLng position, {String? id}) {
    return Marker(
      markerId: MarkerId(id ?? 'drop-off'),
      position: position,
      icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueRed),
      infoWindow: const InfoWindow(title: 'Drop-off Address'),
    );
  }

  static final Map<String, Future<LiveMapIcon>> _vehicleIcons = {};
  static Future<LiveMapIcon>? _riderIcon;

  /// The top view icon for a vehicle type (motorcycle, sedan, suv, van,
  /// luxury), loaded once per type. Unknown or missing types use the sedan;
  /// a missing file falls back to the default marker.
  static Future<LiveMapIcon> vehicleIcon(String? vehicleType) {
    final asset = vehicleIconAsset(vehicleType);
    return _vehicleIcons[asset] ??= _loadIcon(
      asset,
      BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueAzure),
    );
  }

  /// Which top view file draws [vehicleType].
  static String vehicleIconAsset(String? vehicleType) =>
      switch (vehicleType?.toLowerCase()) {
        'motorcycle' => AppAssets.motorcycleTopIcon,
        'suv' => AppAssets.suvTopIcon,
        'van' => AppAssets.vanTopIcon,
        'luxury' => AppAssets.luxuryTopIcon,
        _ => AppAssets.carTopIcon,
      };

  /// The sedan top view, for when the vehicle type isn't known.
  static Future<LiveMapIcon> carIcon() => vehicleIcon(null);

  /// The rider's person pin, loaded once. Falls back to the default marker
  /// while `rider_pin.png` is missing.
  static Future<LiveMapIcon> riderIcon() => _riderIcon ??= _loadIcon(
    AppAssets.riderPinIcon,
    BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueViolet),
  );

  static Future<LiveMapIcon> _loadIcon(
    String asset,
    BitmapDescriptor fallback,
  ) async {
    try {
      await rootBundle.load(asset);
      final icon = await BitmapDescriptor.asset(
        const ImageConfiguration(size: Size(40, 40)),
        asset,
      );
      return LiveMapIcon(icon, isCustom: true);
    } catch (_) {
      return LiveMapIcon(fallback, isCustom: false);
    }
  }

  /// A live car: flat on the map, centred, turned to [heading], drawn above
  /// the pickup and drop off pins. The default stand in marker isn't turned.
  static Marker createCarMarker(
    String id,
    LatLng position, {
    required double heading,
    required LiveMapIcon icon,
  }) {
    return Marker(
      markerId: MarkerId(id),
      position: position,
      icon: icon.descriptor,
      flat: icon.isCustom,
      anchor: icon.isCustom ? const Offset(0.5, 0.5) : const Offset(0.5, 1),
      rotation: icon.isCustom ? heading : 0,
      zIndexInt: 2,
      consumeTapEvents: true,
    );
  }

  /// A rider's live spot on the driver's map, labelled with their first name
  /// on a shared trip.
  static Marker createRiderMarker(
    String id,
    LatLng position, {
    required LiveMapIcon icon,
    String? label,
  }) {
    return Marker(
      markerId: MarkerId(id),
      position: position,
      icon: icon.descriptor,
      anchor: icon.isCustom ? const Offset(0.5, 0.5) : const Offset(0.5, 1),
      zIndexInt: 2,
      infoWindow: label == null ? InfoWindow.noText : InfoWindow(title: label),
    );
  }

  /// Create polyline for route
  static Polyline createRoutePolyline(
    List<LatLng> points, {
    String? id,
    Color? color,
    int? width,
  }) {
    return Polyline(
      polylineId: PolylineId(id ?? 'route'),
      points: points,
      color: color ?? AppColors.routeColor,
      width: width ?? 5,
      startCap: Cap.roundCap,
      endCap: Cap.roundCap,
      jointType: JointType.round,
    );
  }

  /// Calculate bounds for multiple coordinates
  static LatLngBounds calculateBounds(List<LatLng> positions) {
    if (positions.isEmpty) {
      return LatLngBounds(
        southwest: const LatLng(0, 0),
        northeast: const LatLng(0, 0),
      );
    }

    double minLat = positions.first.latitude;
    double maxLat = positions.first.latitude;
    double minLng = positions.first.longitude;
    double maxLng = positions.first.longitude;

    for (var pos in positions) {
      if (pos.latitude < minLat) minLat = pos.latitude;
      if (pos.latitude > maxLat) maxLat = pos.latitude;
      if (pos.longitude < minLng) minLng = pos.longitude;
      if (pos.longitude > maxLng) maxLng = pos.longitude;
    }

    return LatLngBounds(
      southwest: LatLng(minLat, minLng),
      northeast: LatLng(maxLat, maxLng),
    );
  }

  /// Animate camera to position
  static Future<void> animateCameraToPosition(
    GoogleMapController controller,
    LatLng position, {
    double zoom = 15.0,
  }) async {
    await controller.animateCamera(
      CameraUpdate.newCameraPosition(
        CameraPosition(target: position, zoom: zoom),
      ),
    );
  }

  /// Animate camera to bounds
  static Future<void> animateCameraToBounds(
    GoogleMapController controller,
    LatLngBounds bounds, {
    double padding = 100,
  }) async {
    await controller.animateCamera(
      CameraUpdate.newLatLngBounds(bounds, padding),
    );
  }

  /// Get default map style (optional)
  static String? getMapStyle() {
    // You can return custom map style JSON here
    return null;
  }
}
