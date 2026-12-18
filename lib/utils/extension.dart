import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/app_palette.dart';

extension AppContext on BuildContext {
  //returns device width
  ThemeData get theme => Theme.of(this);
  TextTheme get textTheme => theme.textTheme;
  ColorScheme get colorScheme => theme.colorScheme;

  /// The named color roles for the current theme (spec 0011). Falls back to
  /// the built in palette for the theme's brightness when a widget is shown
  /// under a theme without the extension (for example a bare test app).
  AppPalette get colors =>
      theme.extension<AppPalette>() ??
      (theme.brightness == Brightness.dark ? AppPalette.dark : AppPalette.light);

  /// Status bar icons for a full screen page without an app bar: the theme's
  /// own style, dark icons in light and light icons in dark (spec 0011, AC-9).
  SystemUiOverlayStyle get statusBarStyle =>
      theme.appBarTheme.systemOverlayStyle ??
      (theme.brightness == Brightness.dark
          ? SystemUiOverlayStyle.light
          : SystemUiOverlayStyle.dark);
}

extension StringUtils on String {
  // Extracts the first name from a full name string
  String get takeFirst {
    if (isEmpty) return '';
    return split(' ').first;
  }

  String capitalizeFirstChar() {
    if (isEmpty) return '';
    return this[0].toUpperCase() + substring(1);
  }
}

extension NullableStringUtils on String? {
  // Check if not empty or null
  bool get isNotEmptyOrNull => this != null && this!.isNotEmpty;
}
