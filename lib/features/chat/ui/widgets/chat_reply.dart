import 'dart:async';

import 'package:drup/core/animation/reduce_motion.dart';
import 'package:drup/features/chat/model/chat.dart';
import 'package:drup/resources/app_dimen.dart';
import 'package:drup/theme/app_style.dart';
import 'package:drup/utils/extension.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Replies and reactions in a chat (drupapp spec 0012, AC-22, AC-23): the
/// quote inside a bubble and above the composer, swipe to reply, the
/// reactions under a bubble, and the long press menu.

/// The name a quote shows: "You" for your own message, else the quoted
/// person's first name.
String chatQuoteName(ChatReplyTo quote, String viewerId, {String? fallback}) {
  if (quote.senderId != null && quote.senderId == viewerId) return 'You';
  return quote.senderName ?? fallback ?? 'Message';
}

/// A quote: an accent bar, whose message it is, and its text or the kind's
/// label (a voice note or location has no text). Tapping it calls [onTap].
class ChatQuote extends StatelessWidget {
  const ChatQuote({
    super.key,
    required this.quote,
    required this.name,
    this.onMine = false,
    this.onTap,
  });

  final ChatReplyTo quote;
  final String name;

  /// Sits on your own (accent) bubble, so it uses that bubble's colours.
  final bool onMine;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final bar = onMine ? colors.onAccent : colors.accent;
    final title = onMine ? colors.onAccent : colors.accent;
    final body = onMine
        ? colors.onAccent.withValues(alpha: 0.85)
        : colors.textSecondary;
    final fill = onMine
        ? colors.onAccent.withValues(alpha: 0.14)
        : colors.accentSoft;
    final line = chatPreviewLine(quote.kind, quote.text);
    final box = Container(
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(10),
      ),
      clipBehavior: Clip.antiAlias,
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(width: 4, color: bar),
            Flexible(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyles.t3.copyWith(color: title),
                    ),
                    Text(
                      line,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyles.t3.copyWith(
                        fontWeight: FontWeight.w400,
                        color: body,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
    final tap = onTap;
    if (tap == null) return box;
    return Semantics(
      button: true,
      label: 'Reply to $name: $line. Double tap to show the message.',
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: tap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: box,
        ),
      ),
    );
  }
}

/// The quote above the composer while a reply is being written, with a
/// close button (AC-22).
class ChatQuoteBar extends StatelessWidget {
  const ChatQuoteBar({
    super.key,
    required this.quote,
    required this.name,
    required this.onClose,
  });

  final ChatReplyTo quote;
  final String name;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 4, 0),
      child: Row(
        children: [
          Icon(Icons.reply_rounded, color: colors.accent, size: 22),
          const SizedBox(width: 8),
          Expanded(
            child: ChatQuote(quote: quote, name: name),
          ),
          IconButton(
            tooltip: 'Cancel reply',
            constraints: const BoxConstraints.tightFor(width: 48, height: 48),
            color: colors.textSecondary,
            onPressed: onClose,
            icon: const Icon(Icons.close_rounded, size: 22),
          ),
        ],
      ),
    );
  }
}

/// Drag a bubble to the right to reply to it (AC-22). Past [trigger] the
/// phone ticks once and a reply icon fills in; letting go there replies,
/// and the bubble springs back either way.
class ChatSwipeToReply extends StatefulWidget {
  const ChatSwipeToReply({
    super.key,
    required this.child,
    required this.onReply,
  });

  final Widget child;
  final VoidCallback onReply;

  /// How far the bubble moves before letting go replies.
  static const trigger = 64.0;

  /// The furthest the bubble follows the finger.
  static const maxShift = 96.0;

  @override
  State<ChatSwipeToReply> createState() => _ChatSwipeToReplyState();
}

