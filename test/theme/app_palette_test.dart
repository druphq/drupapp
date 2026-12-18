import 'package:drup/theme/app_palette.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

double _contrast(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  final hi = la > lb ? la : lb;
  final lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}

/// Spec 0011, *Contrast pairs*: (name, foreground, background).
List<(String, Color, Color)> _pairs(AppPalette p) {
  final texts = {
    'textPrimary': p.textPrimary,
    'textSecondary': p.textSecondary,
    'accent': p.accent,
    'successText': p.successText,
    'errorText': p.errorText,
    'warningText': p.warningText,
    'infoText': p.infoText,
  };
  final grounds = {
    'background': p.background,
    'surface': p.surface,
    'surfaceMuted': p.surfaceMuted,
  };
  return [
    for (final t in texts.entries)
      for (final g in grounds.entries) ('${t.key} on ${g.key}', t.value, g.value),
    ('onAccent on accent', p.onAccent, p.accent),
    ('textPrimary on inputFill', p.textPrimary, p.inputFill),
    ('onBrandPanel on brandPanel', p.onBrandPanel, p.brandPanel),
    ('brandPanel on onBrandPanel', p.brandPanel, p.onBrandPanel),
    ('textPrimary on brandPanelCard', p.textPrimary, p.brandPanelCard),
    ('textSecondary on brandPanelCard', p.textSecondary, p.brandPanelCard),
    for (final soft in {
      'accentSoft': p.accentSoft,
      'successSoft': p.successSoft,
      'errorSoft': p.errorSoft,
      'warningSoft': p.warningSoft,
    }.entries)
      ('textPrimary on ${soft.key}', p.textPrimary, soft.value),
    // Status badges: each status text color on its own tint (spec 0011).
    ('accent on accentSoft', p.accent, p.accentSoft),
    ('successText on successSoft', p.successText, p.successSoft),
    ('errorText on errorSoft', p.errorText, p.errorSoft),
    ('warningText on warningSoft', p.warningText, p.warningSoft),
  ];
}

void main() {
  group('contrast (AC-7)', () {
    for (final (name, palette) in [
      ('light', AppPalette.light),
      ('dark', AppPalette.dark),
    ]) {
      test('every pair in the $name palette is at least 4.5:1', () {
        final failures = [
          for (final (pair, fg, bg) in _pairs(palette))
            if (_contrast(fg, bg) < 4.5)
              '$pair: ${_contrast(fg, bg).toStringAsFixed(2)}:1',
        ];
        expect(failures, isEmpty);
      });
    }
  });

  test('the light palette keeps today\'s colors (AC-12)', () {
    const p = AppPalette.light;
    // The value each role replaced (the old AppColors name is noted), per
    // the spec's mapping table.
    expect(p.background, const Color(0xFFF5F5F5) /* was AppColors.background */);
    expect(p.surface, const Color(0xFFFFFFFF) /* was AppColors.cardBackground */);
    expect(p.surfaceMuted, const Color(0xFFF0F0F0) /* was AppColors.surface */);
    expect(p.inputFill, const Color(0xFFD2D2D2) /* was AppColors.filledColor */);
    expect(p.divider, const Color(0xFFE0E0E0) /* was AppColors.divider */);
    expect(p.textPrimary, const Color(0xFF000000) /* was AppColors.textPrimary */);
    expect(p.textHint, const Color(0xFFBDBDBD) /* was AppColors.textLight */);
    expect(p.accent, const Color(0xFF222D65) /* was AppColors.accent */);
    expect(p.onAccent, const Color(0xFFFFFFFF) /* was AppColors.white */);
    expect(p.brandPanel, const Color(0xFF222D65) /* navy panels, as before */);
    expect(p.brandPanelCard, const Color(0xFFF0F0F0) /* home panel cards */);
    expect(p.onBrandPanel, const Color(0xFFFFFFFF) /* white on them */);
    expect(p.accentSoft, const Color(0xFFE2E7F2) /* was AppColors.surface100 */);
    expect(p.success, const Color(0xFF4CAF50) /* was AppColors.success */);
    expect(p.successSoft, const Color(0xFFE8F5E9) /* was AppColors.green50 */);
    expect(p.error, const Color(0xFFF44336) /* was AppColors.error */);
    expect(p.warning, const Color(0xFFFFC107) /* was AppColors.warning */);
    expect(p.attention, const Color(0xFFFFA500) /* was AppColors.orange400 */);
    expect(p.warningSoft, const Color(0xFFFFF3E0) /* was AppColors.orange50 */);
    expect(p.info, const Color(0xFF2196F3) /* was AppColors.primary */);
    expect(p.shadow, const Color(0x1A000000) /* was AppColors.shadow */);

    // The darker text colors the spec allows, so they pass AA.
    expect(p.textSecondary, const Color(0xFF6B6B6B));
    expect(p.successText, const Color(0xFF2B7A30));
    expect(p.errorText, const Color(0xFFC62828));
    expect(p.warningText, const Color(0xFF8A5A00));
    // Paler red tint, so red badge text passes AA (was #FFB2B2).
    expect(p.errorSoft, const Color(0xFFFFEBEE));
  });

  test('lerp fades every role between the two palettes', () {
    final mid = AppPalette.light.lerp(AppPalette.dark, 0.5);
    expect(mid.background, Color.lerp(AppPalette.light.background, AppPalette.dark.background, 0.5));
    expect(mid.scrim, Color.lerp(AppPalette.light.scrim, AppPalette.dark.scrim, 0.5));
    expect(AppPalette.light.lerp(AppPalette.dark, 1).accent, AppPalette.dark.accent);
  });
}
