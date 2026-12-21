import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:gap/gap.dart';

import '../../../../resources/app_dimen.dart';
import '../../../../theme/app_style.dart';
import '../../../../utils/extension.dart';
import '../../model/delivery_stop.dart';

/// Why a stop failed, in the sender's words (spec 0007, AC-22).
const _failReasons = <String, String>{
  'no_answer': 'nobody answered',
  'wrong_address': 'wrong address',
  'refused': 'the parcel was refused',
  'closed': 'the place was closed',
  'other': 'something else',
};

/// Each stop's status as the sender reads it (spec 0007, AC-22).
String senderStopStatus(
  DeliveryStop stop, {
  required bool isCurrent,
  required bool driverOnTheWay,
  bool cancelled = false,
}) {
  // A cancelled delivery's open stops were never worked.
  if (cancelled && stop.isOpen) return 'Cancelled';
  final pickup = stop.kind == DeliveryStopKind.pickup;
  final back = stop.kind == DeliveryStopKind.returning;
  switch (stop.status) {
    case DeliveryStopStatus.done:
      if (pickup) return 'Collected';
      final who = (stop.receivedBy ?? '').trim();
      final done = back ? 'Returned' : 'Delivered';
      return who.isEmpty ? done : '$done to $who';
    case DeliveryStopStatus.failed:
      final why = _failReasons[stop.failReason] ?? 'no reason given';
      return pickup ? "Couldn't collect: $why" : "Couldn't deliver: $why";
    case DeliveryStopStatus.arrived:
      return stop.hasOpenHelpRequest
          ? 'Support is helping the driver'
          : 'Driver is there';
    case DeliveryStopStatus.pending:
      if (isCurrent && driverOnTheWay) return 'Driver on the way';
      // A return goes to its pickup: the sender on a many drops trip, a
      // shop on a many pickups one, so the words fit both.
      return back ? 'Going back to the pickup' : 'Waiting';
  }
}

/// Every stop of a multi stop delivery in order for the sender (spec 0007,
/// AC-22): its status, its code while it's still to be delivered, any return
/// stops, and a notice while support is checking on the trip.
class SenderStopsCard extends StatelessWidget {
  const SenderStopsCard({
    super.key,
    required this.stops,
    required this.driverOnTheWay,
    required this.beingChecked,
    this.cancelled = false,
  });

  final List<DeliveryStop> stops;

  /// The delivery was cancelled: no stop is current and no code is shown.
  final bool cancelled;

  /// A driver is assigned and working the run.
  final bool driverOnTheWay;

  /// Support is checking on the trip (spec 0007, AC-12, AC-23).
  final bool beingChecked;

  @override
  Widget build(BuildContext context) {
    final current = cancelled ? null : currentDeliveryStop(stops);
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
            'Stops',
            style: TextStyles.t1.copyWith(
              fontSize: 15,
              fontWeight: FontWeight.w700,
            ),
          ),
          if (beingChecked) ...[
            const Gap(12),
            Semantics(
              liveRegion: true,
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: context.colors.warning.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(Corners.c10),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.support_agent,
                      color: context.colors.warningText,
                    ),
                    const Gap(8),
                    Expanded(
                      child: Text(
                        "We're checking on your delivery.",
                        style: TextStyles.t2.copyWith(
                          fontSize: FontSizes.s16,
                          fontWeight: FontWeight.w600,
                          color: context.colors.warningText,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
          const Gap(12),
          for (final (i, stop) in stops.indexed) ...[
            if (i > 0) Divider(height: 20, color: context.colors.divider),
            _SenderStopRow(
              number: i + 1,
              stop: stop,
              status: senderStopStatus(
                stop,
                isCurrent: identical(stop, current),
                driverOnTheWay: driverOnTheWay,
                cancelled: cancelled,
              ),
              isCurrent: identical(stop, current),
              showCode: !cancelled,
            ),
          ],
        ],
      ),
    );
  }
}

class _SenderStopRow extends StatelessWidget {
  const _SenderStopRow({
    required this.number,
    required this.stop,
    required this.status,
    required this.isCurrent,
    required this.showCode,
  });

  final bool showCode;
  final int number;
  final DeliveryStop stop;
  final String status;
  final bool isCurrent;

  String get _kind => switch (stop.kind) {
    DeliveryStopKind.pickup => 'Pickup',
    DeliveryStopKind.dropoff => 'Drop',
    DeliveryStopKind.returning => 'Return',
  };

  @override
  Widget build(BuildContext context) {
    final failed = stop.status == DeliveryStopStatus.failed;
    final finished = !stop.isOpen;
    final code = stop.deliveryCode;
    final withCode = showCode && code != null && code.isNotEmpty && stop.isOpen;
    final statusColor = failed
        ? context.colors.errorText
        : isCurrent
        ? context.colors.accent
        : context.colors.textSecondary;
    return Semantics(
      container: true,
      label: 'Stop $number, ${_kind.toLowerCase()}, ${stop.address}, $status',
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
                  : isCurrent
                  ? context.colors.accent
                  : context.colors.accent.withValues(alpha: 0.15),
            ),
            child: finished
                ? Icon(
                    failed ? Icons.close : Icons.check,
                    size: 16,
                    color: failed
                        ? context.colors.errorText
                        : context.colors.textSecondary,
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
                  '$_kind · $status',
                  style: TextStyles.t2.copyWith(
                    fontSize: FontSizes.s14,
                    fontWeight: FontWeight.w600,
                    color: statusColor,
                  ),
                ),
                const Gap(2),
                Text(
                  stop.address,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyles.t2.copyWith(fontSize: FontSizes.s16),
                ),
                if ((stop.contactName ?? '').isNotEmpty)
                  Text(
                    stop.contactName!,
                    style: TextStyles.t2.copyWith(
                      fontSize: FontSizes.s14,
                      color: context.colors.textSecondary,
                    ),
                  ),
              ],
            ),
          ),
          if (withCode)
            // The code the recipient gives the driver; the sender can pass it
            // on. Tap to copy.
            Semantics(
              button: true,
              label: 'Code ${code!}. Copy',
              child: InkWell(
                borderRadius: BorderRadius.circular(Corners.c8),
                onTap: () {
                  Clipboard.setData(ClipboardData(text: code));
                  ScaffoldMessenger.of(
                    context,
                  ).showSnackBar(SnackBar(content: Text('Code $code copied')));
                },
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    minHeight: 48,
                    minWidth: 48,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 6,
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          'Code',
                          style: TextStyles.t2.copyWith(
                            fontSize: FontSizes.s13,
                            color: context.colors.textSecondary,
                          ),
                        ),
                        Text(
                          code,
                          style: TextStyles.t1.copyWith(
                            fontSize: FontSizes.s16,
                            fontWeight: FontWeight.w700,
                            color: context.colors.accent,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
