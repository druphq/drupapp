import 'dart:async';
import 'dart:ui' as ui;

import 'package:drup/core/permissions/camera_permission.dart';
import 'package:drup/core/animation/reduce_motion.dart';
import 'package:drup/core/widgets/permission_explainer_sheet.dart';
import 'package:drup/features/chat/model/chat.dart';
import 'package:drup/resources/app_assets.dart';
import 'package:drup/theme/app_style.dart';
import 'package:drup/theme/fixed_colors.dart';
import 'package:drup/utils/extension.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:geocoding/geocoding.dart';
import 'package:geolocator/geolocator.dart';
import 'package:image_picker/image_picker.dart';
import 'package:permission_handler/permission_handler.dart';

/// What the attach button offers (drupapp spec 0012, AC-14, AC-16, AC-17).
enum ChatAttachChoice { camera, video, gallery, location }

/// The longest side of a photo after the phone shrinks it (AC-14).
const chatPhotoMaxSide = 1600.0;

/// The attach sheet: a photo or a video from the camera, a photo or video
/// from the gallery, and Location, each a big target.
Future<ChatAttachChoice?> showChatAttachSheet(BuildContext context) {
  final colors = context.colors;
  final reduce = prefersLessMotion(context);
  return showModalBottomSheet<ChatAttachChoice>(
    context: context,
    backgroundColor: colors.surface,
    sheetAnimationStyle: AnimationStyle(
      curve: Curves.easeOut,
      reverseCurve: Curves.easeIn,
      duration: reduce ? Duration.zero : const Duration(milliseconds: 220),
      reverseDuration: reduce
          ? Duration.zero
          : const Duration(milliseconds: 180),
    ),
    builder: (ctx) {
      Widget option(ChatAttachChoice choice, IconData icon, String label) =>
          ListTile(
            minTileHeight: 56,
            leading: Icon(icon, color: colors.accent),
            title: Text(
              label,
              style: TextStyles.t2.copyWith(
                fontSize: 16,
                color: colors.textPrimary,
              ),
            ),
            onTap: () => Navigator.of(ctx).pop(choice),
          );
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              option(
                ChatAttachChoice.camera,
                Icons.photo_camera_outlined,
                'Take a photo',
              ),
              option(
                ChatAttachChoice.video,
                Icons.videocam_outlined,
                'Record a video',
              ),
              option(
                ChatAttachChoice.gallery,
                Icons.photo_library_outlined,
                'Photo or video from your gallery',
              ),
              option(
                ChatAttachChoice.location,
                Icons.location_on_outlined,
                'Location',
              ),
            ],
          ),
        ),
      );
    },
  );
}

/// A photo picked and shrunk on this phone, ready to send.
typedef ChatPickedPhoto = ({String path, int? width, int? height});

/// Take or choose a photo, shrunk to at most 1600 px on its long side as
/// JPEG (AC-14). The camera asks through an explainer first (AC-42); the
/// gallery uses the phone's photo picker, which needs no permission. Null
/// when the person backs out or refuses.
Future<ChatPickedPhoto?> pickChatPhoto(
  BuildContext context,
  ChatAttachChoice choice, {
  ImagePicker? picker,
}) async {
  final fromCamera = choice == ChatAttachChoice.camera;
  if (fromCamera &&
      !await ensureCamera(
        context,
        line: 'Drup needs your camera to send photos and videos.',
      )) {
    return null;
  }
  try {
    final file = await (picker ?? ImagePicker()).pickImage(
      source: fromCamera ? ImageSource.camera : ImageSource.gallery,
      maxWidth: chatPhotoMaxSide,
      maxHeight: chatPhotoMaxSide,
      imageQuality: 80,
      requestFullMetadata: false,
    );
    if (file == null) return null;
    final size = await _imageSize(await file.readAsBytes());
    return (path: file.path, width: size?.$1, height: size?.$2);
  } on PlatformException catch (e) {
    debugPrint('Picking a photo failed: ${e.code}');
    if (context.mounted) {
      _snack(context, "We couldn't open your photos. Please try again.");
    }
    return null;
  }
}

Future<(int, int)?> _imageSize(Uint8List bytes) async {
  try {
    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    final descriptor = await ui.ImageDescriptor.encoded(buffer);
    final size = (descriptor.width, descriptor.height);
    descriptor.dispose();
    buffer.dispose();
    return size;
  } catch (_) {
    return null;
  }
}

/// The phone's current position with an address label, after asking for
/// location through an explainer (AC-17, AC-42). The label falls back to
/// "Shared location" when no address is found. Null when refused or when
/// the position can't be had.
Future<ChatLocation?> findChatLocation(BuildContext context) async {
  if (!await _ensure(context, _locationAsk)) return null;
  try {
    final position = await Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.high,
        timeLimit: Duration(seconds: 15),
      ),
    );
    var label = chatLocationFallbackLabel;
    try {
      final places = await placemarkFromCoordinates(
        position.latitude,
        position.longitude,
      ).timeout(const Duration(seconds: 6));
      final words = places.isEmpty ? '' : _placeLabel(places.first);
      if (words.isNotEmpty) label = words;
    } catch (_) {
      // No address: the fallback label stands.
    }
    return ChatLocation(
      lat: position.latitude,
      lng: position.longitude,
      label: label,
    );
  } catch (e) {
    debugPrint('Finding the position failed: $e');
    if (context.mounted) {
      _snack(
        context,
        "We couldn't find where you are. Check that location is on and try again.",
      );
    }
    return null;
  }
}

