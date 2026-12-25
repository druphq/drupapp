import 'dart:async';

import 'package:drup/core/animation/reduce_motion.dart';
import 'package:drup/core/widgets/custom_shimmer_widget.dart';
import 'package:drup/di/notifiers.dart';
import 'package:drup/features/app_config/app_config_repository.dart';
import 'package:drup/features/call_log/model/call_log_entry.dart';
import 'package:drup/features/call_log/provider/call_log_notifier.dart';
import 'package:drup/features/call_log/repository/call_log_repository.dart';
import 'package:drup/features/calls/model/call.dart';
import 'package:drup/features/calls/model/group_call.dart';
import 'package:drup/features/calls/repository/calls_repository.dart';
import 'package:drup/features/calls/ui/widgets/call_button.dart';
import 'package:drup/features/calls/ui/widgets/group_rider_avatar.dart';
import 'package:drup/features/calls/ui/widgets/riding_with_card.dart';
import 'package:drup/theme/app_style.dart';
import 'package:drup/utils/extension.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gap/gap.dart';

/// The Calls screen (drupapp spec 0010, AC-18 to AC-21): every in app call
/// made, got or missed in the last 90 days, in two tabs, newest first, with
/// Call back while calling is still open. Opening it marks every missed call
/// seen.
class CallLogScreen extends ConsumerStatefulWidget {
  const CallLogScreen({super.key});

  @override
  ConsumerState<CallLogScreen> createState() => _CallLogScreenState();
}

class _CallLogScreenState extends ConsumerState<CallLogScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      ref.read(missedCallCountProvider.notifier).clear();
      final calls = ref.read(callsRepositoryProvider);
      await ref.read(callLogRepositoryProvider).markAllSeen();
      // The Call button badges reload too.
      calls.missedChanged();
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        backgroundColor: colors.background,
        appBar: AppBar(
          backgroundColor: colors.background,
          title: Text(
            'Calls',
            style: TextStyles.h3.copyWith(color: colors.textPrimary),
          ),
          bottom: TabBar(
            labelColor: colors.textPrimary,
            unselectedLabelColor: colors.textSecondary,
            indicatorColor: colors.accent,
            labelStyle: TextStyles.t1,
            tabs: const [
              Tab(text: 'All'),
              Tab(text: 'Missed'),
            ],
          ),
        ),
        body: const TabBarView(
          children: [_CallLogList(missed: false), _CallLogList(missed: true)],
        ),
      ),
    );
  }
}

class _CallLogList extends ConsumerWidget {
  const _CallLogList({required this.missed});

  final bool missed;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(callLogProvider(missed));
    final notifier = ref.read(callLogProvider(missed).notifier);
    final colors = context.colors;

    if (state.loading) return const _Placeholders();

    if (state.failed && state.entries.isEmpty) {
      return RefreshIndicator(
        onRefresh: notifier.refresh,
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            const Gap(48),
            Icon(Icons.wifi_off, size: 40, color: colors.textSecondary),
            const Gap(16),
            Text(
              "We couldn't load your calls. Pull down to try again.",
              textAlign: TextAlign.center,
              style: TextStyles.t1.copyWith(color: colors.textPrimary),
            ),
            const Gap(16),
            Center(
              child: SizedBox(
                height: 48,
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: colors.accent,
                    foregroundColor: colors.onAccent,
                    minimumSize: const Size(120, 48),
                  ),
                  onPressed: notifier.refresh,
                  child: Text(
                    'Try again',
                    style: TextStyles.t2.copyWith(color: colors.onAccent),
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    }

    if (state.entries.isEmpty) {
      return RefreshIndicator(
        onRefresh: notifier.refresh,
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            const Gap(48),
            Icon(
              missed ? Icons.phone_missed : Icons.call,
              size: 40,
              color: colors.textSecondary,
            ),
            const Gap(16),
            Text(
              missed
                  ? 'No missed calls.'
                  : 'No calls yet. Your in app calls show here for 90 days.',
              textAlign: TextAlign.center,
              style: TextStyles.t1.copyWith(color: colors.textSecondary),
            ),
          ],
        ),
      );
    }

    final now = DateTime.now();
    return RefreshIndicator(
      onRefresh: notifier.refresh,
      child: NotificationListener<ScrollNotification>(
        // The next 20 load as the list nears its end (AC-19).
        onNotification: (n) {
          if (n.metrics.extentAfter < 400) unawaited(notifier.loadMore());
          return false;
        },
        child: ListView.separated(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.symmetric(vertical: 8),
          itemCount: state.entries.length + (state.loadingMore ? 1 : 0),
          separatorBuilder: (_, _) =>
              Divider(height: 1, indent: 76, color: colors.divider),
          itemBuilder: (context, i) {
            if (i >= state.entries.length) {
              return const Padding(
                padding: EdgeInsets.all(16),
                child: Center(child: CircularProgressIndicator()),
              );
            }
            return _CallRow(entry: state.entries[i], now: now);
          },
        ),
      ),
    );
  }
}

