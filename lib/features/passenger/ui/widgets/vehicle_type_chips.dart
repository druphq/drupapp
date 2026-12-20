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
  });

  final List<String> types;
  final String? selected;
  final ValueChanged<String> onSelected;
  final bool enabled;

  /// The price shown on a chip, e.g. "₦1,200"; none when null.
  final String? Function(String type)? priceOf;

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
            child: ChoiceChip(
              label: Text(
                price == null ? label(type) : '${label(type)}  $price',
              ),
              selected: isSelected,
              onSelected: enabled && !isSelected
                  ? (_) => onSelected(type)
                  : null,
              selectedColor: context.colors.accent,
              labelStyle: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: isSelected ? context.colors.onAccent : null,
              ),
              materialTapTargetSize: MaterialTapTargetSize.padded,
              showCheckmark: false,
            ),
          );
        },
      ),
    );
  }
}
