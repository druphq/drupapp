import 'package:drup/core/widgets/permission_explainer_sheet.dart';
import 'package:drup/resources/app_assets.dart';
import 'package:drup/theme/app_style.dart';
import 'package:drup/utils/extension.dart';
import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';

/// Makes sure the app may use the camera before taking a photo: a short
/// explainer first, then the phone's own prompt, and after a refusal for
/// good a plain hint with Open Settings (drupapp spec 0012, AC-42). Returns
/// true only when granted.
///
/// The app declares the camera permission for chat photos, so every screen
/// that opens the camera must ask through this first: without it the
/// picker shows the bare system prompt and fails on a refusal.
///
/// [line] says why, e.g. "Drup needs your camera to send photos and videos."
Future<bool> ensureCamera(BuildContext context, {required String line}) async {
  try {
    var status = await Permission.camera.status;
    if (status.isGranted) return true;
    if (!status.isPermanentlyDenied) {
      if (!context.mounted) return false;
      final allowed = await showPermissionExplainer(
        context,
        icon: AppAssets.infoIcon,
        title: 'Allow your camera',
        line: line,
      );
      if (!allowed) return false;
      status = await Permission.camera.request();
      if (status.isGranted) return true;
      if (!status.isPermanentlyDenied) return false;
    }
    if (context.mounted) await _showCameraBlocked(context);
    return false;
  } catch (e) {
    debugPrint('Camera permission check failed: $e');
    return false;
  }
}

Future<void> _showCameraBlocked(BuildContext context) {
  final colors = context.colors;
  return showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: colors.surface,
      content: Text(
        "Drup can't use your camera. Turn it on in Settings to take photos.",
        style: TextStyles.t2.copyWith(color: colors.textPrimary),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(),
          child: const Text('Not now'),
        ),
        TextButton(
          onPressed: () {
            Navigator.of(ctx).pop();
            openAppSettings();
          },
          child: const Text('Open Settings'),
        ),
      ],
    ),
  );
}
