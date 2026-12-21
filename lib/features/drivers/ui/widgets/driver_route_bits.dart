import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../core/utils/map_helper.dart';
import '../../../../resources/app_dimen.dart';
import '../../../../theme/app_style.dart';
import '../../../../utils/extension.dart';
import '../../model/driver_route_planner.dart';
import '../../model/driver_route_tracker.dart';

/// Within this many metres the card says "You're at…" (spec 0006, AC-4).
const arrivedWithinMeters = 50.0;

/// What the ride card says about the route, or null for nothing (AC-4, AC-9,
/// AC-10).
String? driverRouteText(
  DriverRouteView view, {
  required LatLng? driver,
  required bool shared,
}) {
  final stop = view.stop;
  if (stop == null) return null;
  if (view.locationOff || driver == null) {
    return 'Turn on location to see the route';
  }
  // A multi stop delivery says which stop this is (spec 0007, AC-13).
  final label = stop.isMultiStop
      ? 'Stop ${stop.stopNumber} of ${stop.stopCount} · '
      : '';
  if (metersToStop(driver, stop) < arrivedWithinMeters) {
    return label +
        switch (stop.kind) {
          DriverStopKind.pickup => "You're at the pickup",
          DriverStopKind.package => "You're at the package",
          DriverStopKind.dropoff => "You're at the drop off",
          DriverStopKind.returning => "You're at the return",
        };
  }
  if (view.status == DriverRouteStatus.failed) {
    return 'Route unavailable, retrying';
  }
  final left = view.remainingFrom(driver);
  if (left == null) return 'Finding the route…';
  final km = (left.meters / 1000).toStringAsFixed(1);
  final target = switch (stop.kind) {
    DriverStopKind.pickup => 'to pickup',
    DriverStopKind.package => 'to the package',
    DriverStopKind.dropoff => 'to drop off',
    DriverStopKind.returning => 'to return the parcels',
  };
  // A shared trip or a multi stop delivery names the place (spec 0007, AC-13).
  final place =
      (shared || stop.isMultiStop) && (stop.placeName ?? '').isNotEmpty
      ? ' · ${stop.placeName}'
      : '';
  return '$label${left.minutes} min · $km km $target$place';
}

/// The solid route line, or a dashed straight line when the fetch failed
/// (AC-4, AC-9).
Set<Polyline> driverRoutePolylines(
  DriverRouteView view, {
  required LatLng? driver,
  required Color dashColor,
}) {
  final stop = view.stop;
  if (stop == null || view.locationOff || driver == null) return const {};
  if (view.status == DriverRouteStatus.failed) {
    return {
      Polyline(
        polylineId: const PolylineId('driver_route_fallback'),
        points: [driver, stop.point],
        color: dashColor,
        width: 4,
        patterns: [PatternItem.dash(18), PatternItem.gap(12)],
      ),
    };
  }
  if (!view.hasLine) return const {};
  return {
    MapHelper.createRoutePolyline(view.points, id: 'driver_route', width: 6),
  };
}

/// Opens Google Maps driving directions to [stop], or the same directions in
/// the browser when the Maps app can't be opened (AC-8). No `canLaunchUrl`
/// probe, so no platform query lists are needed.
Future<void> openGoogleMapsTo(LatLng stop) async {
  final lat = stop.latitude;
  final lng = stop.longitude;
  final web = Uri.parse(
    'https://www.google.com/maps/dir/?api=1&destination=$lat,$lng&travelmode=driving',
  );
  Uri? app;
  if (!kIsWeb && Platform.isAndroid) {
    app = Uri.parse('google.navigation:q=$lat,$lng&mode=d');
  } else if (!kIsWeb && Platform.isIOS) {
    app = Uri.parse('comgooglemaps://?daddr=$lat,$lng&directionsmode=driving');
  }
  if (app != null) {
    try {
      if (await launchUrl(app, mode: LaunchMode.externalApplication)) return;
    } catch (_) {
      // Not installed: fall through to the browser.
    }
  }
  try {
    await launchUrl(web, mode: LaunchMode.externalApplication);
  } catch (_) {
    // Nothing can open a link; the card keeps showing the route.
  }
}

/// The route line on the ride card: an icon plus the text from
/// [driverRouteText]. Live region, so a screen reader hears the change.
class DriverRouteLine extends StatelessWidget {
  const DriverRouteLine({super.key, required this.text, required this.warning});

  final String text;

  /// Route unavailable or location off: shown in the warning colour.
  final bool warning;

  @override
  Widget build(BuildContext context) {
    // Amber fails contrast as text; the warning text role passes AA.
    final color = warning
        ? context.colors.warningText
        : context.colors.textPrimary;
    return Semantics(
      liveRegion: true,
      child: Row(
        children: [
          Icon(
            warning ? Icons.error_outline : Icons.navigation_rounded,
            size: 18,
            color: warning ? context.colors.warningText : context.colors.accent,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: TextStyles.t2.copyWith(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: color,
              ),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}

/// The ride card's bottom row: "Google Maps" beside [details] once a stop is
/// set (spec 0006, AC-8), else [details] alone. Both are 48 high. The Maps
/// label shrinks a little rather than cutting off on a narrow phone or a large
/// font setting, and is read as "Open in Google Maps".
class DriverCardActions extends StatelessWidget {
  const DriverCardActions({super.key, required this.details, this.onOpenMaps});

  final Widget details;
  final VoidCallback? onOpenMaps;

  @override
  Widget build(BuildContext context) {
    final openMaps = onOpenMaps;
    return SizedBox(
      height: 48,
      child: openMaps == null
          ? SizedBox(width: double.infinity, child: details)
          : Row(
              children: [
                Expanded(
                  child: Semantics(
                    button: true,
                    label: 'Open in Google Maps',
                    onTap: openMaps,
                    excludeSemantics: true,
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: context.colors.textPrimary,
                        side: BorderSide(color: context.colors.divider),
                        minimumSize: const Size.fromHeight(48),
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(Corners.c10),
                        ),
                      ),
                      onPressed: openMaps,
                      icon: Icon(
                        Icons.assistant_navigation,
                        size: 20,
                        color: context.colors.accent,
                      ),
                      label: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          'Google Maps',
                          maxLines: 1,
                          style: TextStyles.t2.copyWith(
                            fontSize: FontSizes.s14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(child: details),
              ],
            ),
    );
  }
}