class _ChatSwipeToReplyState extends State<ChatSwipeToReply>
    with SingleTickerProviderStateMixin {
  late final AnimationController _back = AnimationController(
    vsync: this,
    duration: DurationsConfig.fastest,
  )..addListener(() => setState(() => _dx = _from * (1 - _back.value)));

  double _dx = 0;
  double _from = 0;
  bool _armed = false;

  @override
  void dispose() {
    _back.dispose();
    super.dispose();
  }

  void _update(DragUpdateDetails details) {
    _back.stop();
    // Past the trigger the bubble follows more slowly, so it feels held.
    final raw = (_dx + details.delta.dx).clamp(0.0, ChatSwipeToReply.maxShift);
    setState(() => _dx = raw);
    final armed = _dx >= ChatSwipeToReply.trigger;
    if (armed && !_armed) unawaited(HapticFeedback.selectionClick());
    _armed = armed;
  }

  void _end([DragEndDetails? _]) {
    if (_armed) widget.onReply();
    _armed = false;
    if (prefersLessMotion(context)) {
      setState(() => _dx = 0);
      return;
    }
    _from = _dx;
    _back
      ..value = 0
      ..animateTo(1, curve: Curves.easeOutBack);
  }

  @override
  Widget build(BuildContext context) {
    final progress = (_dx / ChatSwipeToReply.trigger).clamp(0.0, 1.0);
    final colors = context.colors;
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onHorizontalDragUpdate: _update,
      onHorizontalDragEnd: _end,
      onHorizontalDragCancel: _end,
      child: Stack(
        alignment: Alignment.centerLeft,
        children: [
          if (_dx > 0)
            Positioned(
              left: 16,
              child: Opacity(
                opacity: progress,
                child: Transform.scale(
                  scale: 0.6 + 0.4 * progress,
                  child: Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      color: progress >= 1
                          ? colors.accent
                          : colors.surfaceMuted,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      Icons.reply_rounded,
                      size: 20,
                      color: progress >= 1
                          ? colors.onAccent
                          : colors.textSecondary,
                    ),
                  ),
                ),
              ),
            ),
          Transform.translate(offset: Offset(_dx, 0), child: widget.child),
        ],
      ),
    );
  }
}

/// The reactions under a bubble: each one picked with how many picked it,
/// yours outlined (AC-23).
class ChatReactionsRow extends StatelessWidget {
  const ChatReactionsRow({
    super.key,
    required this.reactions,
    required this.viewerId,
    this.onTap,
  });

  final List<ChatReaction> reactions;
  final String viewerId;

  /// Opens the long press menu, to change or take off your reaction.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final counts = chatReactionCounts(reactions);
    if (counts.isEmpty) return const SizedBox.shrink();
    String? mine;
    for (final r in reactions) {
      if (r.userId == viewerId) mine = r.emoji;
    }
    final label = [for (final c in counts) '${c.emoji} ${c.count}'].join(', ');
    final row = Wrap(
      spacing: 4,
      runSpacing: 4,
      children: [
        for (final c in counts)
          AnimatedContainer(
            duration: prefersLessMotion(context)
                ? Duration.zero
                : DurationsConfig.fastest,
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: c.emoji == mine ? colors.accentSoft : colors.surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: c.emoji == mine ? colors.accent : colors.divider,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(c.emoji, style: const TextStyle(fontSize: 16)),
                if (c.count > 1) ...[
                  const SizedBox(width: 4),
                  Text(
                    '${c.count}',
                    style: TextStyles.t3.copyWith(
                      color: colors.textPrimary,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ],
            ),
          ),
      ],
    );
    return Semantics(
      label: 'Reactions: $label',
      button: onTap != null,
      excludeSemantics: true,
      child: GestureDetector(onTap: onTap, child: row),
    );
  }
}

/// What the long press menu chose.
sealed class ChatMessageAction {
  const ChatMessageAction();
}

class ChatReactAction extends ChatMessageAction {
  const ChatReactAction(this.emoji);
  final String emoji;
}

class ChatReplyAction extends ChatMessageAction {
  const ChatReplyAction();
}

