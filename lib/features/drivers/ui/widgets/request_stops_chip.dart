import 'package:drup/features/drivers/model/request_stops.dart';
import 'package:drup/theme/app_style.dart';
import 'package:drup/utils/extension.dart';
import 'package:flutter/material.dart';
import 'package:gap/gap.dart';

/// "4 stops · 3 drops" on a multi stop offer, so a driver knows the job's size
/// before accepting it (spec 0007). Draws nothing for a single trip.
class RequestStopsChip extends StatelessWidget {
  const RequestStopsChip({super.key, required this.ride, this.explain = false});

  final Map<String, dynamic> ride;

  /// Adds why only the first and last address show before accepting.
  final bool explain;

  @override
  Widget build(BuildContext context) {
    final label = requestStopsLabel(ride);
    if (label == null) return const SizedBox.shrink();
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: context.colors.accent.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.pin_drop_outlined, size: 20, color: context.colors.accent),
          const Gap(8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyles.t2.copyWith(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: context.colors.accent,
                  ),
                ),
                if (explain) ...[
                  const Gap(2),
                  Text(
                    'You see every stop after you accept.',
                    style: TextStyles.t2.copyWith(
                      fontSize: 14,
                      color: context.colors.textSecondary,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
