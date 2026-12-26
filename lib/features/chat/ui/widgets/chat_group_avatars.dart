import 'package:drup/features/calls/model/group_call.dart';
import 'package:drup/features/calls/ui/widgets/group_rider_avatar.dart';
import 'package:drup/features/chat/model/chat.dart';
import 'package:drup/theme/app_style.dart';
import 'package:drup/utils/extension.dart';
import 'package:flutter/material.dart';

/// A group chat's members as stacked photos (drupapp spec 0012, AC-28): up
/// to two overlapping, or a single one, each a photo or the first letter of
/// the first name. [size] is the whole stack's height.
class ChatGroupAvatars extends StatelessWidget {
  const ChatGroupAvatars({super.key, required this.members, this.size = 44});

  final List<ChatMember> members;
  final double size;

  GroupRider _rider(ChatMember m) =>
      GroupRider(userId: m.userId, firstName: m.displayName, photoUrl: m.photo);

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final shown = members.take(2).toList();
    if (shown.length < 2) {
      return SizedBox.square(
        dimension: size,
        child: shown.isEmpty
            ? CircleAvatar(
                backgroundColor: colors.accentSoft,
                child: Icon(Icons.groups, color: colors.accent),
              )
            : GroupRiderAvatar(
                rider: _rider(shown.first),
                radius: size / 2 - 3,
              ),
      );
    }
    // GroupRiderAvatar adds 3 px of padding around its circle.
    final small = size * 0.36;
    return SizedBox.square(
      dimension: size,
      child: Stack(
        children: [
          Positioned(
            left: 0,
            top: 0,
            child: GroupRiderAvatar(rider: _rider(shown[0]), radius: small - 3),
          ),
          Positioned(
            right: 0,
            bottom: 0,
            child: DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: colors.surface,
              ),
              child: GroupRiderAvatar(
                rider: _rider(shown[1]),
                radius: small - 3,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The group's Members list from the chat's menu (AC-30): each rider's photo
/// and first name with "Rider" (AC-6), "You" for the person looking, and
/// "Left the trip" for anyone who left (AC-33).
Future<void> showChatMembers(
  BuildContext context, {
  required ChatInfo chat,
  required String viewerId,
}) {
  final colors = context.colors;
  final ordered = [
    ...chat.members.where((m) => m.leftAt == null),
    ...chat.members.where((m) => m.leftAt != null),
  ];
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: colors.surface,
    showDragHandle: true,
    builder: (context) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Text(
              'Members',
              style: TextStyles.h1.copyWith(
                fontSize: 20,
                color: colors.textPrimary,
              ),
            ),
          ),
          Flexible(
            child: ListView(
              shrinkWrap: true,
              children: [
                for (final m in ordered)
                  ListTile(
                    minTileHeight: 56,
                    leading: GroupRiderAvatar(
                      rider: GroupRider(
                        userId: m.userId,
                        firstName: m.displayName,
                        photoUrl: m.photo,
                      ),
                      radius: 18,
                    ),
                    title: Text(
                      m.userId == viewerId
                          ? '${m.displayName} (You)'
                          : m.displayName,
                      style: TextStyles.t2.copyWith(color: colors.textPrimary),
                    ),
                    subtitle: Text(
                      m.leftAt == null ? m.roleLabel : 'Left the trip',
                      style: TextStyles.t3.copyWith(
                        fontWeight: FontWeight.w400,
                        color: colors.textSecondary,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 8),
        ],
      ),
    ),
  );
}