class ChatCopyAction extends ChatMessageAction {
  const ChatCopyAction();
}

class ChatReportAction extends ChatMessageAction {
  const ChatReportAction();
}

/// The long press menu (AC-22, AC-23, AC-37): the six reactions, with
/// yours marked (picking it again takes it off), then Reply, Copy and
/// Report. Reactions and Reply show only while sending is open; Copy only
/// for a message with text; Report only on someone else's saved message,
/// even after the chat has closed.
Future<ChatMessageAction?> showChatMessageActions(
  BuildContext context, {
  required bool canReact,
  required bool canReply,
  required bool canCopy,
  bool canReport = false,
  String? myReaction,
}) {
  final colors = context.colors;
  return showModalBottomSheet<ChatMessageAction>(
    context: context,
    backgroundColor: colors.surface,
    showDragHandle: true,
    builder: (context) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (canReact)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  for (final emoji in chatReactions)
                    _ReactionChoice(
                      emoji: emoji,
                      picked: emoji == myReaction,
                      onTap: () =>
                          Navigator.pop(context, ChatReactAction(emoji)),
                    ),
                ],
              ),
            ),
          if (canReply)
            ListTile(
              minTileHeight: 56,
              leading: Icon(Icons.reply_rounded, color: colors.textPrimary),
              title: Text(
                'Reply',
                style: TextStyles.t2.copyWith(color: colors.textPrimary),
              ),
              onTap: () => Navigator.pop(context, const ChatReplyAction()),
            ),
          if (canCopy)
            ListTile(
              minTileHeight: 56,
              leading: Icon(Icons.copy_rounded, color: colors.textPrimary),
              title: Text(
                'Copy',
                style: TextStyles.t2.copyWith(color: colors.textPrimary),
              ),
              onTap: () => Navigator.pop(context, const ChatCopyAction()),
            ),
          if (canReport)
            ListTile(
              minTileHeight: 56,
              leading: Icon(Icons.flag_outlined, color: colors.error),
              title: Text(
                'Report',
                style: TextStyles.t2.copyWith(color: colors.error),
              ),
              onTap: () => Navigator.pop(context, const ChatReportAction()),
            ),
          const SizedBox(height: 8),
        ],
      ),
    ),
  );
}

/// One reaction in the menu: 48 px round, filled when it's yours.
class _ReactionChoice extends StatelessWidget {
  const _ReactionChoice({
    required this.emoji,
    required this.picked,
    required this.onTap,
  });

  final String emoji;
  final bool picked;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Semantics(
      button: true,
      selected: picked,
      label: picked ? '$emoji, your reaction. Double tap to remove.' : emoji,
      excludeSemantics: true,
      child: InkResponse(
        onTap: onTap,
        radius: 28,
        child: Container(
          width: 48,
          height: 48,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: picked ? colors.accentSoft : null,
            border: picked
                ? Border.all(color: colors.accent, width: 1.5)
                : null,
          ),
          child: Text(emoji, style: const TextStyle(fontSize: 26)),
        ),
      ),
    );
  }
}

/// The one tap replies above an empty composer in driver mode (AC-24).
class ChatQuickReplies extends StatelessWidget {
  const ChatQuickReplies({
    super.key,
    required this.replies,
    required this.onTap,
  });

  final List<String> replies;
  final ValueChanged<String> onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return SizedBox(
      height: 56,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        itemCount: replies.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, i) => ActionChip(
          label: Text(replies[i]),
          labelStyle: TextStyles.t2.copyWith(
            fontSize: 16,
            fontWeight: FontWeight.w500,
            color: colors.accent,
          ),
          backgroundColor: colors.accentSoft,
          side: BorderSide(color: colors.accent.withValues(alpha: 0.3)),
          shape: const StadiumBorder(),
          materialTapTargetSize: MaterialTapTargetSize.padded,
          padding: const EdgeInsets.symmetric(horizontal: 6),
          onPressed: () => onTap(replies[i]),
        ),
      ),
    );
  }
}
