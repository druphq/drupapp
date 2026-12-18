import 'package:drup/theme/app_palette.dart';
import 'package:drup/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// The light theme as it was before dark mode, kept here as the yardstick
/// for AC-12 (the light look must not change).
ThemeData _legacyLight() => ThemeData(
  useMaterial3: true,
  primaryColor: const Color(0xFF222D65),
  scaffoldBackgroundColor: const Color(0xFFF5F5F5),
  colorScheme: ColorScheme.fromSeed(
    seedColor: const Color(0xFF222D65),
    primary: const Color(0xFF222D65),
    secondary: const Color(0xff222D65),
    error: const Color(0xFFF44336),
  ),
  appBarTheme: const AppBarTheme(
    backgroundColor: Color(0xFFF5F5F5),
    iconTheme: IconThemeData(color: Color(0xff000000)),
    titleTextStyle: TextStyle(
      color: Color(0xff000000),
      fontWeight: FontWeight.w600,
    ),
    elevation: 0,
  ),
  textTheme: const TextTheme(
    bodyLarge: TextStyle(fontSize: 16, color: Color(0xFF000000)),
    titleLarge: TextStyle(fontSize: 18, color: Color(0xFF000000)),
  ),
  dividerTheme: const DividerThemeData(color: Color(0xFFE0E0E0), thickness: 1),
);

void main() {
  group('light theme stays as it was (AC-12)', () {
    final before = _legacyLight();
    final after = AppTheme.light;

    test('same color scheme', () {
      expect(after.colorScheme, before.colorScheme);
    });

    test('same page, app bar, divider and text colors', () {
      expect(after.scaffoldBackgroundColor, before.scaffoldBackgroundColor);
      expect(after.primaryColor, before.primaryColor);
      expect(after.appBarTheme.backgroundColor, before.appBarTheme.backgroundColor);
      expect(after.appBarTheme.iconTheme?.color, before.appBarTheme.iconTheme?.color);
      expect(
        after.appBarTheme.titleTextStyle?.color,
        before.appBarTheme.titleTextStyle?.color,
      );
      expect(after.dividerTheme.color, before.dividerTheme.color);
      expect(after.textTheme.bodyLarge?.color, before.textTheme.bodyLarge?.color);
      expect(after.textTheme.titleLarge?.color, before.textTheme.titleLarge?.color);
    });

    test('dialogs, sheets and snackbars keep their scheme driven colors', () {
      expect(after.dialogTheme.backgroundColor, before.dialogTheme.backgroundColor);
      expect(after.bottomSheetTheme.backgroundColor, before.bottomSheetTheme.backgroundColor);
      expect(after.snackBarTheme.backgroundColor, before.snackBarTheme.backgroundColor);
    });
  });

  test('each theme carries its own palette', () {
    expect(AppTheme.light.extension<AppPalette>(), AppPalette.light);
    expect(AppTheme.dark.extension<AppPalette>(), AppPalette.dark);
    expect(AppTheme.dark.brightness, Brightness.dark);
    expect(AppTheme.dark.scaffoldBackgroundColor, AppPalette.dark.background);
    expect(AppTheme.dark.colorScheme.surface, AppPalette.dark.surface);
    expect(AppTheme.dark.colorScheme.primary, AppPalette.dark.accent);
    expect(AppTheme.dark.textTheme.bodyLarge?.color, AppPalette.dark.textPrimary);
  });

  testWidgets('dark dialogs sit on surface (role table)', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: const AlertDialog(content: Text('Are you sure?')),
      ),
    );
    final material = tester.widget<Material>(
      find.descendant(of: find.byType(AlertDialog), matching: find.byType(Material)).first,
    );
    expect(material.color, AppPalette.dark.surface);
  });

  test('status bar icons: dark on light, light on dark (AC-9)', () {
    final light = AppTheme.light.appBarTheme.systemOverlayStyle!;
    final dark = AppTheme.dark.appBarTheme.systemOverlayStyle!;
    expect(light.statusBarIconBrightness, Brightness.dark);
    expect(light.statusBarBrightness, Brightness.light);
    expect(dark.statusBarIconBrightness, Brightness.light);
    expect(dark.statusBarBrightness, Brightness.dark);
    expect(light.systemNavigationBarColor, isNull);
    expect(SystemUiOverlayStyle.dark.statusBarIconBrightness, Brightness.dark);
  });
}
