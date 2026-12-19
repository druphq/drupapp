import 'package:drup/features/drivers/provider/driver_notifier.dart';
import 'package:drup/network/api_exceptions.dart';
import 'package:drup/resources/app_dimen.dart';
import 'package:drup/theme/app_style.dart';
import 'package:drup/utils/extension.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gap/gap.dart';

/// What the form hands to [BankAccountForm.bottomBuilder] so each place can
/// draw its own buttons.
class BankFormActions {
  const BankFormActions({
    required this.canSave,
    required this.saving,
    required this.hasExisting,
    required this.save,
  });

  /// True once the account name has been checked.
  final bool canSave;
  final bool saving;

  /// A bank account was already saved before this form opened.
  final bool hasExisting;
  final VoidCallback save;
}

/// The bank account form: bank search, 10 digit account number, the account
/// name check and save. Used by the Bank details page and by the Payout step
/// of the driver application (spec 0003).
class BankAccountForm extends ConsumerStatefulWidget {
  const BankAccountForm({
    super.key,
    required this.bottomBuilder,
    required this.onSaved,
    this.header,
  });

  /// Shown at the top of the scrolling area.
  final Widget? header;

  /// The fixed area under the form, usually the primary button.
  final Widget Function(BuildContext context, BankFormActions actions)
  bottomBuilder;

  /// Called after the account is saved.
  final VoidCallback onSaved;

  @override
  ConsumerState<BankAccountForm> createState() => _BankAccountFormState();
}

class _BankAccountFormState extends ConsumerState<BankAccountForm> {
  final _formKey = GlobalKey<FormState>();

  final _accountNumberController = TextEditingController();
  final _accountNameController = TextEditingController();

  Map<String, dynamic>? _selectedBank;
  List<dynamic> _banks = [];

  bool _isLoading = true;
  bool _isVerifying = false;
  bool _isSaving = false;
  bool _isVerified = false;

