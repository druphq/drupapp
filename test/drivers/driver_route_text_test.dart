import 'package:drup/features/drivers/model/driver_route_planner.dart';
import 'package:drup/features/drivers/model/driver_route_tracker.dart';
import 'package:drup/features/drivers/model/route_geometry.dart';
import 'package:drup/features/drivers/ui/widgets/driver_route_bits.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

/// Spec 0006, AC-4, AC-9, AC-10: what the ride card says about the route.
void main() {
  const line = [LatLng(0, 0), LatLng(0, 0.005), LatLng(0, 0.01)];
  DriverStop stop(DriverStopKind kind, {String? place}) => DriverStop(
    point: const LatLng(0, 0.01),
    kind: kind,
    legKey: 'r1|${kind.name}|-',
    placeName: place,
  );
  DriverRouteView shown(DriverStop s) => DriverRouteView(
    status: DriverRouteStatus.shown,
    stop: s,
    points: line,
    distanceMeters: 4300,
    durationSeconds: 720,
    lineLengthAtFetch: RouteGeometry.length(line),
  );

  test('time and distance to each kind of stop', () {
    const start = LatLng(0, 0);
    expect(
      driverRouteText(
        shown(stop(DriverStopKind.pickup)),
        driver: start,
        shared: false,
      ),
      '12 min · 4.3 km to pickup',
    );
    expect(
      driverRouteText(
        shown(stop(DriverStopKind.package)),
        driver: start,
        shared: false,
      ),
      '12 min · 4.3 km to the package',
    );
    expect(
      driverRouteText(
        shown(stop(DriverStopKind.dropoff)),
        driver: start,
        shared: false,
      ),
      '12 min · 4.3 km to drop off',
    );
  });

  test('a shared trip adds the place name', () {
    expect(
      driverRouteText(
        shown(stop(DriverStopKind.pickup, place: 'Ariaria Market')),
        driver: const LatLng(0, 0),
        shared: true,
      ),
      '12 min · 4.3 km to pickup · Ariaria Market',
    );
  });

  test("within 50 m the card says you're there", () {
    const near = LatLng(0, 0.0098); // about 22 m short
    expect(
      driverRouteText(
        shown(stop(DriverStopKind.pickup)),
        driver: near,
        shared: false,
      ),
      "You're at the pickup",
    );
    expect(
      driverRouteText(
        shown(stop(DriverStopKind.package)),
        driver: near,
        shared: false,
      ),
      "You're at the package",
    );
    expect(
      driverRouteText(
        shown(stop(DriverStopKind.dropoff)),
        driver: near,
        shared: false,
      ),
      "You're at the drop off",
    );
  });

  test('a failed fetch and location off explain themselves', () {
    expect(
      driverRouteText(
        DriverRouteView(
          status: DriverRouteStatus.failed,
          stop: stop(DriverStopKind.pickup),
        ),
        driver: const LatLng(0, 0),
        shared: false,
      ),
      'Route unavailable, retrying',
    );
    expect(
      driverRouteText(
        DriverRouteView(stop: stop(DriverStopKind.pickup), locationOff: true),
        driver: null,
        shared: false,
      ),
      'Turn on location to see the route',
    );
  });

  test('no stop, no text; a failed fetch draws a dashed line', () {
    expect(
      driverRouteText(
        const DriverRouteView(),
        driver: const LatLng(0, 0),
        shared: false,
      ),
      isNull,
    );
    final lines = driverRoutePolylines(
      DriverRouteView(
        status: DriverRouteStatus.failed,
        stop: stop(DriverStopKind.pickup),
      ),
      driver: const LatLng(0, 0),
      dashColor: const Color(0xFF888888),
    );
    expect(lines.single.patterns, isNotEmpty);
    expect(lines.single.points, [const LatLng(0, 0), const LatLng(0, 0.01)]);
  });
}
