import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../theme/app_style.dart';
import '../../theme/theme_choice.dart';
import '../../theme/theme_flag.dart';
import '../../utils/extension.dart';

/// The Appearance row for the rider and driver Account screens (spec 0011,
/// AC-2). It brings its own divider above it, so it drops into a list of
/// menu rows separated by dividers. Hidden while dark mode is switched off
/// (AC-11).
class AppearanceRow extends ConsumerWidget {
  const AppearanceRow({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(darkModeReadyProvider)) return const SizedBox.shrink();

    final colors = context.colors;
    final current = _lookOnScreen(context);

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Divider(height: 1, indent: 20, endIndent: 20, color: colors.divider),
        // One clear announcement, "Appearance, Dark", instead of the two
        // texts run together.
        Semantics(
          button: true,
          label: 'Appearance, ${_label(current)}',
          excludeSemantics: true,
          child: ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 20),
            leading: Icon(
              Icons.dark_mode_outlined,
              size: 18,
              color: colors.accent,
            ),
            title: Text(
              'Appearance',
              style: TextStyles.h3.copyWith(
                fontSize: 16,
                color: colors.textPrimary,
              ),
            ),
            trailing: Text(
              _label(current),
              style: TextStyles.h3.copyWith(
                fontSize: 16,
                color: colors.textSecondary,
              ),
            ),
            onTap: () => showAppearanceSheet(context),
          ),
        ),
      ],
    );
  }
}

/// Opens the Appearance sheet: Light or Dark, with the look on screen now
/// ticked (AC-2). Tapping either saves it, closes the sheet and applies it
/// everywhere (AC-3).
Future<void> showAppearanceSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (_) => const _AppearanceSheet(),
  );
}

class _AppearanceSheet extends ConsumerWidget {
  const _AppearanceSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final current = _lookOnScreen(context);

    Widget option(ThemeChoice choice) {
      final selected = choice == current;
      return Semantics(
        inMutuallyExclusiveGroup: true,
        checked: selected,
        button: true,
        child: ListTile(
          minTileHeight: 56,
          contentPadding: const EdgeInsets.symmetric(horizontal: 24),
          title: Text(
            _label(choice),
            style: TextStyles.h3.copyWith(
              fontSize: 16,
              color: colors.textPrimary,
            ),
          ),
          trailing: selected
              ? Icon(Icons.check, color: colors.accent)
              : const SizedBox.shrink(),
          onTap: () {
            ref.read(themeChoiceProvider.notifier).choose(choice);
            Navigator.of(context).pop();
          },
        ),
      );
    }

    return SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
            child: Semantics(
              header: true,
              child: Text(
                'Appearance',
                style: TextStyles.t1.copyWith(color: colors.textPrimary),
              ),
            ),
          ),
          option(ThemeChoice.light),
          option(ThemeChoice.dark),
          const SizedBox(height: 8),
        ],
      ),
    );
  }
}

/// The look on screen now, which is what the row names and the sheet ticks
/// even before a pick.
ThemeChoice _lookOnScreen(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
    ? ThemeChoice.dark
    : ThemeChoice.light;

String _label(ThemeChoice choice) => switch (choice) {
  ThemeChoice.light => 'Light',
  ThemeChoice.dark => 'Dark',
};
