import 'dart:async';

import 'package:drup/core/animation/reduce_motion.dart';
import 'package:drup/features/chat/model/chat.dart';
import 'dart:io';

import 'package:drup/features/chat/ui/chat_format.dart';
import 'package:drup/features/chat/ui/widgets/chat_media_views.dart';
import 'package:drup/features/chat/ui/widgets/chat_mentions.dart';
import 'package:drup/features/chat/ui/widgets/chat_reply.dart';
import 'package:drup/features/chat/ui/widgets/chat_video_views.dart';
import 'package:drup/features/chat/ui/widgets/chat_voice_note.dart';
import 'package:drup/resources/app_dimen.dart';
import 'package:drup/theme/app_style.dart';
import 'package:drup/utils/extension.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// One message (drupapp spec 0012): your own on the right with a clock while
/// it waits and one tick once saved (AC-9, AC-20), others on the left, and a
/// refused one in red with "Not sent. Tap to retry." (AC-11). A photo or a
/// location pin sits above any caption (AC-14, AC-17), and so does a video's
/// preview (AC-16); a voice note plays in place (AC-15). A reply shows its
/// quote on top (AC-22) and reactions sit under the bubble (AC-23); a long
/// press opens the menu and a swipe right replies.
class ChatBubble extends StatelessWidget {
  const ChatBubble({
    super.key,
    required this.message,
    required this.mine,
    this.ticks = ChatTicks.sent,
    this.onFailedTap,
    this.animate = false,
    this.loadMedia,
    this.loadThumb,
    this.downloadProgress,
    this.uploadProgress,
    this.showMap = true,
    this.viewerId = '',
    this.quoteName,
    this.onQuoteTap,
    this.onLongPress,
    this.onSwipeReply,
    this.highlighted = false,
    this.senderName,
    this.senderColor,
    this.senderFace,
    this.faceSpace = false,
    this.mentionNames = const [],
  });

  /// The colour of [senderName]: the sender's own colour in a group, so two
  /// riders with the same first name can be told apart.
  final Color? senderColor;

  /// In a group, the sender's photo or initial beside the first bubble of
  /// their run.
  final Widget? senderFace;

  /// In a group, leave the face's room beside the later bubbles of a run,
  /// so they line up under the first.
  final bool faceSpace;

  /// In a group, the sender's first name above the first of their bubbles
  /// in a row (AC-32); null elsewhere.
  final String? senderName;

  /// The names the message's `mentions` hold, drawn highlighted (AC-35).
  final List<String> mentionNames;

  /// The signed in person, for "You" on quotes and their own reaction.
  final String viewerId;

  /// The name a quote shows; "You" or the quoted person's first name.
  final String Function(ChatReplyTo quote)? quoteName;

  /// Scrolls to the quoted message (AC-22).
  final VoidCallback? onQuoteTap;

  /// Opens the reactions, Reply and Copy menu (AC-22, AC-23).
  final VoidCallback? onLongPress;

  /// Replies to this message; no swipe when null (AC-22).
  final VoidCallback? onSwipeReply;

  /// Briefly marked after a tap on a quote scrolled to it.
  final bool highlighted;

  /// Finds or downloads a photo's, voice note's or video's file on this
  /// phone (AC-19).
  final Future<File?> Function(ChatMessage message)? loadMedia;

  /// Finds or downloads a video's preview image on this phone (AC-16).
  final Future<File?> Function(ChatMessage message)? loadThumb;

  /// How far a video's download has got (AC-19).
  final ValueListenable<double?>? Function(ChatMessage message)?
  downloadProgress;

  /// A waiting photo's or voice note's upload progress (AC-14).
  final ValueListenable<double?>? uploadProgress;

  /// False shows a location pin's card instead of a map (tests).
  final bool showMap;

  final ChatMessage message;
  final bool mine;

  /// The ticks on your own message (AC-20).
  final ChatTicks ticks;

  /// Opens Retry or Delete for a refused message.
  final VoidCallback? onFailedTap;

  /// Settle in when it first appears (a message just sent or received).
  final bool animate;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final failed = message.status == ChatMessageStatus.failed;
    final use24Hour = MediaQuery.alwaysUse24HourFormatOf(context);
    final background = mine ? colors.accent : colors.surfaceMuted;
    final foreground = mine ? colors.onAccent : colors.textPrimary;
    final meta = mine
        ? colors.onAccent.withValues(alpha: 0.8)
        : colors.textSecondary;

