import 'dart:io';

import 'package:drup/core/permissions/camera_permission.dart';
import 'package:drup/features/drivers/model/driver.dart';
import 'package:drup/features/drivers/provider/driver_notifier.dart';
import 'package:drup/resources/app_dimen.dart';
import 'package:drup/theme/app_style.dart';
import 'package:drup/utils/extension.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gap/gap.dart';
import 'package:image_picker/image_picker.dart';

/// The driver's document list with an Add or Replace button per row
/// (spec 0003, Documents step). Used by the application's Documents step and
/// by the standalone Documents page.
///
/// A failed upload marks only its own row "Didn't upload" with Retry, which
/// sends the same photo again; other rows keep their state.
class DocumentsChecklist extends ConsumerStatefulWidget {
  const DocumentsChecklist({
    super.key,
    required this.loaded,
    this.showCounter = true,
    this.showDetailsOnTap = false,
  });

  /// Whether the list was loaded from the server. When false the rows are
  /// hidden behind a "couldn't load" message.
  final bool loaded;

  /// Shows "N of M required documents added" above the list.
  final bool showCounter;

  /// Tapping an uploaded document opens its photo, status and dates (the
  /// standalone Documents page).
  final bool showDetailsOnTap;

  @override
  ConsumerState<DocumentsChecklist> createState() => _DocumentsChecklistState();
}

class _DocumentsChecklistState extends ConsumerState<DocumentsChecklist> {
  final ImagePicker _picker = ImagePicker();
  final Set<String> _uploading = {};
  final Set<String> _failed = {};
  final Map<String, File> _lastPicked = {};

  Future<void> _add(DriverDocument doc) async {
    final source = await _showSourcePicker();
    if (source == null || !mounted) return;
    if (source == ImageSource.camera &&
        !await ensureCamera(
          context,
          line: 'Drup needs your camera to photograph your documents.',
        )) {
      return;
    }
    final picked = await _picker.pickImage(
      source: source,
      maxWidth: 1920,
      maxHeight: 1920,
      imageQuality: 85,
    );
    if (picked == null) return;
    _lastPicked[doc.type] = File(picked.path);
    await _upload(doc.type);
  }

  Future<void> _upload(String type) async {
    final file = _lastPicked[type];
    if (file == null) return;
    setState(() {
      _uploading.add(type);
      _failed.remove(type);
    });
    final ok = await ref
        .read(driverNotifierProvider.notifier)
        .uploadDocument(documentFile: file, type: type);
    if (!mounted) return;
    setState(() {
      _uploading.remove(type);
      if (ok) {
        _lastPicked.remove(type);
      } else {
        _failed.add(type);
      }
    });
  }

