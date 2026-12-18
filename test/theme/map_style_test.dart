import 'dart:convert';
import 'dart:io';

import 'package:drup/theme/app_theme.dart';
import 'package:drup/theme/map_style.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// Spec 0011, AC-8: dark maps get the dark style, light maps none, and the
/// style follows a live theme switch. `GoogleMap` itself doesn't render in
/// widget tests, so this checks the style a map would be given.
void main() {
  test('dark gets the dark style, light gets none', () {
    expect(mapStyleFor(Brightness.dark, 'dark json'), 'dark json');
    expect(mapStyleFor(Brightness.light, 'dark json'), isNull);
    expect(mapStyleFor(Brightness.dark, null), isNull);
  });

  test('the dark style asset is listed and is a valid style array', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    expect(pubspec, contains('- assets/map/'));
    final style = jsonDecode(File(darkMapStyleAsset).readAsStringSync());
    expect(style, isA<List<dynamic>>());
    expect((style as List).isNotEmpty, isTrue);
  });

  testWidgets('the style changes live when the theme switches', (tester) async {
    final mode = ValueNotifier(ThemeMode.light);
    String? seen;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [darkMapStyleProvider.overrideWithValue('dark json')],
        child: ValueListenableBuilder<ThemeMode>(
          valueListenable: mode,
          builder: (_, m, _) => MaterialApp(
            theme: AppTheme.light,
            darkTheme: AppTheme.dark,
            themeMode: m,
            themeAnimationDuration: Duration.zero,
            home: Consumer(
              builder: (context, ref, _) {
                seen = ref.mapStyle(context);
                return const SizedBox();
              },
            ),
          ),
        ),
      ),
    );
    expect(seen, isNull);
    mode.value = ThemeMode.dark;
    await tester.pumpAndSettle();
    expect(seen, 'dark json');
  });
}
