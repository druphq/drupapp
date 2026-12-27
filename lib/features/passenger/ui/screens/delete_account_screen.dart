import 'package:drup/core/widgets/custom_button.dart';
import 'package:drup/router/app_routes.dart';
import 'package:drup/theme/app_style.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gap/gap.dart';
import 'package:go_router/go_router.dart';
import '../../../../di/notifiers.dart';
import '../../../ads/provider/ads_notifier.dart';
import '../../../auth/provider/auth_notifier.dart';
import '../../../drivers/provider/driver_notifier.dart';
import 'package:drup/utils/extension.dart';

class DeleteAccountScreen extends ConsumerStatefulWidget {
  const DeleteAccountScreen({super.key});

  @override
  ConsumerState<DeleteAccountScreen> createState() =>
      _DeleteAccountScreenState();
}

class _DeleteAccountScreenState extends ConsumerState<DeleteAccountScreen> {
  String? _selectedReason;
  final TextEditingController _otherReasonController = TextEditingController();
  bool _isLoading = false;

  final List<String> _reasons = [
    'I found a better alternative',
    'I no longer need the service',
    'Privacy concerns',
    'Too many notifications',
    'Poor customer service',
    'Technical issues',
    'Account security concerns',
    'Other',
  ];

  @override
  void dispose() {
    _otherReasonController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        elevation: 0,
        centerTitle: true,
        title: Text(
          'Delete Account',
          style: TextStyles.t1.copyWith(
            fontSize: 20,
            fontWeight: FontWeight.w600,
          ),
        ),
        scrolledUnderElevation: 0.0,
      ),
      body: SingleChildScrollView(
        child: Column(
          children: [
            // Warning Header
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(24),
              child: Column(
                children: [
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: context.colors.error.withOpacity(0.1),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      Icons.warning_amber_rounded,
                      size: 48,
                      color: context.colors.error,
                    ),
                  ),
                  const Gap(16),
                  Text(
                    'We\'re sorry to see you go',
                    style: TextStyles.t1.copyWith(
                      fontSize: 24,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const Gap(8),
                  Text(
                    'Before you delete your account, please let us know why you\'re leaving.',
                    textAlign: TextAlign.center,
                    style: TextStyles.t2.copyWith(
                      fontSize: 14,
                      color: context.colors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            const Gap(16),

            // What You'll Lose
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: context.colors.error.withOpacity(0.05),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: context.colors.error.withOpacity(0.2)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.info_outline,
                          color: context.colors.error,
                          size: 20,
                        ),
                        const Gap(8),
                        Text(
                          'What you\'ll lose',
                          style: TextStyles.t1.copyWith(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                            color: context.colors.errorText,
                          ),
                        ),
                      ],
                    ),
                    const Gap(12),
                    _buildLoseItem('Your ride history and receipts'),
                    _buildLoseItem('Your saved payment methods'),
                    _buildLoseItem('Your reviews and ratings'),
                    _buildLoseItem('Your account preferences'),
                    _buildLoseItem('Access to any pending rides'),
                  ],
                ),
              ),
            ),
            const Gap(16),

