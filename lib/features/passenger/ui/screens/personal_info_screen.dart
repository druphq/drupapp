import 'dart:io';
import 'package:drup/core/permissions/camera_permission.dart';
import 'package:drup/core/widgets/custom_button.dart';
import 'package:drup/di/notifiers.dart';
import 'package:drup/features/drivers/provider/driver_notifier.dart';
import 'package:drup/router/app_routes.dart';
import 'package:drup/theme/app_style.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gap/gap.dart';
import 'package:image_picker/image_picker.dart';
import '../../../auth/provider/auth_notifier.dart';
import 'package:drup/utils/extension.dart';

class PersonalInfoScreen extends ConsumerStatefulWidget {
  const PersonalInfoScreen({super.key});

  @override
  ConsumerState<PersonalInfoScreen> createState() => _PersonalInfoScreenState();
}

class _PersonalInfoScreenState extends ConsumerState<PersonalInfoScreen> {
  late TextEditingController _firstNameController;
  late TextEditingController _lastNameController;
  late TextEditingController _emailController;
  late TextEditingController _phoneController;
  bool _isEditing = false;
  bool _isUploadingPhoto = false;
  File? _pickedPhoto;
  final ImagePicker _picker = ImagePicker();

  @override
  void initState() {
    super.initState();
    final user = ref.read(userNotifierProvider).user;
    _firstNameController = TextEditingController(text: user?.firstName ?? '');
    _lastNameController = TextEditingController(text: user?.lastName ?? '');
    _emailController = TextEditingController(text: user?.email ?? '');
    _phoneController = TextEditingController(text: user?.phone ?? '');
  }

