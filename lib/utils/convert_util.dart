import 'package:flutter/material.dart';

import 'extension.dart';

/// Text and icon color for a ride status badge (spec 0011 roles).
Color statusColor(BuildContext context, String status) {
  final c = context.colors;
  switch (status.toLowerCase()) {
    case 'completed':
      return c.successText;
    case 'cancelled' || 'expired':
      return c.errorText;
    case 'in_progress' || 'matched' || 'picked_up':
      return c.accent;
    case 'confirmed':
      return c.accent;
    default:
      return c.warningText;
  }
}

/// Background for a ride status badge.
Color statusBg(BuildContext context, String status) {
  final c = context.colors;
  switch (status.toLowerCase()) {
    case 'completed':
      return c.successSoft;
    case 'cancelled' || 'expired':
      return c.errorSoft;
    case 'in_progress' || 'matched' || 'picked_up':
      return c.accentSoft;
    case 'confirmed':
      return c.accentSoft;
    default:
      return c.warningSoft;
  }
}
