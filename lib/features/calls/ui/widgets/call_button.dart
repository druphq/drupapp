import 'package:drup/di/notifiers.dart';
import 'package:drup/features/calls/model/call.dart';
import 'package:drup/features/calls/service/microphone_permission.dart';
import 'package:drup/router/app_routes.dart';
import 'package:drup/theme/app_style.dart';
import 'package:drup/utils/extension.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// "Call" on a ride: checks the microphone, opens the call screen at once and
/// starts the call (spec 0009, AC-5, AC-6).
class CallButton extends ConsumerWidget {
  const CallButton({
    super.key,
    required this.rideId,
    required this.peer,
    required this.otherPerson,
  });

  final String rideId;

  /// The other person as the ride already knows them, so the call screen
  /// fills in before the server answers.
  final CallPeer peer;

  /// Completes "so you can talk to …", e.g. "your driver".
  final String otherPerson;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    return SizedBox(
      height: 48,
      child: FilledButton.icon(
        style: FilledButton.styleFrom(
          backgroundColor: colors.accent,
          foregroundColor: colors.onAccent,
          minimumSize: const Size(48, 48),
          padding: const EdgeInsets.symmetric(horizontal: 20),
        ),
        onPressed: () async {
          final allowed = await ensureMicrophone(
            context,
            otherPerson: otherPerson,
          );
          if (!allowed || !context.mounted) return;
          final notifier = ref.read(callNotifierProvider.notifier);
          if (!ref.read(callNotifierProvider).isIdle) return;
          context.push(AppRoutes.callRoute);
          await notifier.startCall(rideId: rideId, peer: peer);
        },
        icon: const Icon(Icons.call, size: 20),
        label: Text(
          'Call',
          style: TextStyles.t2.copyWith(color: colors.onAccent),
        ),
      ),
    );
  }
}
