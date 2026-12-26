import 'package:drup/features/chat/ui/widgets/chat_group_avatars.dart';
import 'package:drup/features/chat/model/chat.dart';
import 'package:drup/theme/app_style.dart';
import 'package:drup/utils/extension.dart';
import 'package:flutter/material.dart';

/// Mentions in a group chat (drupapp spec 0012, AC-35): typing `@` lists the
/// current members, a pick writes `@Ada` into the text and keeps her id, and
/// a sent message highlights the names its `mentions` hold.

/// The `@word` being typed right before [cursor], or null: an `@` at the
/// start or after a space, then letters only (no space yet). The returned
/// range covers the `@` and the word.
({int start, int end, String query})? chatMentionQuery(
  String text,
  int cursor,
) {
  if (cursor < 0 || cursor > text.length) return null;
  final before = text.substring(0, cursor);
  final match = RegExp(r'(^|\s)@([^\s@]*)$').firstMatch(before);
  if (match == null) return null;
  final at = match.end - match.group(2)!.length - 1;
  return (start: at, end: cursor, query: match.group(2)!);
}

/// The members a query lists: first name starting with it, any case, and
/// never the person typing.
List<ChatMember> chatMentionMatches(
  List<ChatMember> members,
  String query,
  String viewerId,
) {
  final q = query.toLowerCase();
  return [
    for (final m in members)
      if (m.userId != viewerId && m.displayName.toLowerCase().startsWith(q)) m,
  ];
}

/// The ids of [picked] whose `@Name` is still in [text] when it is sent, so
/// a name the person deleted is not mentioned.
List<String> chatMentionsStillIn(String text, Map<String, String> picked) => [
  for (final entry in picked.entries)
    if (text.contains('@${entry.value}')) entry.key,
];

/// [text] with each `@Name` of [names] drawn in [highlight] (AC-35). Names
/// come from the message's `mentions` matched to members, so a typed `@Bob`
/// that names no one stays plain.
List<InlineSpan> chatMentionSpans(
  String text,
  List<String> names, {
  required TextStyle highlight,
}) {
  final wanted = {
    for (final n in names)
      if (n.trim().isNotEmpty) '@${n.trim()}',
  }.toList()..sort((a, b) => b.length.compareTo(a.length));
  if (wanted.isEmpty || text.isEmpty) return [TextSpan(text: text)];
  final pattern = RegExp(wanted.map(RegExp.escape).join('|'));
  final spans = <InlineSpan>[];
  var from = 0;
  for (final match in pattern.allMatches(text)) {
    if (match.start > from) {
      spans.add(TextSpan(text: text.substring(from, match.start)));
    }
    spans.add(TextSpan(text: match.group(0), style: highlight));
    from = match.end;
  }
  if (from < text.length) spans.add(TextSpan(text: text.substring(from)));
  return spans;
}

/// The list `@` opens above the box: each member's photo, so two riders with
/// the same first name can be told apart, and their name (AC-35). Each row
/// is 56 px tall.
class ChatMentionPicker extends StatelessWidget {
  const ChatMentionPicker({
    super.key,
    required this.members,
    required this.onPick,
    this.tintOf,
  });

  final List<ChatMember> members;
  final ValueChanged<ChatMember> onPick;

  /// Each rider's colour in the group, so two riders with the same first
  /// name can be told apart here as over their bubbles.
  final ChatTint? Function(ChatMember member)? tintOf;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Material(
      color: colors.surface,
      elevation: 2,
      borderRadius: BorderRadius.circular(12),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 56 * 3.5),
        child: ListView(
          shrinkWrap: true,
          padding: EdgeInsets.zero,
          children: [
            for (final m in members)
              InkWell(
                key: ValueKey('mention-${m.userId}'),
                onTap: () => onPick(m),
                child: SizedBox(
                  height: 56,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Row(
                      children: [
                        ChatMemberFace(
                          member: m,
                          radius: 18,
                          tint: tintOf?.call(m),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            m.displayName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyles.t2.copyWith(
                              color: tintOf?.call(m)?.fg ?? colors.textPrimary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
