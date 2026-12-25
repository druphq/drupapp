import 'dart:io';

import 'package:drup/core/permissions/camera_permission.dart';
import 'package:drup/features/drivers/model/driver_identity.dart';
import 'package:drup/features/drivers/provider/identity_notifier.dart';
import 'package:drup/resources/app_dimen.dart';
import 'package:drup/theme/app_style.dart';
import 'package:drup/utils/extension.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gap/gap.dart';
import 'package:image_picker/image_picker.dart';

/// The BVN or NIN form (spec 0005, AC-3): pick the ID type, type the 11 digit
/// number, add a photo of the matching document, and send.
///
/// Errors show on Send or when the number field loses focus, never while the
/// driver is typing, and clear as soon as they start fixing it.
class IdentityFormScreen extends ConsumerStatefulWidget {
  const IdentityFormScreen({super.key});

  @override
  ConsumerState<IdentityFormScreen> createState() => _IdentityFormScreenState();
}

/// Matches the server's photo limit (spec 0005, API surface).
const _maxPhotoBytes = 10 * 1024 * 1024;

class _IdentityFormScreenState extends ConsumerState<IdentityFormScreen> {
  final _picker = ImagePicker();
  final _numberController = TextEditingController();
  final _numberFocus = FocusNode();

  String _idType = 'nin';
  File? _photo;
  String? _numberError;
  String? _photoError;

