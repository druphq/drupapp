import 'package:flutter/material.dart';

/// The app's named color roles, each with a light and a dark value
/// (spec 0011, *Color roles*). Screens read them through `context.colors`
/// and never use a fixed color.
///
/// Rules of thumb:
/// * `*Text` roles are for text; the plain status roles are for fills,
///   dots, icons and borders.
/// * On a `*Soft` background, text uses [textPrimary].
@immutable
class AppPalette extends ThemeExtension<AppPalette> {
  const AppPalette({
    required this.background,
    required this.surface,
    required this.surfaceMuted,
    required this.inputFill,
    required this.divider,
    required this.textPrimary,
    required this.textSecondary,
    required this.textHint,
    required this.accent,
    required this.onAccent,
    required this.accentSoft,
    required this.brandPanel,
    required this.onBrandPanel,
    required this.brandPanelCard,
    required this.success,
    required this.successText,
    required this.successSoft,
    required this.error,
    required this.errorText,
    required this.errorSoft,
    required this.warning,
    required this.attention,
    required this.warningText,
    required this.warningSoft,
    required this.info,
    required this.infoText,
    required this.readTick,
    required this.shadow,
    required this.scrim,
  });

  /// Page behind everything.
  final Color background;

  /// Cards, sheets, dialogs, nav bars, ad slots.
  final Color surface;

  /// Filled inputs, chips, gray wells, skeletons.
  final Color surfaceMuted;

  /// Filled text and phone inputs. Kept apart from [surfaceMuted] so the
  /// light fields keep today's gray and stay visible on [background].
  final Color inputFill;

  /// Lines, card and input edges.
  final Color divider;

  /// Body text, headings, one color dark icons.
  final Color textPrimary;

  /// Secondary copy, captions, timestamps.
  final Color textSecondary;

  /// Placeholders, disabled text.
  final Color textHint;

  /// Brand fills, primary buttons, selected states, links, navy icons.
  final Color accent;

  /// Text and icons on [accent] and on status fills.
  final Color onAccent;

  /// Selected rows, brand tinted wells.
  final Color accentSoft;

  /// Large brand panels (rider home panel, confirm sheets, Support and
  /// Verify headers): navy in light, a deep navy in dark so a big panel
  /// never glares at night.
  final Color brandPanel;

  /// Text and icons on [brandPanel].
  final Color onBrandPanel;

  /// Cards sitting on [brandPanel] (the rider home Delivery and Schedule
  /// cards), lifted above the panel in dark.
  final Color brandPanelCard;

  final Color success;
  final Color successText;
  final Color successSoft;

  final Color error;
  final Color errorText;
  final Color errorSoft;

  /// Amber fills and icons.
  final Color warning;

  /// Orange fills and icons.
  final Color attention;

  /// Amber or orange text.
  final Color warningText;
  final Color warningSoft;

  /// Blue fills and icons.
  final Color info;
  final Color infoText;

  /// Two blue ticks on your own chat bubble, on [accent]: clearly apart from
  /// the grey delivered ticks in both themes (drupapp spec 0012, AC-20).
  final Color readTick;

  final Color shadow;

  /// Dim behind sheets and dialogs.
  final Color scrim;

  static const light = AppPalette(
    background: Color(0xFFF5F5F5),
    surface: Color(0xFFFFFFFF),
    surfaceMuted: Color(0xFFF0F0F0),
    inputFill: Color(0xFFD2D2D2),
    divider: Color(0xFFE0E0E0),
    textPrimary: Color(0xFF000000),
    textSecondary: Color(0xFF6B6B6B),
    textHint: Color(0xFFBDBDBD),
    accent: Color(0xFF222D65),
    onAccent: Color(0xFFFFFFFF),
    accentSoft: Color(0xFFE2E7F2),
    brandPanel: Color(0xFF222D65),
    onBrandPanel: Color(0xFFFFFFFF),
    brandPanelCard: Color(0xFFF0F0F0),
    success: Color(0xFF4CAF50),
    successText: Color(0xFF2B7A30),
    successSoft: Color(0xFFE8F5E9),
    error: Color(0xFFF44336),
    errorText: Color(0xFFC62828),
    errorSoft: Color(0xFFFFEBEE),
    warning: Color(0xFFFFC107),
    attention: Color(0xFFFFA500),
    warningText: Color(0xFF8A5A00),
    warningSoft: Color(0xFFFFF3E0),
    info: Color(0xFF2196F3),
    infoText: Color(0xFF1565C0),
    readTick: Color(0xFF7CC4FF),
    shadow: Color(0x1A000000),
    scrim: Color(0x73000000),
  );

