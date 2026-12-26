import 'package:drup/features/calls/model/call.dart';
import 'package:drup/features/calls/ui/widgets/call_button.dart';
import 'package:drup/features/chat/ui/widgets/chat_button.dart';
import 'package:drup/features/passenger/model/delivery_api_models.dart';
import 'package:drup/features/passenger/ui/widgets/driver_vehicle_row.dart';
import 'package:drup/resources/app_dimen.dart';
import 'package:drup/theme/app_style.dart';
import 'package:drup/utils/extension.dart';
import 'package:flutter/material.dart';
import 'package:gap/gap.dart';

/// The driver carrying a sender's delivery, on the delivery details screen
/// (spec 0009, AC-28): who they are and which car, and under it the in app
/// Call button with its missed badge and the Chat button with its unread
/// badge (drupapp spec 0012, AC-29, AC-36).
///
/// Shows nothing until a driver has accepted. Once calling closes, or with the
/// admin switch off, the card stays as a record and [CallButton] hides itself
/// and the phone link, so the driver's number shows only while calling is open.
/// [ChatButton] follows the same window and stays after it to read a chat the
/// sender already has.
class DeliveryDriverCard extends StatelessWidget {
  const DeliveryDriverCard({super.key, required this.delivery});

  final BookedDelivery delivery;

  @override
  Widget build(BuildContext context) {
    final driver = delivery.driver;
    if (driver == null) return const SizedBox.shrink();
    final firstName = driver.firstName.trim();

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
            'Your driver',
            style: TextStyles.t1.copyWith(
              fontSize: 15,
              fontWeight: FontWeight.w700,
            ),
          ),
          const Gap(12),
          DriverVehicleRow(
            name: driver.firstName,
            photoUrl: driver.profilePhoto,
            vehicle: driver.vehicle?.displayName,
            plate: driver.vehicle?.licensePlate,
          ),
          const Gap(12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (delivery.calling.isOpenAt(DateTime.now()))
                CallButton(
                  rideId: delivery.id,
                  otherPerson: 'your driver',
                  calling: delivery.calling,
                  // The driver's user id isn't on the ride read (`id` is their
                  // driver profile), so the badge counts every caller, as on
                  // the rider's ride screen; only the driver calls a sender
                  // (AC-12).
                  peer: CallPeer(
                    userId: '',
                    firstName: firstName.isEmpty ? null : firstName,
                    photoUrl: driver.profilePhoto,
                    roleLabel: 'Your driver',
                  ),
                ),
              // The sender's chat with their driver, keyed by the delivery's
              // own ride (drupapp spec 0012, AC-2). Recipients never get one.
              ChatButton(
                rideId: delivery.id,
                calling: delivery.calling,
                otherPerson: 'your driver',
              ),
            ],
          ),
        ],
      ),
    );
  }
}
