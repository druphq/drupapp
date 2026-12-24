import 'package:drup/di/notifiers.dart';
import 'package:drup/features/app_config/app_config_repository.dart';
import 'package:drup/features/calls/model/group_call.dart';
import 'package:drup/features/calls/service/microphone_permission.dart';
import 'package:drup/features/calls/ui/widgets/group_rider_avatar.dart';
import 'package:drup/router/app_routes.dart';
import 'package:drup/theme/app_style.dart';
import 'package:drup/utils/extension.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gap/gap.dart';
import 'package:go_router/go_router.dart';

/// "Riding with" on a shared trip (drupapp spec 0010, AC-4): the other
/// riders' first names and photos, and Call group.
///
/// Shows only while the ride read carries a `group` (there is someone else
/// on the trip and the window is open) and the calls switch is on, read
/// fresh and hidden while loading or on error (AC-1). The group calls switch
/// comes with slice 2.
class RidingWithCard extends ConsumerWidget {
  const RidingWithCard({super.key, required this.rideId, required this.group});

  /// The rider's own ride id (host or joiner), sent to start the call.
  final String rideId;
  final RideGroup group;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final enabled = ref.watch(audioCallsEnabledProvider).valueOrNull == true;
    final others = group.others;
    if (!enabled || others.isEmpty) return const SizedBox.shrink();
    final colors = context.colors;
    final names = others.map((r) => r.displayName).join(', ');

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colors.surfaceMuted,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Riding with',
                  style: TextStyles.t2.copyWith(color: colors.textSecondary),
                ),
                const Gap(8),
                Row(
                  children: [
                    for (final rider in others) ...[
                      GroupRiderAvatar(rider: rider, radius: 18),
                      const Gap(4),
                    ],
                    const Gap(6),
                    Expanded(
                      child: Text(
                        names,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyles.t1.copyWith(
                          color: colors.textPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const Gap(12),
          SizedBox(
            height: 48,
            child: FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: colors.accent,
                foregroundColor: colors.onAccent,
                minimumSize: const Size(48, 48),
                padding: const EdgeInsets.symmetric(horizontal: 16),
              ),
              onPressed: () => startGroupCall(context, ref, rideId, group),
              icon: const Icon(Icons.groups, size: 20),
              label: Text(
                'Call group',
                style: TextStyles.t2.copyWith(color: colors.onAccent),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Call group (AC-5): the microphone first, then the group call screen at
/// once, then the start (which joins the group's live call if there is one).
Future<void> startGroupCall(
  BuildContext context,
  WidgetRef ref,
  String rideId,
  RideGroup group,
) async {
  final allowed = await ensureMicrophone(
    context,
    otherPerson: 'the other riders',
  );
  if (!allowed || !context.mounted) return;
  if (!ref.read(callNotifierProvider).isIdle) return;
  final notifier = ref.read(groupCallNotifierProvider.notifier);
  if (ref.read(groupCallNotifierProvider).isLive) return;
  context.push(AppRoutes.groupCallRoute);
  await notifier.start(rideId: rideId, group: group);
}
