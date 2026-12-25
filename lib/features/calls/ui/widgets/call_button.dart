import 'package:drup/di/notifiers.dart';
import 'package:drup/features/app_config/app_config_repository.dart';
import 'package:drup/features/calls/model/call.dart';
import 'package:drup/features/calls/service/microphone_permission.dart';
import 'package:drup/router/app_routes.dart';
import 'package:drup/theme/app_style.dart';
import 'package:drup/theme/fixed_colors.dart';
import 'package:drup/utils/extension.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

/// "Call" on a ride: checks the microphone, opens the call screen at once and
/// starts the call (spec 0009, AC-5, AC-6). It carries the missed call badge
/// for this person (AC-12) and, beside it, "Call by phone instead" (AC-20).
///
/// Shows nothing unless the admin switch is on (read fresh, hidden while
/// loading or on error, AC-1) and the ride's [calling] window is open (AC-3).
/// The phone action shows only next to the Call button; with it hidden the
/// screen stays as it was before in app calls.
class CallButton extends ConsumerWidget {
  const CallButton({
    super.key,
    required this.rideId,
    required this.peer,
    required this.otherPerson,
    required this.calling,
    this.calleeId,
    this.phone,
  });

  /// The ride this screen shows: the rider's own ride, or the driver's (the
  /// host ride on a shared trip, AC-2).
  final String rideId;

  /// The other person as the ride already knows them, so the call screen
  /// fills in before the server answers. Its user id picks their badge; a
  /// rider's screen has none, and counts every caller on the ride.
  final CallPeer peer;

  /// Completes "so you can talk to …", e.g. "your driver".
  final String otherPerson;

  /// The ride's (or passenger's) calling window from the server.
  final CallingWindow calling;

  /// Which passenger a driver calls; required on a shared ride (AC-2).
  final String? calleeId;

  /// The other person's number, for "Call by phone instead" and for Call by
  /// phone if the call fails.
  final String? phone;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final enabled = ref.watch(audioCallsEnabledProvider).valueOrNull == true;
    if (!enabled || !calling.isOpenAt(DateTime.now())) {
      return const SizedBox.shrink();
    }
    final colors = context.colors;
    final missed = ref.watch(
      missedCallsProvider(rideId).select((m) => m.countFrom(peer.userId)),
    );
    final number = phone?.trim() ?? '';

    final call = SizedBox(
      height: 48,
      child: FilledButton.icon(
        style: FilledButton.styleFrom(
          backgroundColor: colors.accent,
          foregroundColor: colors.onAccent,
          minimumSize: const Size(48, 48),
          padding: const EdgeInsets.symmetric(horizontal: 20),
        ),
        onPressed: () {
          // Calling them back is looking at their missed calls (AC-12).
          if (missed > 0) {
            ref
                .read(missedCallsProvider(rideId).notifier)
                .markSeen(peer.userId);
          }
          placeCall(
            context,
            ref,
            rideId: rideId,
            calleeId: calleeId,
            peer: peer,
            otherPerson: otherPerson,
            phone: phone,
          );
        },
        icon: const Icon(Icons.call, size: 20),
        label: Text(
          'Call',
          style: TextStyles.t2.copyWith(color: colors.onAccent),
        ),
      ),
    );

    return Wrap(
      spacing: 8,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Semantics(
          label: missed == 0
              ? null
              : '$missed missed ${missed == 1 ? 'call' : 'calls'} from $otherPerson',
          child: Badge(
            isLabelVisible: missed > 0,
            backgroundColor: colors.error,
            textColor: FixedColors.white,
            offset: const Offset(-2, -4),
            label: ExcludeSemantics(child: Text('$missed')),
            child: call,
          ),
        ),
        if (number.isNotEmpty)
          TextButton.icon(
            style: TextButton.styleFrom(
              foregroundColor: colors.textSecondary,
              minimumSize: const Size(48, 48),
              padding: const EdgeInsets.symmetric(horizontal: 12),
            ),
            onPressed: () => launchUrl(Uri(scheme: 'tel', path: number)),
            icon: const Icon(Icons.dialpad, size: 18),
            label: Text(
              'Call by phone instead',
              style: TextStyles.t2.copyWith(
                fontSize: 14,
                color: colors.textSecondary,
              ),
            ),
          ),
      ],
    );
  }
}

/// Start a call from anywhere in the app: the Call button, or Call back on a
/// missed call notification. Checks the microphone first (AC-5), then shows
/// the call screen at once and starts the call (AC-6).
Future<void> placeCall(
  BuildContext context,
  WidgetRef ref, {
  required String rideId,
  String? calleeId,
  required CallPeer peer,
  required String otherPerson,
  String? phone,
}) async {
  final allowed = await ensureMicrophone(context, otherPerson: otherPerson);
  if (!allowed || !context.mounted) return;
  final notifier = ref.read(callNotifierProvider.notifier);
  if (!ref.read(callNotifierProvider).isIdle) return;
  // One call at a time: not while in a group call (drupapp spec 0010, AC-7).
  if (ref.read(groupCallNotifierProvider).isLive) return;
  context.push(AppRoutes.callRoute);
  await notifier.startCall(
    rideId: rideId,
    calleeId: calleeId,
    peer: peer,
    phone: phone,
  );
}
