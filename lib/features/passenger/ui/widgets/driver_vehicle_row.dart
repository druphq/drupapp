import 'package:drup/resources/app_dimen.dart';
import 'package:drup/theme/app_style.dart';
import 'package:drup/utils/extension.dart';
import 'package:flutter/material.dart';
import 'package:gap/gap.dart';

/// The matched driver and their car, so the rider can check that the car
/// pulling up is the right one: photo, name, "colour make model" and the plate.
/// The car line and the plate hide when the driver hasn't added them.
class DriverVehicleRow extends StatelessWidget {
  const DriverVehicleRow({
    super.key,
    required this.name,
    this.photoUrl,
    this.vehicle,
    this.plate,
    this.subtitle,
  });

  final String name;
  final String? photoUrl;

  /// "Black Toyota Corolla".
  final String? vehicle;
  final String? plate;

  /// An extra line under the car, such as the pickup time.
  final String? subtitle;

  static String? _clean(String? value) {
    final trimmed = value?.trim();
    return (trimmed == null || trimmed.isEmpty) ? null : trimmed;
  }

  @override
  Widget build(BuildContext context) {
    final photo = _clean(photoUrl);
    final car = _clean(vehicle);
    final plateText = _clean(plate)?.toUpperCase();
    final extra = _clean(subtitle);
    final secondary = TextStyles.t2.copyWith(
      fontSize: FontSizes.s16,
      color: context.colors.textSecondary,
    );

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        CircleAvatar(
          radius: 24,
          backgroundColor: context.colors.textPrimary.withValues(alpha: 0.1),
          backgroundImage: photo != null ? NetworkImage(photo) : null,
          child: photo == null
              ? Icon(Icons.person, color: context.colors.textSecondary)
              : null,
        ),
        const Gap(12.0),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _clean(name) ?? 'Your driver',
                style: TextStyles.t1.copyWith(
                  fontSize: FontSizes.s16,
                  fontWeight: FontWeight.w700,
                  color: context.colors.textPrimary,
                ),
              ),
              if (car != null) ...[const Gap(2.0), Text(car, style: secondary)],
              if (plateText != null) ...[
                const Gap(6.0),
                Semantics(
                  label: 'Plate number $plateText',
                  excludeSemantics: true,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10.0,
                      vertical: 4.0,
                    ),
                    decoration: BoxDecoration(
                      border: Border.all(color: context.colors.accent),
                      borderRadius: BorderRadius.circular(Corners.c4),
                      color: context.colors.surfaceMuted,
                    ),
                    child: Text(
                      plateText,
                      style: TextStyles.t2.copyWith(
                        fontSize: FontSizes.s16,
                        color: context.colors.accent,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 1.0,
                      ),
                    ),
                  ),
                ),
              ],
              if (extra != null) ...[
                const Gap(6.0),
                Text(extra, style: secondary),
              ],
            ],
          ),
        ),
      ],
    );
  }
}
