import 'package:drup/features/call_log/provider/call_log_notifier.dart';
import 'package:drup/theme/app_style.dart';
import 'package:drup/theme/fixed_colors.dart';
import 'package:drup/utils/extension.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// "Calls" in a menu, right after Messages, with the red count of unseen
/// missed calls in the signed in mode (drupapp spec 0010, AC-18). The count is
/// read each time the menu opens.
class CallsMenuItem extends ConsumerWidget {
  const CallsMenuItem({
    super.key,
    required this.onTap,
    this.enabled = true,
    this.contentPadding,
    this.titleStyle,
  });

  final VoidCallback onTap;
  final bool enabled;

  /// To match the menu it sits in.
  final EdgeInsetsGeometry? contentPadding;
  final TextStyle? titleStyle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final count = ref.watch(missedCallCountProvider);
    final color = enabled
        ? colors.accent
        : colors.textSecondary.withValues(alpha: 0.8);
    return ListTile(
      leading: Icon(Icons.call_outlined, color: color, size: 20),
      contentPadding: contentPadding,
      title: Text(
        'Calls',
        style: (titleStyle ?? TextStyles.t2).copyWith(
          fontSize: 16,
          fontWeight: FontWeight.w400,
          color: enabled ? titleStyle?.color : color,
        ),
      ),
      trailing: count == 0
          ? null
          : Semantics(
              label: '$count missed ${count == 1 ? 'call' : 'calls'}',
              child: ExcludeSemantics(
                child: Container(
                  constraints: const BoxConstraints(minWidth: 24),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: colors.error,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    count > 99 ? '99+' : '$count',
                    textAlign: TextAlign.center,
                    style: TextStyles.t2.copyWith(
                      fontSize: 13,
                      color: FixedColors.white,
                    ),
                  ),
                ),
              ),
            ),
      onTap: enabled ? onTap : null,
    );
  }
}