String _placeLabel(Placemark p) {
  final parts = <String>[];
  for (final part in [
    p.name,
    p.street,
    p.subLocality,
    p.locality,
    p.administrativeArea,
  ]) {
    final words = part?.trim() ?? '';
    if (words.isEmpty || parts.contains(words)) continue;
    // A bare plus code ("6FR5+2X") says nothing to a person.
    if (RegExp(r'^[0-9A-Z]{4}\+[0-9A-Z]{2,}$').hasMatch(words)) continue;
    parts.add(words);
    if (parts.length == 3) break;
  }
  return parts.join(', ');
}

/// Ask before sending a pin: where it is, and Send location (AC-17).
Future<bool> confirmChatLocation(BuildContext context, ChatLocation location) {
  final colors = context.colors;
  return showModalBottomSheet<bool>(
    context: context,
    backgroundColor: colors.surface,
    builder: (ctx) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Send your current location?',
              style: TextStyles.t1.copyWith(color: colors.textPrimary),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Icon(Icons.location_on, color: colors.error),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    location.label,
                    style: TextStyles.t2.copyWith(
                      fontSize: 16,
                      fontWeight: FontWeight.w400,
                      color: colors.textPrimary,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),
            SizedBox(
              height: 52,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: colors.accent,
                  foregroundColor: colors.onAccent,
                ),
                onPressed: () => Navigator.of(ctx).pop(true),
                icon: const Icon(Icons.send_rounded),
                label: const Text('Send location'),
              ),
            ),
            const SizedBox(height: 4),
            SizedBox(
              height: 48,
              child: TextButton(
                onPressed: () => Navigator.of(ctx).pop(false),
                child: const Text('Cancel'),
              ),
            ),
          ],
        ),
      ),
    ),
  ).then((sent) => sent == true);
}

/// A full screen preview of the picked photo with a caption box and Send
/// (AC-14). Pops with the caption on Send, null on back.
class ChatPhotoSendScreen extends StatefulWidget {
  const ChatPhotoSendScreen({super.key, required this.image});

  final ImageProvider image;

  @override
  State<ChatPhotoSendScreen> createState() => _ChatPhotoSendScreenState();
}

class _ChatPhotoSendScreenState extends State<ChatPhotoSendScreen> {
  final _caption = TextEditingController();

  @override
  void dispose() {
    _caption.dispose();
    super.dispose();
  }

  void _send() => Navigator.of(context).pop(_caption.text.trim());

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Scaffold(
      backgroundColor: FixedColors.photoBackdrop,
      appBar: AppBar(
        backgroundColor: FixedColors.photoBackdrop,
        foregroundColor: FixedColors.white,
        title: const Text('Send photo'),
      ),
      body: Column(
        children: [
          Expanded(
            child: InteractiveViewer(
              maxScale: 4,
              child: Center(
                child: Image(image: widget.image, fit: BoxFit.contain),
              ),
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: TextField(
                      controller: _caption,
                      minLines: 1,
                      maxLines: 4,
                      textCapitalization: TextCapitalization.sentences,
                      inputFormatters: [
                        LengthLimitingTextInputFormatter(chatCaptionMaxLength),
                      ],
                      style: TextStyles.t2.copyWith(
                        fontSize: 16,
                        fontWeight: FontWeight.w400,
                        color: FixedColors.white,
                      ),
                      decoration: InputDecoration(
                        hintText: 'Add a caption',
                        hintStyle: TextStyles.t2.copyWith(
                          fontSize: 16,
                          fontWeight: FontWeight.w400,
                          color: FixedColors.onPhotoHint,
                        ),
                        filled: true,
                        fillColor: FixedColors.onPhotoField,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 12,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(24),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  IconButton.filled(
                    tooltip: 'Send',
                    constraints: const BoxConstraints.tightFor(
                      width: 52,
                      height: 52,
                    ),
                    style: IconButton.styleFrom(
                      backgroundColor: colors.accent,
                      foregroundColor: colors.onAccent,
                    ),
                    onPressed: _send,
                    icon: const Icon(Icons.send_rounded, size: 24),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

typedef _Ask = ({
  Permission permission,
  String icon,
  String title,
  String line,
  String blocked,
});

const _locationAsk = (
  permission: Permission.locationWhenInUse,
  icon: AppAssets.pinIcon,
  title: 'Share where you are',
  line: 'Drup needs your location to share where you are.',
  blocked:
      "Drup can't use your location. Turn it on in Settings to share where you are.",
);

/// The explainer, then the phone's own prompt (AC-42). True only when
/// granted. After a refusal for good, a plain hint with Open Settings.
Future<bool> _ensure(BuildContext context, _Ask ask) async {
  var status = await ask.permission.status;
  if (status.isGranted || status.isLimited) return true;
  if (!status.isPermanentlyDenied) {
    if (!context.mounted) return false;
    final allowed = await showPermissionExplainer(
      context,
      icon: ask.icon,
      title: ask.title,
      line: ask.line,
    );
    if (!allowed) return false;
    status = await ask.permission.request();
    if (status.isGranted || status.isLimited) return true;
    if (!status.isPermanentlyDenied) return false;
  }
  if (context.mounted) await _showBlocked(context, ask.blocked);
  return false;
}

Future<void> _showBlocked(BuildContext context, String words) {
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

void _snack(BuildContext context, String words) {
  ScaffoldMessenger.maybeOf(
    context,
  )?.showSnackBar(SnackBar(content: Text(words)));
}