  static const dark = AppPalette(
    background: Color(0xFF0B0D14),
    surface: Color(0xFF12151F),
    surfaceMuted: Color(0xFF1A1E2B),
    inputFill: Color(0xFF1A1E2B),
    divider: Color(0xFF2A3042),
    textPrimary: Color(0xFFEDEFF5),
    textSecondary: Color(0xFFA9B0C4),
    textHint: Color(0xFF5C637A),
    accent: Color(0xFF9AA6DA),
    onAccent: Color(0xFF0E1330),
    accentSoft: Color(0xFF1A2140),
    brandPanel: Color(0xFF1A2140),
    onBrandPanel: Color(0xFFEDEFF5),
    brandPanelCard: Color(0xFF262E52),
    success: Color(0xFF6FCF87),
    successText: Color(0xFF6FCF87),
    successSoft: Color(0xFF0F2A18),
    error: Color(0xFFFF8A80),
    errorText: Color(0xFFFF8A80),
    errorSoft: Color(0xFF331414),
    warning: Color(0xFFF5B84A),
    attention: Color(0xFFF5B84A),
    warningText: Color(0xFFF5B84A),
    warningSoft: Color(0xFF2E2108),
    info: Color(0xFF90CAF9),
    infoText: Color(0xFF90CAF9),
    readTick: Color(0xFF0B4FD6),
    shadow: Color(0x66000000),
    scrim: Color(0x99000000),
  );

  @override
  AppPalette copyWith({
    Color? background,
    Color? surface,
    Color? surfaceMuted,
    Color? inputFill,
    Color? divider,
    Color? textPrimary,
    Color? textSecondary,
    Color? textHint,
    Color? accent,
    Color? onAccent,
    Color? accentSoft,
    Color? brandPanel,
    Color? onBrandPanel,
    Color? brandPanelCard,
    Color? success,
    Color? successText,
    Color? successSoft,
    Color? error,
    Color? errorText,
    Color? errorSoft,
    Color? warning,
    Color? attention,
    Color? warningText,
    Color? warningSoft,
    Color? info,
    Color? infoText,
    Color? readTick,
    Color? shadow,
    Color? scrim,
  }) {
    return AppPalette(
      background: background ?? this.background,
      surface: surface ?? this.surface,
      surfaceMuted: surfaceMuted ?? this.surfaceMuted,
      inputFill: inputFill ?? this.inputFill,
      divider: divider ?? this.divider,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      textHint: textHint ?? this.textHint,
      accent: accent ?? this.accent,
      onAccent: onAccent ?? this.onAccent,
      accentSoft: accentSoft ?? this.accentSoft,
      brandPanel: brandPanel ?? this.brandPanel,
      onBrandPanel: onBrandPanel ?? this.onBrandPanel,
      brandPanelCard: brandPanelCard ?? this.brandPanelCard,
      success: success ?? this.success,
      successText: successText ?? this.successText,
      successSoft: successSoft ?? this.successSoft,
      error: error ?? this.error,
      errorText: errorText ?? this.errorText,
      errorSoft: errorSoft ?? this.errorSoft,
      warning: warning ?? this.warning,
      attention: attention ?? this.attention,
      warningText: warningText ?? this.warningText,
      warningSoft: warningSoft ?? this.warningSoft,
      info: info ?? this.info,
      infoText: infoText ?? this.infoText,
      readTick: readTick ?? this.readTick,
      shadow: shadow ?? this.shadow,
      scrim: scrim ?? this.scrim,
    );
  }

  /// Fades every role during a theme switch (without this the custom roles
  /// would snap instead of fading with the rest of the theme).
  @override
  AppPalette lerp(ThemeExtension<AppPalette>? other, double t) {
    if (other is! AppPalette) return this;
    Color l(Color a, Color b) => Color.lerp(a, b, t)!;
    return AppPalette(
      background: l(background, other.background),
      surface: l(surface, other.surface),
      surfaceMuted: l(surfaceMuted, other.surfaceMuted),
      inputFill: l(inputFill, other.inputFill),
      divider: l(divider, other.divider),
      textPrimary: l(textPrimary, other.textPrimary),
      textSecondary: l(textSecondary, other.textSecondary),
      textHint: l(textHint, other.textHint),
      accent: l(accent, other.accent),
      onAccent: l(onAccent, other.onAccent),
      accentSoft: l(accentSoft, other.accentSoft),
      brandPanel: l(brandPanel, other.brandPanel),
      onBrandPanel: l(onBrandPanel, other.onBrandPanel),
      brandPanelCard: l(brandPanelCard, other.brandPanelCard),
      success: l(success, other.success),
      successText: l(successText, other.successText),
      successSoft: l(successSoft, other.successSoft),
      error: l(error, other.error),
      errorText: l(errorText, other.errorText),
      errorSoft: l(errorSoft, other.errorSoft),
      warning: l(warning, other.warning),
      attention: l(attention, other.attention),
      warningText: l(warningText, other.warningText),
      warningSoft: l(warningSoft, other.warningSoft),
      info: l(info, other.info),
      infoText: l(infoText, other.infoText),
      readTick: l(readTick, other.readTick),
      shadow: l(shadow, other.shadow),
      scrim: l(scrim, other.scrim),
    );
  }
}
