import 'package:drup/features/calls/model/group_call.dart';
import 'package:drup/theme/app_style.dart';
import 'package:drup/utils/extension.dart';
import 'package:flutter/material.dart';

/// A rider's photo, or the first letter of their first name when there is
/// none (drupapp spec 0010, AC-4). [ring] draws a green ring while they are
/// connected in a group call.
class GroupRiderAvatar extends StatelessWidget {
  const GroupRiderAvatar({
    super.key,
    required this.rider,
    this.radius = 22,
    this.ring = false,
  });

  final GroupRider rider;
  final double radius;
  final bool ring;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final photo = rider.photoUrl;
    final avatar = CircleAvatar(
      radius: radius,
      backgroundColor: colors.accentSoft,
      foregroundImage: (photo != null && photo.isNotEmpty)
          ? NetworkImage(photo)
          : null,
      child: Text(
        rider.initial,
        style: TextStyles.h1.copyWith(
          color: colors.accent,
          fontSize: radius * 0.8,
        ),
      ),
    );
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(
          color: ring ? colors.success : Colors.transparent,
          width: 3,
        ),
      ),
      child: avatar,
    );
  }
}
