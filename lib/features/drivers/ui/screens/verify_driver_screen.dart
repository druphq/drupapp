import 'package:drup/core/animation/fade_rise.dart';
import 'package:drup/core/widgets/custom_button.dart';
import 'package:drup/resources/app_assets.dart';
import 'package:drup/di/providers.dart';
import 'package:drup/network/api_exceptions.dart';
import 'package:drup/features/drivers/model/driver.dart';
import 'package:drup/features/drivers/provider/driver_notifier.dart';
import 'package:drup/features/drivers/ui/widgets/driver_app_drawer.dart';
import 'package:drup/resources/app_dimen.dart';
import 'package:drup/resources/app_strings.dart';
import 'package:drup/router/app_routes.dart';
import 'package:drup/theme/app_style.dart';
import 'package:drup/utils/util_functions.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gap/gap.dart';
import 'package:go_router/go_router.dart';
import 'package:drup/utils/extension.dart';

/// Main driver verification screen.
///
/// Calls `GET /users/driver-status` on load and renders:
/// • No application  → prompt to apply
/// • pending_verification / under_review → status tracker
/// • active → approved, navigate to driver home
/// • suspended / banned / deactivated → blocked message
class VerifyDriverScreen extends ConsumerStatefulWidget {
  const VerifyDriverScreen({super.key});

  @override
  ConsumerState<VerifyDriverScreen> createState() => _VerifyDriverScreenState();
}

class _VerifyDriverScreenState extends ConsumerState<VerifyDriverScreen> {
  bool _isLoading = true;
  String? _error;

  // Parsed from /users/driver-status response
  bool _hasApplication = false;
  String?
  _status; // pending_verification, under_review, active, suspended, banned, deactivated
  List<dynamic> _rejectedDocs = const [];
  String? _rejectionReason;
  Map<String, dynamic>? _driverProfile;

