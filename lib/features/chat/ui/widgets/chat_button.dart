import 'package:drup/core/animation/reduce_motion.dart';
import 'package:drup/features/app_config/app_config_repository.dart';
import 'package:drup/features/calls/model/call.dart';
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

/// "Chat" beside the Call button on a ride (drupapp spec 0012, AC-29): opens
/// the one to one chat with the other person, creating it on the first tap,
/// with a red count of their unread messages.
///
/// Shows nothing unless the chat switch is on (read fresh, hidden while
/// loading or on error, AC-1) and either the pair may chat now, which is the
/// same window as calling (AC-4), or a chat between them already exists, which
/// then opens read only. Where the ride has more than one chat (a replaced
/// driver), it opens the newest.
class ChatButton extends ConsumerStatefulWidget {
  const ChatButton({
    super.key,
    required this.rideId,
    required this.calling,
    required this.otherPerson,
  });

  /// The rider's own ride, or the passenger's ride for a driver (AC-2).
  final String rideId;

  /// The pair's calling window from the server (AC-4).
  final CallingWindow calling;

  /// Completes "Chat with …", e.g. "your driver".
  final String otherPerson;

  @override
  ConsumerState<ChatButton> createState() => _ChatButtonState();
}

class _ChatButtonState extends ConsumerState<ChatButton> {
  bool _opening = false;

  Future<void> _open({ChatInfo? existing}) async {
    if (_opening) return;
    // Sending has closed: open the chat they already have, read only. Asking
    // the server to open one would make an empty chat for nothing.
    if (existing != null) {
      await ref.read(chatSourceProvider)?.saveChat(existing);
      if (!mounted) return;
      _push(existing.id);
      return;
    }
    setState(() => _opening = true);
    final response = await ref
        .read(chatRepositoryProvider)
        .openRideChat(widget.rideId);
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
    _push(chat.id);
  }

  void _push(String chatId) => context.push(
    Uri(
      path: AppRoutes.chatRoute,
      queryParameters: {'chatId': chatId},
    ).toString(),
  );

  @override
  Widget build(BuildContext context) {
    final enabled = ref.watch(chatEnabledProvider).valueOrNull == true;
    if (!enabled || widget.rideId.isEmpty) return const SizedBox.shrink();
    // A host rider's group chat shares their ride id; this button is only
    // ever the one to one chat (AC-29).
    final chats = ref
        .watch(rideChatsProvider(widget.rideId))
        ?.where((c) => !c.isGroup)
        .toList();
    final newest = (chats == null || chats.isEmpty) ? null : chats.first;
    final open = widget.calling.isOpenAt(DateTime.now());
    if (!open && newest == null) return const SizedBox.shrink();
    final unread = newest?.unreadCount ?? 0;
    final colors = context.colors;
    final button = Semantics(
      button: true,
      label: unread == 0
          ? 'Chat with ${widget.otherPerson}'
          : 'Chat with ${widget.otherPerson}, $unread unread '
                '${unread == 1 ? 'message' : 'messages'}',
      excludeSemantics: true,
      child: SizedBox(
        height: 48,
        child: OutlinedButton.icon(
          style: OutlinedButton.styleFrom(
            foregroundColor: colors.accent,
            side: BorderSide(color: colors.accent),
            minimumSize: const Size(48, 48),
            padding: const EdgeInsets.symmetric(horizontal: 20),
          ),
          onPressed: _opening
              ? null
              : () => _open(existing: open ? null : newest),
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
                    Icons.chat_bubble_outline,
                    key: ValueKey('chat'),
                    size: 20,
                  ),
          ),
          label: Text(
            'Chat',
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
