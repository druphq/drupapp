import 'package:drup/core/animation/searching_ripple.dart';
import 'package:drup/core/widgets/custom_button.dart';
import 'package:drup/features/ads/model/ad.dart';
import 'package:drup/features/ads/ui/ad_slot.dart';
import 'package:drup/resources/app_dimen.dart';
import 'package:drup/theme/app_style.dart';
import 'package:flutter/material.dart';
import 'package:gap/gap.dart';
import 'package:drup/utils/extension.dart';

class SearchRideWidget extends StatelessWidget {
  const SearchRideWidget({
    super.key,
    this.isSlotSelected = false,
    this.failed = false,
    this.onRetry,
    this.onCancel,
  });
  final bool isSlotSelected;

  /// The search did not work: say so and offer a retry instead of the ripple.
  final bool failed;
  final VoidCallback? onRetry;
  final VoidCallback? onCancel;

  @override
  Widget build(BuildContext context) {
    if (failed) return _buildFailed(context);
    return Container(
      alignment: Alignment.topCenter,
      decoration: BoxDecoration(
        color: context.colors.surface,
        borderRadius: BorderRadius.only(
          topLeft: Radius.circular(Corners.c20),
          topRight: Radius.circular(Corners.c20),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24.0),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.start,
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Gap(30.0),
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        isSlotSelected
                            ? 'Booking your ride...'
                            : 'Searching for available rides...',
                        style: TextStyles.t1.copyWith(
                          fontSize: FontSizes.s18,
                          fontWeight: FontWeight.w600,
                          color: context.colors.textPrimary,
                        ),
                      ),
                      // Gap(4),
                      Text(
                        isSlotSelected
                            ? 'Hold on, scheduling your ride...'
                            : 'Hold on lets search for available rides around you',
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.start,
                        style: TextStyles.t2.copyWith(
                          fontSize: FontSizes.s14,
                          color: context.colors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: context.colors.error.withOpacity(0.1),
                    border: Border.all(color: context.colors.error),
                  ),
                  padding: EdgeInsets.all(4),
                  child: Icon(
                    Icons.drive_eta,
                    color: context.colors.error,
                    size: 24,
                  ),
                ),
              ],
            ),

            Center(
              child: SearchingRipple(
                size: 180,
                primaryColor: context.colors.accent, // teal-ish outer rings
              ),
            ),
            // Ad slot (spec 0010): only while searching, takes no space
            // unless a banner has loaded. Links open in the in app browser,
            // but a screen action would leave a live search, so it does
            // nothing here.
            const AdSlot(
              placement: AdPlacement.findingDriver,
              padding: EdgeInsets.only(top: 8),
              screenActions: false,
            ),
            Gap(MediaQuery.of(context).size.height * 0.06),
          ],
        ),
      ),
    );
  }

  Widget _buildFailed(BuildContext context) {
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: context.colors.surface,
        borderRadius: BorderRadius.only(
          topLeft: Radius.circular(Corners.c20),
          topRight: Radius.circular(Corners.c20),
        ),
      ),
      padding: EdgeInsets.fromLTRB(
        24,
        30,
        24,
        MediaQuery.of(context).padding.bottom + 24,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            isSlotSelected
                ? 'We could not book your ride'
                : 'We could not find rides',
            style: TextStyles.t1.copyWith(
              fontSize: FontSizes.s18,
              fontWeight: FontWeight.w600,
              color: context.colors.textPrimary,
            ),
          ),
          const Gap(4),
          Text(
            'Check your connection and try again.',
            style: TextStyles.t2.copyWith(
              fontSize: FontSizes.s14,
              color: context.colors.textSecondary,
            ),
          ),
          const Gap(20),
          CustomButton(text: 'Try again', onPressed: onRetry),
          const Gap(8),
          SizedBox(
            width: double.infinity,
            height: 48,
            child: TextButton(onPressed: onCancel, child: const Text('Go back')),
          ),
        ],
      ),
    );
  }
}
