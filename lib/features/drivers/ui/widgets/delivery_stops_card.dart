import 'package:flutter/material.dart';
import 'package:gap/gap.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../resources/app_dimen.dart';
import '../../../../theme/app_style.dart';
import '../../../../utils/extension.dart';
import '../../../passenger/model/delivery_stop.dart';

/// Why a stop failed, as the driver picks it and the server takes it
/// (spec 0007, AC-12).
const stopFailReasons = <String, String>{
  'no_answer': 'No answer',
  'wrong_address': 'Wrong address',
  'refused': 'Refused the parcel',
  'closed': 'Closed',
  'other': 'Something else',
};

/// "4:05" for a countdown in seconds.
String waitClock(int seconds) {
  final s = seconds < 0 ? 0 : seconds;
  return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
}

/// The action the driver takes next at the current stop (spec 0007, AC-11).
enum DeliveryStopAction { arrive, collect, deliver }

/// What the current stop needs next, or null when there's nothing to do.
DeliveryStopAction? nextStopAction(DeliveryStop? stop) {
  if (stop == null) return null;
  if (stop.status == DeliveryStopStatus.pending) {
    return DeliveryStopAction.arrive;
  }
  if (stop.status == DeliveryStopStatus.arrived) {
    return stop.kind == DeliveryStopKind.pickup
        ? DeliveryStopAction.collect
        : DeliveryStopAction.deliver;
  }
  return null;
}

/// The button label for [action] at [stop].
String stopActionLabel(DeliveryStopAction action, DeliveryStop stop) =>
    switch (action) {
      DeliveryStopAction.arrive => "I've arrived",
      DeliveryStopAction.collect => 'Collected the parcels',
      DeliveryStopAction.deliver =>
        stop.kind == DeliveryStopKind.returning
            ? 'Returned the parcels'
            : 'Deliver with code',
    };

/// Every stop of a multi stop delivery in order (spec 0007, AC-10): the
/// current one stands out and the others are read only. No codes are ever
/// shown to the driver.
class DeliveryStopsCard extends StatelessWidget {
  const DeliveryStopsCard({super.key, required this.stops});

  final List<DeliveryStop> stops;

  @override
  Widget build(BuildContext context) {
    final current = currentDeliveryStop(stops);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: context.colors.surface,
        borderRadius: BorderRadius.circular(Corners.c20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            current == null
                ? 'All stops finished'
                : 'Stop ${stops.indexOf(current) + 1} of ${stops.length}',
            style: TextStyles.t1.copyWith(
              fontSize: FontSizes.s16,
              fontWeight: FontWeight.w700,
            ),
          ),
          const Gap(12),
          for (final (i, stop) in stops.indexed) ...[
            if (i > 0) Divider(height: 20, color: context.colors.divider),
            _StopRow(
              number: i + 1,
              stop: stop,
              isCurrent: identical(stop, current),
            ),
          ],
        ],
      ),
    );
  }
}

class _StopRow extends StatelessWidget {
  const _StopRow({
    required this.number,
    required this.stop,
    required this.isCurrent,
  });

  final int number;
  final DeliveryStop stop;
  final bool isCurrent;

  String get _kindLabel => switch (stop.kind) {
    DeliveryStopKind.pickup => 'Pickup',
    DeliveryStopKind.dropoff => 'Drop',
    DeliveryStopKind.returning => 'Return',
  };

  String get _statusLabel => switch (stop.status) {
    DeliveryStopStatus.pending => isCurrent ? 'Next' : 'Waiting',
    DeliveryStopStatus.arrived => "You're here",
    DeliveryStopStatus.done =>
      stop.kind == DeliveryStopKind.pickup ? 'Collected' : 'Delivered',
    DeliveryStopStatus.failed =>
      'Failed: ${stopFailReasons[stop.failReason] ?? 'no reason'}',
  };

  @override
  Widget build(BuildContext context) {
    final finished = !stop.isOpen;
    final accent = isCurrent
        ? context.colors.accent
        : context.colors.textSecondary;
    final phone = stop.contactPhone ?? '';
    return Semantics(
      container: true,
      label:
          'Stop $number, ${_kindLabel.toLowerCase()}, ${stop.address}, $_statusLabel',
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 28,
            height: 28,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: finished
                  ? context.colors.surfaceMuted
                  : accent.withValues(alpha: isCurrent ? 1 : 0.15),
            ),
            child: finished
                ? Icon(
                    stop.status == DeliveryStopStatus.done
                        ? Icons.check
                        : Icons.close,
                    size: 16,
                    color: context.colors.textSecondary,
                  )
                : Text(
                    '$number',
                    style: TextStyles.t2.copyWith(
                      fontSize: FontSizes.s14,
                      fontWeight: FontWeight.w700,
                      color: isCurrent
                          ? context.colors.onAccent
                          : context.colors.textPrimary,
                    ),
                  ),
          ),
          const Gap(12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '$_kindLabel · $_statusLabel',
                  style: TextStyles.t2.copyWith(
                    fontSize: FontSizes.s13,
                    fontWeight: FontWeight.w600,
                    color: accent,
                  ),
                ),
                const Gap(2),
                Text(
                  stop.address,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyles.t2.copyWith(
                    fontSize: FontSizes.s16,
                    color: finished
                        ? context.colors.textSecondary
                        : context.colors.textPrimary,
                  ),
                ),
                if ((stop.contactName ?? '').isNotEmpty ||
                    (stop.packageDescription ?? '').isNotEmpty) ...[
                  const Gap(2),
                  Text(
                    [
                      if ((stop.contactName ?? '').isNotEmpty) stop.contactName,
                      if ((stop.packageDescription ?? '').isNotEmpty)
                        stop.packageDescription,
                    ].join(' · '),
                    style: TextStyles.t2.copyWith(
                      fontSize: FontSizes.s14,
                      color: context.colors.textSecondary,
                    ),
                  ),
                ],
                if ((stop.notes ?? '').isNotEmpty)
                  Text(
                    stop.notes!,
                    style: TextStyles.t2.copyWith(
                      fontSize: FontSizes.s14,
                      color: context.colors.textSecondary,
                    ),
                  ),
              ],
            ),
          ),
          if (!finished && phone.isNotEmpty)
            IconButton(
              tooltip: 'Call ${stop.contactName ?? 'contact'}',
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              icon: Icon(Icons.call, color: context.colors.accent),
              onPressed: () => launchUrl(Uri(scheme: 'tel', path: phone)),
            ),
        ],
      ),
    );
  }
}
