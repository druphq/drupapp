import 'package:flutter/material.dart';

/// Colors that stay the same in light and dark (spec 0011).
///
/// Only for things drawn on a fixed background: the navy splash, driver
/// splash and driver onboarding pages, the white DRUP logos on them, and
/// controls laid over a photo (the ad close button). Everything else reads
/// its colors from `context.colors`.
class FixedColors {
  FixedColors._();

  /// The splash navy (same as `AppColors.splashBg`).
  static const Color splashNavy = Color(0xff253B80);

  /// The deeper brand navy behind the driver splash.
  static const Color driverNavy = Color(0xff222D65);

  /// The three onboarding page blues.
  static const Color onboardBlue = Color(0xff5490D0);
  static const Color onboardBlueMid = Color(0xff4B7DB8);
  static const Color onboardBlueLight = Color(0xff5C9EDC);

  /// Logos, text and icons on the navy pages, and chips over photos.
  static const Color white = Color(0xffffffff);

  /// An icon on a white chip over a photo.
  static const Color ink = Color(0xDD000000);
}
