import 'dart:async';

import 'package:drup/core/animation/reduce_motion.dart';
import 'package:drup/di/notifiers.dart';
import 'package:drup/features/calls/model/group_call.dart';
import 'package:drup/features/calls/provider/group_call_notifier.dart';
import 'package:drup/features/calls/service/microphone_permission.dart';
import 'package:drup/features/calls/ui/call_screen.dart'
    show audioRouteIcon, showAudioRouteSheet;
import 'package:drup/features/calls/ui/widgets/call_round_button.dart';
import 'package:drup/features/calls/ui/widgets/group_rider_avatar.dart';
import 'package:drup/theme/app_style.dart';
import 'package:drup/utils/extension.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gap/gap.dart';
import 'package:go_router/go_router.dart';

/// The group call screen (drupapp spec 0010, AC-12): "Shared ride call", a
/// tile per other rider with their state, the timer, and Mute, Speaker and
/// Hang up (the largest, at the bottom centre).
class GroupCallScreen extends ConsumerStatefulWidget {
  const GroupCallScreen({super.key});

  @override
  ConsumerState<GroupCallScreen> createState() => _GroupCallScreenState();
}

class _GroupCallScreenState extends ConsumerState<GroupCallScreen> {
  Timer? _ticker;
  bool _answeringHere = false;

