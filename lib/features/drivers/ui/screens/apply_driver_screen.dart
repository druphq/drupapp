import 'package:drup/core/widgets/year_picker_sheet.dart';
import 'package:drup/core/widgets/custom_button.dart';
import 'package:drup/features/auth/provider/auth_notifier.dart';
import 'package:drup/features/drivers/provider/driver_notifier.dart';
import 'package:drup/resources/app_dimen.dart';
import 'package:drup/theme/app_style.dart';
import 'package:drup/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gap/gap.dart';
import 'package:go_router/go_router.dart';
import 'package:drup/utils/extension.dart';

/// Screen for submitting a driver application.
/// Collects personal info + vehicle details only.
/// Documents are uploaded separately via the Documents screen
/// after the application is submitted and a driver token is obtained.
class ApplyDriverScreen extends ConsumerStatefulWidget {
  const ApplyDriverScreen({super.key});

  @override
  ConsumerState<ApplyDriverScreen> createState() => _ApplyDriverScreenState();
}

class _ApplyDriverScreenState extends ConsumerState<ApplyDriverScreen> {
  final _formKey = GlobalKey<FormState>();

  // Personal info controllers
  final _firstNameCtrl = TextEditingController();
  final _lastNameCtrl = TextEditingController();
  final _dobCtrl = TextEditingController();

  // Vehicle controllers
  final _makeCtrl = TextEditingController();
  final _modelCtrl = TextEditingController();
  final _yearCtrl = TextEditingController();
  final _colorCtrl = TextEditingController();
  final _plateCtrl = TextEditingController();

  String? _selectedVehicleType;
  bool _isSubmitting = false;

