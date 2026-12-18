import 'dart:io';
import 'package:drup/features/drivers/model/driver.dart';
import 'package:drup/features/drivers/provider/driver_notifier.dart';
import 'package:drup/resources/app_dimen.dart';
import 'package:drup/theme/app_style.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gap/gap.dart';
import 'package:image_picker/image_picker.dart';
import 'package:drup/utils/extension.dart';

class DocumentsScreen extends ConsumerStatefulWidget {
  const DocumentsScreen({super.key});

  @override
  ConsumerState<DocumentsScreen> createState() => _DocumentsScreenState();
}

class _DocumentsScreenState extends ConsumerState<DocumentsScreen> {
  bool _isLoading = true;

  /// Tracks which document types are currently being uploaded.
  final Set<String> _uploadingTypes = {};

  final ImagePicker _picker = ImagePicker();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadDocuments());
  }

  Future<void> _loadDocuments() async {
    setState(() => _isLoading = true);
    await ref.read(driverNotifierProvider.notifier).fetchDocuments();
    if (mounted) setState(() => _isLoading = false);
  }

  Future<void> _uploadDocument(String type, String label) async {
    final source = await _showSourcePicker();
    if (source == null) return;

    final XFile? picked = await _picker.pickImage(
      source: source,
      maxWidth: 1920,
      maxHeight: 1920,
      imageQuality: 85,
    );
    if (picked == null) return;

    setState(() => _uploadingTypes.add(type));

    final success = await ref
        .read(driverNotifierProvider.notifier)
        .uploadDocument(documentFile: File(picked.path), type: type);

    if (mounted) {
      setState(() => _uploadingTypes.remove(type));

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            success
                ? '$label uploaded successfully!'
                : ref.read(driverNotifierProvider).errorMessage ??
                      'Failed to upload $label',
          ),
          backgroundColor: success ? context.colors.success : context.colors.warning,
        ),
      );
    }
  }

  Future<ImageSource?> _showSourcePicker() async {
    return showModalBottomSheet<ImageSource>(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(Corners.c20)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: context.colors.divider,
                  borderRadius: BorderRadius.circular(2),
                ),                                                                  
              ),
              const Gap(16),
              Text(
                'Select Source',
                style: TextStyles.t1.copyWith(
                  fontSize: 18,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const Gap(16),
              ListTile(
                leading: Icon(
                  Icons.photo_library,
                  color: context.colors.accent,
                ),
                title: Text(
                  'Gallery',
                  style: TextStyles.t1.copyWith(fontSize: 16),
                ),
                onTap: () => Navigator.pop(ctx, ImageSource.gallery),
              ),
              ListTile(
                leading: Icon(Icons.camera_alt, color: context.colors.accent),
                title: Text(
                  'Camera',
                  style: TextStyles.t1.copyWith(fontSize: 16),
                ),
                onTap: () => Navigator.pop(ctx, ImageSource.camera),
              ),
            ],
          ),
        ),
      ),
    );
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
                    _buildDocumentsList(),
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
    final uploadedCount = docs.where((d) => d.uploaded).length;
    final requiredCount = requiredDocs.length;
    final allApproved = requiredDocs.every((d) => d.isApproved);
    final anyRejected = docs.any((d) => d.isRejected);
    final anyPending = docs.any((d) => d.isPending);
    final missingDocs = requiredDocs.where((d) => !d.uploaded).toList();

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
            '$uploadedCount of $requiredCount documents uploaded',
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

  Widget _buildDocumentsList() {
    final docs = ref.watch(driverNotifierProvider).documents;

    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: context.colors.surface,
        borderRadius: BorderRadius.circular(Corners.c20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
            child: Text(
              'Required Documents',
              style: TextStyles.t1.copyWith(
                fontSize: 16,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          if (docs.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 24),
              child: Center(
                child: Text(
                  'No documents available',
                  style: TextStyles.t2.copyWith(
                    fontSize: 13,
                    color: context.colors.textSecondary,
                  ),
                ),
              ),
            )
          else
            ...List.generate(docs.length, (index) {
              return Column(
                children: [
                  if (index > 0)
                    const Divider(height: 1, indent: 20, endIndent: 20),
                  _buildDocumentTile(doc: docs[index]),
                ],
              );
            }),
          const Gap(8),
        ],
      ),
    );
  }

  Widget _buildDocumentTile({required DriverDocument doc}) {
    final isUploading = _uploadingTypes.contains(doc.type);

    final Color statusColor;
    final String statusText;
    final IconData statusIcon;

    if (doc.isApproved) {
      statusColor = context.colors.success;
      statusText = 'Approved';
      statusIcon = Icons.check_circle;
    } else if (doc.isPending) {
      statusColor = context.colors.attention;
      statusText = 'Pending';
      statusIcon = Icons.hourglass_top;
    } else if (doc.isRejected) {
      statusColor = context.colors.error;
      statusText = 'Rejected';
      statusIcon = Icons.cancel;
    } else if (!doc.uploaded) {
      statusColor = context.colors.textSecondary;
      statusText = 'Not Uploaded';
      statusIcon = Icons.cloud_upload_outlined;
    } else {
      statusColor = context.colors.textSecondary;
      statusText = 'Uploaded';
      statusIcon = Icons.insert_drive_file;
    }

    return InkWell(
      onTap: isUploading ? null : () => _onDocumentTap(doc),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        child: Row(
          children: [
            // Status icon
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: statusColor.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(Corners.c8),
              ),
              child: isUploading
                  ? SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: context.colors.accent,
                      ),
                    )
                  : Icon(statusIcon, color: statusColor, size: 20),
            ),
            const Gap(14),

            // Labels
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          doc.name,
                          style: TextStyles.t1.copyWith(
                            fontSize: 15,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                      if (doc.required) ...[
                        const Gap(4),
                        Text(
                          '*',
                          style: TextStyles.t1.copyWith(
                            fontSize: 15,
                            color: context.colors.errorText,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ],
                  ),
                  const Gap(2),
                  Text(
                    statusText,
                    style: TextStyles.t2.copyWith(
                      fontSize: 12,
                      color: statusColor,
                    ),
                  ),
                  if (doc.isRejected && doc.rejectionReason != null) ...[
                    const Gap(4),
                    Text(
                      'Reason: ${doc.rejectionReason}',
                      style: TextStyles.t2.copyWith(
                        fontSize: 11,
                        color: context.colors.errorText,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ],
              ),
            ),

            // Action icon
            if (!isUploading)
              Icon(
                doc.canUpload
                    ? Icons.cloud_upload_outlined
                    : Icons.chevron_right,
                color: context.colors.textSecondary,
                size: 22,
              ),
          ],
        ),
      ),
    );
  }

  void _onDocumentTap(DriverDocument doc) {
    // Allow upload if not uploaded, rejected, or status null
    if (doc.canUpload) {
      _uploadDocument(doc.type, doc.name);
      return;
    }

    // Show details for uploaded documents
    _showDocumentDetails(doc);
  }

  void _showDocumentDetails(DriverDocument doc) {
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(Corners.c20)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: context.colors.divider,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const Gap(16),
              Text(
                doc.name,
                style: TextStyles.t1.copyWith(
                  fontSize: 18,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const Gap(16),

              if (doc.url != null) ...[
                ClipRRect(
                  borderRadius: BorderRadius.circular(Corners.c8),
                  child: Image.network(
                    doc.url!,
                    height: 200,
                    width: double.infinity,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => Container(
                      height: 200,
                      color: context.colors.surfaceMuted,
                      child: Center(
                        child: Icon(
                          Icons.image_not_supported,
                          color: context.colors.textSecondary,
                          size: 48,
                        ),
                      ),
                    ),
                  ),
                ),
                const Gap(16),
              ],

              _buildDetailRow('Status', _formatStatus(doc.status ?? 'unknown')),
              if (doc.uploadedAt != null)
                _buildDetailRow('Uploaded', _formatDateTime(doc.uploadedAt!)),
              if (doc.expiryDate != null)
                _buildDetailRow('Expires', _formatDateTime(doc.expiryDate!)),

              const Gap(16),

              // Re-upload button for approved docs
              if (doc.isApproved)
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: () {
                      Navigator.pop(ctx);
                      _uploadDocument(doc.type, doc.name);
                    },
                    icon: const Icon(Icons.cloud_upload_outlined),
                    label: const Text('Re-upload'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: context.colors.accent,
                      side: BorderSide(color: context.colors.accent),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                    ),
                  ),
                ),
              const Gap(8),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildDetailRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: TextStyles.t2.copyWith(
              fontSize: 14,
              color: context.colors.textSecondary,
            ),
          ),
          Text(value, style: TextStyles.t1.copyWith(fontSize: 14)),
        ],
      ),
    );
  }

  String _formatStatus(String status) {
    return status
        .replaceAll('_', ' ')
        .split(' ')
        .map(
          (w) => w.isNotEmpty ? '${w[0].toUpperCase()}${w.substring(1)}' : '',
        )
        .join(' ');
  }

  String _formatDateTime(DateTime dt) {
    return '${dt.day}/${dt.month}/${dt.year}';
  }
}
