import 'package:drup/core/widgets/permission_explainer_sheet.dart';
import 'package:drup/resources/app_assets.dart';
import 'package:drup/theme/app_style.dart';
import 'package:drup/utils/extension.dart';
import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Makes sure the app may use the microphone before a call (spec 0009, AC-5):
/// a short explainer first, then the phone's own prompt. When it is refused,
/// explains how to turn it on in Settings. Returns true only when granted.
///
/// [otherPerson] completes "so you can talk to …", e.g. "your driver".
Future<bool> ensureMicrophone(
  BuildContext context, {
  required String otherPerson,
}) => ensureMicrophoneFor(
  context,
  line: 'Drup needs your microphone so you can talk to $otherPerson.',
  blocked:
      "Drup can't use your microphone. Turn it on in Settings to make calls.",
  hintAfterAnyRefusal: true,
);

/// The same check with its own words: [line] in the explainer, [blocked]
/// in the Open Settings hint (drupapp spec 0012, AC-42, for voice notes). The
/// hint shows only once the microphone was refused for good; an ordinary
/// refusal just returns false. Calls ([hintAfterAnyRefusal]) show it after
/// any refusal (spec 0009, AC-5).
Future<bool> ensureMicrophoneFor(
  BuildContext context, {
  required String line,
  required String blocked,
  bool hintAfterAnyRefusal = false,
}) async {
  var status = await Permission.microphone.status;
  if (status.isGranted) return true;

  if (!status.isPermanentlyDenied) {
    if (!context.mounted) return false;
    final allowed = await showPermissionExplainer(
      context,
      icon: AppAssets.supportIcon,
      title: 'Allow your microphone',
      line: line,
    );
    if (!allowed) return false;
    status = await Permission.microphone.request();
    if (status.isGranted) return true;
    if (!hintAfterAnyRefusal && !status.isPermanentlyDenied) return false;
  }

  if (context.mounted) await _showMicrophoneBlocked(context, blocked);
  return false;
}

/// The Bluetooth permission for playing calls through a car or headset
/// (spec 0009, AC-15), asked the first time Audio output opens: a short
/// explainer, then the phone's prompt. Never asked again after a refusal;
/// true only when granted (always on Android 11 and older).
Future<bool> ensureBluetoothForCalls(BuildContext context) async {
  try {
    var status = await Permission.bluetoothConnect.status;
    if (status.isGranted) return true;
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool(_bluetoothAskedKey) == true ||
        status.isPermanentlyDenied) {
      return false;
    }
    await prefs.setBool(_bluetoothAskedKey, true);
    if (!context.mounted) return false;
    final allowed = await showPermissionExplainer(
      context,
      icon: AppAssets.supportIcon,
      title: 'Use your car or headset',
      line:
          'Drup needs Bluetooth so you can hear the call in your car or headset.',
    );
    if (!allowed) return false;
    status = await Permission.bluetoothConnect.request();
    return status.isGranted;
  } catch (_) {
    return false;
  }
}

const _bluetoothAskedKey = 'app_call_bluetooth_asked';

Future<void> _showMicrophoneBlocked(BuildContext context, String words) {
  final colors = context.colors;
  return showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: colors.surface,
      content: Text(
        words,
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