  static const _vehicleTypes = [
    ('sedan', 'Sedan'),
    ('suv', 'SUV'),
    ('van', 'Van'),
    ('luxury', 'Luxury'),
    ('motorcycle', 'Motorcycle'),
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _prefillFromProfile();
    });
  }

  /// Prefill form fields from cached driver profile (if reapplying / editing).
  void _prefillFromProfile() {
    // First time applicants: start from the name already on their account.
    final me = ref.read(currentUserProvider);
    if (me != null) {
      _firstNameCtrl.text = me.firstName ?? '';
      _lastNameCtrl.text = me.lastName ?? '';
    }

    final appStatus = ref.read(driverNotifierProvider).applicationStatus;
    if (appStatus == null) return;

    final profile = appStatus['driverProfile'] as Map<String, dynamic>?;
    if (profile == null) return;

    final user = profile['user'] as Map<String, dynamic>? ?? profile;

    setState(() {
      _firstNameCtrl.text =
          (user['firstName'] as String?) ?? _firstNameCtrl.text;
      _lastNameCtrl.text = (user['lastName'] as String?) ?? _lastNameCtrl.text;
      _dobCtrl.text = _extractDateOnly(user['dateOfBirth'] as String?);

      // Vehicle data
      final vehicle = profile['vehicle'] as Map<String, dynamic>?;
      if (vehicle != null) {
        final vType = vehicle['type'] as String?;
        if (vType != null && _vehicleTypes.any((t) => t.$1 == vType)) {
          _selectedVehicleType = vType;
        }
        _makeCtrl.text = (vehicle['make'] as String?) ?? '';
        _modelCtrl.text = (vehicle['model'] as String?) ?? '';
        _yearCtrl.text = (vehicle['year']?.toString()) ?? '';
        _colorCtrl.text = (vehicle['color'] as String?) ?? '';
        _plateCtrl.text = (vehicle['licensePlate'] as String?) ?? '';
      }
    });
  }

  /// Extract "YYYY-MM-DD" from an ISO date string.
  String _extractDateOnly(String? iso) {
    if (iso == null || iso.isEmpty) return '';
    final dt = DateTime.tryParse(iso);
    if (dt == null) return iso;
    return '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';
  }

  @override
  void dispose() {
    _firstNameCtrl.dispose();
    _lastNameCtrl.dispose();
    _dobCtrl.dispose();
    _makeCtrl.dispose();
    _modelCtrl.dispose();
    _yearCtrl.dispose();
    _colorCtrl.dispose();
    _plateCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: DateTime(now.year - 25),
      firstDate: DateTime(1940),
      lastDate: DateTime(now.year - 18),
      builder: (context, child) {
        return Theme(
          data: Theme.of(
            context,
          ).copyWith(colorScheme: AppTheme.pickerScheme(context)),
          child: child!,
        );
      },
    );
    if (picked != null) {
      _dobCtrl.text =
          '${picked.year}-${picked.month.toString().padLeft(2, '0')}-${picked.day.toString().padLeft(2, '0')}';
    }
  }

  Future<void> _pickYear() async {
    final year = await showYearPickerSheet(
      context,
      selected: int.tryParse(_yearCtrl.text),
    );
    if (year != null) setState(() => _yearCtrl.text = '$year');
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() => _isSubmitting = true);

    final vehicle = {
      'type': _selectedVehicleType,
      'make': _makeCtrl.text.trim(),
      'model': _modelCtrl.text.trim(),
      'year': int.tryParse(_yearCtrl.text.trim()),
      'color': _colorCtrl.text.trim(),
      'licensePlate': _plateCtrl.text.trim(),
    };

    final notifier = ref.read(driverNotifierProvider.notifier);
    // Someone who already applied (for example after a rejection) corrects
    // their application; applying a second time is refused by the server.
    final hasApplication =
        ref.read(driverNotifierProvider).applicationStatus?['hasApplication'] ==
        true;
    final success = hasApplication
        ? await notifier.updateApplication(
            firstName: _firstNameCtrl.text.trim().isEmpty
                ? null
                : _firstNameCtrl.text.trim(),
            lastName: _lastNameCtrl.text.trim().isEmpty
                ? null
                : _lastNameCtrl.text.trim(),
            dateOfBirth: _dobCtrl.text.trim().isEmpty
                ? null
                : _dobCtrl.text.trim(),
            vehicle: vehicle,
          )
        : await notifier.applyAsDriver(
            firstName: _firstNameCtrl.text.trim().isEmpty
                ? null
                : _firstNameCtrl.text.trim(),
            lastName: _lastNameCtrl.text.trim().isEmpty
                ? null
                : _lastNameCtrl.text.trim(),
            dateOfBirth: _dobCtrl.text.trim().isEmpty
                ? null
                : _dobCtrl.text.trim(),
            vehicle: vehicle,
          );

    if (!mounted) return;
    setState(() => _isSubmitting = false);

    if (success) {
      // Pop back to verify screen which will refresh and show pending status.
      // The notifier already called switchRole('driver') to obtain the driver
      // token, so document endpoints are now accessible.
      if (mounted) context.pop(true);
      return;
    } else {
      final error = ref.read(driverNotifierProvider).errorMessage;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(error ?? 'Failed to submit application'),
          backgroundColor: context.colors.error,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.colors.background,
      appBar: AppBar(
        elevation: 0,
        backgroundColor: Colors.transparent,
        scrolledUnderElevation: 0,
        leading: IconButton(
          icon: Icon(Icons.arrow_back, color: context.colors.textPrimary),
          onPressed: () => context.pop(),
        ),
        title: Text('Apply as Driver', style: TextStyles.t1),
        centerTitle: true,
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            // ── Personal Info Card ──
            _card(
              title: 'Personal Information',
              children: [
                _fieldLabel('First Name'),
                TextFormField(
                  controller: _firstNameCtrl,
                  decoration: _inputDecoration('e.g. Favour'),
                  textCapitalization: TextCapitalization.words,
                  validator: (v) {
                    if (v != null &&
                        v.trim().isNotEmpty &&
                        v.trim().length < 2) {
                      return 'Min 2 characters';
                    }
                    return null;
                  },
                ),
                const Gap(14),
                _fieldLabel('Last Name'),
                TextFormField(
                  controller: _lastNameCtrl,
                  decoration: _inputDecoration('e.g. Ben'),
                  textCapitalization: TextCapitalization.words,
                  validator: (v) {
                    if (v != null &&
                        v.trim().isNotEmpty &&
                        v.trim().length < 2) {
                      return 'Min 2 characters';
                    }
                    return null;
                  },
                ),
                const Gap(14),
                _fieldLabel('Date of Birth'),
                Semantics(
                  button: true,
                  label: 'Date of birth',
                  child: TextFormField(
                    controller: _dobCtrl,
                    decoration: _inputDecoration('Choose date').copyWith(
                      suffixIcon: IconButton(
                        icon: Icon(
                          Icons.calendar_today_outlined,
                          size: 20,
                          color: context.colors.textSecondary,
                        ),
                        onPressed: _pickDate,
                      ),
                    ),
                    readOnly: true,
                    onTap: _pickDate,
                  ),
                ),
              ],
            ),

            // ── Vehicle Card ──
            const Gap(16),
            _card(
              title: 'Vehicle Details',
              children: [
                _fieldLabel('Vehicle Type'),
                DropdownButtonFormField<String>(
                  value: _selectedVehicleType,
                  decoration: _inputDecoration('Select type'),
                  items: _vehicleTypes
                      .map(
                        (t) => DropdownMenuItem(value: t.$1, child: Text(t.$2)),
                      )
                      .toList(),
                  onChanged: (v) => setState(() => _selectedVehicleType = v),
                  validator: (v) => v == null ? 'Required' : null,
                ),
                const Gap(14),
                _fieldLabel('Make'),
                TextFormField(
                  controller: _makeCtrl,
                  decoration: _inputDecoration('e.g. Toyota'),
                  textCapitalization: TextCapitalization.words,
                  validator: (v) => (v == null || v.trim().length < 2)
                      ? 'Min 2 characters'
                      : null,
                ),
                const Gap(14),
                _fieldLabel('Model'),
                TextFormField(
                  controller: _modelCtrl,
                  decoration: _inputDecoration('e.g. Corolla'),
                  textCapitalization: TextCapitalization.words,
                  validator: (v) => (v == null || v.trim().length < 2)
                      ? 'Min 2 characters'
                      : null,
                ),
                const Gap(14),
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _fieldLabel('Year'),
                          Semantics(
                            button: true,
                            label: 'Vehicle year',
                            child: TextFormField(
                              controller: _yearCtrl,
                              decoration: _inputDecoration('Choose year')
                                  .copyWith(
                                    suffixIcon: Icon(
                                      Icons.expand_more,
                                      color: context.colors.textSecondary,
                                    ),
                                  ),
                              readOnly: true,
                              onTap: _pickYear,
                              validator: (v) => int.tryParse(v ?? '') == null
                                  ? 'Choose a year'
                                  : null,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Gap(12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _fieldLabel('Color'),
                          TextFormField(
                            controller: _colorCtrl,
                            decoration: _inputDecoration('e.g. White'),
                            textCapitalization: TextCapitalization.words,
                            validator: (v) => (v == null || v.trim().length < 2)
                                ? 'Min 2 chars'
                                : null,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const Gap(14),
                _fieldLabel('License Plate'),
                TextFormField(
                  controller: _plateCtrl,
                  decoration: _inputDecoration('e.g. KJA-456-AB'),
                  textCapitalization: TextCapitalization.characters,
                  validator: (v) => (v == null || v.trim().length < 2)
                      ? 'Min 2 characters'
                      : null,
                ),
              ],
            ),

            const Gap(32),

            // ── Submit ──
            CustomButton(
              text: 'Submit Application',
              isLoading: _isSubmitting,
              onPressed: _isSubmitting ? null : _submit,
            ),

            const Gap(16),

            Center(
              child: Text(
                'Your application will be reviewed by our team.\nThis typically takes 1–3 business days.',
                textAlign: TextAlign.center,
                style: TextStyles.t2.copyWith(
                  fontSize: 13,
                  color: context.colors.textSecondary,
                  height: 1.5,
                ),
              ),
            ),

            const Gap(32),
          ],
        ),
      ),
    );
  }

  // ── Helpers ──

  Widget _card({required String title, required List<Widget> children}) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: context.colors.surface,
        borderRadius: BorderRadius.circular(Corners.c20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                title,
                style: TextStyles.t1.copyWith(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: context.colors.textPrimary,
                ),
              ),
            ],
          ),
          const Gap(4),
          Divider(color: context.colors.divider),
          const Gap(8),
          ...children,
        ],
      ),
    );
  }

  Widget _fieldLabel(String label) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Text(
        label,
        style: TextStyles.t2.copyWith(
          fontSize: 13,
          color: context.colors.textSecondary,
          fontWeight: FontWeight.w500,
        ),
      ),
    );
  }

  InputDecoration _inputDecoration(String hint) {
    return InputDecoration(
      hintText: hint,
      hintStyle: TextStyles.t2.copyWith(
        color: context.colors.textHint,
        fontSize: 14,
      ),
      filled: true,
      fillColor: context.colors.surfaceMuted,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(Corners.c20),
        borderSide: BorderSide.none,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(Corners.c20),
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(Corners.c20),
        borderSide: BorderSide(color: context.colors.accent, width: 1.5),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(Corners.c20),
        borderSide: BorderSide(color: context.colors.error, width: 1),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(Corners.c20),
        borderSide: BorderSide(color: context.colors.error, width: 1.5),
      ),
    );
  }
}
