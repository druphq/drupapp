import 'dart:async';

import 'package:drup/core/animation/reduce_motion.dart';
import 'package:drup/di/notifiers.dart';
import 'package:drup/features/calls/model/call.dart';
import 'package:drup/features/calls/provider/call_notifier.dart';
import 'package:drup/features/calls/repository/calls_repository.dart';
import 'package:drup/features/calls/service/call_media.dart';
import 'package:drup/features/calls/service/microphone_permission.dart';
import 'package:drup/theme/app_style.dart';
import 'package:drup/theme/fixed_colors.dart';
import 'package:drup/utils/extension.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gap/gap.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

/// "mm:ss" for a number of seconds.
String formatCallDuration(int seconds) {
  final m = (seconds ~/ 60).toString().padLeft(2, '0');
  final s = (seconds % 60).toString().padLeft(2, '0');
  return '$m:$s';
}

/// The words under the name for a call in [state] (spec 0009).
String callStatusText(CallState state, {DateTime? now}) {
  switch (state.phase) {
    case CallPhase.idle:
      return '';
    case CallPhase.outgoing:
      return state.ringConfirmed ? 'Ringing…' : 'Calling…';
    case CallPhase.incoming:
      // The screen opens once Accept is tapped on the phone's ring (AC-7).
      return state.answering ? 'Answering…' : 'Incoming call';
    case CallPhase.connecting:
      return 'Connecting…';
    case CallPhase.reconnecting:
      return 'Reconnecting…';
    case CallPhase.inCall:
      // A normal phone call has the audio (AC-19).
      if (state.held) return 'On hold';
      final since = state.connectedAt;
      final seconds = since == null
          ? 0
          : (now ?? DateTime.now()).difference(since).inSeconds;
      return formatCallDuration(seconds < 0 ? 0 : seconds);
    case CallPhase.ended:
      return switch (state.outcome) {
        CallOutcome.ended =>
          state.durationSeconds == null
              ? 'Call ended'
              : 'Call ended · ${formatCallDuration(state.durationSeconds!)}',
        CallOutcome.noAnswer => 'No answer.',
        CallOutcome.declined => "They can't take your call right now.",
        CallOutcome.failed => "We couldn't connect the call.",
        CallOutcome.dropped => 'Call dropped.',
        CallOutcome.busy => "They're on another call. Try again in a moment.",
        CallOutcome.notOnRide => "They're no longer on this ride.",
        CallOutcome.missedHere => 'You missed this call.',
        CallOutcome.error || null => state.message ?? callErrorFallback,
      };
  }
}

/// The full screen for one call: who, where it is, and the buttons (spec
/// 0009). Closes itself when the call goes back to idle.
class CallScreen extends ConsumerStatefulWidget {
  const CallScreen({super.key});

  /// True while the screen is open, so a second one is never pushed.
  static bool isShowing = false;

  @override
  ConsumerState<CallScreen> createState() => _CallScreenState();
}

class _CallScreenState extends ConsumerState<CallScreen> {
  Timer? _ticker;

  /// The call this screen already answered for the phone's ring (AC-5).
  String? _answeredFor;

