import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The dark map style (spec 0011, AC-8): Google's "Night mode" style sample,
/// kept as JSON in the assets.
const String darkMapStyleAsset = 'assets/map/dark_map_style.json';

/// Reads the dark map style once. Called in `main()` before `runApp`, so a
/// map that opens in dark is dark from its first frame. Null if it can't be
/// read; maps then stay in the normal style rather than failing.
Future<String?> loadDarkMapStyle() async {
  try {
    return await rootBundle.loadString(darkMapStyleAsset);
  } catch (_) {
    return null;
  }
}

/// The dark map style read at launch. `main()` overrides it.
final darkMapStyleProvider = Provider<String?>((_) => null);

/// The `style` to give a `GoogleMap`: the dark style in dark, none in light.
/// Pickup, destination and driver markers and the route are drawn on top
/// and keep their own colors.
String? mapStyleFor(Brightness brightness, String? darkStyle) =>
    brightness == Brightness.dark ? darkStyle : null;

extension MapStyleRef on WidgetRef {
  /// The map style for the theme on screen now. Rebuilds with the theme, so
  /// the map changes live when the look switches.
  String? mapStyle(BuildContext context) =>
      mapStyleFor(Theme.of(context).brightness, watch(darkMapStyleProvider));
}
