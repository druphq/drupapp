import 'package:drup/core/widgets/custom_button.dart';
import 'package:drup/features/drivers/ui/widgets/bank_account_form.dart';
import 'package:drup/resources/app_dimen.dart';
import 'package:drup/theme/app_style.dart';
import 'package:drup/utils/extension.dart';
import 'package:flutter/material.dart';
import 'package:gap/gap.dart';

/// The driver's bank account page (driver account and the Go online check).
class BankDetailScreen extends StatelessWidget {
  const BankDetailScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.colors.background,
      appBar: AppBar(
        elevation: 0,
        centerTitle: true,
        scrolledUnderElevation: 0.0,
        backgroundColor: context.colors.background,
        title: Text('Bank Details', style: TextStyles.t1),
      ),
      body: BankAccountForm(
        header: Container(
          width: double.infinity,
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: context.colors.accent.withValues(alpha: 0.06),
            borderRadius: BorderRadius.circular(Corners.c10),
          ),
          child: Row(
            children: [
              Icon(Icons.info_outline, size: 20, color: context.colors.accent),
              const Gap(10),
              Expanded(
                child: Text(
                  'Add the bank account your earnings should go to.',
                  style: TextStyles.t2.copyWith(
                    fontSize: 14,
                    color: context.colors.accent,
                  ),
                ),
              ),
            ],
          ),
        ),
        onSaved: () {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(const SnackBar(content: Text('Bank account saved.')));
          Navigator.of(context).pop(true);
        },
        bottomBuilder: (context, a) => CustomButton(
          text: a.hasExisting ? 'Update bank account' : 'Save bank account',
          isLoading: a.saving,
          onPressed: a.canSave ? a.save : null,
        ),
      ),
    );
  }
}
