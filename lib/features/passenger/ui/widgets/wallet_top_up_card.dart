import 'package:drup/di/notifiers.dart';
import 'package:drup/resources/app_dimen.dart';
import 'package:drup/router/app_routes.dart';
import 'package:drup/theme/app_style.dart';
import 'package:drup/utils/extension.dart';
import 'package:drup/utils/util_functions.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gap/gap.dart';
import 'package:go_router/go_router.dart';

/// The server accepts top ups from ₦100 to ₦5,000,000.
const minTopUp = 100;
const maxTopUp = 5000000;

/// Checks a typed top up amount. Returns a plain error, or null when fine.
String? topUpAmountError(String text) {
  final amount = int.tryParse(text.replaceAll(RegExp(r'[^0-9]'), ''));
  if (amount == null || amount == 0) return 'Enter an amount.';
  if (amount < minTopUp) return 'The smallest top up is ₦100.';
  if (amount > maxTopUp) return 'The largest top up is ₦5,000,000.';
  return null;
}

/// Wallet balance with a Top up button. Top up asks for an amount, opens
/// Paystack in the app, then shows whether the money arrived.
class WalletTopUpCard extends ConsumerStatefulWidget {
  const WalletTopUpCard({super.key, this.onToppedUp});

  /// Called after a top up finishes, so the screen can refresh its history.
  final VoidCallback? onToppedUp;

  @override
  ConsumerState<WalletTopUpCard> createState() => _WalletTopUpCardState();
}

class _WalletTopUpCardState extends ConsumerState<WalletTopUpCard> {
  bool _starting = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(rideNotifierProvider.notifier).fetchWalletBalance();
    });
  }

  Future<void> _topUp() async {
    final amount = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      backgroundColor: context.colors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(Corners.c20)),
      ),
      builder: (_) => const _TopUpAmountSheet(),
    );
    if (amount == null || !mounted) return;

    final notifier = ref.read(rideNotifierProvider.notifier);
    final before = ref.read(rideNotifierProvider).walletBalance?.balance ?? 0;
    setState(() => _starting = true);
    final started = await notifier.topUpWallet(amount.toDouble());
    if (!mounted) return;
    setState(() => _starting = false);

    if (started == null) {
      _say(
        ref.read(rideNotifierProvider).errorMessage ??
            "We couldn't start the top up. Please try again.",
      );
      return;
    }

    // Paying closes the page itself; the person can also close it with X
    // after paying. Either way, check the balance once the page is gone.
    final router = GoRouter.of(context);
    await router.push(
      AppRoutes.paymentWebViewRoute,
      extra: {
        'authorizationUrl': started.authorizationUrl,
        'onPaymentComplete': () => router.pop(),
      },
    );
    await notifier.fetchWalletBalance();
    widget.onToppedUp?.call();
    if (!mounted) return;
    final after =
        ref.read(rideNotifierProvider).walletBalance?.balance ?? before;
    if (after > before) {
      _say('₦${formatThousand(after - before)} added to your wallet.');
    }
  }

  void _say(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final balance = ref.watch(
      rideNotifierProvider.select((s) => s.walletBalance?.balance),
    );
    final owed =
        ref.watch(rideNotifierProvider.select((s) => s.walletBalance?.owed)) ??
        0;

    return Container(
      margin: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: context.colors.surface,
        borderRadius: BorderRadius.circular(Corners.c20),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Wallet balance',
                  style: TextStyles.t2.copyWith(
                    fontSize: 14,
                    color: context.colors.textSecondary,
                  ),
                ),
                const Gap(4),
                Text(
                  balance == null ? '—' : '₦${formatThousand(balance)}',
                  style: TextStyles.t1.copyWith(
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                // What a returned delivery left owing (spec 0007, AC-20).
                if (owed > 0) ...[
                  const Gap(6),
                  Text(
                    'You owe ₦${formatThousand(owed)}. Your next top up pays it first.',
                    style: TextStyles.t2.copyWith(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: context.colors.error,
                    ),
                  ),
                ],
              ],
            ),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              minimumSize: const Size(112, 48),
              backgroundColor: context.colors.accent,
              foregroundColor: context.colors.onAccent,
            ),
            onPressed: _starting ? null : _topUp,
            child: _starting
                ? SizedBox.square(
                    dimension: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: context.colors.onAccent,
                    ),
                  )
                : const Text('Top up'),
          ),
        ],
      ),
    );
  }
}

class _TopUpAmountSheet extends StatefulWidget {
  const _TopUpAmountSheet();

  @override
  State<_TopUpAmountSheet> createState() => _TopUpAmountSheetState();
}

class _TopUpAmountSheetState extends State<_TopUpAmountSheet> {
  final _controller = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _continue() {
    final error = topUpAmountError(_controller.text);
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    Navigator.of(
      context,
    ).pop(int.parse(_controller.text.replaceAll(RegExp(r'[^0-9]'), '')));
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        20,
        20,
        20 + MediaQuery.of(context).viewInsets.bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Top up your wallet',
            style: TextStyles.t1.copyWith(
              fontSize: 18,
              fontWeight: FontWeight.w700,
            ),
          ),
          const Gap(16),
          TextField(
            controller: _controller,
            autofocus: true,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            onChanged: (_) {
              if (_error != null) setState(() => _error = null);
            },
            onSubmitted: (_) => _continue(),
            decoration: InputDecoration(
              prefixText: '₦ ',
              hintText: 'Amount',
              errorText: _error,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(Corners.c10),
              ),
            ),
          ),
          const Gap(12),
          Wrap(
            spacing: 8,
            children: [
              for (final preset in const [1000, 2000, 5000, 10000])
                ActionChip(
                  label: Text('₦${formatThousand(preset)}'),
                  onPressed: () {
                    _controller.text = '$preset';
                    setState(() => _error = null);
                  },
                ),
            ],
          ),
          const Gap(20),
          FilledButton(
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(52),
              backgroundColor: context.colors.accent,
              foregroundColor: context.colors.onAccent,
            ),
            onPressed: _continue,
            child: const Text('Continue to payment'),
          ),
        ],
      ),
    );
  }
}
