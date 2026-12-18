import 'package:drup/core/widgets/app_phone_field.dart';
import 'package:drup/core/widgets/custom_button.dart';
import 'package:drup/core/widgets/custom_text_field.dart';
import 'package:drup/theme/app_palette.dart';
import 'package:drup/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Spec 0011, Milestone 2: the shared widgets and the picker scheme take
/// their colors from the theme, so they follow light and dark (AC-6), and
/// light stays as it was (AC-12).
Widget _host(ThemeData theme, Widget child) => MaterialApp(
  theme: theme,
  home: Scaffold(body: Center(child: child)),
);

Color? _fill(WidgetTester tester) =>
    tester.widget<InputDecorator>(find.byType(InputDecorator)).decoration.fillColor;

void main() {
  for (final (name, theme, palette) in [
    ('light', AppTheme.light, AppPalette.light),
    ('dark', AppTheme.dark, AppPalette.dark),
  ]) {
    testWidgets('button uses accent and onAccent in $name', (tester) async {
      await tester.pumpWidget(_host(theme, CustomButton(text: 'Go', onPressed: () {})));
      final style = tester.widget<ElevatedButton>(find.byType(ElevatedButton)).style!;
      expect(style.backgroundColor!.resolve({}), palette.accent);
      expect(style.foregroundColor!.resolve({}), palette.onAccent);
      expect(style.backgroundColor!.resolve({WidgetState.disabled}), palette.divider);
    });

    testWidgets('text field uses inputFill in $name', (tester) async {
      await tester.pumpWidget(_host(theme, const CustomTextField(hintText: 'Name')));
      expect(_fill(tester), palette.inputFill);
    });

    testWidgets('phone field uses inputFill in $name', (tester) async {
      await tester.pumpWidget(_host(theme, const AppPhoneField(hint: 'Phone')));
      expect(_fill(tester), palette.inputFill);
    });

    testWidgets('picker scheme matches the $name theme', (tester) async {
      late ColorScheme scheme;
      await tester.pumpWidget(
        _host(
          theme,
          Builder(
            builder: (context) {
              scheme = AppTheme.pickerScheme(context);
              return const SizedBox();
            },
          ),
        ),
      );
      expect(scheme.brightness, theme.brightness);
      expect(scheme.primary, palette.accent);
      expect(scheme.surface, palette.surface);
      expect(scheme.onSurface, palette.textPrimary);
    });
  }

  testWidgets('light picker scheme is the one the pickers forced before (AC-12)', (
    tester,
  ) async {
    const before = ColorScheme.light(
      primary: Color(0xFF222D65),
      onPrimary: Colors.white,
      secondary: Color(0xFF222D65),
      onSecondary: Colors.white,
      surface: Colors.white,
      onSurface: Color(0xff000000),
      tertiary: Color(0xFF222D65),
      onTertiary: Colors.white,
    );
    late ColorScheme after;
    await tester.pumpWidget(
      _host(
        AppTheme.light,
        Builder(
          builder: (context) {
            after = AppTheme.pickerScheme(context);
            return const SizedBox();
          },
        ),
      ),
    );
    expect(after, before);
  });
}