  @override
  void dispose() {
    _firstNameController.dispose();
    _lastNameController.dispose();
    _emailController.dispose();
    _phoneController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final userState = ref.watch(userNotifierProvider);
    final user = userState.user;

    return Scaffold(
      appBar: AppBar(
        elevation: 0,
        centerTitle: true,
        title: Text(
          'Personal Info',
          style: TextStyles.t1.copyWith(
            fontSize: 20,
            fontWeight: FontWeight.w600,
          ),
        ),
        actions: [
          if (!_isEditing)
            TextButton(
              onPressed: () => setState(() => _isEditing = true),
              child: Text(
                'Edit',
                style: TextStyles.t2.copyWith(
                  color: context.colors.accent,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Profile Image Section
            Center(
              child: Stack(
                children: [
                  Container(
                    width: 100,
                    height: 100,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: context.colors.accent.withOpacity(0.1),
                      border: Border.all(color: context.colors.accent, width: 3),
                      image: _pickedPhoto != null
                          ? DecorationImage(
                              image: FileImage(_pickedPhoto!),
                              fit: BoxFit.cover,
                            )
                          : user?.profileImage != null
                          ? DecorationImage(
                              image: NetworkImage(user!.profileImage!),
                              fit: BoxFit.cover,
                            )
                          : null,
                    ),
                    child: _pickedPhoto == null && user?.profileImage == null
                        ? Icon(
                            Icons.person,
                            size: 50,
                            color: context.colors.accent,
                          )
                        : null,
                  ),
                  if (_isEditing)
                    Positioned(
                      bottom: 0,
                      right: 0,
                      child: GestureDetector(
                        onTap: _pickPhoto,
                        child: Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: context.colors.accent,
                            shape: BoxShape.circle,
                          ),
                          child: _isUploadingPhoto
                              ? SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: context.colors.onAccent,
                                  ),
                                )
                              : Icon(
                                  Icons.camera_alt,
                                  size: 18,
                                  color: context.colors.onAccent,
                                ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const Gap(32),

            // Form Fields
            Container(
              padding: const EdgeInsets.all(20),
              child: Column(
                children: [
                  _buildTextField(
                    label: 'First Name',
                    controller: _firstNameController,
                    enabled: _isEditing,
                  ),
                  const Gap(16),
                  _buildTextField(
                    label: 'Last Name',
                    controller: _lastNameController,
                    enabled: _isEditing,
                  ),
                  const Gap(16),
                  _buildTextField(
                    label: 'Email',
                    controller: _emailController,
                    enabled: _isEditing,
                    keyboardType: TextInputType.emailAddress,
                    suffix: user?.isEmailVerified == true
                        ? Icon(
                            Icons.verified,
                            color: context.colors.success,
                            size: 20,
                          )
                        : TextButton(
                            onPressed: _sendVerificationEmail,
                            child: Text(
                              'Verify',
                              style: TextStyles.t2.copyWith(
                                color: context.colors.warningText,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                  ),
                  const Gap(16),
                  _buildTextField(
                    label: 'Phone Number',
                    controller: _phoneController,
                    enabled: false, // Phone cannot be changed
                    keyboardType: TextInputType.phone,
                    suffix: user?.isPhoneVerified == true
                        ? Icon(
                            Icons.verified,
                            color: context.colors.success,
                            size: 20,
                          )
                        : null,
                  ),
                ],
              ),
            ),
            const Gap(24),

            // Save Button
            if (_isEditing)
              CustomButton(text: 'Save Changes', onPressed: _saveChanges),
            const Gap(32),
          ],
        ),
      ),
    );
  }

  Widget _buildTextField({
    required String label,
    required TextEditingController controller,
    required bool enabled,
    TextInputType? keyboardType,
    Widget? suffix,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyles.t2.copyWith(
            fontSize: 14,
            color: context.colors.textSecondary,
          ),
        ),
        const Gap(8),
        TextFormField(
          controller: controller,
          enabled: enabled,
          keyboardType: keyboardType,
          style: TextStyles.t1.copyWith(fontSize: 16),
          decoration: InputDecoration(
            filled: true,
            fillColor: enabled ? context.colors.surfaceMuted : context.colors.surfaceMuted,
            suffixIcon: suffix,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide.none,
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide(color: context.colors.divider),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide(color: context.colors.accent),
            ),
            disabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide.none,
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _pickPhoto() async {
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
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
    if (source == null || !mounted) return;
    if (source == ImageSource.camera &&
        !await ensureCamera(
          context,
          line: 'Drup needs your camera to take your profile photo.',
        )) {
      return;
    }

    final XFile? picked = await _picker.pickImage(
      source: source,
      maxWidth: 1024,
      maxHeight: 1024,
      imageQuality: 85,
    );
    if (picked == null) return;

    setState(() => _pickedPhoto = File(picked.path));
  }

  void _showResult(String message, {required bool ok}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: ok ? context.colors.success : context.colors.error,
      ),
    );
  }

  /// Ask the server to email a new code, then open the screen to enter it.
  Future<void> _sendVerificationEmail() async {
    final email = _emailController.text.trim();
    if (email.isEmpty) {
      _showResult('Please add your email first.', ok: false);
      return;
    }
    final notifier = ref.read(userNotifierProvider.notifier);
    final sent = await notifier.resendEmailVerification();
    if (!mounted) return;
    if (sent) {
      _showResult('We sent a code to $email.', ok: true);
      context.push(AppRoutes.emailVerificationRoute, extra: {'email': email});
    } else {
      _showResult(
        ref.read(userNotifierProvider).errorMessage ??
            "We couldn't send the code. Please try again.",
        ok: false,
      );
    }
  }

  Future<void> _saveChanges() async {
    final notifier = ref.read(userNotifierProvider.notifier);
    final user = ref.read(userNotifierProvider).user;
    final firstName = _firstNameController.text.trim();
    final lastName = _lastNameController.text.trim();
    final email = _emailController.text.trim();

    final detailsChanged =
        firstName != (user?.firstName ?? '') ||
        lastName != (user?.lastName ?? '') ||
        email != (user?.email ?? '');
    if (!detailsChanged && _pickedPhoto == null) {
      setState(() => _isEditing = false);
      return;
    }

    setState(() => _isUploadingPhoto = true);
    var ok = true;
    String? problem;

    if (detailsChanged) {
      ok = await notifier.updateProfileInfo(
        firstName: firstName,
        lastName: lastName,
        email: email.isEmpty ? null : email,
      );
      if (!ok) problem = ref.read(userNotifierProvider).errorMessage;
    }

    // Drivers keep their photo on the driver profile
    if (ok && _pickedPhoto != null) {
      final isDriver = ref.read(isDriverProvider);
      ok = isDriver
          ? await ref
                .read(driverNotifierProvider.notifier)
                .uploadProfilePhoto(_pickedPhoto!)
          : await notifier.uploadPhoto(_pickedPhoto!);
      if (!ok) {
        problem = isDriver
            ? ref.read(driverNotifierProvider).errorMessage
            : ref.read(userNotifierProvider).errorMessage;
      }
    }

    if (!mounted) return;
    setState(() {
      _isUploadingPhoto = false;
      // Stay in edit mode after a failure so nothing typed is lost
      _isEditing = !ok;
      if (ok) _pickedPhoto = null;
    });
    _showResult(
      ok
          ? 'Your profile has been updated.'
          : problem ?? "We couldn't save your changes. Please try again.",
      ok: ok,
    );
  }
}
