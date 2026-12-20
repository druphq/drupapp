import 'package:drup/theme/app_style.dart';
import 'package:drup/utils/extension.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

/// How long the rider has left to pay, in plain words: "1 hour",
/// "2 hours", "25 minutes". drup-api sets the deadline from how far off the
/// trip is (10 minutes up to 12 hours), so it isn't always an hour.
String paymentWindowText(DateTime deadline, {DateTime? now}) {
  final minutes = deadline.difference(now ?? DateTime.now()).inMinutes;
  // A minute or two passes before the rider reads it: 58 minutes is "1 hour".
  if (minutes < 55) {
    final m = minutes < 1 ? 1 : minutes;
    return m == 1 ? '1 minute' : '$m minutes';
  }
  final hours = (minutes / 60).round().clamp(1, 24);
  return hours == 1 ? '1 hour' : '$hours hours';
}

/// The line under "Ride Reserved", such as "Please make payment within
/// 1 hour (by 9:00 PM) to book your ride."
String reservedMessage(String what, DateTime? deadline, {DateTime? now}) {
  if (deadline == null) {
    return 'Please make payment before the deadline to book your $what.';
  }
  // intl puts a narrow no break space before AM/PM; use a plain one.
  final by = DateFormat.jm().format(deadline).replaceAll('\u202f', ' ');
  return 'Please make payment within ${paymentWindowText(deadline, now: now)} '
      '(by $by) to book your $what. You can pay any time from My Rides.';
}

/// Shown after Pay later: the trip is held, not booked, until it's paid.
Future<void> showReservedDialog(
  BuildContext context, {
  required String what,
  DateTime? deadline,
}) {
  final title = what == 'delivery' ? 'Delivery Reserved' : 'Ride Reserved';
  return _showResultDialog(
    context,
    icon: Icons.schedule,
    iconColor: context.colors.accent,
    title: title,
    message: reservedMessage(what, deadline),
  );
}

/// Shown when the payment page couldn't open. A snackbar would sit under the
/// booking sheet, out of sight, so this is a dialog.
Future<void> showPaymentStartFailedDialog(
  BuildContext context,
) => _showResultDialog(
  context,
  icon: Icons.error_outline,
  iconColor: context.colors.textSecondary,
  title: "Payment didn't start",
  message:
      "We couldn't open the payment page. Check your connection and try again.",
);

/// Shown on ride details right after paying, once the server says it's paid.
Future<void> showRidePaidDialog(BuildContext context) => _showResultDialog(
  context,
  icon: Icons.check_circle,
  iconColor: context.colors.success,
  title: 'Ride paid',
  message:
      "Your ride is booked. We'll tell you when a driver accepts, and when they arrive.",
);

/// Shown when the payment page closed but the ride still isn't paid.
Future<void> showPaymentNotConfirmedDialog(
  BuildContext context,
) => _showResultDialog(
  context,
  icon: Icons.error_outline,
  iconColor: context.colors.textSecondary,
  title: 'Payment not confirmed',
  message:
      "We couldn't confirm your payment yet. If you paid, check this ride again in a minute. If not, tap Make Payment before the deadline.",
);

Future<void> _showResultDialog(
  BuildContext context, {
  required IconData icon,
  required Color iconColor,
  required String title,
  required String message,
}) {
  return showDialog<void>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      icon: Icon(icon, size: 48, color: iconColor),
      title: Text(
        title,
        textAlign: TextAlign.center,
        style: TextStyles.t3.copyWith(
          fontSize: FontSizes.s20,
          fontWeight: FontWeight.w600,
        ),
      ),
      content: Text(
        message,
        textAlign: TextAlign.center,
        style: TextStyles.t2.copyWith(
          fontSize: FontSizes.s16,
          color: dialogContext.colors.textSecondary,
        ),
      ),
      actionsAlignment: MainAxisAlignment.center,
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext),
          style: TextButton.styleFrom(minimumSize: const Size(120, 48)),
          child: Text(
            'OK',
            style: TextStyles.t1.copyWith(
              fontSize: FontSizes.s16,
              fontWeight: FontWeight.w600,
              color: dialogContext.colors.accent,
            ),
          ),
        ),
      ],
    ),
  );
}
