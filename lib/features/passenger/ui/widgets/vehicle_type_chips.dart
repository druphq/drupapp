import 'package:drup/utils/extension.dart';
import 'package:flutter/material.dart';

/// The rider's vehicle choice above the ride options (spec 0002, AC-1, AC-2),
/// and the sender's on the delivery sheet, with a price on each (AC-15).
/// Shows only the types the server prices on this route; one is selected.
class VehicleTypeChips extends StatelessWidget {
  const VehicleTypeChips({
    super.key,
    required this.types,
    required this.selected,
    required this.onSelected,
    this.enabled = true,
    this.priceOf,
    this.onPanel = false,
  });

  final List<String> types;
  final String? selected;
  final ValueChanged<String> onSelected;
  final bool enabled;

  /// The price shown on a chip, e.g. "₦1,200"; none when null.
  final String? Function(String type)? priceOf;

  /// Sits on the dark brand panel (the delivery sheet), not on a surface.
  final bool onPanel;

  /// One choice chip, coloured for a surface or for the brand panel. On the
  /// panel the selected chip is filled with the panel's text colour, since
  /// the light theme's accent is the panel's own navy.
  static Widget chip(
    BuildContext context, {
    required String text,
    required bool selected,
    required VoidCallback? onTap,
    bool onPanel = false,
  }) {
    final colors = context.colors;
    final fill = onPanel ? colors.onBrandPanel : colors.accent;
    final selectedText = onPanel ? colors.brandPanel : colors.onAccent;
    return ChoiceChip(
      label: Text(text),
      selected: selected,
      onSelected: onTap == null ? null : (_) => onTap(),
      backgroundColor: onPanel ? colors.brandPanel : null,
      disabledColor: onPanel ? colors.brandPanel : null,
      selectedColor: fill,
      side: onPanel
          ? BorderSide(color: colors.onBrandPanel.withValues(alpha: 0.6))
          : null,
      labelStyle: TextStyle(
        fontSize: 16,
        fontWeight: FontWeight.w600,
        color: selected ? selectedText : (onPanel ? colors.onBrandPanel : null),
      ),
      materialTapTargetSize: MaterialTapTargetSize.padded,
      showCheckmark: false,
    );
  }

  static String label(String type) => switch (type) {
    'motorcycle' => 'Motorcycle',
    'suv' => 'SUV',
    'van' => 'Van',
    'luxury' => 'Luxury',
    _ => 'Sedan',
  };

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 48,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: types.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          final type = types[index];
          final isSelected = type == selected;
          final price = priceOf?.call(type);
          return Center(
            child: chip(
              context,
              text: price == null ? label(type) : '${label(type)}  $price',
              selected: isSelected,
              // The selected chip stays enabled so it keeps its colour.
              onTap: enabled
                  ? () {
                      if (!isSelected) onSelected(type);
                    }
                  : null,
              onPanel: onPanel,
            ),
          );
        },
      ),
    );
  }
}