  @override
  void initState() {
    super.initState();
    CallScreen.isShowing = true;
    // Redraw the timer once a second while connected.
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && ref.read(callNotifierProvider).phase == CallPhase.inCall) {
        setState(() {});
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final state = ref.read(callNotifierProvider);
      if (state.isIdle) {
        _close();
      } else {
        _answerIfAccepted(state);
      }
    });
  }

  /// Accept was tapped on the phone's ring: ask for the microphone the usual
  /// way, then answer (AC-5).
  void _answerIfAccepted(CallState state) {
    if (state.phase != CallPhase.incoming || !state.answering) return;
    if (_answeredFor == state.callId) return;
    _answeredFor = state.callId;
    unawaited(_accept(state));
  }

  @override
  void dispose() {
    CallScreen.isShowing = false;
    _ticker?.cancel();
    super.dispose();
  }

  /// Leaves the call screen. A sheet open over it (the microphone explainer)
  /// closes with it: popping only the top route would close the sheet and
  /// leave an empty call screen behind.
  void _close() {
    _closeSheetsAbove();
    if (context.canPop()) context.pop();
  }

  /// Closes any sheet open over the call screen.
  void _closeSheetsAbove() {
    final route = ModalRoute.of(context);
    if (route != null && !route.isCurrent) {
      Navigator.of(context).popUntil((top) => top == route);
    }
  }

  Future<void> _accept(CallState state) async {
    final notifier = ref.read(callNotifierProvider.notifier);
    final allowed = await ensureMicrophone(
      context,
      otherPerson: _otherPersonWords(state.peer),
    );
    if (!mounted) return;
    if (allowed) {
      await notifier.accept();
    } else {
      notifier.decline();
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(callNotifierProvider, (previous, next) {
      if (next.isIdle) {
        _close();
        return;
      }
      // The ring ran out (or the caller gave up) while they were still
      // deciding about the microphone: that question is moot now (AC-5).
      if (previous?.phase == CallPhase.incoming &&
          next.phase == CallPhase.ended) {
        _closeSheetsAbove();
      }
      _answerIfAccepted(next);
    });
    final state = ref.watch(callNotifierProvider);
    final notifier = ref.read(callNotifierProvider.notifier);
    final colors = context.colors;
    final reduceMotion = prefersLessMotion(context);
    final live =
        state.phase != CallPhase.idle && state.phase != CallPhase.ended;

    return PopScope(
      // A live call is left with the red button, never by swiping back.
      canPop: !live,
      child: Scaffold(
        backgroundColor: colors.background,
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            // Full width, so everything sits in the middle even when no
            // child is as wide as the screen (calling, in a call).
            child: SizedBox(
              width: double.infinity,
              child: Column(
                children: [
                  const Spacer(flex: 2),
                  _Avatar(peer: state.peer),
                  const Gap(24),
                  Text(
                    state.peer?.displayName ?? '',
                    textAlign: TextAlign.center,
                    style: TextStyles.h1.copyWith(color: colors.textPrimary),
                  ),
                  const Gap(6),
                  Text(
                    state.peer?.roleLabel ?? '',
                    textAlign: TextAlign.center,
                    style: TextStyles.t2.copyWith(color: colors.textSecondary),
                  ),
                  const Gap(20),
                  AnimatedSwitcher(
                    duration: reduceMotion
                        ? Duration.zero
                        : const Duration(milliseconds: 200),
                    switchInCurve: Curves.easeOut,
                    switchOutCurve: Curves.easeIn,
                    child: Text(
                      callStatusText(state),
                      // Only the phase change animates, not every timer tick.
                      key: ValueKey((state.phase, state.held)),
                      textAlign: TextAlign.center,
                      style: TextStyles.t1.copyWith(
                        color:
                            state.phase == CallPhase.ended &&
                                state.outcome != CallOutcome.ended
                            ? colors.errorText
                            : colors.textPrimary,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                  const Gap(12),
                  _WeakConnection(
                    visible:
                        state.weakConnection && state.phase == CallPhase.inCall,
                  ),
                  const Spacer(flex: 3),
                  _Controls(
                    state: state,
                    onDecline: notifier.decline,
                    onHangUp: notifier.hangUp,
                    onMute: notifier.toggleMute,
                    onAudioOutput: () => _onAudioButton(context, ref),
                    onClose: notifier.dismiss,
                    onCallAgain: notifier.callAgain,
                    onCallByPhone: _callByPhone,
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
}

/// Opens the phone's dialer with the other person's number (AC-20).
void _callByPhone(String phone) {
  launchUrl(Uri(scheme: 'tel', path: phone));
}

String _otherPersonWords(CallPeer? peer) =>
    peer?.roleLabel == 'Your driver' ? 'your driver' : 'your passenger';

class _Avatar extends StatelessWidget {
  const _Avatar({required this.peer});

  final CallPeer? peer;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final photo = peer?.photoUrl;
    final initial = peer?.initial ?? '';
    return CircleAvatar(
      radius: 56,
      backgroundColor: colors.accentSoft,
      foregroundImage: (photo != null && photo.isNotEmpty)
          ? NetworkImage(photo)
          : null,
      child: initial.isEmpty
          ? Icon(Icons.person, size: 56, color: colors.accent)
          : Text(
              initial,
              style: TextStyles.h1.copyWith(color: colors.accent, fontSize: 40),
            ),
    );
  }
}

class _Controls extends StatelessWidget {
  const _Controls({
    required this.state,
    required this.onDecline,
    required this.onHangUp,
    required this.onMute,
    required this.onAudioOutput,
    required this.onClose,
    required this.onCallAgain,
    required this.onCallByPhone,
  });

  final CallState state;
  final VoidCallback onDecline;
  final VoidCallback onHangUp;
  final VoidCallback onMute;
  final VoidCallback onAudioOutput;
  final VoidCallback onClose;
  final VoidCallback onCallAgain;
  final void Function(String phone) onCallByPhone;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    switch (state.phase) {
      case CallPhase.idle:
        return const SizedBox(height: 96);
      case CallPhase.incoming:
        // Accept happened on the phone's ring; this screen only answers it
        // (after the microphone check) or lets the person back out.
        return _RoundButton(
          icon: Icons.call_end,
          label: 'Decline',
          color: colors.error,
          onPressed: onDecline,
        );
      case CallPhase.ended:
        if (state.outcome == CallOutcome.ended) {
          return const SizedBox(height: 96);
        }
        return _OutcomeActions(
          state: state,
          onClose: onClose,
          onCallAgain: onCallAgain,
          onCallByPhone: onCallByPhone,
        );
      case CallPhase.outgoing:
        return _RoundButton(
          icon: Icons.call_end,
          label: 'Hang up',
          color: colors.error,
          onPressed: onHangUp,
        );
      case CallPhase.connecting:
      case CallPhase.inCall:
      case CallPhase.reconnecting:
        // Mute and Audio output above; Hang up, the biggest, at the bottom
        // centre (AC-15).
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                _RoundButton(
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
                // a one tap Speaker switch, lit while on (AC-15).
                if (state.bluetoothAudio)
                  _RoundButton(
                    icon: audioRouteIcon(state.audioRoute),
                    label: 'Audio',
                    color: colors.surfaceMuted,
                    iconColor: colors.textPrimary,
                    size: 60,
                    onPressed: onAudioOutput,
                  )
                else
                  _RoundButton(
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
                    onPressed: onAudioOutput,
                  ),
              ],
            ),
            const Gap(28),
            _RoundButton(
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

/// "Weak connection" with a signal icon, faded in and out (AC-16).
class _WeakConnection extends StatelessWidget {
  const _WeakConnection({required this.visible});

  final bool visible;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return AnimatedOpacity(
      opacity: visible ? 1 : 0,
      duration: prefersLessMotion(context)
          ? Duration.zero
          : const Duration(milliseconds: 200),
      curve: visible ? Curves.easeOut : Curves.easeIn,
      child: Semantics(
        liveRegion: true,
        label: visible ? 'Weak connection' : null,
        child: ExcludeSemantics(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.signal_cellular_alt_1_bar,
                size: 20,
                color: colors.errorText,
              ),
              const Gap(6),
              Text(
                'Weak connection',
                style: TextStyles.t2.copyWith(color: colors.errorText),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The icon for where the call plays.
IconData audioRouteIcon(String? routeId) => switch (routeId) {
  'speaker' => Icons.volume_up,
  'bluetooth' => Icons.bluetooth_audio,
  'wired-headset' => Icons.headset,
  _ => Icons.phone_in_talk,
};

/// The words for where the call plays: "Phone", "Speaker", or a Bluetooth
/// device's own name such as the car.
String audioRouteLabel(AudioRoute route) => switch (route.id) {
  'earpiece' => 'Phone',
  'speaker' => 'Speaker',
  'wired-headset' => 'Headphones',
  _ => route.label.trim().isEmpty ? 'Bluetooth' : route.label,
};

/// The Audio button: the list when a car or headset is connected (checked
/// again on each tap, since one may connect mid call), otherwise the
/// loudspeaker on or off in one tap (AC-15).
Future<void> _onAudioButton(BuildContext context, WidgetRef ref) async {
  final notifier = ref.read(callNotifierProvider.notifier);
  if (await notifier.refreshBluetoothAudio()) {
    if (context.mounted) await showAudioOutputSheet(context, ref);
  } else {
    await notifier.toggleSpeaker();
  }
}

/// The Audio output list: Phone, Speaker and any connected Bluetooth device
/// (AC-15). The first time, Android 12 and later ask for the Bluetooth
/// permission; without it only Phone and Speaker show.
Future<void> showAudioOutputSheet(BuildContext context, WidgetRef ref) async {
  final notifier = ref.read(callNotifierProvider.notifier);
  final bluetooth = await ensureBluetoothForCalls(context);
  final routes = (await notifier.audioRoutes())
      .where((route) => bluetooth || !route.isBluetooth)
      .toList();
  if (!context.mounted) return;
  final colors = context.colors;
  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: colors.surface,
    showDragHandle: true,
    builder: (sheet) => Consumer(
      builder: (sheet, ref, _) {
        final current = ref.watch(callNotifierProvider).audioRoute;
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
                child: Text(
                  'Play the call on',
                  style: TextStyles.t1.copyWith(color: colors.textPrimary),
                ),
              ),
              for (final route in routes)
                ListTile(
                  minTileHeight: 56,
                  leading: Icon(
                    audioRouteIcon(route.id),
                    color: colors.textPrimary,
                  ),
                  title: Text(
                    audioRouteLabel(route),
                    style: TextStyles.t2.copyWith(color: colors.textPrimary),
                  ),
                  trailing: route.id == current
                      ? Icon(Icons.check, color: colors.accent)
                      : null,
                  selected: route.id == current,
                  onTap: () {
                    notifier.selectAudioRoute(route.id);
                    Navigator.of(sheet).pop();
                  },
                ),
              const Gap(8),
            ],
          ),
        );
      },
    ),
  );
}

/// The buttons under a call that didn't go through: Call again first when it
/// may help (no answer, declined, busy, couldn't connect, dropped), then Call
/// by phone when this phone has the number, then Close (AC-9 to AC-13).
/// One filled button at a time, so the next step is obvious.
class _OutcomeActions extends StatelessWidget {
  const _OutcomeActions({
    required this.state,
    required this.onClose,
    required this.onCallAgain,
    required this.onCallByPhone,
  });

  final CallState state;
  final VoidCallback onClose;
  final VoidCallback onCallAgain;
  final void Function(String phone) onCallByPhone;

  @override
  Widget build(BuildContext context) {
    final phone = state.peerPhone?.trim() ?? '';
    final callAgain = state.canCallAgain;
    final byPhone = phone.isNotEmpty && state.outcome != CallOutcome.notOnRide;
    const size = Size(double.infinity, 56);

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (callAgain)
          FilledButton.icon(
            style: FilledButton.styleFrom(minimumSize: size),
            onPressed: onCallAgain,
            icon: const Icon(Icons.call),
            label: Text(
              state.outcome == CallOutcome.missedHere
                  ? 'Call back'
                  : 'Call again',
            ),
          ),
        if (byPhone) ...[
          if (callAgain) const Gap(12),
          (callAgain ? OutlinedButton.icon : FilledButton.icon)(
            style: callAgain
                ? OutlinedButton.styleFrom(minimumSize: size)
                : FilledButton.styleFrom(minimumSize: size),
            onPressed: () => onCallByPhone(phone),
            icon: const Icon(Icons.dialpad),
            label: const Text('Call by phone'),
          ),
        ],
        const Gap(12),
        if (callAgain || byPhone)
          TextButton(
            style: TextButton.styleFrom(minimumSize: size),
            onPressed: onClose,
            child: const Text('Close'),
          )
        else
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: size),
            onPressed: onClose,
            child: const Text('Close'),
          ),
      ],
    );
  }
}

/// A big round call button with its label under it; 72 px, well past the
/// 48 px minimum, with a small press squash.
class _RoundButton extends StatefulWidget {
  const _RoundButton({
    required this.icon,
    required this.label,
    required this.color,
    required this.onPressed,
    this.iconColor,
    this.size = 72,
    this.selected,
  });

  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onPressed;

  /// White on the red or green circle unless set.
  final Color? iconColor;

  /// 72 for the main buttons, 60 for Mute and Audio; both past 48.
  final double size;

  /// For a toggle (Mute): read out as on or off.
  final bool? selected;

  @override
  State<_RoundButton> createState() => _RoundButtonState();
}

class _RoundButtonState extends State<_RoundButton> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final reduceMotion = prefersLessMotion(context);
    return Semantics(
      button: true,
      toggled: widget.selected,
      label: widget.label,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          GestureDetector(
            onTapDown: (_) => setState(() => _pressed = true),
            onTapCancel: () => setState(() => _pressed = false),
            onTapUp: (_) => setState(() => _pressed = false),
            onTap: widget.onPressed,
            child: AnimatedScale(
              scale: _pressed && !reduceMotion ? 0.94 : 1,
              duration: const Duration(milliseconds: 90),
              curve: Curves.easeOut,
              child: Container(
                width: widget.size,
                height: widget.size,
                decoration: BoxDecoration(
                  color: widget.color,
                  shape: BoxShape.circle,
                ),
                // White on the red or green circle in both looks.
                child: Icon(
                  widget.icon,
                  color: widget.iconColor ?? FixedColors.white,
                  size: widget.size * 0.44,
                ),
              ),
            ),
          ),
          const Gap(10),
          ExcludeSemantics(
            child: Text(
              widget.label,
              style: TextStyles.t2.copyWith(color: colors.textPrimary),
            ),
          ),
        ],
      ),
    );
  }
}
