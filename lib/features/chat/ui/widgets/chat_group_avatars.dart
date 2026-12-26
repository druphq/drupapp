import 'package:drup/features/calls/model/group_call.dart';
import 'package:drup/features/calls/ui/widgets/group_rider_avatar.dart';
import 'package:drup/features/chat/model/chat.dart';
import 'package:drup/theme/app_style.dart';
import 'package:drup/utils/extension.dart';
import 'package:flutter/material.dart';

/// A group chat's members as stacked photos (drupapp spec 0012, AC-28): two
/// overlapping, the second over the first's corner with a thin ring, or a
/// single one, each a photo or the first letter of the first name. [size] is
/// the whole stack's width and height.
class ChatGroupAvatars extends StatelessWidget {
  const ChatGroupAvatars({super.key, required this.members, this.size = 44});

  final List<ChatMember> members;
  final double size;

  /// How far the ring around the front photo reaches.
  static const ring = 2.0;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final shown = members.take(2).toList();
    if (shown.length < 2) {
      return SizedBox.square(
        dimension: size,
        child: shown.isEmpty
            ? CircleAvatar(
                radius: size / 2,
                backgroundColor: colors.accentSoft,
                child: Icon(Icons.groups, color: colors.accent),
              )
            : _Face(member: shown.first, radius: size / 2),
      );
    }
    // Each photo is 70% of the box; together they fill it corner to corner.
    final face = size * 0.7;
    return SizedBox.square(
      dimension: size,
      child: Stack(
        children: [
          Positioned(
            left: 0,
            top: 0,
            child: _Face(member: shown[0], radius: face / 2),
          ),
          Positioned(
            right: 0,
            bottom: 0,
            child: Container(
              key: const ValueKey('front-face'),
              padding: const EdgeInsets.all(ring),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: colors.surface,
              ),
              child: _Face(member: shown[1], radius: face / 2 - ring),
            ),
          ),
        ],
      ),
    );
  }
}

/// One rider's photo, or the first letter of their first name.
class _Face extends StatelessWidget {
  const _Face({required this.member, required this.radius});

  final ChatMember member;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final photo = member.photo;
    final name = member.displayName;
    return CircleAvatar(
      radius: radius,
      backgroundColor: colors.accentSoft,
      foregroundImage: photo == null ? null : NetworkImage(photo),
      child: Text(
        name.isEmpty ? '' : name.substring(0, 1).toUpperCase(),
        style: TextStyles.t2.copyWith(
          color: colors.accent,
          fontSize: radius * 0.8,
        ),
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