  Map<String, dynamic>? _existingAccount;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadData());
  }

  Future<void> _loadData() async {
    final notifier = ref.read(driverNotifierProvider.notifier);
    // Load banks first so we can match the saved bank code.
    await notifier.fetchBankList();
    await notifier.fetchBankAccount();
    if (!mounted) return;
    final state = ref.read(driverNotifierProvider);
    final bankAccount = state.bankAccount;
    setState(() {
      _banks = state.bankList;
      _existingAccount = bankAccount;
      _isLoading = false;
      if (bankAccount != null) {
        _accountNumberController.text =
            (bankAccount['accountNumber'] ??
                    bankAccount['account_number'] ??
                    '')
                .toString();
        _accountNameController.text =
            (bankAccount['accountName'] ?? bankAccount['account_name'] ?? '')
                .toString();
        _isVerified = true;

        final bankCode =
            (bankAccount['bankCode'] ?? bankAccount['bank_code'] ?? '')
                .toString();
        if (bankCode.isNotEmpty && _banks.isNotEmpty) {
          _selectedBank = _banks.firstWhere(
            (b) => (b['code'] ?? b['bankCode'] ?? '').toString() == bankCode,
            orElse: () => null,
          );
        }
      }
    });
  }

  @override
  void dispose() {
    _accountNumberController.dispose();
    _accountNameController.dispose();
    super.dispose();
  }

  void _showError(String text) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(text), backgroundColor: context.colors.error),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return Center(
        child: CircularProgressIndicator(color: context.colors.accent),
      );
    }
    return Column(
      children: [
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Form(
              key: _formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (widget.header != null) ...[widget.header!, const Gap(20)],
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: context.colors.surface,
                      borderRadius: BorderRadius.circular(Corners.c20),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _label('Bank'),
                        const Gap(6),
                        _buildBankDropdown(),
                        const Gap(16),
                        _label('Account number'),
                        const Gap(6),
                        TextFormField(
                          controller: _accountNumberController,
                          keyboardType: TextInputType.number,
                          // Digits only: pasted spaces and dashes are dropped.
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly,
                            LengthLimitingTextInputFormatter(10),
                          ],
                          onChanged: (_) {
                            if (_isVerified) {
                              setState(() {
                                _isVerified = false;
                                _accountNameController.clear();
                              });
                            }
                          },
                          decoration: _inputDecoration(
                            '10 digit account number',
                          ),
                          validator: (v) {
                            if (v == null || v.trim().isEmpty) {
                              return 'Enter your account number';
                            }
                            if (v.trim().length < 10) {
                              return 'Account numbers have 10 digits';
                            }
                            return null;
                          },
                        ),
                        const Gap(12),
                        if (!_isVerified)
                          SizedBox(
                            width: double.infinity,
                            height: 48,
                            child: OutlinedButton(
                              onPressed: _isVerifying ? null : _verifyAccount,
                              style: OutlinedButton.styleFrom(
                                side: BorderSide(color: context.colors.accent),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(
                                    Corners.c10,
                                  ),
                                ),
                              ),
                              child: _isVerifying
                                  ? const SizedBox.square(
                                      dimension: 20,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : Text(
                                      'Check account',
                                      style: TextStyles.t2.copyWith(
                                        fontSize: 16,
                                        fontWeight: FontWeight.w600,
                                        color: context.colors.accent,
                                      ),
                                    ),
                            ),
                          ),
                        const Gap(16),
                        _label('Account name'),
                        const Gap(6),
                        TextFormField(
                          controller: _accountNameController,
                          readOnly: true,
                          decoration: _inputDecoration('Shown after the check')
                              .copyWith(
                                filled: true,
                                fillColor: context.colors.surfaceMuted,
                                suffixIcon: _isVerified
                                    ? Icon(
                                        Icons.check_circle,
                                        color: context.colors.success,
                                        size: 20,
                                      )
                                    : null,
                              ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
            child: widget.bottomBuilder(
              context,
              BankFormActions(
                canSave: _isVerified && !_isSaving,
                saving: _isSaving,
                hasExisting: _existingAccount != null,
                save: _saveAccount,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildBankDropdown() {
    final bankName = _selectedBank != null
        ? (_selectedBank!['name'] ?? _selectedBank!['bankName'] ?? '')
              .toString()
        : '';
    final hasValue = bankName.isNotEmpty;

    return FormField<Map<String, dynamic>>(
      validator: (_) => _selectedBank == null ? 'Choose your bank' : null,
      builder: (fieldState) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            InkWell(
              onTap: _openBankSearch,
              borderRadius: BorderRadius.circular(Corners.c10),
              child: Container(
                width: double.infinity,
                constraints: const BoxConstraints(minHeight: 48),
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 14,
                ),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(Corners.c10),
                  border: Border.all(
                    color: fieldState.hasError
                        ? context.colors.error
                        : context.colors.divider,
                  ),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        hasValue ? bankName : 'Choose your bank',
                        style: TextStyles.t2.copyWith(
                          fontSize: 16,
                          color: hasValue
                              ? context.colors.textPrimary
                              : context.colors.textHint,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    Icon(Icons.arrow_drop_down, color: context.colors.textHint),
                  ],
                ),
              ),
            ),
            if (fieldState.hasError)
              Padding(
                padding: const EdgeInsets.only(left: 14, top: 6),
                child: Text(
                  fieldState.errorText!,
                  style: TextStyle(
                    fontSize: 14,
                    color: context.colors.errorText,
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  void _openBankSearch() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => _BankSearchSheet(
        banks: _banks,
        selectedBank: _selectedBank,
        onSelected: (bank) {
          setState(() {
            _selectedBank = bank;
            if (_isVerified) {
              _isVerified = false;
              _accountNameController.clear();
            }
          });
        },
      ),
    );
  }

  Future<void> _verifyAccount() async {
    if (_selectedBank == null) {
      _showError('Choose your bank first.');
      return;
    }
    if (_accountNumberController.text.trim().length < 10) {
      _showError('Enter your 10 digit account number.');
      return;
    }

    setState(() => _isVerifying = true);
    final bankCode =
        (_selectedBank!['code'] ?? _selectedBank!['bankCode'] ?? '').toString();
    final result = await ref
        .read(driverNotifierProvider.notifier)
        .verifyBankAccount(
          bankCode: bankCode,
          accountNumber: _accountNumberController.text.trim(),
        );

    if (!mounted) return;
    setState(() => _isVerifying = false);
    if (result != null) {
      final name = (result['accountName'] ?? result['account_name'] ?? '')
          .toString();
      setState(() {
        _accountNameController.text = name;
        _isVerified = true;
      });
    } else {
      _showError(
        "We couldn't find that account. Check the bank and number, then try again.",
      );
    }
  }

  Future<void> _saveAccount() async {
    if (!_formKey.currentState!.validate()) return;
    if (!_isVerified) return;

    setState(() => _isSaving = true);
    final bankName =
        (_selectedBank?['name'] ?? _selectedBank?['bankName'] ?? '').toString();
    final bankCode =
        (_selectedBank?['code'] ?? _selectedBank?['bankCode'] ?? '').toString();

    final success = await ref
        .read(driverNotifierProvider.notifier)
        .updateBankAccount(
          bankName: bankName,
          bankCode: bankCode,
          accountNumber: _accountNumberController.text.trim(),
          accountName: _accountNameController.text.trim(),
        );

    if (!mounted) return;
    setState(() => _isSaving = false);
    if (success) {
      widget.onSaved();
    } else {
      _showError(
        plainServerMessage(
          ref.read(driverNotifierProvider).errorMessage,
          "We couldn't save your bank account. Check your connection and try again.",
        ),
      );
    }
  }

  Widget _label(String text) {
    return Text(
      text,
      style: TextStyles.t2.copyWith(
        fontSize: 14,
        fontWeight: FontWeight.w600,
        color: context.colors.textSecondary,
      ),
    );
  }

  InputDecoration _inputDecoration(String hint) {
    return InputDecoration(
      hintText: hint,
      hintStyle: TextStyles.t2.copyWith(
        fontSize: 16,
        color: context.colors.textHint,
      ),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(Corners.c10),
        borderSide: BorderSide(color: context.colors.divider),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(Corners.c10),
        borderSide: BorderSide(color: context.colors.divider),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(Corners.c10),
        borderSide: BorderSide(color: context.colors.accent),
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
    );
  }
}

// =============================================================================
// Searchable bank list bottom sheet
// =============================================================================

class _BankSearchSheet extends StatefulWidget {
  final List<dynamic> banks;
  final Map<String, dynamic>? selectedBank;
  final ValueChanged<Map<String, dynamic>> onSelected;

  const _BankSearchSheet({
    required this.banks,
    required this.selectedBank,
    required this.onSelected,
  });

  @override
  State<_BankSearchSheet> createState() => _BankSearchSheetState();
}

class _BankSearchSheetState extends State<_BankSearchSheet> {
  final _searchController = TextEditingController();
  List<Map<String, dynamic>> _filtered = [];

  @override
  void initState() {
    super.initState();
    _filtered = _castBanks(widget.banks);
    _searchController.addListener(_onSearch);
  }

  List<Map<String, dynamic>> _castBanks(List<dynamic> raw) {
    return raw.whereType<Map<String, dynamic>>().toList()..sort((a, b) {
      final nameA = (a['name'] ?? a['bankName'] ?? '').toString().toLowerCase();
      final nameB = (b['name'] ?? b['bankName'] ?? '').toString().toLowerCase();
      return nameA.compareTo(nameB);
    });
  }

  void _onSearch() {
    final query = _searchController.text.trim().toLowerCase();
    final all = _castBanks(widget.banks);
    if (query.isEmpty) {
      setState(() => _filtered = all);
    } else {
      setState(() {
        _filtered = all
            .where(
              (b) => (b['name'] ?? b['bankName'] ?? '')
                  .toString()
                  .toLowerCase()
                  .contains(query),
            )
            .toList();
      });
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return Container(
      height: MediaQuery.of(context).size.height * 0.65 + bottomInset,
      decoration: BoxDecoration(
        color: context.colors.surface,
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      child: Column(
        children: [
          // Handle
          const Gap(10),
          Container(
            width: 40,
            height: 4,
            decoration: BoxDecoration(
              color: context.colors.divider,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const Gap(14),

          // Header
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text(
              'Select Bank',
              style: TextStyles.t1.copyWith(
                fontSize: 18,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const Gap(12),

          // Search field
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: TextField(
              controller: _searchController,
              autofocus: true,
              style: TextStyles.t2.copyWith(fontSize: 14),
              decoration: InputDecoration(
                hintText: 'Search bank...',
                hintStyle: TextStyles.t2.copyWith(
                  fontSize: 14,
                  color: context.colors.textHint,
                ),
                prefixIcon: const Icon(Icons.search, size: 20),
                suffixIcon: _searchController.text.isNotEmpty
                    ? GestureDetector(
                        onTap: () {
                          _searchController.clear();
                        },
                        child: const Icon(Icons.close, size: 18),
                      )
                    : null,
                filled: true,
                fillColor: context.colors.surfaceMuted,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(Corners.c10),
                  borderSide: BorderSide.none,
                ),
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 12,
                ),
              ),
            ),
          ),
          const Gap(8),

          // Bank list
          Expanded(
            child: _filtered.isEmpty
                ? Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.search_off,
                          size: 48,
                          color: context.colors.textHint,
                        ),
                        const Gap(8),
                        Text(
                          'No banks match your search',
                          style: TextStyles.t2.copyWith(
                            fontSize: 14,
                            color: context.colors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    itemCount: _filtered.length,
                    separatorBuilder: (_, __) => Divider(
                      height: 1,
                      indent: 16,
                      endIndent: 16,
                      color: context.colors.divider,
                    ),
                    itemBuilder: (context, index) {
                      final bank = _filtered[index];
                      final name = (bank['name'] ?? bank['bankName'] ?? '')
                          .toString();
                      final isSelected =
                          widget.selectedBank != null &&
                          (bank['code'] ?? bank['bankCode'] ?? '').toString() ==
                              (widget.selectedBank!['code'] ??
                                      widget.selectedBank!['bankCode'] ??
                                      '')
                                  .toString();

                      return ListTile(
                        dense: true,
                        title: Text(
                          name,
                          style: TextStyles.t2.copyWith(
                            fontSize: 14,
                            fontWeight: isSelected
                                ? FontWeight.w600
                                : FontWeight.w400,
                            color: isSelected
                                ? context.colors.accent
                                : context.colors.textPrimary,
                          ),
                        ),
                        trailing: isSelected
                            ? Icon(
                                Icons.check_circle,
                                color: context.colors.accent,
                                size: 20,
                              )
                            : null,
                        onTap: () {
                          widget.onSelected(bank);
                          Navigator.pop(context);
                        },
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
