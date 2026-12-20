import 'package:drup/features/drivers/model/driver.dart';
import 'package:drup/features/drivers/provider/driver_notifier.dart';
import 'package:drup/features/drivers/provider/identity_notifier.dart';
import 'package:drup/features/drivers/ui/widgets/documents_checklist.dart';
import 'package:drup/features/drivers/ui/widgets/identity_widgets.dart';
import 'package:drup/resources/app_dimen.dart';
import 'package:drup/theme/app_style.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gap/gap.dart';
import 'package:drup/utils/extension.dart';

class DocumentsScreen extends ConsumerStatefulWidget {
  const DocumentsScreen({super.key});

  @override
  ConsumerState<DocumentsScreen> createState() => _DocumentsScreenState();
}

class _DocumentsScreenState extends ConsumerState<DocumentsScreen> {
  bool _isLoading = true;
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadDocuments());
  }

  Future<void> _loadDocuments() async {
    setState(() => _isLoading = true);
    final identity = ref.read(identityNotifierProvider.notifier).refresh();
    final ok = await ref.read(driverNotifierProvider.notifier).fetchDocuments();
    await identity;
    if (mounted) {
      setState(() {
        _isLoading = false;
        _loaded = ok;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.colors.background,
      appBar: AppBar(
        elevation: 0,
        centerTitle: true,
        scrolledUnderElevation: 0.0,
        backgroundColor: context.colors.background,
        title: Text('Documents', style: TextStyles.t1),
      ),
      body: _isLoading
          ? Center(
              child: CircularProgressIndicator(color: context.colors.accent),
            )
          : RefreshIndicator(
              color: context.colors.accent,
              onRefresh: _loadDocuments,
              child: SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Summary card
                    _buildSummaryCard(),
                    const Gap(16),

                    // Documents list
                    DocumentsChecklist(
                      loaded: _loaded,
                      showCounter: false,
                      showDetailsOnTap: true,
                    ),
                    const Gap(16),

                    // BVN or NIN (spec 0005): not one of the application's
                    // required documents, so it sits on its own card.
                    const IdentityDocumentCard(),
                    const Gap(32),
                  ],
                ),
              ),
            ),
    );
  }

  Widget _buildSummaryCard() {
    final docs = ref.watch(driverNotifierProvider).documents;
    final requiredDocs = docs.where((d) => d.required).toList();
    final uploadedCount = requiredDocs.where((d) => d.isDone).length;
    final requiredCount = requiredDocs.length;
    final allApproved = requiredDocs.every((d) => d.isApproved);
    final anyRejected = docs.any((d) => d.isRejected);
    final anyPending = docs.any((d) => d.isPending);
    final missingDocs = missingRequiredDocuments(docs);

    final String verificationStatus;
    if (allApproved && requiredDocs.isNotEmpty) {
      verificationStatus = 'verified';
    } else if (anyRejected) {
      verificationStatus = 'rejected';
    } else if (anyPending) {
      verificationStatus = 'pending_review';
    } else {
      verificationStatus = 'incomplete';
    }

    final Color statusColor;
    final String statusLabel;
    final IconData statusIcon;

    switch (verificationStatus) {
      case 'verified':
        statusColor = context.colors.success;
        statusLabel = 'Verified';
        statusIcon = Icons.verified;
        break;
      case 'pending_review':
        statusColor = context.colors.attention;
        statusLabel = 'Pending Review';
        statusIcon = Icons.hourglass_top;
        break;
      case 'rejected':
        statusColor = context.colors.warning;
        statusLabel = 'Rejected';
        statusIcon = Icons.cancel_outlined;
        break;
      default:
        statusColor = context.colors.textSecondary;
        statusLabel = 'Incomplete';
        statusIcon = Icons.info_outline;
    }

    return Container(
      width: double.infinity,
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
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(Corners.c8),
                ),
                child: Icon(statusIcon, color: statusColor, size: 24),
              ),
              const Gap(14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Document Verification',
                      style: TextStyles.t1.copyWith(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const Gap(4),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: statusColor.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(Corners.c4),
                      ),
                      child: Text(
                        statusLabel,
                        style: TextStyles.t2.copyWith(
                          fontSize: 12,
                          color: statusColor,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const Gap(16),

          // Progress bar
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: requiredCount > 0 ? uploadedCount / requiredCount : 0,
              backgroundColor: context.colors.surfaceMuted,
              valueColor: AlwaysStoppedAnimation(statusColor),
              minHeight: 6,
            ),
          ),
          const Gap(8),
          Text(
            '$uploadedCount of $requiredCount required documents added',
            style: TextStyles.t2.copyWith(
              fontSize: 13,
              color: context.colors.textSecondary,
            ),
          ),

          // Missing documents
          if (requiredCount > 0 && missingDocs.isNotEmpty) ...[
            const Gap(12),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: missingDocs.map((doc) {
                final label = doc.name;
                return Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: context.colors.warning.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(Corners.c4),
                    border: Border.all(
                      color: context.colors.warning.withValues(alpha: 0.3),
                    ),
                  ),
                  child: Text(
                    label,
                    style: TextStyles.t2.copyWith(
                      fontSize: 11,
                      color: context.colors.warningText,
                    ),
                  ),
                );
              }).toList(),
            ),
          ],
        ],
      ),
    );
  }
}
