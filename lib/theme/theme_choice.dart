import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'theme_flag.dart';

/// The look a person picked in Appearance (spec 0011).
enum ThemeChoice { light, dark }

/// Where the pick is saved on the phone. It is a device setting, so signing
/// out and deleting the account leave it in place (AC-3).
const String themeChoiceKey = 'theme_choice';

/// Reads the saved pick. Called in `main()` before `runApp`, so the first
/// frame is already in the right look (AC-4). Null means no pick yet.
Future<ThemeChoice?> readSavedThemeChoice() async {
  try {
    final prefs = await SharedPreferences.getInstance();
    return _parse(prefs.getString(themeChoiceKey));
  } catch (_) {
    return null;
  }
}

ThemeChoice? _parse(String? value) => switch (value) {
  'light' => ThemeChoice.light,
  'dark' => ThemeChoice.dark,
  _ => null,
};

/// The saved pick read at launch. `main()` overrides it.
final initialThemeChoiceProvider = Provider<ThemeChoice?>((_) => null);

/// The person's pick: null follows the phone, otherwise it sticks.
/// This is the only place that writes [themeChoiceKey].
class ThemeChoiceNotifier extends StateNotifier<ThemeChoice?> {
  ThemeChoiceNotifier(super.initial);

  /// Saves [choice] and applies it everywhere at once (AC-3). Picking the
  /// option already shown also counts as a pick.
  Future<void> choose(ThemeChoice choice) async {
    state = choice;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(themeChoiceKey, choice.name);
    } catch (_) {
      // The pick still applies for this session; it just won't be saved.
    }
  }
}

final themeChoiceProvider =
    StateNotifierProvider<ThemeChoiceNotifier, ThemeChoice?>(
      (ref) => ThemeChoiceNotifier(ref.watch(initialThemeChoiceProvider)),
    );

/// What `MaterialApp.themeMode` uses. Always light while the release switch
/// is off (AC-11); otherwise the phone's setting until a pick (AC-1).
final themeModeProvider = Provider<ThemeMode>((ref) {
  if (!ref.watch(darkModeReadyProvider)) return ThemeMode.light;
  return switch (ref.watch(themeChoiceProvider)) {
    ThemeChoice.light => ThemeMode.light,
    ThemeChoice.dark => ThemeMode.dark,
    null => ThemeMode.system,
  };
});

/// How long a theme switch fades: 200 ms, or instant when the phone asks
/// for reduced motion (AC-5).
Duration themeFadeDuration({required bool reduceMotion}) =>
    reduceMotion ? Duration.zero : const Duration(milliseconds: 200);