  @override
  void initState() {
    super.initState();
    _numberFocus.addListener(() {
      // Punish late: check the number when the driver leaves the field.
      if (!_numberFocus.hasFocus && _numberController.text.trim().isNotEmpty) {
        setState(() => _numberError = _checkNumber());
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final identity = ref.read(identityNotifierProvider).identity;
      if (identity?.idType != null) setState(() => _idType = identity!.idType!);
      ref.read(identityNotifierProvider.notifier).refresh();
    });
  }

  @override
  void dispose() {
    // The picked ID photo sits in the app's temporary files: remove it once
    // the form closes, sent or not, so it doesn't linger on the phone.
    _deleteQuietly(_photo);
    _numberController.dispose();
    _numberFocus.dispose();
    super.dispose();
  }

  String get _typeLabel => _idType.toUpperCase();

  String? _checkNumber() =>
      normaliseIdentityNumber(_numberController.text) == null
      ? 'Your $_typeLabel should be 11 digits.'
      : null;

  Future<void> _pickPhoto(ImageSource source) async {
    if (source == ImageSource.camera &&
        !await ensureCamera(
          context,
          line: 'Drup needs your camera to take a photo of your ID.',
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
    final file = File(picked.path);
    if (!mounted) {
      _deleteQuietly(file);
      return;
    }
    final tooBig = await file.length() > _maxPhotoBytes;
    // A replaced or refused photo is not needed any more.
    if (_photo?.path != file.path) _deleteQuietly(_photo);
    if (tooBig) _deleteQuietly(file);
    setState(() {
      _photo = tooBig ? null : file;
      _photoError = tooBig
          ? 'This photo is larger than 10 MB. Take it again, then add it.'
          : null;
    });
  }

  /// Delete a temporary photo, ignoring a file that is already gone.
  void _deleteQuietly(File? file) {
    if (file == null) return;
    file.delete().catchError((_) => file);
  }

  Future<void> _send() async {
    FocusScope.of(context).unfocus();
    final numberError = _checkNumber();
    final photoError = _photo == null
        ? 'Add a photo of your ID, then send.'
        : null;
    setState(() {
      _numberError = numberError;
      _photoError = photoError;
    });
    if (numberError != null || photoError != null) return;

    HapticFeedback.lightImpact();
    final ok = await ref
        .read(identityNotifierProvider.notifier)
        .submit(
          idType: _idType,
          number: normaliseIdentityNumber(_numberController.text)!,
          photo: _photo!,
        );
    if (!mounted) return;
    if (ok) {
      _numberController.clear();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Sent. We will let you know once it is checked.'),
        ),
      );
      Navigator.of(context).maybePop();
    } else {
      HapticFeedback.heavyImpact();
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(identityNotifierProvider);
    final identity = state.identity;

    return Scaffold(
      backgroundColor: context.colors.background,
      appBar: AppBar(
        elevation: 0,
        centerTitle: true,
        scrolledUnderElevation: 0.0,
        backgroundColor: context.colors.background,
        title: Text('BVN or NIN', style: TextStyles.t1),
      ),
      body: SafeArea(
        child: identity != null && !identity.canSubmit
            ? _statusView(identity)
            : _form(state),
      ),
    );
  }

  /// Shown while pending or once approved: nothing to send.
  Widget _statusView(DriverIdentity identity) {
    final approved = identity.isApproved;
    final color = approved ? context.colors.success : context.colors.accent;
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            approved ? Icons.verified_rounded : Icons.hourglass_top_rounded,
            size: 56,
            color: color,
          ),
          const Gap(16),
          Text(
            approved
                ? 'Your BVN or NIN is approved.'
                : 'Your BVN or NIN is being checked.',
            textAlign: TextAlign.center,
            style: TextStyles.t1.copyWith(
              fontSize: FontSizes.s18,
              fontWeight: FontWeight.w700,
              color: context.colors.textPrimary,
            ),
          ),
          if (identity.maskedLabel != null) ...[
            const Gap(8),
            Text(
              identity.maskedLabel!,
              style: TextStyles.t2.copyWith(
                fontSize: FontSizes.s16,
                color: context.colors.textSecondary,
              ),
            ),
          ],
          if (!approved) ...[
            const Gap(8),
            Text(
              'We will send you a notification once it is checked.',
              textAlign: TextAlign.center,
              style: TextStyles.t2.copyWith(
                fontSize: FontSizes.s16,
                color: context.colors.textSecondary,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _form(IdentityState state) {
    final identity = state.identity;
    final sending = state.isSubmitting;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (identity?.isRejected == true) ...[
            _notice(
              icon: Icons.error_outline,
              color: context.colors.errorText,
              text:
                  'Your last one was not approved: '
                  '${identity!.rejectionReason ?? 'please check it'}. '
                  'Fix it and send again.',
            ),
            const Gap(16),
          ],
          Text(
            'Drup checks every driver\'s identity to keep riders safe. '
            'Your number is stored encrypted and only shown to our review team.',
            style: TextStyles.t2.copyWith(
              fontSize: FontSizes.s16,
              color: context.colors.textSecondary,
            ),
          ),
          const Gap(20),
          _label('ID type'),
          const Gap(8),
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'nin', label: Text('NIN')),
              ButtonSegment(value: 'bvn', label: Text('BVN')),
            ],
            selected: {_idType},
            showSelectedIcon: false,
            style: SegmentedButton.styleFrom(
              minimumSize: const Size.fromHeight(48),
              textStyle: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
              ),
            ),
            onSelectionChanged: sending
                ? null
                : (value) => setState(() {
                    _idType = value.first;
                    if (_numberError != null) _numberError = _checkNumber();
                  }),
          ),
          const Gap(20),
          _label('$_typeLabel number'),
          const Gap(8),
          TextField(
            controller: _numberController,
            focusNode: _numberFocus,
            enabled: !sending,
            keyboardType: TextInputType.number,
            textInputAction: TextInputAction.done,
            autofillHints: const [],
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp(r'[\d\s-]')),
              LengthLimitingTextInputFormatter(20),
            ],
            style: TextStyles.t1.copyWith(
              fontSize: FontSizes.s16,
              color: context.colors.textPrimary,
            ),
            decoration: InputDecoration(
              hintText: '11 digits',
              errorText: _numberError,
              filled: true,
              fillColor: context.colors.surface,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(Corners.c10),
              ),
            ),
            // Reward early: clear the error as soon as they start fixing it.
            onChanged: (_) {
              if (_numberError != null) setState(() => _numberError = null);
            },
            onSubmitted: (_) => _send(),
          ),
          const Gap(20),
          _label('Photo of your ID'),
          const Gap(4),
          Text(
            'A photo of your NIN slip, national ID card, or a bank document '
            'showing your BVN',
            style: TextStyles.t2.copyWith(
              fontSize: FontSizes.s14,
              color: context.colors.textSecondary,
            ),
          ),
          const Gap(12),
          if (_photo != null) ...[
            ClipRRect(
              borderRadius: BorderRadius.circular(Corners.c10),
              child: Image.file(
                _photo!,
                height: 180,
                fit: BoxFit.cover,
                semanticLabel: 'The photo of your ID',
              ),
            ),
            const Gap(12),
          ],
          Row(
            children: [
              Expanded(
                child: _photoButton(
                  Icons.photo_camera_outlined,
                  _photo == null ? 'Take photo' : 'Retake',
                  sending ? null : () => _pickPhoto(ImageSource.camera),
                ),
              ),
              const Gap(12),
              Expanded(
                child: _photoButton(
                  Icons.photo_library_outlined,
                  'From gallery',
                  sending ? null : () => _pickPhoto(ImageSource.gallery),
                ),
              ),
            ],
          ),
          if (_photoError != null) ...[
            const Gap(8),
            _inlineError(_photoError!),
          ],
          if (state.errorMessage != null) ...[
            const Gap(16),
            _notice(
              icon: Icons.error_outline,
              color: context.colors.errorText,
              text: state.errorMessage!,
            ),
          ],
          const Gap(24),
          SizedBox(
            height: 50,
            child: ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: context.colors.accent,
                foregroundColor: context.colors.onAccent,
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(Corners.c10),
                ),
              ),
              onPressed: sending ? null : _send,
              child: sending
                  ? SizedBox.square(
                      dimension: 22,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: context.colors.onAccent,
                      ),
                    )
                  : Text(
                      'Send',
                      style: TextStyles.btnStyle.copyWith(
                        fontSize: FontSizes.s16,
                      ),
                    ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _label(String text) => Text(
    text,
    style: TextStyles.t1.copyWith(
      fontSize: FontSizes.s16,
      fontWeight: FontWeight.w600,
      color: context.colors.textPrimary,
    ),
  );

  Widget _photoButton(IconData icon, String label, VoidCallback? onTap) {
    return OutlinedButton.icon(
      onPressed: onTap,
      icon: Icon(icon, size: 20),
      label: Text(label),
      style: OutlinedButton.styleFrom(
        minimumSize: const Size.fromHeight(48),
        foregroundColor: context.colors.accent,
        side: BorderSide(color: context.colors.divider),
        textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Corners.c10),
        ),
      ),
    );
  }

  Widget _inlineError(String text) => Text(
    text,
    style: TextStyles.t2.copyWith(
      fontSize: FontSizes.s14,
      color: context.colors.errorText,
    ),
  );

  Widget _notice({
    required IconData icon,
    required Color color,
    required String text,
  }) {
    return Semantics(
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(Corners.c10),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 20, color: color),
            const Gap(8),
            Expanded(
              child: Text(
                text,
                style: TextStyles.t2.copyWith(
                  fontSize: FontSizes.s16,
                  color: context.colors.textPrimary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
