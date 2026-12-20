import 'dart:async';

import 'package:drup/core/widgets/custom_button.dart';
import 'package:drup/core/widgets/permission_explainer_sheet.dart';
import 'package:drup/core/widgets/year_picker_sheet.dart';
import 'package:drup/di/providers.dart';
import 'package:drup/features/auth/provider/auth_notifier.dart';
import 'package:drup/features/drivers/model/driver.dart';
import 'package:drup/features/drivers/provider/driver_notifier.dart';
import 'package:drup/features/drivers/ui/widgets/bank_account_form.dart';
import 'package:drup/features/drivers/ui/widgets/documents_checklist.dart';
import 'package:drup/features/passenger/repository/user_repository.dart';
import 'package:drup/network/api_exceptions.dart';
import 'package:drup/resources/app_dimen.dart';
import 'package:drup/router/app_routes.dart';
import 'package:drup/theme/app_style.dart';
import 'package:drup/theme/app_theme.dart';
import 'package:drup/utils/extension.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gap/gap.dart';
import 'package:go_router/go_router.dart';
import '../../../../core/animation/reduce_motion.dart';

/// The four steps of the driver application, in order (spec 0003).
enum ApplyStep {
  about,
  vehicle,
  documents,
  payout;

  /// Reads the `step` query argument of [AppRoutes.applyDriverRoute].
  static ApplyStep? fromName(String? name) =>
      ApplyStep.values.where((s) => s.name == name).firstOrNull;
}

/// The driver application: About you, Vehicle, Documents, Payout (spec 0003).
///
/// About you and Vehicle are sent together in one request on the Vehicle step,
/// because the server takes them in one call. Until then the answers live in
/// a local draft, so leaving the app, a crash or a failed send loses nothing.
/// Documents and Payout only open once an application exists (they need the
/// driver token the send gives).
class ApplyDriverScreen extends ConsumerStatefulWidget {
  const ApplyDriverScreen({super.key, this.initialStep});

  /// Where to open. Null follows the resume rule: Vehicle when the draft has
  /// About you complete, else About you.
  final ApplyStep? initialStep;

  @override
  ConsumerState<ApplyDriverScreen> createState() => _ApplyDriverScreenState();
}