  /// The bank account check answered (with or without an account).
  bool _bankChecked = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _fetchStatus());
  }

  /// Statuses that show the review timeline, unless documents are missing.
  static const _reviewStatuses = {
    'pending',
    'pending_verification',
    'under_review',
  };

  /// Documents are checked for these (unknown statuses too, as today they
  /// showed the review timeline).
  bool get _needsDocCheck =>
      _hasApplication &&
      (_status == null ||
          _reviewStatuses.contains(_status) ||
          !const {
            'rejected',
            'approved',
            'active',
            'expired',
            'suspended',
            'deactivated',
            'banned',
          }.contains(_status));

  Future<void> _fetchStatus() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });

    final notifier = ref.read(driverNotifierProvider.notifier);
    await notifier.fetchApplicationStatus();

    if (!mounted) return;

    final appStatus = ref.read(driverNotifierProvider).applicationStatus;
    final errMsg = ref.read(driverNotifierProvider).errorMessage;

    if (appStatus == null) {
      setState(() {
        _error = plainServerMessage(
          errMsg,
          "We couldn't load your application. Check your connection and try again.",
        );
        _isLoading = false;
      });
      return;
    }

    _hasApplication = appStatus['hasApplication'] as bool? ?? false;
    _status = appStatus['status'] as String?;
    _driverProfile = appStatus['driverProfile'] as Map<String, dynamic>?;
    _rejectedDocs =
        appStatus['rejectedDocuments'] as List<dynamic>? ?? const [];
    _rejectionReason = appStatus['rejectionReason'] as String?;

    // "Finish your application" is worked out from the document list
    // (spec 0003). Without the list we can't tell, so we fail closed and
    // never claim the application is complete.
    if (_needsDocCheck) {
      final results = await Future.wait([
        notifier.fetchDocuments(),
        notifier.fetchBankAccount(),
      ]);
      if (!mounted) return;
      _bankChecked = results[1];
      if (!results[0]) {
        setState(() {
          _error =
              "We couldn't load your documents. Check your connection and try again.";
          _isLoading = false;
        });
        return;
      }
    }

    setState(() => _isLoading = false);
  }

  bool get _showsIntro => !_isLoading && _error == null && !_hasApplication;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.colors.background,
      appBar: AppBar(
        elevation: 0,
        backgroundColor: Colors.transparent,
        scrolledUnderElevation: 0,
        leading: _showsIntro
            ? IconButton(
                icon: const Icon(Icons.arrow_back),
                tooltip: 'Back to rider mode',
                color: context.colors.textPrimary,
                onPressed: _backToRiderMode,
              )
            : Builder(
                builder: (context) => IconButton(
                  icon: const Icon(Icons.menu, size: 24.0),
                  tooltip: 'Menu',
                  color: context.colors.textPrimary,
                  onPressed: () => Scaffold.of(context).openDrawer(),
                ),
              ),
        title: _showsIntro
            ? null
            : Text('Driver Verification', style: TextStyles.t1),
        centerTitle: true,
      ),
      drawer: const DriverAppDrawer(),
      body: _isLoading
          ? Center(
              child: CircularProgressIndicator(color: context.colors.accent),
            )
          : _error != null
          ? _buildErrorView()
          : _hasApplication
          ? _buildStatusView()
          : _buildNoApplicationView(),
    );
  }

  // ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
  // ERROR VIEW
  // ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

  Widget _buildErrorView() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: context.colors.error.withValues(alpha: 0.1),
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.error_outline,
                size: 48,
                color: context.colors.error,
              ),
            ),
            const Gap(24),
            Text(
              'Something went wrong',
              style: TextStyles.h2.copyWith(
                color: context.colors.textPrimary,
                fontWeight: FontWeight.w600,
              ),
            ),
            const Gap(8),
            Text(
              _error!,
              textAlign: TextAlign.center,
              style: TextStyles.t2.copyWith(
                color: context.colors.textSecondary,
                fontSize: 14,
              ),
            ),
            const Gap(24),
            CustomButton(text: 'Retry', onPressed: _fetchStatus),
          ],
        ),
      ),
    );
  }

  // ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
  // NO APPLICATION — prompt user to apply
  // ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

  static const _neededItems = [
    "Driver's licence",
    'National ID',
    'Vehicle registration',
    'Vehicle insurance',
    'Photos of your vehicle, inside and out',
    'A clear photo of you',
  ];

  /// Back to rider mode, as "Maybe later" used to do.
  void _backToRiderMode() {
    ref.read(userRepositoryProvider).storeUserMode(AppStrings.passengerMode);
    context.go(AppRoutes.homeRoute);
  }

  /// Opens the application flow and refreshes this page whatever happened
  /// there, so it always shows the latest state.
  Future<void> _openApplication([String? step]) async {
    await context.push(
      step == null
          ? AppRoutes.applyDriverRoute
          : '${AppRoutes.applyDriverRoute}?step=$step',
    );
    if (mounted) _fetchStatus();
  }

  /// "Drive with Drup" (spec 0002): what you get, what you need, one button.
  Widget _buildNoApplicationView() {
    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
            children: [
              FadeRise(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Semantics(
                      header: true,
                      child: Text(
                        'Drive with Drup',
                        style: TextStyles.h1.copyWith(
                          fontSize: 28,
                          fontWeight: FontWeight.bold,
                          color: context.colors.textPrimary,
                        ),
                      ),
                    ),
                    const Gap(8),
                    Text(
                      'Earn on your own time, with your own car or motorcycle.',
                      style: TextStyles.t2.copyWith(
                        fontSize: 16,
                        color: context.colors.textSecondary,
                        height: 1.4,
                      ),
                    ),
                  ],
                ),
              ),
              const Gap(24),
              for (final (i, b) in const [
                (
                  AppAssets.scheduleIcon,
                  'Choose your hours',
                  "Go online when it suits you, and off when it doesn't.",
                ),
                (
                  AppAssets.walletIcon,
                  'Get paid to your bank',
                  'Your earnings go straight to your bank account.',
                ),
                (
                  AppAssets.verifiedIcon,
                  'Riders you can trust',
                  'Every rider signs in with a verified phone number.',
                ),
              ].indexed) ...[
                FadeRise(
                  delay: Duration(milliseconds: 40 * (i + 1)),
                  child: _benefitRow(icon: b.$1, title: b.$2, line: b.$3),
                ),
                const Gap(16),
              ],
              const Gap(8),
              FadeRise(
                delay: const Duration(milliseconds: 160),
                child: Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: context.colors.surface,
                    borderRadius: BorderRadius.circular(Corners.c20),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Semantics(
                        header: true,
                        child: Text(
                          "What you'll need",
                          style: TextStyles.t1.copyWith(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                            color: context.colors.textPrimary,
                          ),
                        ),
                      ),
                      const Gap(12),
                      for (final item in _neededItems)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: Row(
                            children: [
                              ImageIcon(
                                const AssetImage(AppAssets.fileIcon),
                                size: 20,
                                color: context.colors.accent,
                              ),
                              const Gap(12),
                              Expanded(
                                child: Text(
                                  item,
                                  style: TextStyles.t2.copyWith(
                                    fontSize: 16,
                                    color: context.colors.textPrimary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              const Gap(16),
              Text(
                'Takes about 10 minutes. You can stop and pick up where you left off.',
                style: TextStyles.t2.copyWith(
                  fontSize: 14,
                  color: context.colors.textSecondary,
                  height: 1.4,
                ),
              ),
            ],
          ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
            child: CustomButton(
              text: 'Start application',
              onPressed: () => _openApplication(),
            ),
          ),
        ),
      ],
    );
  }

  Widget _benefitRow({
    required String icon,
    required String title,
    required String line,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 48,
          height: 48,
          decoration: BoxDecoration(
            color: context.colors.accent.withValues(alpha: 0.1),
            shape: BoxShape.circle,
          ),
          alignment: Alignment.center,
          child: ImageIcon(
            AssetImage(icon),
            size: 22,
            color: context.colors.accent,
          ),
        ),
        const Gap(14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: TextStyles.t1.copyWith(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: context.colors.textPrimary,
                ),
              ),
              const Gap(2),
              Text(
                line,
                style: TextStyles.t2.copyWith(
                  fontSize: 15,
                  color: context.colors.textSecondary,
                  height: 1.4,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  // ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
  // STATUS VIEW — pending / under_review / active / suspended / banned
  // ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

  /// The progress page state, first match wins (spec 0003).
  Widget _buildStatusView() {
    switch (_status) {
      case 'rejected':
        return _buildRejectedView();
      case 'approved':
      case 'active':
        return _buildApprovedView();
      case 'suspended':
      case 'deactivated':
      case 'banned':
        return _buildBlockedView();
    }
    if (_needsDocCheck) {
      final missing = missingRequiredDocuments(
        ref.watch(driverNotifierProvider.select((s) => s.documents)),
      );
      if (missing.isNotEmpty) return _buildFinishView(missing);
    }
    return _buildReviewView();
  }

  // ── Finish your application (sent, documents missing) ──

  Widget _buildFinishView(List<DriverDocument> missing) {
    return Column(
      children: [
        Expanded(
          child: RefreshIndicator(
            color: context.colors.accent,
            onRefresh: _fetchStatus,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
              children: [
                FadeRise(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Semantics(
                        header: true,
                        child: Text(
                          'Finish your application',
                          style: TextStyles.h1.copyWith(
                            fontSize: 26,
                            fontWeight: FontWeight.bold,
                            color: context.colors.textPrimary,
                          ),
                        ),
                      ),
                      const Gap(8),
                      Text(
                        "You're almost there. Add these so we can start checking:",
                        style: TextStyles.t2.copyWith(
                          fontSize: 16,
                          height: 1.4,
                          color: context.colors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                const Gap(20),
                FadeRise(
                  delay: const Duration(milliseconds: 40),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 12,
                    ),
                    decoration: BoxDecoration(
                      color: context.colors.surface,
                      borderRadius: BorderRadius.circular(Corners.c20),
                    ),
                    child: Column(
                      children: [
                        for (final doc in missing)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            child: Row(
                              children: [
                                ImageIcon(
                                  const AssetImage(AppAssets.fileIcon),
                                  size: 20,
                                  color: context.colors.accent,
                                ),
                                const Gap(12),
                                Expanded(
                                  child: Text(
                                    doc.name,
                                    style: TextStyles.t2.copyWith(
                                      fontSize: 16,
                                      color: context.colors.textPrimary,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
            child: CustomButton(
              text: 'Continue',
              onPressed: () => _openApplication('documents'),
            ),
          ),
        ),
      ],
    );
  }

  // ── We're reviewing your application ──

  Widget _buildReviewView() {
    final createdAt = _driverProfile?['createdAt'] as String?;
    final noBank =
        _bankChecked &&
        ref.watch(driverNotifierProvider.select((s) => s.bankAccount)) == null;

    return RefreshIndicator(
      color: context.colors.accent,
      onRefresh: _fetchStatus,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(24),
        children: [
          FadeRise(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    "We're reviewing your application",
                    style: TextStyles.h1.copyWith(
                      fontSize: 26,
                      fontWeight: FontWeight.bold,
                      color: context.colors.textPrimary,
                    ),
                  ),
                ),
                const Gap(8),
                Text(
                  "We'll let you know as soon as it's done.",
                  style: TextStyles.t2.copyWith(
                    fontSize: 16,
                    height: 1.4,
                    color: context.colors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          const Gap(24),
          FadeRise(
            delay: const Duration(milliseconds: 40),
            child: _card(
              icon: Icons.timeline,
              title: 'Application progress',
              children: [
                _progressStep(
                  label: 'Application sent',
                  isCompleted: true,
                  isActive: false,
                ),
                _progressConnector(isCompleted: true),
                _progressStep(
                  label: 'Documents checked',
                  isCompleted: false,
                  isActive: true,
                ),
                _progressConnector(isCompleted: false),
                _progressStep(
                  label: 'Approved',
                  isCompleted: false,
                  isActive: false,
                ),
              ],
            ),
          ),
          if (noBank) ...[
            const Gap(16),
            FadeRise(
              delay: const Duration(milliseconds: 80),
              child: _payoutRow(),
            ),
          ],
          const Gap(16),
          _actionCard(
            icon: Icons.upload_file,
            label: 'Upload documents',
            onTap: () async {
              await context.push(AppRoutes.documentsRoute);
              if (mounted) _fetchStatus();
            },
          ),
          const Gap(12),
          _actionCard(
            icon: Icons.directions_car,
            label: 'Vehicle info',
            onTap: () async {
              await context.push(AppRoutes.vehicleInfoRoute);
              if (mounted) _fetchStatus();
            },
          ),
          if (createdAt != null) ...[
            const Gap(16),
            Center(
              child: Text(
                'Applied on ${formatShortDate(createdAt)}',
                style: TextStyles.t2.copyWith(
                  fontSize: 14,
                  color: context.colors.textSecondary,
                ),
              ),
            ),
          ],
          const Gap(32),
        ],
      ),
    );
  }

  Widget _payoutRow() {
    return Material(
      color: context.colors.surface,
      borderRadius: BorderRadius.circular(Corners.c20),
      child: InkWell(
        borderRadius: BorderRadius.circular(Corners.c20),
        onTap: () => _openApplication('payout'),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: context.colors.accent.withValues(alpha: 0.1),
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: ImageIcon(
                  const AssetImage(AppAssets.bankIcon),
                  size: 22,
                  color: context.colors.accent,
                ),
              ),
              const Gap(14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Add payout details',
                      style: TextStyles.t1.copyWith(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: context.colors.textPrimary,
                      ),
                    ),
                    const Gap(2),
                    Text(
                      'Needed before you go online',
                      style: TextStyles.t2.copyWith(
                        fontSize: 15,
                        color: context.colors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right, color: context.colors.textSecondary),
            ],
          ),
        ),
      ),
    );
  }

  // ── Rejected ──

  Widget _buildRejectedView() {
    // The server lists the documents that need fixing in `rejectedDocuments`
    // and the admin's note in `rejectionReason` (A62).
    final rejectedDocs = _rejectedDocs;
    final rejectionNote =
        _rejectionReason ?? _driverProfile?['rejectionReason'] as String?;

    return RefreshIndicator(
      color: context.colors.accent,
      onRefresh: _fetchStatus,
      child: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          const Gap(16),

          // Status hero
          Center(
            child: Container(
              width: 120,
              height: 120,
              decoration: BoxDecoration(
                color: context.colors.error.withValues(alpha: 0.1),
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.cancel_outlined,
                size: 56,
                color: context.colors.error,
              ),
            ),
          ),

          const Gap(24),

          Text(
            'Application Rejected',
            textAlign: TextAlign.center,
            style: TextStyles.h1.copyWith(
              fontSize: 24,
              fontWeight: FontWeight.bold,
              color: context.colors.textPrimary,
            ),
          ),

          const Gap(8),

          Text(
            rejectionNote != null
                ? 'Reason: $rejectionNote\nFix this, then tap Update and reapply.'
                : rejectedDocs.isNotEmpty
                ? 'Your application was not approved.\nPlease fix the issues below and reapply.'
                : 'Your application was not approved.\nPlease check your details and reapply.',
            textAlign: TextAlign.center,
            style: TextStyles.t2.copyWith(
              fontSize: 14,
              color: context.colors.textSecondary,
              height: 1.5,
            ),
          ),

          const Gap(24),

          // Status badge
          Center(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              decoration: BoxDecoration(
                color: context.colors.error.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(Corners.c50),
              ),
              child: Text(
                'Rejected',
                style: TextStyles.t1.copyWith(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: context.colors.errorText,
                ),
              ),
            ),
          ),

          // Rejected documents list
          if (rejectedDocs.isNotEmpty) ...[
            const Gap(24),
            _card(
              icon: Icons.warning_amber_rounded,
              title: 'Issues Found',
              children: [
                ...rejectedDocs.map((d) {
                  final doc = d as Map<String, dynamic>;
                  final type =
                      doc['name'] as String? ??
                      _capitalize(
                        (doc['type'] as String? ?? 'document').replaceAll(
                          '_',
                          ' ',
                        ),
                      );
                  final reason = doc['rejectionReason'] as String?;
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          Icons.error_outline,
                          size: 18,
                          color: context.colors.error,
                        ),
                        const Gap(8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                type,
                                style: TextStyles.t1.copyWith(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              if (reason != null)
                                Text(
                                  reason,
                                  style: TextStyles.t2.copyWith(
                                    fontSize: 13,
                                    color: context.colors.textSecondary,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  );
                }),
              ],
            ),
          ],

          const Gap(32),

          // Reapply button
          CustomButton(
            text: 'Update and reapply',
            // Documents first if any were rejected, otherwise the details.
            onPressed: () => _openApplication(
              rejectedDocs.isNotEmpty ? 'documents' : 'about',
            ),
          ),

          const Gap(32),
        ],
      ),
    );
  }

  // ── Approved ──

  Widget _buildApprovedView() {
    final createdAt = _driverProfile?['createdAt'] as String?;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        children: [
          const Gap(16),

          // Hero icon
          Center(
            child: Container(
              width: 120,
              height: 120,
              decoration: BoxDecoration(
                color: context.colors.success.withValues(alpha: 0.1),
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.check_circle_outline,
                size: 64,
                color: context.colors.success,
              ),
            ),
          ),

          const Gap(24),

          Text(
            'Application Approved!',
            textAlign: TextAlign.center,
            style: TextStyles.h1.copyWith(
              fontSize: 24,
              fontWeight: FontWeight.bold,
              color: context.colors.textPrimary,
            ),
          ),

          const Gap(8),

          Text(
            'Congratulations! Your driver application has been\napproved. You can now start accepting rides.',
            textAlign: TextAlign.center,
            style: TextStyles.t2.copyWith(
              fontSize: 14,
              color: context.colors.textSecondary,
              height: 1.5,
            ),
          ),

          const Gap(24),

          // Progress tracker
          _card(
            icon: Icons.timeline,
            title: 'Application Progress',
            children: [
              _progressStep(
                label: 'Application Submitted',
                isCompleted: true,
                isActive: false,
              ),
              _progressConnector(isCompleted: true),
              _progressStep(
                label: 'Documents Verified',
                isCompleted: true,
                isActive: false,
              ),
              _progressConnector(isCompleted: true),
              _progressStep(
                label: 'Approved',
                isCompleted: true,
                isActive: false,
              ),
            ],
          ),

          if (createdAt != null) ...[
            const Gap(16),
            Center(
              child: Text(
                'Applied on ${formatShortDate(createdAt)}',
                style: TextStyles.t2.copyWith(
                  fontSize: 13,
                  color: context.colors.textHint,
                ),
              ),
            ),
          ],

          const Gap(32),

          CustomButton(
            text: 'Continue',
            onPressed: () {
              // Mark as seen so next launch goes straight to driver home
              ref.read(userRepositoryProvider).storeDriverApprovalSeen(true);
              context.go(AppRoutes.driverHomeRoute);
            },
          ),

          const Gap(32),
        ],
      ),
    );
  }

  // ── Blocked (suspended / banned / deactivated) ──

  Widget _buildBlockedView() {
    final isBanned = _status == 'banned';
    final color = isBanned ? context.colors.error : context.colors.warning;

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 120,
              height: 120,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.1),
                shape: BoxShape.circle,
              ),
              child: Icon(
                isBanned ? Icons.block : Icons.pause_circle_outline,
                size: 64,
                color: color,
              ),
            ),
            const Gap(32),
            Text(
              _status == 'banned'
                  ? 'Account Banned'
                  : _status == 'suspended'
                  ? 'Account Suspended'
                  : 'Account Deactivated',
              style: TextStyles.h1.copyWith(
                fontSize: 24,
                fontWeight: FontWeight.bold,
                color: context.colors.textPrimary,
              ),
            ),
            const Gap(12),
            Text(
              isBanned
                  ? 'Your driver account has been permanently banned.\nPlease contact support for more information.'
                  : 'Your driver account has been temporarily suspended.\nPlease contact support for assistance.',
              textAlign: TextAlign.center,
              style: TextStyles.t2.copyWith(
                fontSize: 14,
                color: context.colors.textSecondary,
                height: 1.5,
              ),
            ),
            const Gap(32),
            Center(
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(Corners.c50),
                ),
                child: Text(
                  _formatStatus(_status),
                  style: TextStyles.t1.copyWith(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: color,
                  ),
                ),
              ),
            ),
            const Gap(32),
            CustomButton(
              text: 'Contact Support',
              onPressed: () {
                // TODO: navigate to support screen
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Support coming soon')),
                );
              },
            ),
            const Gap(16),
            TextButton(
              onPressed: () => context.pop(),
              child: Text(
                'Go Back',
                style: TextStyles.t2.copyWith(
                  fontSize: 14,
                  color: context.colors.textSecondary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
  // SHARED HELPERS
  // ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

  Widget _card({
    required IconData icon,
    required String title,
    required List<Widget> children,
  }) {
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
              Icon(icon, size: 20, color: context.colors.accent),
              const Gap(8),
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

  /// Small tappable card used for quick-action navigation (e.g. documents,
  /// vehicle info).
  Widget _actionCard({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(Corners.c10),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 12),
        decoration: BoxDecoration(
          color: context.colors.surface,
          borderRadius: BorderRadius.circular(Corners.c10),
          border: Border.all(color: context.colors.divider),
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: context.colors.accent.withValues(alpha: 0.1),
                shape: BoxShape.circle,
              ),
              child: Icon(icon, color: context.colors.accent, size: 22),
            ),
            const Gap(8),
            Text(
              label,
              textAlign: TextAlign.center,
              style: TextStyles.t1.copyWith(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: context.colors.textPrimary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _progressStep({
    required String label,
    required bool isCompleted,
    required bool isActive,
  }) {
    final color = isCompleted
        ? context.colors.success
        : isActive
        ? context.colors.warning
        : context.colors.divider;

    return Row(
      children: [
        Container(
          width: 28,
          height: 28,
          decoration: BoxDecoration(
            color: isCompleted
                ? context.colors.success
                : isActive
                ? context.colors.warning.withValues(alpha: 0.15)
                : context.colors.surfaceMuted,
            shape: BoxShape.circle,
            border: Border.all(color: color, width: 2),
          ),
          child: isCompleted
              ? Icon(Icons.check, size: 16, color: context.colors.onAccent)
              : isActive
              ? Icon(Icons.more_horiz, size: 16, color: context.colors.warning)
              : null,
        ),
        const Gap(12),
        Text(
          label,
          style: TextStyles.t1.copyWith(
            fontSize: 14,
            fontWeight: isActive ? FontWeight.w600 : FontWeight.w500,
            color: isCompleted || isActive
                ? context.colors.textPrimary
                : context.colors.textHint,
          ),
        ),
      ],
    );
  }

  Widget _progressConnector({required bool isCompleted}) {
    return Padding(
      padding: const EdgeInsets.only(left: 13),
      child: Container(
        width: 2,
        height: 28,
        color: isCompleted ? context.colors.success : context.colors.divider,
      ),
    );
  }

  String _formatStatus(String? status) {
    if (status == null) return 'Unknown';
    return status
        .replaceAll('_', ' ')
        .split(' ')
        .map(
          (w) => w.isNotEmpty ? '${w[0].toUpperCase()}${w.substring(1)}' : '',
        )
        .join(' ');
  }

  String _capitalize(String s) {
    if (s.isEmpty) return s;
    return '${s[0].toUpperCase()}${s.substring(1)}';
  }
}
