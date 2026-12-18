import 'package:drup/core/widgets/appearance_sheet.dart';
import 'package:drup/theme/app_palette.dart';
import 'package:drup/theme/app_theme.dart';
import 'package:drup/theme/theme_choice.dart';
import 'package:drup/theme/theme_flag.dart';
import 'package:drup/utils/extension.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A small app wired like `DrupApp`: same themes, same theme mode provider.
class _App extends ConsumerWidget {
  const _App();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return MaterialApp(
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      themeMode: ref.watch(themeModeProvider),
      home: Scaffold(
        body: Builder(
          builder: (context) => Column(
            children: [
              const AppearanceRow(),
              Text('bg', style: TextStyle(color: context.colors.background)),
            ],
          ),
        ),
      ),
    );
  }
}

Future<void> _pump(
  WidgetTester tester, {
  bool ready = true,
  ThemeChoice? saved,
  Brightness phone = Brightness.light,
}) async {
  tester.platformDispatcher.platformBrightnessTestValue = phone;
  addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        darkModeReadyProvider.overrideWithValue(ready),
        initialThemeChoiceProvider.overrideWithValue(saved),
      ],
      child: const _App(),
    ),
  );
  await tester.pumpAndSettle();
}

Brightness _brightness(WidgetTester tester) =>
    Theme.of(tester.element(find.text('bg'))).brightness;

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('no pick: follows the phone, also when it changes (AC-1)', (
    tester,
  ) async {
    await _pump(tester, phone: Brightness.dark);
    expect(_brightness(tester), Brightness.dark);

    tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
    await tester.pumpAndSettle();
    expect(_brightness(tester), Brightness.light);
  });

  testWidgets('row names the look on screen and the sheet ticks it (AC-2)', (
    tester,
  ) async {
    await _pump(tester, phone: Brightness.dark);
    expect(find.text('Appearance'), findsOneWidget);
    expect(find.text('Dark'), findsOneWidget);

    await tester.tap(find.text('Appearance'));
    await tester.pumpAndSettle();
    expect(find.text('Light'), findsOneWidget);
    final darkTile = find.ancestor(
      of: find.text('Dark').last,
      matching: find.byType(ListTile),
    );
    expect(
      find.descendant(of: darkTile, matching: find.byIcon(Icons.check)),
      findsOneWidget,
    );
  });

  testWidgets('a pick saves, closes the sheet and beats the phone (AC-3)', (
    tester,
  ) async {
    await _pump(tester, phone: Brightness.light);
    await tester.tap(find.text('Appearance'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Dark'));
    await tester.pumpAndSettle();

    expect(find.byType(BottomSheet), findsNothing);
    expect(_brightness(tester), Brightness.dark);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(themeChoiceKey), 'dark');

    // The phone flips to light: the pick still wins.
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
    await tester.pumpAndSettle();
    expect(_brightness(tester), Brightness.dark);
  });

  testWidgets('tapping the option already ticked still saves it (AC-3)', (
    tester,
  ) async {
    await _pump(tester, phone: Brightness.light);
    await tester.tap(find.text('Appearance'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Light').last);
    await tester.pumpAndSettle();

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(themeChoiceKey), 'light');
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    await tester.pumpAndSettle();
    expect(_brightness(tester), Brightness.light);
  });

  testWidgets('a saved pick shows from the first frame (AC-4)', (
    tester,
  ) async {
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          darkModeReadyProvider.overrideWithValue(true),
          initialThemeChoiceProvider.overrideWithValue(ThemeChoice.dark),
        ],
        child: const _App(),
      ),
    );
    // No settle: this is the very first frame.
    expect(_brightness(tester), Brightness.dark);
    final text = tester.widget<Text>(find.text('bg'));
    expect(text.style?.color, AppPalette.dark.background);
  });

  test('switching fades over 200 ms, or is instant with reduced motion (AC-5)', () {
    expect(themeFadeDuration(reduceMotion: false), const Duration(milliseconds: 200));
    expect(themeFadeDuration(reduceMotion: true), Duration.zero);
  });

  test('readSavedThemeChoice reads what was saved', () async {
    SharedPreferences.setMockInitialValues({themeChoiceKey: 'dark'});
    expect(await readSavedThemeChoice(), ThemeChoice.dark);
    SharedPreferences.setMockInitialValues({themeChoiceKey: 'nonsense'});
    expect(await readSavedThemeChoice(), isNull);
    SharedPreferences.setMockInitialValues({});
    expect(await readSavedThemeChoice(), isNull);
  });

  testWidgets('switch off: always light and no row, even with a pick (AC-11)', (
    tester,
  ) async {
    await _pump(
      tester,
      ready: false,
      saved: ThemeChoice.dark,
      phone: Brightness.dark,
    );
    expect(_brightness(tester), Brightness.light);
    expect(find.text('Appearance'), findsNothing);
  });
}
