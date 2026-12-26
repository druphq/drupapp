import 'package:drup/core/animation/reduce_motion.dart';
import 'package:drup/features/chat/model/chat.dart';
import 'package:drup/features/chat/service/voice_recorder.dart';
import 'package:drup/features/chat/ui/widgets/chat_group_avatars.dart';
import 'package:drup/features/chat/ui/widgets/chat_mentions.dart';
import 'package:drup/features/chat/ui/widgets/chat_reply.dart';
import 'package:drup/features/chat/ui/widgets/chat_voice_note.dart';
import 'package:drup/features/chat/ui/widgets/no_edge_swipe.dart';
import 'package:drup/resources/app_dimen.dart';
import 'package:drup/theme/app_style.dart';
import 'package:drup/utils/extension.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'dart:async';

/// The text box and Send button (drupapp spec 0012, AC-9). Send shows only
/// as enabled once there is something to send; the bubble appears at once.
/// The attach button beside the box opens Camera, Gallery and Location
/// (AC-14, AC-17). With an empty box, Send becomes the mic: hold to record a
/// voice note, slide left to cancel, release to send (AC-15). A reply's quote
/// sits above the box (AC-22), and in driver mode one tap replies show
/// while the box is empty (AC-24).
class ChatComposer extends StatefulWidget {
  const ChatComposer({
    super.key,
    required this.onSend,
    this.onChanged,
    this.onAttach,
    this.voice,
    this.microphoneReady,
    this.askMicrophone,
    this.onVoiceNote,
    this.onRecording,
    this.recordingBlocked,
    this.quote,
    this.quickReplies = const [],
    this.onQuickReply,
    this.focusNode,
    this.mentionable = const [],
    this.viewerId = '',
    this.onSendMentions,
    this.mentionTint,
  });

  /// Each rider's colour in the `@` list.
  final ChatTint? Function(ChatMember member)? mentionTint;

  /// In a group, the current members `@` lists (AC-35); empty elsewhere.
  final List<ChatMember> mentionable;

  /// The person typing, left out of the `@` list.
  final String viewerId;

  /// Sends a text with the ids of the members it names with @. Used instead
  /// of [onSend] when set.
  final void Function(String text, List<String> mentions)? onSendMentions;

  /// The quote bar of the message being replied to, or null (AC-22).
  final Widget? quote;

  /// Chip texts shown above an empty box; none when empty (AC-24).
  final List<String> quickReplies;

  /// Sends a chip's text.
  final ValueChanged<String>? onQuickReply;

  /// The box's focus, so starting a reply can bring up the keyboard.
  final FocusNode? focusNode;

  final ValueChanged<String> onSend;

  /// Records voice notes; no mic when null.
  final VoiceNoteRecorder? voice;

  /// Whether the microphone is already allowed. When it isn't, a press asks
  /// through [askMicrophone] and records nothing; the next hold records.
  final Future<bool> Function()? microphoneReady;

  /// The microphone explainer, then the phone's own prompt (AC-42).
  final Future<void> Function()? askMicrophone;

  /// A finished voice note to send.
  final ValueChanged<VoiceNote>? onVoiceNote;

  /// Recording started or stopped, for "recording audio…" (AC-21).
  final ValueChanged<bool>? onRecording;

  /// Plain words for why a voice note can't be recorded right now (a call is
  /// on), or null when it can. A press then says them and records nothing.
  final String? Function()? recordingBlocked;

  /// Opens the attach sheet; no attach button when null.
  final VoidCallback? onAttach;

  /// Every change to the text, for "typing…" (AC-21).
  final ValueChanged<String>? onChanged;

  @override
  State<ChatComposer> createState() => _ChatComposerState();
}