  Future<ImageSource?> _showSourcePicker() {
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
                  color: ctx.colors.divider,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const Gap(16),
              Text(
                'Add a photo',
                style: TextStyles.t1.copyWith(
                  fontSize: 18,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const Gap(8),
              ListTile(
                minTileHeight: 56,
                leading: Icon(Icons.camera_alt, color: ctx.colors.accent),
                title: Text(
                  'Take a photo',
                  style: TextStyles.t1.copyWith(fontSize: 16),
                ),
                onTap: () => Navigator.pop(ctx, ImageSource.camera),
              ),
              ListTile(
                minTileHeight: 56,
                leading: Icon(Icons.photo_library, color: ctx.colors.accent),
                title: Text(
                  'Choose from gallery',
                  style: TextStyles.t1.copyWith(fontSize: 16),
                ),
                onTap: () => Navigator.pop(ctx, ImageSource.gallery),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final docs = ref.watch(driverNotifierProvider.select((s) => s.documents));

    if (!widget.loaded) {
      return _message(
        "We couldn't load your document list. Pull down to try again.",
      );
    }
    if (docs.isEmpty) {
      return _message('There are no documents to add right now.');
    }

    final required = docs.where((d) => d.required).toList();
    final optional = docs.where((d) => !d.required).toList();
    final added = required.where((d) => d.isDone).length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.showCounter && required.isNotEmpty) ...[
          Semantics(
            liveRegion: true,
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: '$added of ${required.length}',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  const TextSpan(text: ' required documents added'),
                ],
              ),
              style: TextStyles.t2.copyWith(
                fontSize: 16,
                color: context.colors.textPrimary,
              ),
            ),
          ),
          const Gap(12),
        ],
        if (required.isNotEmpty) _group(required),
        if (optional.isNotEmpty) ...[
          const Gap(20),
          Text(
            'Optional',
            style: TextStyles.t1.copyWith(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: context.colors.textPrimary,
            ),
          ),
          const Gap(8),
          _group(optional),
        ],
      ],
    );
  }

  Widget _message(String text) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: context.colors.surface,
        borderRadius: BorderRadius.circular(Corners.c20),
      ),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: TextStyles.t2.copyWith(
          fontSize: 16,
          color: context.colors.textSecondary,
        ),
      ),
    );
  }

  Widget _group(List<DriverDocument> docs) {
    return Container(
      decoration: BoxDecoration(
        color: context.colors.surface,
        borderRadius: BorderRadius.circular(Corners.c20),
      ),
      child: Column(
        children: [
          for (final (i, doc) in docs.indexed) ...[
            if (i > 0)
              Divider(
                height: 1,
                indent: 16,
                endIndent: 16,
                color: context.colors.divider,
              ),
            _row(doc),
          ],
        ],
      ),
    );
  }

  Widget _row(DriverDocument doc) {
    final uploading = _uploading.contains(doc.type);
    final failed = _failed.contains(doc.type);

    final (String label, Color color) = uploading
        ? ('Uploading', context.colors.accent)
        : failed
        ? ("Didn't upload", context.colors.errorText)
        : doc.isApproved
        ? ('Approved', context.colors.success)
        : doc.isRejected
        ? ('Rejected', context.colors.errorText)
        : doc.uploaded
        ? ('Uploaded', context.colors.success)
        : ('Not uploaded', context.colors.textSecondary);

    final Widget action;
    if (uploading) {
      action = SizedBox(
        width: 48,
        height: 48,
        child: Center(
          child: SizedBox.square(
            dimension: 22,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: context.colors.accent,
            ),
          ),
        ),
      );
    } else if (failed) {
      action = _rowButton('Retry', () => _upload(doc.type));
    } else {
      action = _rowButton(doc.uploaded ? 'Replace' : 'Add', () => _add(doc));
    }

    final canOpen = widget.showDetailsOnTap && doc.uploaded && !uploading;
    return InkWell(
      onTap: canOpen ? () => _showDetails(doc) : null,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    doc.name,
                    style: TextStyles.t1.copyWith(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: context.colors.textPrimary,
                    ),
                  ),
                  const Gap(4),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(Corners.c4),
                    ),
                    child: Text(
                      label,
                      style: TextStyles.t2.copyWith(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: color,
                      ),
                    ),
                  ),
                  if (doc.isRejected &&
                      !uploading &&
                      !failed &&
                      (doc.rejectionReason ?? '').trim().isNotEmpty) ...[
                    const Gap(4),
                    Text(
                      doc.rejectionReason!,
                      style: TextStyles.t2.copyWith(
                        fontSize: 14,
                        color: context.colors.textSecondary,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const Gap(8),
            action,
          ],
        ),
      ),
    );
  }

  void _showDetails(DriverDocument doc) {
    String date(DateTime d) => '${d.day}/${d.month}/${d.year}';
    Widget row(String label, String value) => Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: TextStyles.t2.copyWith(
              fontSize: 16,
              color: context.colors.textSecondary,
            ),
          ),
          Text(value, style: TextStyles.t1.copyWith(fontSize: 16)),
        ],
      ),
    );
    final status = doc.isApproved
        ? 'Approved'
        : doc.isRejected
        ? 'Rejected'
        : doc.isPending
        ? 'Being checked'
        : 'Uploaded';

    showModalBottomSheet<void>(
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
                      color: ctx.colors.surfaceMuted,
                      alignment: Alignment.center,
                      child: Icon(
                        Icons.image_not_supported,
                        color: ctx.colors.textSecondary,
                        size: 48,
                      ),
                    ),
                  ),
                ),
                const Gap(16),
              ],
              row('Status', status),
              if (doc.uploadedAt != null)
                row('Uploaded', date(doc.uploadedAt!)),
              if (doc.expiryDate != null) row('Expires', date(doc.expiryDate!)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _rowButton(String label, VoidCallback onTap) {
    return TextButton(
      onPressed: onTap,
      style: TextButton.styleFrom(
        minimumSize: const Size(72, 48),
        foregroundColor: context.colors.accent,
        textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
      ),
      child: Text(label),
    );
  }
}