/// One call: who, which way, when, how it went, and Call back or Join.
class _CallRow extends ConsumerWidget {
  const _CallRow({required this.entry, required this.now});

  final CallLogEntry entry;
  final DateTime now;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final missed = entry.isMissed;
    final outcomeColor = missed ? colors.errorText : colors.textSecondary;
    final arrow = missed
        ? Icons.call_missed
        : (entry.made ? Icons.call_made : Icons.call_received);

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 12, 10),
      child: Row(
        children: [
          _RowAvatar(entry: entry),
          const Gap(14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  entry.nameLine,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyles.t1.copyWith(
                    color: missed ? colors.errorText : colors.textPrimary,
                  ),
                ),
                const Gap(4),
                Row(
                  children: [
                    Semantics(
                      label: entry.made ? 'Made' : 'Received',
                      child: Icon(arrow, size: 16, color: outcomeColor),
                    ),
                    const Gap(4),
                    Flexible(
                      child: Text(
                        '${entry.outcomeText} · ${entry.timeLabel(now)}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyles.t2.copyWith(color: outcomeColor),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const Gap(8),
          _RowAction(entry: entry, now: now),
        ],
      ),
    );
  }
}

class _RowAvatar extends StatelessWidget {
  const _RowAvatar({required this.entry});

  final CallLogEntry entry;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    if (entry.isGroup) {
      return CircleAvatar(
        radius: 23,
        backgroundColor: colors.accentSoft,
        child: Icon(Icons.groups, color: colors.accent),
      );
    }
    final peer = entry.peer;
    return GroupRiderAvatar(
      rider: GroupRider(
        userId: peer?.userId ?? '',
        firstName: peer?.firstName,
        photoUrl: peer?.photoUrl,
      ),
      radius: 20,
    );
  }
}

/// Join on a live group call this person is not in; Call back while the
/// server's window is open and the switches allow it; "Calling closed"
/// otherwise (AC-20).
class _RowAction extends ConsumerWidget {
  const _RowAction({required this.entry, required this.now});

  final CallLogEntry entry;
  final DateTime now;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final switchOn = entry.isGroup
        ? ref.watch(groupCallsEnabledProvider).valueOrNull == true
        : ref.watch(audioCallsEnabledProvider).valueOrNull == true;
    final rideId = entry.rideId ?? '';

    if (entry.inProgress) {
      if (!entry.isGroup || !entry.canJoin || !switchOn || rideId.isEmpty) {
        return const SizedBox.shrink();
      }
      return _ActionButton(
        label: 'Join',
        icon: Icons.call,
        onPressed: () =>
            joinGroupCall(context, ref, rideId: rideId, callId: entry.id),
      );
    }

    if (!switchOn || !entry.calling.isOpenAt(now) || rideId.isEmpty) {
      return Text(
        'Calling closed',
        style: TextStyles.t2.copyWith(
          fontSize: 14,
          color: colors.textSecondary,
        ),
      );
    }
    return _ActionButton(
      label: 'Call back',
      icon: Icons.call,
      onPressed: () {
        if (entry.isGroup) {
          startGroupCall(
            context,
            ref,
            rideId,
            RideGroup(id: rideId, members: entry.members),
          );
          return;
        }
        final peer = entry.peer;
        if (peer == null) return;
        placeCall(
          context,
          ref,
          rideId: rideId,
          calleeId: entry.calleeId,
          peer: peer,
          otherPerson: otherPersonFor(peer.roleLabel),
        );
      },
    );
  }
}

class _ActionButton extends StatelessWidget {
  const _ActionButton({
    required this.label,
    required this.icon,
    required this.onPressed,
  });

  final String label;
  final IconData icon;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return SizedBox(
      height: 48,
      child: TextButton.icon(
        style: TextButton.styleFrom(
          foregroundColor: colors.accent,
          minimumSize: const Size(48, 48),
          padding: const EdgeInsets.symmetric(horizontal: 12),
        ),
        onPressed: onPressed,
        icon: Icon(icon, size: 18),
        label: Text(label, style: TextStyles.t2.copyWith(color: colors.accent)),
      ),
    );
  }
}

/// Placeholder rows while the first page loads (AC-21).
class _Placeholders extends StatelessWidget {
  const _Placeholders();

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    // A list that clips on a short screen instead of overflowing.
    final rows = ListView(
      physics: const NeverScrollableScrollPhysics(),
      children: [
        for (var i = 0; i < 7; i++)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
            child: Row(
              children: [
                CircleAvatar(radius: 23, backgroundColor: colors.surfaceMuted),
                const Gap(14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        height: 14,
                        width: 160,
                        color: colors.surfaceMuted,
                      ),
                      const Gap(8),
                      Container(
                        height: 12,
                        width: 110,
                        color: colors.surfaceMuted,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
      ],
    );
    return Semantics(
      label: 'Loading your calls',
      child: ExcludeSemantics(
        child: prefersLessMotion(context)
            ? rows
            : CustomShimmerWidget(child: rows),
      ),
    );
  }
}
