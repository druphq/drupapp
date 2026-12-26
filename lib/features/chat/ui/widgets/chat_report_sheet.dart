import 'package:drup/core/animation/reduce_motion.dart';
import 'package:drup/theme/app_style.dart';
import 'package:drup/utils/extension.dart';
import 'package:flutter/material.dart';

/// Reporting someone else's message (drupapp spec 0012, AC-37): pick one of
/// four reasons, add a note if you like (up to 500 characters), and send.
/// The server keeps a copy for Drup's team (AC-8).

/// The reasons, as the server names them, with the words a person reads.
const chatReportReasons = <String, String>{
  'harassment': 'Harassment or threats',
  'inappropriate': 'Inappropriate content',
  'scam': 'Scam or fraud',
  'other': 'Something else',
};

/// The longest note the server takes.
const chatReportNoteMax = 500;

/// What the sheet sends: the reason key and the note, or null for none.
/// Returns null when the report was saved, or plain words saying why not.
typedef ChatReportSend = Future<String?> Function(String reason, String? note);

/// Shows the report sheet. Resolves true once the report was sent, so the
/// chat can thank the person; false when they closed it.
Future<bool> showChatReportSheet(
  BuildContext context, {
  required ChatReportSend onSend,
}) {
  final colors = context.colors;
  return showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    backgroundColor: colors.surface,
    showDragHandle: true,
    builder: (ctx) => ChatReportSheet(onSend: onSend),
  ).then((sent) => sent == true);
}

class ChatReportSheet extends StatefulWidget {
  const ChatReportSheet({super.key, required this.onSend});

  final ChatReportSend onSend;

  @override
  State<ChatReportSheet> createState() => _ChatReportSheetState();
}

class _ChatReportSheetState extends State<ChatReportSheet> {
  final _note = TextEditingController();
  String? _reason;
  bool _sending = false;
  String? _error;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final reason = _reason;
    if (reason == null || _sending) return;
    setState(() {
      _sending = true;
      _error = null;
    });
    final note = _note.text.trim();
    final error = await widget.onSend(reason, note.isEmpty ? null : note);
    if (!mounted) return;
    if (error == null) {
      Navigator.of(context).pop(true);
      return;
    }
    setState(() {
      _sending = false;
      _error = error;
    });
  }

  /// Fixing anything clears the last error (reward early).
  void _changed() {
    if (_error != null) setState(() => _error = null);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final error = _error;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          0,
          20,
          12 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Report this message',
                style: TextStyles.t1.copyWith(color: colors.textPrimary),
              ),
              const SizedBox(height: 4),
              Text(
                "Drup's team will see a copy of this message.",
                style: TextStyles.t2.copyWith(
                  fontSize: 16,
                  fontWeight: FontWeight.w400,
                  color: colors.textSecondary,
                ),
              ),
              const SizedBox(height: 12),
              RadioGroup<String>(
                groupValue: _reason,
                onChanged: (value) {
                  if (_sending) return;
                  setState(() {
                    _reason = value;
                    _error = null;
                  });
                },
                child: Column(
                  children: [
                    for (final entry in chatReportReasons.entries)
                      RadioListTile<String>(
                        value: entry.key,
                        enabled: !_sending,
                        contentPadding: EdgeInsets.zero,
                        minTileHeight: 52,
                        activeColor: colors.accent,
                        title: Text(
                          entry.value,
                          style: TextStyles.t2.copyWith(
                            fontSize: 16,
                            color: colors.textPrimary,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _note,
                enabled: !_sending,
                maxLength: chatReportNoteMax,
                minLines: 2,
                maxLines: 4,
                onChanged: (_) => _changed(),
                textCapitalization: TextCapitalization.sentences,
                style: TextStyles.t2.copyWith(
                  fontSize: 16,
                  fontWeight: FontWeight.w400,
                  color: colors.textPrimary,
                ),
                decoration: const InputDecoration(
                  labelText: 'Add a note (optional)',
                  alignLabelWithHint: true,
                  border: OutlineInputBorder(),
                ),
              ),
              AnimatedSize(
                duration: prefersLessMotion(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 200),
                curve: Curves.easeOut,
                child: error == null
                    ? const SizedBox(width: double.infinity)
                    : Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Semantics(
                          liveRegion: true,
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Icon(
                                Icons.error_outline,
                                color: colors.error,
                                size: 20,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  error,
                                  style: TextStyles.t2.copyWith(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w400,
                                    color: colors.error,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
              ),
              const SizedBox(height: 16),
              SizedBox(
                height: 52,
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: colors.error,
                    foregroundColor: colors.onAccent,
                  ),
                  onPressed: _reason == null || _sending ? null : _send,
                  child: _sending
                      ? SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.5,
                            color: colors.onAccent,
                          ),
                        )
                      : const Text('Send report'),
                ),
              ),
              const SizedBox(height: 4),
              SizedBox(
                height: 48,
                child: TextButton(
                  onPressed: _sending
                      ? null
                      : () => Navigator.of(context).pop(false),
                  child: const Text('Cancel'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
