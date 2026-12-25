import 'package:drup/core/animation/reduce_motion.dart';
import 'package:drup/features/app_config/app_config_repository.dart';
import 'package:drup/features/calls/model/call.dart';
import 'package:drup/features/chat/model/chat.dart';
import 'package:drup/features/chat/provider/chat_sync.dart';
import 'package:drup/features/chat/repository/chat_repository.dart';
import 'package:drup/router/app_routes.dart';
import 'package:drup/theme/app_style.dart';
import 'package:drup/utils/extension.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// "Chat" beside the Call button on a ride (drupapp spec 0012, AC-29): opens
/// the one to one chat with the other person, creating it on the first tap.
///
/// Shows nothing unless the chat switch is on (read fresh, hidden while
/// loading or on error, AC-1) and the pair may chat now, which is the same
/// window as calling (AC-4).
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

  Future<void> _open() async {
    if (_opening) return;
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
    context.push(
      Uri(
        path: AppRoutes.chatRoute,
        queryParameters: {'chatId': chat.id},
      ).toString(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final enabled = ref.watch(chatEnabledProvider).valueOrNull == true;
    if (!enabled || !widget.calling.isOpenAt(DateTime.now())) {
      return const SizedBox.shrink();
    }
    final colors = context.colors;
    return Semantics(
      button: true,
      label: 'Chat with ${widget.otherPerson}',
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
  }
}
