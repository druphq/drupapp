import 'package:drup/theme/app_style.dart';
import 'package:flutter/material.dart';
import 'package:gap/gap.dart';
import 'package:drup/utils/extension.dart';

class ConnectDriverWidget extends StatelessWidget {
  const ConnectDriverWidget({super.key});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24.0),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.start,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Connecting to a driver',
                      style: TextStyles.t1.copyWith(
                        fontSize: FontSizes.s18,
                        fontWeight: FontWeight.w600,
                        color: context.colors.textPrimary,
                      ),
                    ),
                    // Gap(4),
                    Text(
                      'A driver will be assigned to you once your order is confirmed',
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
                child: Icon(Icons.drive_eta, color: context.colors.error, size: 24),
              ),
            ],
          ),

          Gap(30.0),

          LinearProgressIndicator(
            valueColor: AlwaysStoppedAnimation<Color>(context.colors.accent),
            backgroundColor: context.colors.accent.withOpacity(0.2),
            minHeight: 6,
            value: 0.5,
            trackGap: 8.0,
            borderRadius: BorderRadius.circular(4),
          ),
        ],
      ),
    );
  }
}