            // Reason Selection
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(20),

              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Reason for leaving',
                    style: TextStyles.t1.copyWith(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const Gap(4),
                  Text(
                    'Please select a reason (required)',
                    style: TextStyles.t2.copyWith(
                      fontSize: 12,
                      color: context.colors.textSecondary,
                    ),
                  ),
                  const Gap(16),
                  ..._reasons.map((reason) => _buildReasonOption(reason)),
                  if (_selectedReason == 'Other') ...[
                    const Gap(12),
                    TextFormField(
                      controller: _otherReasonController,
                      maxLines: 3,
                      style: TextStyles.t2.copyWith(fontSize: 14),
                      decoration: InputDecoration(
                        hintText: 'Please tell us more...',
                        hintStyle: TextStyles.t2.copyWith(
                          fontSize: 14,
                          color: context.colors.textHint,
                        ),
                        filled: true,
                        fillColor: context.colors.surfaceMuted,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide.none,
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide(color: context.colors.accent),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const Gap(24),

            // Buttons
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Column(
                children: [
                  CustomButton(
                    text: _isLoading ? 'Deleting...' : 'Delete My Account',
                    backgroundColor: context.colors.error,
                    onPressed: _selectedReason == null || _isLoading
                        ? () {}
                        : _confirmDelete,
                  ),
                  const Gap(12),
                  TextButton(
                    onPressed: () => context.pop(),
                    child: Text(
                      'Cancel, keep my account',
                      style: TextStyles.t2.copyWith(
                        fontSize: 16,
                        color: context.colors.accent,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const Gap(32),
          ],
        ),
      ),
    );
  }

  Widget _buildLoseItem(String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          Icon(
            Icons.remove_circle_outline,
            color: context.colors.error,
            size: 16,
          ),
          const Gap(8),
          Expanded(
            child: Text(
              text,
              style: TextStyles.t2.copyWith(
                fontSize: 14,
                color: context.colors.textSecondary,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildReasonOption(String reason) {
    final isSelected = _selectedReason == reason;

    return GestureDetector(
      onTap: () => setState(() => _selectedReason = reason),
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          color: isSelected
              ? context.colors.accent.withOpacity(0.1)
              : context.colors.surfaceMuted,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isSelected ? context.colors.accent : Colors.transparent,
            width: 1.5,
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 20,
              height: 20,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: isSelected ? context.colors.accent : context.colors.divider,
                  width: 2,
                ),
                color: isSelected ? context.colors.accent : Colors.transparent,
              ),
              child: isSelected
                  ? Icon(Icons.check, size: 14, color: context.colors.onAccent)
                  : null,
            ),
            const Gap(12),
            Expanded(
              child: Text(
                reason,
                style: TextStyles.t2.copyWith(
                  fontSize: 14,
                  color: isSelected ? context.colors.accent : context.colors.textPrimary,
                  fontWeight: isSelected ? FontWeight.w500 : FontWeight.normal,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _confirmDelete() {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Row(
          children: [
            Icon(Icons.warning_amber_rounded, color: context.colors.error),
            const Gap(8),
            Text(
              'Final Confirmation',
              style: TextStyles.t1.copyWith(
                fontSize: 18,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
        content: Text(
          'This action is permanent and cannot be undone. Are you absolutely sure you want to delete your account?',
          style: TextStyles.t2.copyWith(fontSize: 14),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(
              'Cancel',
              style: TextStyles.t2.copyWith(color: context.colors.textSecondary),
            ),
          ),
          TextButton(
            onPressed: () {
              Navigator.pop(context);
              _deleteAccount();
            },
            style: TextButton.styleFrom(foregroundColor: context.colors.errorText),
            child: const Text('Yes, Delete'),
          ),
        ],
      ),
    );
  }

  Future<void> _deleteAccount() async {
    setState(() => _isLoading = true);

    try {
      // Get the reason
      final reason = _selectedReason == 'Other'
          ? _otherReasonController.text.isNotEmpty
                ? _otherReasonController.text
                : 'Other'
          : _selectedReason;

      // Both modes delete through the same endpoint. Going through the mode
      // the app is in also stops that mode's background work (a driver's
      // location tracking) and clears its saved state.
      final isDriver = ref.read(isInDriverModeProvider);
      bool success;
      String? error;

      if (isDriver) {
        success = await ref
            .read(driverNotifierProvider.notifier)
            .deleteAccount(reason: reason);
        if (!success) {
          error = ref.read(driverNotifierProvider).errorMessage;
        }
      } else {
        success = await ref
            .read(userNotifierProvider.notifier)
            .deleteAccount(reason: reason);
        if (!success) {
          error = ref.read(userNotifierProvider).errorMessage;
        }
      }

      if (!success) {
        throw error ?? 'We could not delete your account. Please try again.';
      }
    } catch (e) {
      setState(() => _isLoading = false);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              e is String
                  ? e
                  : 'We could not delete your account. Please try again.',
            ),
            backgroundColor: context.colors.error,
          ),
        );
      }
      return;
    }

    // The account is gone. Deleting skips the normal sign out, so drop this
    // person's ads here, outside the try: nothing after this point may report
    // the deletion as failed.
    ref.read(adsProvider.notifier).forgetSession();
    // Leave this phone signed out too; otherwise the router keeps the person
    // on their home screen.
    await ref.read(authNotifierProvider.notifier).signOutLocally();

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Account deleted successfully'),
          backgroundColor: context.colors.success,
        ),
      );
      context.go(AppRoutes.loginRoute);
    }
  }
}