class _ChatComposerState extends State<ChatComposer>
    with SingleTickerProviderStateMixin {
  final _controller = TextEditingController();
  bool _hasText = false;

  /// Members picked from the `@` list, id to the name written (AC-35).
  final Map<String, String> _picked = {};

  /// The `@word` being typed, while the list is open.
  ({int start, int end, String query})? _mention;
  bool _pressed = false;

  /// Sliding the finger this far left cancels a recording (AC-15).
  static const cancelDistance = 110.0;

  /// The finger is on the mic.
  bool _holding = false;

  /// A press is checking the microphone or starting the recorder.
  bool _starting = false;
  double _startX = 0;
  double _dragX = 0;

  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 700),
  );

  @override
  void initState() {
    super.initState();
    _controller.addListener(() {
      final hasText = _controller.text.trim().isNotEmpty;
      if (hasText != _hasText) setState(() => _hasText = hasText);
      _mentionChanged();
    });
    widget.voice?.addListener(_voiceChanged);
  }

  @override
  void didUpdateWidget(ChatComposer old) {
    super.didUpdateWidget(old);
    if (old.voice != widget.voice) {
      old.voice?.removeListener(_voiceChanged);
      widget.voice?.addListener(_voiceChanged);
    }
  }

  @override
  void dispose() {
    widget.voice?.removeListener(_voiceChanged);
    // Sending closed mid hold (the closed bar took the composer's place):
    // the note is thrown away and the others stop seeing "recording audio…".
    if (_recording) {
      unawaited(widget.voice?.cancel());
      widget.onRecording?.call(false);
    }
    _pulse.dispose();
    _controller.dispose();
    super.dispose();
  }

  bool get _recording => widget.voice?.recording ?? false;

  void _voiceChanged() {
    if (!mounted) return;
    if (_recording && !_pulse.isAnimating && !prefersLessMotion(context)) {
      _pulse.repeat(reverse: true);
    } else if (!_recording) {
      _pulse.stop();
    }
    setState(() {});
  }

  void _say(String words) {
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(words), duration: const Duration(seconds: 2)),
      );
  }

  Future<void> _micDown(PointerDownEvent event) async {
    final voice = widget.voice;
    if (voice == null || _starting || voice.recording) return;
    final blocked = widget.recordingBlocked?.call();
    if (blocked != null) {
      _say(blocked);
      return;
    }
    _holding = true;
    _starting = true;
    _startX = event.position.dx;
    setState(() => _dragX = 0);
    try {
      final ready =
          await (widget.microphoneReady?.call() ?? Future.value(true));
      if (!mounted) return;
      if (!ready) {
        _holding = false;
        await widget.askMicrophone?.call();
        return;
      }
      if (!_holding) {
        // Let go before recording began: a tap, not a hold.
        _say('Hold to record');
        return;
      }
      unawaited(HapticFeedback.lightImpact());
      final started = await voice.start(onLimit: _limitReached);
      if (!mounted) return;
      if (!started) {
        _say(
          "We couldn't start recording. Make sure no call or other app is using your microphone, then try again.",
        );
        return;
      }
      widget.onRecording?.call(true);
      if (!_holding) await _finish();
    } finally {
      _starting = false;
    }
  }

  void _micMove(PointerMoveEvent event) {
    if (!_recording) return;
    final dx = (event.position.dx - _startX).clamp(-cancelDistance, 0.0);
    setState(() => _dragX = dx);
    if (dx <= -cancelDistance) unawaited(_cancel());
  }

  void _micUp(PointerUpEvent _) {
    _holding = false;
    if (_recording) unawaited(_finish());
  }

  void _micCancel(PointerCancelEvent _) {
    _holding = false;
    if (_recording) unawaited(_cancel());
  }

  Future<void> _finish() async {
    final outcome = await widget.voice!.finish();
    widget.onRecording?.call(false);
    if (!mounted) return;
    setState(() => _dragX = 0);
    switch (outcome) {
      case VoiceNoteReady(:final note):
        widget.onVoiceNote?.call(note);
      case VoiceNoteTooShort():
        _say('Hold to record');
      case VoiceNoteNone():
        break;
    }
  }

  Future<void> _cancel() async {
    _holding = false;
    await widget.voice?.cancel();
    widget.onRecording?.call(false);
    unawaited(HapticFeedback.selectionClick());
    if (mounted) setState(() => _dragX = 0);
  }

  /// Two minutes reached with the finger still down: it sends by itself.
  void _limitReached(VoiceNote note) {
    _holding = false;
    widget.onRecording?.call(false);
    unawaited(HapticFeedback.mediumImpact());
    widget.onVoiceNote?.call(note);
    if (mounted) setState(() => _dragX = 0);
  }

  void _send() {
    final text = _controller.text.trim();
    if (text.isEmpty) return;
    final withMentions = widget.onSendMentions;
    if (withMentions != null) {
      withMentions(text, chatMentionsStillIn(text, _picked));
    } else {
      widget.onSend(text);
    }
    _picked.clear();
    _controller.clear();
    widget.onChanged?.call('');
  }

  /// Open, narrow or close the `@` list as the text and cursor move (AC-35).
  void _mentionChanged() {
    if (widget.mentionable.isEmpty) return;
    final selection = _controller.selection;
    final next = selection.isCollapsed
        ? chatMentionQuery(_controller.text, selection.baseOffset)
        : null;
    if (next != _mention) setState(() => _mention = next);
  }

  List<ChatMember> get _mentionMatches {
    final query = _mention;
    if (query == null) return const [];
    return chatMentionMatches(widget.mentionable, query.query, widget.viewerId);
  }

  /// Write the picked name in place of `@word`, with a space after it.
  void _pickMention(ChatMember member) {
    final query = _mention;
    if (query == null) return;
    final name = member.displayName;
    final text = _controller.text;
    final inserted = '@$name ';
    final next = text.replaceRange(query.start, query.end, inserted);
    _picked[member.userId] = name;
    _controller.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: query.start + inserted.length),
    );
    widget.onChanged?.call(next);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final nearLimit = _controller.text.length > chatTextMaxLength - 200;
    final quote = widget.quote;
    final chips =
        widget.quickReplies.isNotEmpty &&
        widget.onQuickReply != null &&
        !_hasText &&
        !_recording;
    final mentions = _recording ? const <ChatMember>[] : _mentionMatches;
    return Material(
      color: colors.surface,
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (mentions.isNotEmpty)
              Padding(
                key: const ValueKey('mention-picker'),
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                child: ChatMentionPicker(
                  members: mentions,
                  onPick: _pickMention,
                  tintOf: widget.mentionTint,
                ),
              ),
            if (chips)
              ChatQuickReplies(
                replies: widget.quickReplies,
                onTap: widget.onQuickReply!,
              ),
            ?quote,
            // Keyed, so a list or bar appearing above it never rebuilds the
            // box, which would drop the keyboard mid word.
            Padding(
              key: const ValueKey('composer-box'),
              padding: EdgeInsets.fromLTRB(
                widget.onAttach == null ? 12 : 4,
                8,
                8,
                8,
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  // The box stays in place under the recording bar, so a focused
                  // box keeps the keyboard up and the mic stays under the finger.
                  Expanded(
                    child: Stack(
                      children: [
                        IgnorePointer(
                          ignoring: _recording,
                          child: Opacity(
                            opacity: _recording ? 0 : 1,
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                if (widget.onAttach != null)
                                  IconButton(
                                    tooltip:
                                        'Attach a photo, video or location',
                                    constraints: const BoxConstraints.tightFor(
                                      width: 48,
                                      height: 48,
                                    ),
                                    color: colors.textSecondary,
                                    onPressed: widget.onAttach,
                                    icon: const Icon(
                                      Icons.add_circle_outline,
                                      size: 26,
                                    ),
                                  ),
                                Expanded(
                                  child: TextField(
                                    controller: _controller,
                                    focusNode: widget.focusNode,
                                    onChanged: widget.onChanged,
                                    minLines: 1,
                                    maxLines: 5,
                                    textCapitalization:
                                        TextCapitalization.sentences,
                                    keyboardType: TextInputType.multiline,
                                    inputFormatters: [
                                      LengthLimitingTextInputFormatter(
                                        chatTextMaxLength,
                                      ),
                                    ],
                                    style: TextStyles.t2.copyWith(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w400,
                                      color: colors.textPrimary,
                                    ),
                                    decoration: InputDecoration(
                                      hintText: 'Message',
                                      hintStyle: TextStyles.t2.copyWith(
                                        fontSize: 16,
                                        fontWeight: FontWeight.w400,
                                        color: colors.textHint,
                                      ),
                                      counterText: nearLimit
                                          ? '${_controller.text.length}/$chatTextMaxLength'
                                          : null,
                                      filled: true,
                                      fillColor: colors.inputFill,
                                      contentPadding:
                                          const EdgeInsets.symmetric(
                                            horizontal: 16,
                                            vertical: 12,
                                          ),
                                      border: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(24),
                                        borderSide: BorderSide.none,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        if (_recording)
                          Positioned(
                            left: 0,
                            right: 0,
                            bottom: 0,
                            child: _recordingStrip(context),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 6),
                  if (widget.voice != null && !_hasText)
                    _micButton(context)
                  else
                    // Press feedback: Send squashes a little under the finger.
                    Listener(
                      onPointerDown: (_) => setState(() => _pressed = true),
                      onPointerUp: (_) => setState(() => _pressed = false),
                      onPointerCancel: (_) => setState(() => _pressed = false),
                      child: AnimatedScale(
                        scale: _pressed && !prefersLessMotion(context)
                            ? 0.92
                            : 1,
                        duration: const Duration(milliseconds: 90),
                        curve: Curves.easeOut,
                        child: IconButton.filled(
                          tooltip: 'Send',
                          constraints: const BoxConstraints.tightFor(
                            width: 48,
                            height: 48,
                          ),
                          style: IconButton.styleFrom(
                            backgroundColor: colors.accent,
                            foregroundColor: colors.onAccent,
                            disabledBackgroundColor: colors.surfaceMuted,
                            disabledForegroundColor: colors.textHint,
                          ),
                          onPressed: _hasText ? _send : null,
                          icon: AnimatedSwitcher(
                            duration: prefersLessMotion(context)
                                ? Duration.zero
                                : DurationsConfig.fastest,
                            child: Icon(
                              Icons.send_rounded,
                              key: ValueKey(_hasText),
                              size: 22,
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

extension on _ChatComposerState {
  /// The bar while recording: a pulsing dot, the time, and "Slide to
  /// cancel", which follows the finger and fades as it nears the edge.
  Widget _recordingStrip(BuildContext context) {
    final colors = context.colors;
    final voice = widget.voice!;
    final fade = 1 - (-_dragX / _ChatComposerState.cancelDistance) * 0.8;
    return Container(
      height: 48,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(
        color: colors.inputFill,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Row(
        children: [
          FadeTransition(
            opacity: Tween(begin: 1.0, end: 0.3).animate(_pulse),
            child: Icon(Icons.mic, color: colors.error, size: 22),
          ),
          const SizedBox(width: 8),
          Text(
            voiceLength(voice.elapsed),
            semanticsLabel: 'Recording, ${voiceLength(voice.elapsed)}',
            style: TextStyles.t2.copyWith(
              fontSize: 16,
              fontWeight: FontWeight.w500,
              color: colors.textPrimary,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          const Spacer(),
          Transform.translate(
            offset: Offset(_dragX * 0.5, 0),
            child: Opacity(
              opacity: fade.clamp(0.2, 1.0),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.chevron_left, color: colors.textSecondary),
                  Text(
                    'Slide to cancel',
                    style: TextStyles.t2.copyWith(
                      fontSize: 16,
                      fontWeight: FontWeight.w400,
                      color: colors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// The mic: grows a little under the finger while recording and follows a
  /// slide to cancel.
  Widget _micButton(BuildContext context) {
    final colors = context.colors;
    final reduce = prefersLessMotion(context);
    final recording = _recording;
    return Semantics(
      button: true,
      label: recording
          ? 'Recording. Release to send, slide left to cancel.'
          : 'Record a voice note. Hold to record, release to send.',
      excludeSemantics: true,
      child: NoEdgeSwipe(
        child: Listener(
          onPointerDown: _micDown,
          onPointerMove: _micMove,
          onPointerUp: _micUp,
          onPointerCancel: _micCancel,
          child: Transform.translate(
            offset: Offset(recording ? _dragX * 0.25 : 0, 0),
            child: AnimatedScale(
              scale: recording && !reduce ? 1.2 : 1,
              duration: reduce ? Duration.zero : DurationsConfig.fastest,
              curve: Curves.easeOutBack,
              child: Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: colors.accent,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.mic_rounded,
                  size: 24,
                  color: colors.onAccent,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// What replaces the composer once sending has closed (AC-31).
class ChatClosedBar extends StatelessWidget {
  const ChatClosedBar({super.key, required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Material(
      color: colors.surfaceMuted,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
          child: Row(
            children: [
              Icon(Icons.lock_outline, size: 20, color: colors.textSecondary),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  text,
                  style: TextStyles.t2.copyWith(
                    fontSize: 16,
                    fontWeight: FontWeight.w400,
                    color: colors.textSecondary,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
