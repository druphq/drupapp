import 'package:drup/core/animation/reduce_motion.dart';
import 'package:drup/features/chat/model/chat.dart';
import 'package:drup/resources/app_dimen.dart';
import 'package:drup/theme/app_style.dart';
import 'package:drup/utils/extension.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// The text box and Send button (drupapp spec 0012, AC-9). Send shows only
/// as enabled once there is something to send; the bubble appears at once.
/// The attach button beside the box opens Camera, Gallery and Location
/// (AC-14, AC-17).
class ChatComposer extends StatefulWidget {
  const ChatComposer({
    super.key,
    required this.onSend,
    this.onChanged,
    this.onAttach,
  });

  final ValueChanged<String> onSend;

  /// Opens the attach sheet; no attach button when null.
  final VoidCallback? onAttach;

  /// Every change to the text, for "typing…" (AC-21).
  final ValueChanged<String>? onChanged;

  @override
  State<ChatComposer> createState() => _ChatComposerState();
}

class _ChatComposerState extends State<ChatComposer> {
  final _controller = TextEditingController();
  bool _hasText = false;
  bool _pressed = false;

  @override
  void initState() {
    super.initState();
    _controller.addListener(() {
      final hasText = _controller.text.trim().isNotEmpty;
      if (hasText != _hasText) setState(() => _hasText = hasText);
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _send() {
    final text = _controller.text.trim();
    if (text.isEmpty) return;
    widget.onSend(text);
    _controller.clear();
    widget.onChanged?.call('');
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final nearLimit = _controller.text.length > chatTextMaxLength - 200;
    return Material(
      color: colors.surface,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.fromLTRB(widget.onAttach == null ? 12 : 4, 8, 8, 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              if (widget.onAttach != null)
                IconButton(
                  tooltip: 'Attach a photo or location',
                  constraints: const BoxConstraints.tightFor(
                    width: 48,
                    height: 48,
                  ),
                  color: colors.textSecondary,
                  onPressed: widget.onAttach,
                  icon: const Icon(Icons.add_circle_outline, size: 26),
                ),
              Expanded(
                child: TextField(
                  controller: _controller,
                  onChanged: widget.onChanged,
                  minLines: 1,
                  maxLines: 5,
                  textCapitalization: TextCapitalization.sentences,
                  keyboardType: TextInputType.multiline,
                  inputFormatters: [
                    LengthLimitingTextInputFormatter(chatTextMaxLength),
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
                    contentPadding: const EdgeInsets.symmetric(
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
              const SizedBox(width: 6),
              // Press feedback: Send squashes a little under the finger.
              Listener(
                onPointerDown: (_) => setState(() => _pressed = true),
                onPointerUp: (_) => setState(() => _pressed = false),
                onPointerCancel: (_) => setState(() => _pressed = false),
                child: AnimatedScale(
                  scale: _pressed && !prefersLessMotion(context) ? 0.92 : 1,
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
