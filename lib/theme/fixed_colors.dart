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

  /// Logos, text and icons on the navy pages, and chips over photos.
  static const Color white = Color(0xffffffff);

  /// An icon on a white chip over a photo.
  static const Color ink = Color(0xDD000000);

  /// Behind a photo shown full screen, in light and dark mode alike
  /// (drupapp spec 0012).
  static const Color photoBackdrop = Color(0xff000000);

  /// The dim cover over a photo while it uploads.
  static const Color photoScrim = Color(0x59000000);

  /// The band behind a caption on a full screen photo.
  static const Color captionScrim = Color(0x8A000000);

  /// A hint, a field and a ring's track on a dark photo screen.
  static const Color onPhotoHint = Color(0x99FFFFFF);
  static const Color onPhotoField = Color(0x1FFFFFFF);
  static const Color onPhotoTrack = Color(0x3DFFFFFF);
}