    final load = loadMedia;
    final thumb = loadThumb;
    final location = message.location;
    final Widget? media = message.kind == 'photo' && load != null
        ? ChatPhoto(message: message, load: load, progress: uploadProgress)
        : message.kind == 'video' && load != null && thumb != null
        ? ChatVideo(
            message: message,
            load: load,
            loadThumb: thumb,
            downloadProgress: downloadProgress,
            progress: uploadProgress,
          )
        : message.kind == 'voice' && load != null
        ? Padding(
            padding: const EdgeInsets.fromLTRB(2, 2, 4, 0),
            child: ChatVoiceNote(
              message: message,
              load: load,
              color: foreground,
              playedColor: mine ? colors.onAccent : colors.accent,
              progress: uploadProgress,
            ),
          )
        : message.kind == 'location' && location != null
        ? ChatLocationPin(location: location, showMap: showMap)
        : null;
    final words = message.text ?? '';
    final quote = message.replyTo;

    final Widget? quoteBox = quote == null
        ? null
        : Padding(
            padding: media == null
                ? const EdgeInsets.only(bottom: 6)
                : const EdgeInsets.fromLTRB(0, 0, 0, 4),
            child: SizedBox(
              width: media == null ? null : chatMediaWidth,
              child: ChatQuote(
                quote: quote,
                name: quoteName?.call(quote) ?? chatQuoteName(quote, viewerId),
                onMine: mine,
                onTap: onQuoteTap,
              ),
            ),
          );
    final Widget? textBox = media == null || words.isNotEmpty
        ? Padding(
            padding: media == null
                ? EdgeInsets.zero
                : const EdgeInsets.fromLTRB(8, 6, 8, 0),
            child: SizedBox(
              width: media == null ? null : chatMediaWidth - 16,
              child: Align(
                alignment: Alignment.centerLeft,
                widthFactor: media == null ? 1 : null,
                // Plain text: a long press opens the menu, whose Copy
                // takes the place of selecting (AC-22).
                child: Text.rich(
                  TextSpan(
                    children: chatMentionSpans(
                      words,
                      mentionNames,
                      highlight: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: mine ? foreground : colors.accent,
                      ),
                    ),
                  ),
                  style: TextStyles.t2.copyWith(
                    fontSize: 16,
                    fontWeight: FontWeight.w400,
                    height: 1.35,
                    color: foreground,
                  ),
                ),
              ),
            ),
          )
        : null;

    final bubble = Container(
      constraints: BoxConstraints(
        maxWidth: MediaQuery.sizeOf(context).width * 0.78,
      ),
      padding: media == null
          ? const EdgeInsets.fromLTRB(12, 8, 12, 6)
          : const EdgeInsets.fromLTRB(4, 4, 4, 6),
      decoration: BoxDecoration(
        color: highlighted
            ? Color.alphaBlend(
                colors.attention.withValues(alpha: 0.35),
                background,
              )
            : background,
        border: failed ? Border.all(color: colors.error, width: 1.5) : null,
        borderRadius: BorderRadius.only(
          topLeft: const Radius.circular(16),
          topRight: const Radius.circular(16),
          bottomLeft: Radius.circular(mine ? 16 : 4),
          bottomRight: Radius.circular(mine ? 4 : 16),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (quoteBox != null && media == null && textBox != null)
            // A reply's text starts at its quote's left edge, however wide
            // each of them is.
            IntrinsicWidth(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [quoteBox, textBox],
              ),
            )
          else ...[
            ?quoteBox,
            ?media,
            ?textBox,
          ],
          const SizedBox(height: 2),
          Padding(
            padding: media == null
                ? EdgeInsets.zero
                : const EdgeInsets.only(right: 8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  chatTime(message.createdAt, use24Hour: use24Hour),
                  style: TextStyles.body1.copyWith(fontSize: 12, color: meta),
                ),
                if (mine) ...[
                  const SizedBox(width: 4),
                  ChatTickIcon(ticks: ticks, color: meta),
                ],
              ],
            ),
          ),
        ],
      ),
    );

    Widget content = Column(
      crossAxisAlignment: mine
          ? CrossAxisAlignment.end
          : CrossAxisAlignment.start,
      children: [
        if (senderName case final name? when !mine)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 2),
            child: Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyles.t3.copyWith(
                fontWeight: FontWeight.w700,
                color: senderColor ?? colors.accent,
              ),
            ),
          ),
        bubble,
        if (message.reactions.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: ChatReactionsRow(
              reactions: message.reactions,
              viewerId: viewerId,
              onTap: onLongPress,
            ),
          ),
        if (failed)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.error_outline, size: 16, color: colors.error),
                const SizedBox(width: 4),
                Text(
                  'Not sent. Tap to retry.',
                  style: TextStyles.t3.copyWith(color: colors.errorText),
                ),
              ],
            ),
          ),
      ],
    );

    if (failed && onFailedTap != null) {
      content = Semantics(
        button: true,
        label: 'Message not sent. Double tap for Retry or Delete.',
        child: InkWell(
          onTap: onFailedTap,
          borderRadius: BorderRadius.circular(16),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: content,
          ),
        ),
      );
    }

    final longPress = onLongPress;
    if (!failed && longPress != null) {
      content = Semantics(
        onLongPressHint: 'show reactions, reply and copy',
        child: GestureDetector(
          onLongPress: () {
            unawaited(HapticFeedback.mediumImpact());
            longPress();
          },
          child: content,
        ),
      );
    }

    // In a group, the sender's face sits beside the first bubble of a run
    // and later bubbles keep its room, so a run lines up.
    final face = senderFace;
    if (!mine && (face != null || faceSpace)) {
      content = Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: SizedBox.square(dimension: 32, child: face),
          ),
          const SizedBox(width: 8),
          Flexible(child: content),
        ],
      );
    }
    final aligned = Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
        child: content,
      ),
    );

    final reply = onSwipeReply;
    final Widget placed = reply == null
        ? aligned
        : ChatSwipeToReply(onReply: reply, child: aligned);

    if (!animate || prefersLessMotion(context)) return placed;
    // A new bubble rises and settles from the composer side.
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: DurationsConfig.fast,
      curve: Curves.easeOutBack,
      builder: (context, t, child) => Opacity(
        opacity: t.clamp(0, 1),
        child: Transform.translate(
          offset: Offset(0, (1 - t) * 12),
          child: Transform.scale(
            scale: 0.96 + 0.04 * t,
            alignment: mine ? Alignment.bottomRight : Alignment.bottomLeft,
            child: child,
          ),
        ),
      ),
      child: placed,
    );
  }
}

