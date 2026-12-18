import 'package:flutter/material.dart';

/// The colors that never change with the theme (spec 0011): map markers,
/// the route line, and the navy behind the splash and onboarding logos.
///
/// Everything else reads a named role from the theme with `context.colors`
/// (see `AppPalette`), so it follows light and dark.
class AppColors {
  AppColors._();

  // Map
  static const Color pickupMarker = Color(0xFF4CAF50);
  static const Color destinationMarker = Color(0xFFF44336);
  static const Color driverMarker = Color(0xFF2196F3);
  static const Color routeColor = Color(0xFF2196F3);

  // Navy behind the splash and onboarding logos
  static const Color splashBg = Color(0xff253B80);
  static const Color accent500 = Color(0xff253B80);
}