  @override
  void initState() {
    super.initState();
    // The timer ticks once a second while the call is up.
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      final state = ref.read(groupCallNotifierProvider);
      if (mounted && state.answeredAt != null) setState(() {});
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _answerIfAccepted(ref.read(groupCallNotifierProvider));
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  void _close() {
    if (context.canPop()) context.pop();
  }

  /// Accept was tapped on the phone's ring: check the microphone, then
  /// answer, or turn the ring down when it is refused (AC-8).
  Future<void> _answerIfAccepted(GroupCallState state) async {
    if (!state.answering || _answeringHere) return;
    _answeringHere = true;
    final notifier = ref.read(groupCallNotifierProvider.notifier);
    final allowed = await ensureMicrophone(
      context,
      otherPerson: 'the other riders',
    );
    _answeringHere = false;
    if (!mounted) return;
    if (allowed) {
      await notifier.accept();
    } else {
      await notifier.decline();
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(groupCallNotifierProvider, (previous, next) {
      if (next.isIdle) {
        _close();
        return;
      }
      _answerIfAccepted(next);
    });
    final state = ref.watch(groupCallNotifierProvider);
    final notifier = ref.read(groupCallNotifierProvider.notifier);
    final colors = context.colors;
    final reduceMotion = prefersLessMotion(context);
    final ended = state.phase == GroupCallPhase.ended;
    final answeredAt = state.answeredAt;
    final timer = state.phase == GroupCallPhase.inCall && answeredAt != null
        ? formatGroupCallTime(DateTime.now().difference(answeredAt).inSeconds)
        : null;

    return PopScope(
      // A live call is left with the red button, never by swiping back.
      canPop: ended || state.isIdle,
      // Back on the ended screen leaves it for good, so the opener never
      // brings it back (an ended start has no call id to remember).
      onPopInvokedWithResult: (didPop, _) {
        if (didPop && ended) Future.microtask(notifier.dismiss);
      },
      child: Scaffold(
        backgroundColor: colors.background,
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: SizedBox(
              width: double.infinity,
              child: Column(
                children: [
                  const Gap(40),
                  Text(
                    groupCallRoleLabel,
                    textAlign: TextAlign.center,
                    style: TextStyles.h1.copyWith(color: colors.textPrimary),
                  ),
                  const Gap(8),
                  AnimatedSwitcher(
                    duration: reduceMotion
                        ? Duration.zero
                        : const Duration(milliseconds: 200),
                    switchInCurve: Curves.easeOut,
                    switchOutCurve: Curves.easeIn,
                    child: Text(
                      _headline(state, timer),
                      key: ValueKey((state.phase, timer == null)),
                      textAlign: TextAlign.center,
                      style: TextStyles.t1.copyWith(
                        color: ended && state.canCallAgain
                            ? colors.errorText
                            : colors.textSecondary,
                      ),
                    ),
                  ),
                  const Gap(32),
                  Expanded(
                    child: SingleChildScrollView(
                      child: Wrap(
                        alignment: WrapAlignment.center,
                        spacing: 24,
                        runSpacing: 24,
                        children: [
                          for (final tile in state.tiles)
                            _Tile(tile: tile, reduceMotion: reduceMotion),
                        ],
                      ),
                    ),
                  ),
                  _Controls(
                    state: state,
                    onMute: notifier.toggleMute,
                    onSpeaker: notifier.toggleSpeaker,
                    onAudioOutput: () => showAudioRouteSheet(
                      context,
                      routes: notifier.audioRoutes,
                      current: (ref) =>
                          ref.watch(groupCallNotifierProvider).audioRoute,
                      select: notifier.selectAudioRoute,
                    ),
                    onHangUp: notifier.hangUp,
                    onClose: notifier.dismiss,
                    onCallAgain: () => _callAgain(state),
                  ),
                  const Gap(32),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Call again after a start that failed: the same rules as Call group.
  Future<void> _callAgain(GroupCallState state) async {
    final rideId = state.rideId;
    final group = ref.read(rideNotifierProvider).bookedRide?.group;
    final notifier = ref.read(groupCallNotifierProvider.notifier);
    if (rideId == null || group == null) {
      notifier.dismiss();
      return;
    }
    // `start` resets the ended call itself; dismissing first would go idle
    // and close this screen under the new call.
    await notifier.start(rideId: rideId, group: group);
  }

  String _headline(GroupCallState state, String? timer) {
    switch (state.phase) {
      case GroupCallPhase.ended:
        return state.endedText ?? 'Call ended';
      case GroupCallPhase.incoming:
      case GroupCallPhase.joining:
        final name = state.starter?.displayName;
        return name == null ? 'Joining…' : 'Joining $name’s call…';
      case GroupCallPhase.inCall:
        final inCall = state.tiles.where((t) => t.connected).length + 1;
        return timer == null ? '$inCall in call' : '$timer · $inCall in call';
      case GroupCallPhase.idle:
      case GroupCallPhase.starting:
      case GroupCallPhase.calling:
        return 'Calling the other riders…';
    }
  }
}

/// One other rider: photo or first letter, first name, and their state.
class _Tile extends StatelessWidget {
  const _Tile({required this.tile, required this.reduceMotion});

  final GroupCallTile tile;
  final bool reduceMotion;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final rider = tile.rider;
    final faded =
        tile.member.state == GroupMemberState.left ||
        tile.member.state == GroupMemberState.declined ||
        tile.member.state == GroupMemberState.missed ||
        tile.member.state == GroupMemberState.busy;
    return Semantics(
      label: '${rider.displayName}, ${tile.statusText}',
      child: ExcludeSemantics(
        child: SizedBox(
          width: 132,
          child: AnimatedOpacity(
            opacity: faded ? 0.5 : 1,
            duration: reduceMotion
                ? Duration.zero
                : const Duration(milliseconds: 200),
            curve: Curves.easeOut,
            child: Column(
              children: [
                GroupRiderAvatar(
                  rider: rider,
                  radius: 44,
                  ring: tile.connected,
                ),
                const Gap(12),
                Text(
                  rider.displayName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyles.t1.copyWith(color: colors.textPrimary),
                ),
                const Gap(4),
                AnimatedSwitcher(
                  duration: reduceMotion
                      ? Duration.zero
                      : const Duration(milliseconds: 180),
                  switchInCurve: Curves.easeOut,
                  switchOutCurve: Curves.easeIn,
                  child: Text(
                    tile.statusText,
                    key: ValueKey(tile.statusText),
                    style: TextStyles.t2.copyWith(color: colors.textSecondary),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Controls extends StatelessWidget {
  const _Controls({
    required this.state,
    required this.onMute,
    required this.onSpeaker,
    required this.onAudioOutput,
    required this.onHangUp,
    required this.onClose,
    required this.onCallAgain,
  });

  final GroupCallState state;
  final VoidCallback onMute;
  final VoidCallback onSpeaker;
  final VoidCallback onAudioOutput;
  final VoidCallback onHangUp;
  final VoidCallback onClose;
  final VoidCallback onCallAgain;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    switch (state.phase) {
      case GroupCallPhase.idle:
        return const SizedBox(height: 96);
      case GroupCallPhase.ended:
        if (!state.canCallAgain) return const SizedBox(height: 96);
        // Riders have no phone numbers for each other: Call again only
        // (AC-24).
        return Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            CallRoundButton(
              icon: Icons.close,
              label: 'Close',
              color: colors.surfaceMuted,
              iconColor: colors.textPrimary,
              onPressed: onClose,
            ),
            CallRoundButton(
              icon: Icons.call,
              label: 'Call again',
              color: colors.success,
              onPressed: onCallAgain,
            ),
          ],
        );
      case GroupCallPhase.incoming:
      case GroupCallPhase.starting:
        return CallRoundButton(
          icon: Icons.call_end,
          label: state.phase == GroupCallPhase.incoming ? 'Decline' : 'Hang up',
          color: colors.error,
          onPressed: onHangUp,
        );
      case GroupCallPhase.calling:
      case GroupCallPhase.joining:
      case GroupCallPhase.inCall:
        // Mute and Speaker above; Hang up, the biggest, at the bottom centre
        // (AC-12, spec 0009 AC-15).
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                CallRoundButton(
                  icon: state.muted ? Icons.mic_off : Icons.mic,
                  label: state.muted ? 'Unmute' : 'Mute',
                  color: state.muted ? colors.textPrimary : colors.surfaceMuted,
                  iconColor: state.muted
                      ? colors.background
                      : colors.textPrimary,
                  size: 60,
                  selected: state.muted,
                  onPressed: onMute,
                ),
                // With a car or headset connected: the list. Without one:
                // a one tap Speaker switch, lit while on (spec 0009, AC-15).
                if (state.bluetoothAudio)
                  CallRoundButton(
                    icon: audioRouteIcon(state.audioRoute),
                    label: 'Audio',
                    color: colors.surfaceMuted,
                    iconColor: colors.textPrimary,
                    size: 60,
                    onPressed: onAudioOutput,
                  )
                else
                  CallRoundButton(
                    icon: Icons.volume_up,
                    label: 'Speaker',
                    color: state.onSpeaker
                        ? colors.textPrimary
                        : colors.surfaceMuted,
                    iconColor: state.onSpeaker
                        ? colors.background
                        : colors.textPrimary,
                    size: 60,
                    selected: state.onSpeaker,
                    onPressed: onSpeaker,
                  ),
              ],
            ),
            const Gap(28),
            CallRoundButton(
              icon: Icons.call_end,
              label: 'Hang up',
              color: colors.error,
              onPressed: onHangUp,
            ),
          ],
        );
    }
  }
}