/// The ticks on your own message (AC-20), also on the Chats list (AC-28).
class ChatTickIcon extends StatelessWidget {
  const ChatTickIcon({super.key, required this.ticks, required this.color});

  final ChatTicks ticks;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final (icon, size, tint, label) = switch (ticks) {
      ChatTicks.waiting => (Icons.schedule, 14.0, color, 'Sending'),
      ChatTicks.failed => (Icons.error_outline, 14.0, colors.error, 'Not sent'),
      ChatTicks.sent => (Icons.done, 16.0, color, 'Sent'),
      ChatTicks.delivered => (Icons.done_all, 16.0, color, 'Delivered'),
      ChatTicks.read => (Icons.done_all, 16.0, colors.readTick, 'Read'),
    };
    final tick = Icon(icon, size: size, color: tint, semanticLabel: label);
    if (prefersLessMotion(context)) return tick;
    // A changed tick pops in, so "read" is noticed.
    return AnimatedSwitcher(
      duration: DurationsConfig.fastest,
      switchInCurve: Curves.easeOutBack,
      transitionBuilder: (child, animation) =>
          ScaleTransition(scale: animation, child: child),
      child: KeyedSubtree(key: ValueKey(ticks), child: tick),
    );
  }
}

/// A system notice, centred in small text (AC-32).
class ChatNotice extends StatelessWidget {
  const ChatNotice({super.key, required this.text});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 8),
    child: Text(
      text,
      textAlign: TextAlign.center,
      style: TextStyles.t3.copyWith(color: context.colors.textSecondary),
    ),
  );
}

/// A date separator: "Today", "Yesterday" or "d MMM" (AC-32).
class ChatDaySeparator extends StatelessWidget {
  const ChatDaySeparator({super.key, required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Center(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          decoration: BoxDecoration(
            color: colors.surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: colors.divider),
          ),
          child: Text(
            label,
            style: TextStyles.t3.copyWith(color: colors.textSecondary),
          ),
        ),
      ),
    );
  }
}
