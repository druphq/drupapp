import 'package:drup/core/animation/reduce_motion.dart';
import 'package:drup/features/app_config/app_config_repository.dart';
import 'package:drup/features/chat/model/chat.dart';
import 'package:drup/features/chat/provider/chat_list_notifier.dart';
import 'package:drup/features/chat/provider/chat_sync.dart';
import 'package:drup/features/chat/repository/chat_repository.dart';
import 'package:drup/router/app_routes.dart';
import 'package:drup/theme/app_style.dart';
import 'package:drup/theme/fixed_colors.dart';
import 'package:drup/utils/extension.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// "Group chat" on the "Riding with" card (drupapp spec 0012, AC-29): opens
/// the shared trip's group chat, creating it on the first tap, with a red
/// count of its unread messages.
///
/// Shows nothing unless both the chat and the group chat switches are on,
/// read fresh and hidden while loading or on error (AC-1). The card itself
/// shows only while this rider is in a group of 2 or more, so sending is open
/// whenever this button is there.
class GroupChatButton extends ConsumerStatefulWidget {
  const GroupChatButton({
    super.key,
    required this.rideId,
    required this.hostRideId,
  });

  /// The rider's own ride (host or joiner), sent to open the chat.
  final String rideId;

  /// The trip's host ride, which the group chat is keyed by.
  final String hostRideId;

  @override
  ConsumerState<GroupChatButton> createState() => _GroupChatButtonState();
}

class _GroupChatButtonState extends ConsumerState<GroupChatButton> {
  bool _opening = false;

  Future<void> _open() async {
    if (_opening) return;
    setState(() => _opening = true);
    final response = await ref
        .read(chatRepositoryProvider)
        .openGroupChat(widget.rideId);
    if (!mounted) return;
    setState(() => _opening = false);
    final chat = response.data;
    if (!response.success || chat == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(response.message ?? chatErrorFallback)),
      );
      return;
    }
    await ref.read(chatSourceProvider)?.saveChat(chat);
    if (!mounted) return;
    await context.push(
      Uri(
        path: AppRoutes.chatRoute,
        queryParameters: {'chatId': chat.id},
      ).toString(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final enabled = ref.watch(groupChatEnabledProvider).valueOrNull == true;
    if (!enabled || widget.rideId.isEmpty || widget.hostRideId.isEmpty) {
      return const SizedBox.shrink();
    }
    final chats = ref.watch(rideChatsProvider(widget.hostRideId));
    final group = chats?.where((c) => c.isGroup).firstOrNull;
    final unread = group?.unreadCount ?? 0;
    final colors = context.colors;
    final button = Semantics(
      button: true,
      label: unread == 0
          ? 'Group chat with the other riders'
          : 'Group chat with the other riders, $unread unread '
                '${unread == 1 ? 'message' : 'messages'}',
      excludeSemantics: true,
      child: SizedBox(
        height: 48,
        child: OutlinedButton.icon(
          style: OutlinedButton.styleFrom(
            foregroundColor: colors.accent,
            side: BorderSide(color: colors.accent),
            minimumSize: const Size(48, 48),
            padding: const EdgeInsets.symmetric(horizontal: 16),
          ),
          onPressed: _opening ? null : _open,
          icon: AnimatedSwitcher(
            duration: prefersLessMotion(context)
                ? Duration.zero
                : const Duration(milliseconds: 150),
            child: _opening
                ? SizedBox(
                    key: const ValueKey('opening'),
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: colors.accent,
                    ),
                  )
                : const Icon(
                    Icons.forum_outlined,
                    key: ValueKey('chat'),
                    size: 20,
                  ),
          ),
          label: Text(
            'Group chat',
            style: TextStyles.t2.copyWith(color: colors.accent),
          ),
        ),
      ),
    );
    return Badge(
      isLabelVisible: unread > 0,
      backgroundColor: colors.error,
      textColor: FixedColors.white,
      offset: const Offset(-2, -4),
      label: Text(unread > 99 ? '99+' : '$unread'),
      child: button,
    );
  }
}
