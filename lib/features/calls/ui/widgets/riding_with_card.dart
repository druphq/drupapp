import 'dart:async';

import 'package:drup/di/notifiers.dart';
import 'package:drup/core/animation/reduce_motion.dart';
import 'package:drup/features/app_config/app_config_repository.dart';
import 'package:drup/features/calls/model/group_call.dart';
import 'package:drup/features/calls/service/microphone_permission.dart';
import 'package:drup/features/calls/ui/widgets/group_rider_avatar.dart';
import 'package:drup/features/chat/ui/widgets/group_chat_button.dart';
import 'package:drup/router/app_routes.dart';
import 'package:drup/theme/app_style.dart';
import 'package:drup/theme/fixed_colors.dart';
import 'package:drup/utils/extension.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gap/gap.dart';
import 'package:go_router/go_router.dart';

/// "Riding with" on a shared trip (drupapp spec 0010, AC-4): the other
/// riders' first names and photos, Call group with its missed badge (AC-10),
/// and while the group has a live call this rider is not in, "Group call ·
/// N in call" with Join (AC-14).
///
/// Shows only while the ride read carries a `group` (someone else is on the
/// trip and the window is open) and either Call group (the calls and group
/// calls switches) or Group chat (the chat and group chat switches, drupapp
/// spec 0012, AC-29) may show; each switch is read fresh and counts as off
/// while loading or on error (AC-1).
class RidingWithCard extends ConsumerWidget {
  const RidingWithCard({super.key, required this.rideId, required this.group});

  /// The rider's own ride id (host or joiner), sent to start the call.
  final String rideId;
  final RideGroup group;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final calls = ref.watch(groupCallsEnabledProvider).valueOrNull == true;
    final chat = ref.watch(groupChatEnabledProvider).valueOrNull == true;
    final others = group.others;
    if ((!calls && !chat) || others.isEmpty) return const SizedBox.shrink();
    final colors = context.colors;
    final reduceMotion = prefersLessMotion(context);
    final names = others.map((r) => r.displayName).join(', ');
    final missed = ref.watch(
      missedCallsProvider(rideId).select((m) => m.groupCount),
    );
    final live = ref.watch(liveGroupCallProvider(group));
    final me = group.members.where((m) => m.isYou).firstOrNull?.userId;
    final inThisCall = ref.watch(
      groupCallNotifierProvider.select((s) => s.isLive && s.callId == live?.id),
    );
    final showBanner =
        calls && live != null && !live.inCall.contains(me) && !inThisCall;

    final callGroup = SizedBox(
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
    );

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colors.surfaceMuted,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Riding with',
                      style: TextStyles.t2.copyWith(
                        color: colors.textSecondary,
                      ),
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
              if (calls) ...[
                const Gap(12),
                Semantics(
                  label: missed == 0
                      ? null
                      : '$missed missed group ${missed == 1 ? 'call' : 'calls'}',
                  child: Badge(
                    isLabelVisible: missed > 0,
                    backgroundColor: colors.error,
                    textColor: FixedColors.white,
                    offset: const Offset(-2, -4),
                    label: ExcludeSemantics(child: Text('$missed')),
                    child: callGroup,
                  ),
                ),
              ],
            ],
          ),
          if (chat) ...[
            const Gap(12),
            Align(
              alignment: Alignment.centerLeft,
              child: GroupChatButton(rideId: rideId, hostRideId: group.id),
            ),
          ],
          // The banner slides in and out with the live call (AC-14).
          AnimatedSize(
            duration: reduceMotion
                ? Duration.zero
                : const Duration(milliseconds: 220),
            curve: Curves.easeOut,
            alignment: Alignment.topCenter,
            child: showBanner
                ? _LiveCallBanner(
                    inCall: live.inCall.length,
                    onJoin: () {
                      unawaited(
                        ref
                            .read(missedCallsProvider(rideId).notifier)
                            .markGroupSeen(),
                      );
                      joinGroupCall(
                        context,
                        ref,
                        rideId: rideId,
                        callId: live.id,
                      );
                    },
                  )
                : const SizedBox(width: double.infinity),
          ),
        ],
      ),
    );
  }
}

/// "Group call · N in call" with Join (AC-14).
class _LiveCallBanner extends StatelessWidget {
  const _LiveCallBanner({required this.inCall, required this.onJoin});

  final int inCall;
  final VoidCallback onJoin;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
        decoration: BoxDecoration(
          color: colors.successSoft,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            Icon(Icons.graphic_eq, size: 20, color: colors.successText),
            const Gap(8),
            Expanded(
              child: Text(
                'Group call · $inCall in call',
                style: TextStyles.t1.copyWith(color: colors.successText),
              ),
            ),
            SizedBox(
              height: 48,
              child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: colors.success,
                  foregroundColor: FixedColors.white,
                  minimumSize: const Size(64, 48),
                ),
                onPressed: onJoin,
                child: Text(
                  'Join',
                  style: TextStyles.t2.copyWith(color: FixedColors.white),
                ),
              ),
            ),
          ],
        ),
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
  // Calling the group is looking at its missed calls (AC-10).
  unawaited(ref.read(missedCallsProvider(rideId).notifier).markGroupSeen());
  context.push(AppRoutes.groupCallRoute);
  await notifier.start(rideId: rideId, group: group);
}

/// Join a live group call by its id, from the banner or a missed notice
/// (AC-8, AC-10, AC-14): the microphone first, then the screen at once.
Future<void> joinGroupCall(
  BuildContext context,
  WidgetRef ref, {
  required String rideId,
  required String callId,
}) async {
  final allowed = await ensureMicrophone(
    context,
    otherPerson: 'the other riders',
  );
  if (!allowed || !context.mounted) return;
  if (!ref.read(callNotifierProvider).isIdle) return;
  final notifier = ref.read(groupCallNotifierProvider.notifier);
  if (ref.read(groupCallNotifierProvider).isLive) return;
  context.push(AppRoutes.groupCallRoute);
  await notifier.join(rideId: rideId, callId: callId);
}
