import 'package:drup/features/app_config/app_config_repository.dart';
import 'package:drup/features/chat/provider/chat_list_notifier.dart';
import 'package:drup/theme/app_style.dart';
import 'package:drup/theme/fixed_colors.dart';
import 'package:drup/utils/extension.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// "Chats" in a menu, next to Calls, with the red count of unread messages
/// in the signed in mode (AC-28). Hidden unless the chat switch is on, read
/// fresh each time the menu opens (AC-1).
class ChatsMenuItem extends ConsumerWidget {
  const ChatsMenuItem({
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
    if (ref.watch(chatEnabledProvider).valueOrNull != true) {
      return const SizedBox.shrink();
    }
    final colors = context.colors;
    final count = ref.watch(chatUnreadTotalProvider);
    final color = enabled
        ? colors.accent
        : colors.textSecondary.withValues(alpha: 0.8);
    return ListTile(
      leading: Icon(Icons.chat_bubble_outline, color: color, size: 20),
      contentPadding: contentPadding,
      minTileHeight: 48,
      title: Text(
        'Chats',
        style: (titleStyle ?? TextStyles.t2).copyWith(
          fontSize: 16,
          fontWeight: FontWeight.w400,
          color: enabled ? titleStyle?.color : color,
        ),
      ),
      trailing: count == 0
          ? null
          : Semantics(
              label: '$count unread ${count == 1 ? 'message' : 'messages'}',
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