class _ApplyDriverScreenState extends ConsumerState<ApplyDriverScreen>
    with WidgetsBindingObserver {
  static const _vehicleTypes = [
    ('sedan', 'Sedan'),
    ('suv', 'SUV'),
    ('van', 'Van'),
    ('luxury', 'Luxury'),
    ('motorcycle', 'Motorcycle'),
  ];

  static const _aboutKeys = ['firstName', 'lastName', 'dob'];
  static const _vehicleKeys = [
    'type',
    'make',
    'model',
    'year',
    'color',
    'plate',
  ];

  late final Map<String, TextEditingController> _ctrl = {
    for (final k in ['firstName', 'lastName', 'dob', 'make', 'model', 'year'])
      k: TextEditingController(),
    'color': TextEditingController(),
    'plate': TextEditingController(),
  };
  late final Map<String, FocusNode> _focus = {
    for (final k in [
      'firstName',
      'lastName',
      'make',
      'model',
      'color',
      'plate',
    ])
      k: FocusNode(),
  };
  String? _vehicleType;

  ApplyStep _step = ApplyStep.about;
  bool _forward = true;
  bool _ready = false;

  final Map<String, String> _errors = {};
  final Set<String> _edited = {};

  bool _sending = false;
  String? _sendError;

  bool _docsLoading = false;
  bool _docsLoaded = false;

  Timer? _draftTimer;
  bool _draftPending = false;

  /// The application was sent from this screen.
  bool _sent = false;

  /// Kept so the draft can still be saved while the screen is closing, when
  /// `ref` can no longer be used.
  late final UserRepository _userRepo;

  @override
  void initState() {
    super.initState();
    _userRepo = ref.read(userRepositoryProvider);
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => _init());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _flushDraft();
    for (final c in _ctrl.values) {
      c.dispose();
    }
    for (final f in _focus.values) {
      f.dispose();
    }
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.detached) {
      _flushDraft();
    }
  }

  Map<String, dynamic>? get _appStatus =>
      ref.read(driverNotifierProvider).applicationStatus;

  bool get _hasApplication => _appStatus?['hasApplication'] == true;

  // ── Setup: prefill, draft, start step ──

  Future<void> _init() async {
    // Prefill order: the signed in user's name, then the application on the
    // server (reapply), then the local draft, which wins over both.
    final me = ref.read(currentUserProvider);
    if (me != null) {
      _ctrl['firstName']!.text = me.firstName ?? '';
      _ctrl['lastName']!.text = me.lastName ?? '';
    }
    _prefillFromProfile();

    final draft = await _userRepo.getApplicationDraft();
    if (!mounted) return;
    if (draft != null) _applyDraft(draft);

    // Listeners go on after prefill, so prefilling never counts as an edit.
    // Controllers also notify on cursor moves; only a text change is an edit.
    for (final e in _ctrl.entries) {
      var last = e.value.text;
      e.value.addListener(() {
        if (e.value.text == last) return;
        last = e.value.text;
        _onEdited(e.key);
      });
    }
    for (final e in _focus.entries) {
      e.value.addListener(() {
        if (!e.value.hasFocus) _validateOnLeave(e.key);
      });
    }

    var start = widget.initialStep;
    // Documents and Payout need an application (and its driver token).
    if ((start == ApplyStep.documents || start == ApplyStep.payout) &&
        !_hasApplication) {
      start = null;
    }
    start ??= (!_hasApplication && draft?['aboutComplete'] == true)
        ? ApplyStep.vehicle
        : ApplyStep.about;

    setState(() {
      _step = start!;
      _ready = true;
    });
    if (start == ApplyStep.documents) _loadDocuments();
  }

  void _prefillFromProfile() {
    final profile = _appStatus?['driverProfile'] as Map<String, dynamic>?;
    if (profile == null) return;
    final user = profile['user'] as Map<String, dynamic>? ?? profile;

    _ctrl['firstName']!.text =
        (user['firstName'] as String?) ?? _ctrl['firstName']!.text;
    _ctrl['lastName']!.text =
        (user['lastName'] as String?) ?? _ctrl['lastName']!.text;
    _ctrl['dob']!.text = _dateOnly(user['dateOfBirth'] as String?);

    final vehicle = profile['vehicle'] as Map<String, dynamic>?;
    if (vehicle == null) return;
    final type = vehicle['type'] as String?;
    if (_vehicleTypes.any((t) => t.$1 == type)) _vehicleType = type;
    _ctrl['make']!.text = (vehicle['make'] as String?) ?? '';
    _ctrl['model']!.text = (vehicle['model'] as String?) ?? '';
    _ctrl['year']!.text = vehicle['year']?.toString() ?? '';
    _ctrl['color']!.text = (vehicle['color'] as String?) ?? '';
    _ctrl['plate']!.text = (vehicle['licensePlate'] as String?) ?? '';
  }

  void _applyDraft(Map<String, dynamic> d) {
    for (final k in _ctrl.keys) {
      final v = d[k];
      if (v is String) _ctrl[k]!.text = v;
    }
    final type = d['type'];
    if (type is String && _vehicleTypes.any((t) => t.$1 == type)) {
      _vehicleType = type;
    }
  }

  /// "YYYY-MM-DD" from an ISO date.
  String _dateOnly(String? iso) {
    if (iso == null || iso.isEmpty) return '';
    final dt = DateTime.tryParse(iso);
    if (dt == null) return iso;
    return '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';
  }

  // ── Draft (AC-5): saved on change, 300 ms debounce ──

  void _scheduleDraft() {
    // Once sent, the server holds the answers; a draft written now would win
    // over them on a later reapply.
    if (_sent) return;
    _draftPending = true;
    _draftTimer?.cancel();
    _draftTimer = Timer(const Duration(milliseconds: 300), _flushDraft);
  }

  void _flushDraft() {
    _draftTimer?.cancel();
    if (!_draftPending) return;
    _draftPending = false;
    _userRepo.storeApplicationDraft({
      for (final e in _ctrl.entries) e.key: e.value.text,
      'type': _vehicleType,
      'aboutComplete': _aboutKeys.every((k) => _validate(k) == null),
    });
  }

  // ── Validation: on Next and on leaving a field, never while typing ──

  String? _validate(String key) {
    String text(String k) => _ctrl[k]!.text.trim();
    switch (key) {
      case 'firstName':
        return text(key).isEmpty ? 'Enter your first name' : null;
      case 'lastName':
        return text(key).isEmpty ? 'Enter your last name' : null;
      case 'dob':
        return text(key).isEmpty ? 'Choose your date of birth' : null;
      case 'type':
        return _vehicleType == null ? 'Choose your vehicle type' : null;
      case 'make':
        return text(key).length < 2 ? 'Enter the make of your vehicle' : null;
      case 'model':
        return text(key).length < 2 ? 'Enter the model of your vehicle' : null;
      case 'year':
        return int.tryParse(text(key)) == null ? 'Choose the year' : null;
      case 'color':
        return text(key).length < 2 ? 'Enter the colour' : null;
      case 'plate':
        return _normalisedPlate.length < 2 ? 'Enter the plate number' : null;
    }
    return null;
  }

  /// Capitals, with spaces and dashes removed (forgiving input).
  String get _normalisedPlate => _ctrl['plate']!.text
      .trim()
      .toUpperCase()
      .replaceAll(RegExp(r'[\s-]'), '');

  void _onEdited(String key) {
    _edited.add(key);
    _scheduleDraft();
    if (_errors.containsKey(key)) setState(() => _errors.remove(key));
  }

  void _validateOnLeave(String key) {
    if (!_edited.contains(key)) return;
    final error = _validate(key);
    setState(() {
      if (error == null) {
        _errors.remove(key);
      } else {
        _errors[key] = error;
      }
    });
  }

  /// Shows every error in [keys]; true when all are fine.
  bool _check(List<String> keys) {
    final found = {
      for (final k in keys)
        if (_validate(k) case final e?) k: e,
    };
    setState(() {
      _errors.removeWhere((k, _) => keys.contains(k));
      _errors.addAll(found);
    });
    return found.isEmpty;
  }

  // ── Navigation between steps ──

  void _goTo(ApplyStep step) {
    FocusScope.of(context).unfocus();
    setState(() {
      _forward = step.index > _step.index;
      _step = step;
      _sendError = null;
    });
    if (step == ApplyStep.documents) _loadDocuments();
  }

  void _back() {
    switch (_step) {
      case ApplyStep.about:
        _leave();
      case ApplyStep.vehicle:
        _goTo(ApplyStep.about);
      case ApplyStep.documents:
        _goTo(ApplyStep.vehicle);
      case ApplyStep.payout:
        _goTo(ApplyStep.documents);
    }
  }

  /// Back to the progress page (Verify driver), which refreshes itself.
  void _leave() {
    _flushDraft();
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(AppRoutes.verifyDriverRoute);
    }
  }

  // ── Actions ──

  void _next() {
    if (!_check(_aboutKeys)) return;
    _flushDraft();
    _goTo(ApplyStep.vehicle);
  }

  Future<void> _send() async {
    if (_sending) return;
    if (!_check(_aboutKeys)) {
      _goTo(ApplyStep.about);
      return;
    }
    if (!_check(_vehicleKeys)) return;
    _flushDraft();

    setState(() {
      _sending = true;
      _sendError = null;
    });

    String? orNull(String k) {
      final v = _ctrl[k]!.text.trim();
      return v.isEmpty ? null : v;
    }

    final vehicle = {
      'type': _vehicleType,
      'make': _ctrl['make']!.text.trim(),
      'model': _ctrl['model']!.text.trim(),
      'year': int.tryParse(_ctrl['year']!.text.trim()),
      'color': _ctrl['color']!.text.trim(),
      'licensePlate': _normalisedPlate,
    };

    final notifier = ref.read(driverNotifierProvider.notifier);
    // Someone who already applied (for example after a rejection) corrects
    // their application; applying a second time is refused by the server.
    final ok = _hasApplication
        ? await notifier.updateApplication(
            firstName: orNull('firstName'),
            lastName: orNull('lastName'),
            dateOfBirth: orNull('dob'),
            vehicle: vehicle,
          )
        : await notifier.applyAsDriver(
            firstName: orNull('firstName'),
            lastName: orNull('lastName'),
            dateOfBirth: orNull('dob'),
            vehicle: vehicle,
          );
    if (!mounted) return;

    if (!ok) {
      setState(() {
        _sending = false;
        _sendError = plainServerMessage(
          ref.read(driverNotifierProvider).errorMessage,
          "We couldn't send your application. Check your connection and try again.",
        );
      });
      return;
    }

    // Sent: the draft has done its job.
    _sent = true;
    _draftTimer?.cancel();
    _draftPending = false;
    await _userRepo.clearApplicationDraft();
    if (!mounted) return;
    setState(() => _sending = false);

    await maybeAskForNotifications(
      context,
      _userRepo,
      title: "Hear when you're approved",
      line:
          "We'll tell you when your application is checked, and when new ride requests come in.",
      onAllowed: notifier.registerDeviceToken,
    );
    if (mounted) _goTo(ApplyStep.documents);
  }

  Future<void> _loadDocuments() async {
    setState(() => _docsLoading = true);
    final ok = await ref.read(driverNotifierProvider.notifier).fetchDocuments();
    if (mounted) {
      setState(() {
        _docsLoading = false;
        _docsLoaded = ok;
      });
    }
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final latest = DateTime(now.year - 18, now.month, now.day);
    final current = DateTime.tryParse(_ctrl['dob']!.text);
    final picked = await showDatePicker(
      context: context,
      initialDate: current != null && current.isBefore(latest)
          ? current
          : DateTime(now.year - 25),
      firstDate: DateTime(1940),
      lastDate: latest,
      builder: (context, child) => Theme(
        data: Theme.of(
          context,
        ).copyWith(colorScheme: AppTheme.pickerScheme(context)),
        child: child!,
      ),
    );
    if (picked != null) {
      _ctrl['dob']!.text = _dateOnly(picked.toIso8601String());
    }
  }

  Future<void> _pickYear() async {
    final year = await showYearPickerSheet(
      context,
      selected: int.tryParse(_ctrl['year']!.text),
    );
    if (year != null) _ctrl['year']!.text = '$year';
  }

  // ── Build ──

  @override
  Widget build(BuildContext context) {
    final reduceMotion = prefersLessMotion(context);
    final duration = reduceMotion
        ? Duration.zero
        : const Duration(milliseconds: 220);
    final n = _step.index + 1;

    return PopScope(
      canPop: _step == ApplyStep.about,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: Scaffold(
        backgroundColor: context.colors.background,
        appBar: AppBar(
          elevation: 0,
          backgroundColor: Colors.transparent,
          scrolledUnderElevation: 0,
          leading: IconButton(
            icon: Icon(
              _step == ApplyStep.about ? Icons.close : Icons.arrow_back,
            ),
            tooltip: _step == ApplyStep.about ? 'Close' : 'Back',
            color: context.colors.textPrimary,
            onPressed: _back,
          ),
          title: Text(
            _step == ApplyStep.payout
                ? 'Step 4 of 4 · Optional'
                : 'Step $n of 4',
            style: TextStyles.t2.copyWith(
              fontSize: 16,
              fontWeight: FontWeight.w600,
              color: context.colors.textSecondary,
            ),
          ),
          centerTitle: true,
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(6),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: TweenAnimationBuilder<double>(
                tween: Tween(end: n / 4),
                duration: duration,
                curve: Curves.easeOut,
                builder: (context, value, _) => ClipRRect(
                  borderRadius: BorderRadius.circular(3),
                  child: LinearProgressIndicator(
                    value: value,
                    minHeight: 6,
                    backgroundColor: context.colors.surfaceMuted,
                    valueColor: AlwaysStoppedAnimation(context.colors.accent),
                    semanticsLabel: 'Application progress',
                    semanticsValue: 'Step $n of 4',
                  ),
                ),
              ),
            ),
          ),
        ),
        body: !_ready
            ? Center(
                child: CircularProgressIndicator(color: context.colors.accent),
              )
            : AnimatedSwitcher(
                duration: duration,
                switchInCurve: Curves.easeOut,
                switchOutCurve: Curves.easeIn,
                transitionBuilder: (child, animation) {
                  final dx = _forward ? 24.0 : -24.0;
                  return FadeTransition(
                    opacity: animation,
                    child: AnimatedBuilder(
                      animation: animation,
                      builder: (context, c) => Transform.translate(
                        offset: Offset(dx * (1 - animation.value), 0),
                        child: c,
                      ),
                      child: child,
                    ),
                  );
                },
                child: KeyedSubtree(
                  key: ValueKey(_step),
                  child: switch (_step) {
                    ApplyStep.about => _aboutStep(),
                    ApplyStep.vehicle => _vehicleStep(),
                    ApplyStep.documents => _documentsStep(),
                    ApplyStep.payout => _payoutStep(),
                  },
                ),
              ),
      ),
    );
  }

  // ── Steps ──

  Widget _aboutStep() {
    return _layout(
      heading: 'About you',
      line: "This should match your driver's licence.",
      children: [
        _reasonBox(),
        _textField('firstName', 'First name', 'e.g. Favour', words: true),
        _textField('lastName', 'Last name', 'e.g. Ben', words: true),
        _pickerField(
          'dob',
          'Date of birth',
          'Choose date',
          Icons.calendar_today_outlined,
          _pickDate,
        ),
      ],
      bottom: CustomButton(text: 'Next', onPressed: _next),
    );
  }

  Widget _vehicleStep() {
    return _layout(
      heading: 'Your vehicle',
      line: "Tell us about the car or motorcycle you'll drive.",
      children: [
        _label('Type'),
        DropdownButtonFormField<String>(
          initialValue: _vehicleType,
          decoration: _decoration('Choose type', _errors['type']),
          style: TextStyles.t2.copyWith(
            fontSize: 16,
            color: context.colors.textPrimary,
          ),
          items: [
            for (final t in _vehicleTypes)
              DropdownMenuItem(value: t.$1, child: Text(t.$2)),
          ],
          onChanged: (v) {
            setState(() {
              _vehicleType = v;
              _errors.remove('type');
            });
            _scheduleDraft();
          },
        ),
        const Gap(16),
        _textField('make', 'Make', 'e.g. Toyota', words: true),
        _textField('model', 'Model', 'e.g. Corolla', words: true),
        _pickerField(
          'year',
          'Year',
          'Choose year',
          Icons.expand_more,
          _pickYear,
        ),
        _textField('color', 'Colour', 'e.g. White', words: true),
        _textField('plate', 'Plate number', 'e.g. ABC 123 XY', caps: true),
      ],
      bottom: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (_sendError != null) ...[_errorBox(_sendError!), const Gap(12)],
          CustomButton(
            text: _sendError != null ? 'Try again' : 'Send application',
            isLoading: _sending,
            onPressed: _sending ? null : _send,
          ),
        ],
      ),
    );
  }

  Widget _documentsStep() {
    final docs = ref.watch(driverNotifierProvider.select((s) => s.documents));
    final complete = _docsLoaded && missingRequiredDocuments(docs).isEmpty;

    return _layout(
      heading: 'Your documents',
      line: 'Take a clear photo of each one, or choose it from your gallery.',
      onRefresh: _loadDocuments,
      children: [
        _reasonBox(),
        if (_docsLoading && docs.isEmpty)
          Padding(
            padding: const EdgeInsets.all(32),
            child: Center(
              child: CircularProgressIndicator(color: context.colors.accent),
            ),
          )
        else
          DocumentsChecklist(loaded: _docsLoaded),
      ],
      bottom: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          CustomButton(
            text: 'Continue',
            onPressed: complete ? () => _goTo(ApplyStep.payout) : null,
          ),
          const Gap(4),
          _textButton('Finish later', _leave),
        ],
      ),
    );
  }

  Widget _payoutStep() {
    return BankAccountForm(
      header: _heading(
        'Where should we pay you?',
        "Add the bank account your earnings should go to. You can do this later, but you'll need it before you go online.",
      ),
      onSaved: _leave,
      bottomBuilder: (context, a) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          CustomButton(
            text: 'Save and finish',
            isLoading: a.saving,
            onPressed: a.canSave ? a.save : null,
          ),
          const Gap(4),
          _textButton('Skip for now', _leave),
        ],
      ),
    );
  }

  // ── Building blocks ──

  /// Common frame: heading and line, scrolling content, one primary button
  /// fixed at the bottom where the thumb is.
  Widget _layout({
    required String heading,
    required String line,
    required List<Widget> children,
    required Widget bottom,
    Future<void> Function()? onRefresh,
  }) {
    Widget list = ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(24, 20, 24, 24),
      children: [_heading(heading, line), const Gap(24), ...children],
    );
    if (onRefresh != null) {
      list = RefreshIndicator(
        color: context.colors.accent,
        onRefresh: onRefresh,
        child: list,
      );
    }
    return Column(
      children: [
        Expanded(child: list),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
            child: bottom,
          ),
        ),
      ],
    );
  }

  Widget _heading(String heading, String line) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: Text(
            heading,
            style: TextStyles.h1.copyWith(
              fontSize: 26,
              fontWeight: FontWeight.bold,
              color: context.colors.textPrimary,
            ),
          ),
        ),
        const Gap(8),
        Text(
          line,
          style: TextStyles.t2.copyWith(
            fontSize: 16,
            height: 1.4,
            color: context.colors.textSecondary,
          ),
        ),
      ],
    );
  }

  /// "Why it wasn't approved" on a reapply (AC-11).
  Widget _reasonBox() {
    final status = _appStatus;
    if (status?['status'] != 'rejected') return const SizedBox.shrink();
    final profile = status?['driverProfile'] as Map<String, dynamic>?;
    final reason =
        (status?['rejectionReason'] as String?) ??
        (profile?['rejectionReason'] as String?);
    if (reason == null || reason.trim().isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: context.colors.error.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(Corners.c10),
        ),
        child: Text.rich(
          TextSpan(
            children: [
              const TextSpan(
                text: "Why it wasn't approved: ",
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
              TextSpan(text: reason.trim()),
            ],
          ),
          style: TextStyles.t2.copyWith(
            fontSize: 16,
            height: 1.4,
            color: context.colors.textPrimary,
          ),
        ),
      ),
    );
  }

  Widget _errorBox(String text) {
    return Semantics(
      liveRegion: true,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: context.colors.error.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(Corners.c10),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              Icons.error_outline,
              size: 20,
              color: context.colors.errorText,
            ),
            const Gap(10),
            Expanded(
              child: Text(
                text,
                style: TextStyles.t2.copyWith(
                  fontSize: 15,
                  color: context.colors.errorText,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _textButton(String label, VoidCallback onTap) {
    return SizedBox(
      width: double.infinity,
      height: 48,
      child: TextButton(
        onPressed: onTap,
        child: Text(
          label,
          style: TextStyles.t2.copyWith(
            fontSize: 16,
            fontWeight: FontWeight.w600,
            color: context.colors.textSecondary,
          ),
        ),
      ),
    );
  }

  Widget _textField(
    String key,
    String label,
    String hint, {
    bool words = false,
    bool caps = false,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _label(label),
          TextField(
            controller: _ctrl[key],
            focusNode: _focus[key],
            textInputAction: TextInputAction.next,
            textCapitalization: caps
                ? TextCapitalization.characters
                : words
                ? TextCapitalization.words
                : TextCapitalization.none,
            style: TextStyles.t2.copyWith(
              fontSize: 16,
              color: context.colors.textPrimary,
            ),
            decoration: _decoration(hint, _errors[key]),
          ),
        ],
      ),
    );
  }

  /// A read only field that opens a picker (date of birth, year).
  Widget _pickerField(
    String key,
    String label,
    String hint,
    IconData icon,
    VoidCallback onTap,
  ) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _label(label),
          Semantics(
            button: true,
            label: label,
            child: TextField(
              controller: _ctrl[key],
              readOnly: true,
              onTap: onTap,
              style: TextStyles.t2.copyWith(
                fontSize: 16,
                color: context.colors.textPrimary,
              ),
              decoration: _decoration(hint, _errors[key]).copyWith(
                suffixIcon: Icon(icon, color: context.colors.textSecondary),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _label(String label) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Text(
        label,
        style: TextStyles.t2.copyWith(
          fontSize: 14,
          color: context.colors.textSecondary,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  InputDecoration _decoration(String hint, String? error) {
    OutlineInputBorder border(Color? c, [double w = 1]) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(Corners.c20),
      borderSide: c == null ? BorderSide.none : BorderSide(color: c, width: w),
    );
    return InputDecoration(
      hintText: hint,
      errorText: error,
      errorStyle: TextStyle(fontSize: 14, color: context.colors.errorText),
      hintStyle: TextStyles.t2.copyWith(
        color: context.colors.textHint,
        fontSize: 16,
      ),
      filled: true,
      fillColor: context.colors.surfaceMuted,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      border: border(null),
      enabledBorder: border(null),
      focusedBorder: border(context.colors.accent, 1.5),
      errorBorder: border(context.colors.error),
      focusedErrorBorder: border(context.colors.error, 1.5),
    );
  }
}
