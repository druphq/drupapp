import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app_palette.dart';

/// The light and dark themes, each built from its [AppPalette] (spec 0011).
///
/// Dialogs, sheets, snackbars, inputs and the date and time pickers take
/// their colors from the [ColorScheme], so they follow the theme without
/// their own overrides. The light scheme is exactly the one the app used
/// before dark mode, so the light look does not change (AC-12).
class AppTheme {
  AppTheme._();

  static final ThemeData light = _build(AppPalette.light, Brightness.light);
  static final ThemeData dark = _build(AppPalette.dark, Brightness.dark);

  static ColorScheme _scheme(AppPalette p, Brightness brightness) {
    final seeded = ColorScheme.fromSeed(
      seedColor: AppPalette.light.accent,
      brightness: brightness,
      primary: p.accent,
      secondary: p.accent,
      error: p.error,
    );
    if (brightness == Brightness.light) return seeded;
    return seeded.copyWith(
      onPrimary: p.onAccent,
      onSecondary: p.onAccent,
      onError: p.onAccent,
      surface: p.surface,
      onSurface: p.textPrimary,
      onSurfaceVariant: p.textSecondary,
      surfaceContainerLowest: p.background,
      surfaceContainerLow: p.surface,
      surfaceContainer: p.surface,
      // Dialogs and pickers read surfaceContainerHigh: keep them on surface.
      surfaceContainerHigh: p.surface,
      surfaceContainerHighest: p.surfaceMuted,
      outline: p.divider,
      outlineVariant: p.divider,
      shadow: p.shadow,
      scrim: p.scrim,
      inverseSurface: p.textPrimary,
      onInverseSurface: p.surface,
      inversePrimary: AppPalette.light.accent,
    );
  }

  /// The scheme for date and time pickers: the app's navy on plain cards,
  /// light or dark to match the theme. In light it is exactly the scheme the
  /// pickers forced before dark mode, so they look the same (AC-12).
  static ColorScheme pickerScheme(BuildContext context) {
    final p =
        Theme.of(context).extension<AppPalette>() ??
        (Theme.of(context).brightness == Brightness.dark
            ? AppPalette.dark
            : AppPalette.light);
    final make = Theme.of(context).brightness == Brightness.dark
        ? ColorScheme.dark
        : ColorScheme.light;
    return make(
      primary: p.accent,
      onPrimary: p.onAccent,
      secondary: p.accent,
      onSecondary: p.onAccent,
      surface: p.surface,
      onSurface: p.textPrimary,
      tertiary: p.accent,
      onTertiary: p.onAccent,
    );
  }

  static ThemeData _build(AppPalette p, Brightness brightness) {
    final isDark = brightness == Brightness.dark;
    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      primaryColor: p.accent,
      scaffoldBackgroundColor: p.background,
      colorScheme: _scheme(p, brightness),
      appBarTheme: AppBarTheme(
        backgroundColor: p.background,
        iconTheme: IconThemeData(color: p.textPrimary),
        titleTextStyle: TextStyle(
          color: p.textPrimary,
          fontWeight: FontWeight.w600,
        ),
        elevation: 0,
        // Dark icons on light screens, light icons on dark screens (AC-9).
        systemOverlayStyle: SystemUiOverlayStyle(
          statusBarColor: Colors.transparent,
          statusBarIconBrightness: isDark ? Brightness.light : Brightness.dark,
          statusBarBrightness: isDark ? Brightness.dark : Brightness.light,
        ),
      ),
      textTheme: TextTheme(
        displayLarge: TextStyle(
          fontSize: 32,
          fontWeight: FontWeight.bold,
          color: p.textPrimary,
        ),
        displayMedium: TextStyle(
          fontSize: 28,
          fontWeight: FontWeight.bold,
          color: p.textPrimary,
        ),
        displaySmall: TextStyle(
          fontSize: 24,
          fontWeight: FontWeight.bold,
          color: p.textPrimary,
        ),
        headlineMedium: TextStyle(
          fontSize: 20,
          fontWeight: FontWeight.w600,
          color: p.textPrimary,
        ),
        titleLarge: TextStyle(
          fontSize: 18,
          fontWeight: FontWeight.w600,
          color: p.textPrimary,
        ),
        titleMedium: TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w500,
          color: p.textPrimary,
        ),
        bodyLarge: TextStyle(fontSize: 16, color: p.textPrimary),
        bodyMedium: TextStyle(fontSize: 14, color: p.textPrimary),
        bodySmall: TextStyle(fontSize: 12, color: p.textPrimary),
      ),
      dividerTheme: DividerThemeData(color: p.divider, thickness: 1),
      extensions: [p],
    );
  }
}
