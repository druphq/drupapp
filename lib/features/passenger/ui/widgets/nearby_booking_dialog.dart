import 'package:drup/theme/app_style.dart';
import 'package:drup/utils/extension.dart';
import 'package:flutter/material.dart';

/// Asks the server's near booking question, such as "You already have a ride
/// at 9:00 PM. Book another one?" (spec 0003, AC-3). True only when the rider
/// taps **Book another**; Cancel, back, or tapping outside all mean no.
Future<bool> showNearbyBookingDialog(
  BuildContext context,
  String question,
) async {
  final yes = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      content: Text(
        question,
        style: TextStyles.t2.copyWith(
          fontSize: FontSizes.s16,
          color: context.colors.textPrimary,
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          style: TextButton.styleFrom(minimumSize: const Size(64, 48)),
          child: Text(
            'Cancel',
            style: TextStyles.t2.copyWith(
              fontSize: FontSizes.s16,
              color: context.colors.textSecondary,
            ),
          ),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context, true),
          style: TextButton.styleFrom(minimumSize: const Size(64, 48)),
          child: Text(
            'Book another',
            style: TextStyles.t1.copyWith(
              fontSize: FontSizes.s16,
              fontWeight: FontWeight.w600,
              color: context.colors.accent,
            ),
          ),
        ),
      ],
    ),
  );
  return yes ?? false;
}
