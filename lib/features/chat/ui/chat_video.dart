import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:drup/core/animation/reduce_motion.dart';
import 'package:drup/core/permissions/camera_permission.dart';
import 'package:drup/features/calls/service/microphone_permission.dart';
import 'package:drup/features/chat/model/chat.dart';
import 'package:drup/theme/app_style.dart';
import 'package:drup/theme/fixed_colors.dart';
import 'package:drup/utils/extension.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:video_compress/video_compress.dart';
import 'package:video_player/video_player.dart';

/// The longest video (drupapp spec 0012, AC-16).
const chatVideoMaxMs = 30 * 1000;

/// A video is refused once it rounds to more than 30 seconds, so a camera
/// that stops a moment past 30 s still sends; the server allows a little
/// more again.
const chatVideoRefuseFromMs = chatVideoMaxMs + 500;

/// The biggest video the server takes, after shrinking (AC-16).
const chatVideoMaxBytes = 25 * 1024 * 1024;

/// The biggest preview image the server takes (AC-16).
const chatVideoThumbMaxBytes = 1024 * 1024;

const chatVideoTooLong = 'Videos can be up to 30 seconds.';
const chatVideoTooBig =
    'That video is too big to send, even after shrinking. Videos can be up to 25 MB.';
const chatVideoUnreadable =
    "We couldn't read that video. Please choose another one.";
const chatNotPhotoOrVideo =
    "That file isn't a photo or a video. Please choose another one.";

/// A video picked or recorded on this phone, before it is shrunk.
sealed class ChatPicked {
  const ChatPicked();
}

class ChatPickedPhotoFile extends ChatPicked {
  const ChatPickedPhotoFile(this.path, {this.width, this.height});
  final String path;
  final int? width;
  final int? height;
}

class ChatPickedVideoFile extends ChatPicked {
  const ChatPickedVideoFile(this.path, {required this.durationMs});
  final String path;
  final int durationMs;
}

/// A video shrunk on this phone with its preview image, ready to send.
class ChatPreparedVideo {
  const ChatPreparedVideo({
    required this.path,
    required this.thumbPath,
    required this.durationMs,
    this.width,
    this.height,
  });

  final String path;

  /// Null when no preview could be made; the video still sends.
  final String? thumbPath;
  final int durationMs;

  /// The preview image's size, so the bubble has the shape people see.
  final int? width;
  final int? height;
}

/// The phone's video tools (AC-16): read a length, shrink to about 720p,
/// make a preview image. Fakeable in tests.
abstract class ChatVideoTools {
  /// The video's length in milliseconds; null when it can't be read.
  Future<int?> durationMs(String path);

  /// Shrink to about 720p. [onProgress] hears from 0 to 1. Null when
  /// cancelled or when it failed.
  Future<({String path, int sizeBytes, int? durationMs})?> shrink(
    String path, {
    void Function(double progress)? onProgress,
  });

  /// Stop a shrink in progress.
  Future<void> cancel();

  /// A JPEG preview from the video at [quality] (1 to 100); null on failure.
  Future<String?> thumbnail(String path, {required int quality});
}

/// [ChatVideoTools] on `video_compress`.
class VideoCompressTools implements ChatVideoTools {
  @override
  Future<int?> durationMs(String path) async {
    try {
      final info = await VideoCompress.getMediaInfo(path);
      final ms = info.duration;
      return ms == null || ms <= 0 ? null : ms.round();
    } catch (e) {
      debugPrint('Reading a video failed: $e');
      return null;
    }
  }

  @override
  Future<({String path, int sizeBytes, int? durationMs})?> shrink(
    String path, {
    void Function(double progress)? onProgress,
  }) async {
    final subscription = VideoCompress.compressProgress$.subscribe((p) {
      onProgress?.call((p / 100).clamp(0.0, 1.0));
    });
    try {
      final info = await VideoCompress.compressVideo(
        path,
        quality: VideoQuality.Res1280x720Quality,
        includeAudio: true,
      );
      final out = info?.path;
      if (info == null || info.isCancel == true || out == null) return null;
      final size = info.filesize ?? await File(out).length();
      return (path: out, sizeBytes: size, durationMs: info.duration?.round());
    } catch (e) {
      debugPrint('Shrinking a video failed: $e');
      return null;
    } finally {
      subscription.unsubscribe();
    }
  }

  @override
  Future<void> cancel() async {
    try {
      await VideoCompress.cancelCompression();
    } catch (_) {}
  }

  @override
  Future<String?> thumbnail(String path, {required int quality}) async {
    try {
      final file = await VideoCompress.getFileThumbnail(path, quality: quality);
      return await file.exists() ? file.path : null;
    } catch (e) {
      debugPrint('Making a video preview failed: $e');
      return null;
    }
  }
}

final chatVideoToolsProvider = Provider<ChatVideoTools>(
  (ref) => VideoCompressTools(),
);

/// Too long to send? It rounds to more than 30 seconds (AC-16).
bool chatVideoTooLongFor(int durationMs) => durationMs >= chatVideoRefuseFromMs;

bool _looksLikeVideo(XFile file) {
  final mime = file.mimeType?.toLowerCase() ?? '';
  if (mime.startsWith('video/')) return true;
  if (mime.startsWith('image/')) return false;
  final name = file.path.toLowerCase();
  return const [
    '.mp4',
    '.mov',
    '.3gp',
    '.mkv',
    '.webm',
    '.m4v',
  ].any(name.endsWith);
}

bool _looksLikeImage(XFile file) {
  final mime = file.mimeType?.toLowerCase() ?? '';
  if (mime.startsWith('image/')) return true;
  final name = file.path.toLowerCase();
  return const [
    '.jpg',
    '.jpeg',
    '.png',
    '.webp',
    '.heic',
    '.heif',
  ].any(name.endsWith);
}

/// Choose a photo or a video from the phone's picker (AC-14, AC-16). A
/// photo comes back shrunk to [maxSide] as JPEG; a video comes back as it
/// is, with its length, and is refused in plain words when it is over 30
/// seconds. Anything else (the phone's file picker also offers documents
/// and audio) is refused in plain words. Null when the person backs out or
/// the file can't be used.
Future<ChatPicked?> pickChatGallery(
  BuildContext context, {
  required double maxSide,
  ImagePicker? picker,
  ChatVideoTools? tools,
}) async {
  try {
    final file = await (picker ?? ImagePicker()).pickMedia(
      maxWidth: maxSide,
      maxHeight: maxSide,
      imageQuality: 80,
      requestFullMetadata: false,
    );
    if (file == null || !context.mounted) return null;
    if (_looksLikeVideo(file)) {
      return await _checkedVideo(
        context,
        file.path,
        tools ?? VideoCompressTools(),
      );
    }
    final size = await _imageSize(await file.readAsBytes());
    if (size == null && !_looksLikeImage(file)) {
      // The phone's file picker also offers documents and audio.
      if (context.mounted) _snack(context, chatNotPhotoOrVideo);
      return null;
    }
    return ChatPickedPhotoFile(file.path, width: size?.$1, height: size?.$2);
  } on PlatformException catch (e) {
    debugPrint('Picking from the gallery failed: ${e.code}');
    if (context.mounted) {
      _snack(context, "We couldn't open your photos. Please try again.");
    }
    return null;
  }
}

/// Record a video with the phone's camera, stopping at 30 seconds (AC-16).
/// The camera, then the microphone, are each asked for through their own
/// explainer first (AC-42). Null when refused, backed out, or too long.
Future<ChatPickedVideoFile?> recordChatVideo(
  BuildContext context, {
  ImagePicker? picker,
  ChatVideoTools? tools,
}) async {
  if (!await ensureCamera(
    context,
    line: 'Drup needs your camera to send photos and videos.',
  )) {
    return null;
  }
  if (!context.mounted) return null;
  if (!await ensureMicrophoneFor(
    context,
    line: 'Drup needs your microphone to record sound with your videos.',
    blocked:
        "Drup can't use your microphone. Turn it on in Settings to record videos with sound.",
  )) {
    return null;
  }
  try {
    final file = await (picker ?? ImagePicker()).pickVideo(
      source: ImageSource.camera,
      maxDuration: const Duration(milliseconds: chatVideoMaxMs),
    );
    if (file == null || !context.mounted) return null;
    return await _checkedVideo(
      context,
      file.path,
      tools ?? VideoCompressTools(),
    );
  } on PlatformException catch (e) {
    debugPrint('Recording a video failed: ${e.code}');
    if (context.mounted) {
      _snack(context, "We couldn't open your camera. Please try again.");
    }
    return null;
  }
}

Future<ChatPickedVideoFile?> _checkedVideo(
  BuildContext context,
  String path,
  ChatVideoTools tools,
) async {
  final ms = await tools.durationMs(path);
  final refusal = ms == null
      ? chatVideoUnreadable
      : chatVideoTooLongFor(ms)
      ? chatVideoTooLong
      : null;
  if (refusal != null) unawaited(_dropPickerCopy(path));
  if (!context.mounted) return null;
  if (refusal != null || ms == null) {
    if (refusal != null) _snack(context, refusal);
    return null;
  }
  return ChatPickedVideoFile(path, durationMs: ms);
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

/// Shrink a video to about 720p and make its preview image (AC-16): the
/// preview is a JPEG under 1 MB, made again at a lower quality when the
/// first one is too big, and left out when it still is. Plain words when
/// the video can't be used.
Future<({ChatPreparedVideo? video, String? error})> prepareChatVideo(
  ChatVideoTools tools,
  ChatPickedVideoFile picked, {
  void Function(double progress)? onProgress,
}) async {
  final shrunk = await tools.shrink(picked.path, onProgress: onProgress);
  if (shrunk == null) return (video: null, error: null);
  if (shrunk.sizeBytes > chatVideoMaxBytes) {
    await _delete(shrunk.path);
    return (video: null, error: chatVideoTooBig);
  }
  final durationMs = shrunk.durationMs ?? picked.durationMs;
  if (chatVideoTooLongFor(durationMs)) {
    await _delete(shrunk.path);
    return (video: null, error: chatVideoTooLong);
  }
  String? thumb;
  for (final quality in const [70, 40]) {
    final made = await tools.thumbnail(shrunk.path, quality: quality);
    if (made == null) break;
    if (await File(made).length() <= chatVideoThumbMaxBytes) {
      thumb = made;
      break;
    }
    await _delete(made);
  }
  final size = thumb == null
      ? null
      : await _imageSize(await File(thumb).readAsBytes());
  return (
    video: ChatPreparedVideo(
      path: shrunk.path,
      thumbPath: thumb,
      durationMs: durationMs,
      width: size?.$1,
      height: size?.$2,
    ),
    error: null,
  );
}

Future<void> _delete(String? path) async {
  if (path == null) return;
  try {
    await File(path).delete();
  } catch (_) {}
}

/// The picker leaves its own copy of a picked or recorded video in the
/// app's cache (a 30 second clip can be 30 MB or more). Once the video is
/// shrunk and sent, or given up, that copy goes, but only from the app's own
/// cache folder, never the person's gallery.
Future<void> _dropPickerCopy(String path) async {
  try {
    final cache = (await getTemporaryDirectory()).path;
    if (!path.startsWith('$cache/')) return;
    await File(path).delete();
  } catch (_) {}
}

/// What the video send screen hands back on Send.
typedef ChatVideoToSend = ({ChatPreparedVideo video, String caption});

/// The video send screen (AC-16): it shrinks the video with a progress
/// ring, then plays a preview with a caption box and Send. Back stops the
/// shrinking and throws the copies away. Pops with the video and caption
/// on Send, null otherwise.
class ChatVideoSendScreen extends ConsumerStatefulWidget {
  const ChatVideoSendScreen({super.key, required this.picked});

  final ChatPickedVideoFile picked;

  @override
  ConsumerState<ChatVideoSendScreen> createState() =>
      _ChatVideoSendScreenState();
}

class _ChatVideoSendScreenState extends ConsumerState<ChatVideoSendScreen> {
  final _caption = TextEditingController();
  late final ChatVideoTools _tools;
  double _progress = 0;
  ChatPreparedVideo? _video;
  String? _error;
  VideoPlayerController? _player;
  bool _sent = false;
  bool _closed = false;

  @override
  void initState() {
    super.initState();
    _tools = ref.read(chatVideoToolsProvider);
    unawaited(_prepare());
  }

  Future<void> _prepare() async {
    final result = await prepareChatVideo(
      _tools,
      widget.picked,
      onProgress: (p) {
        if (mounted) setState(() => _progress = p);
      },
    );
    final video = result.video;
    if (_closed) {
      // Backed out while it shrank: nothing of it stays.
      await _delete(video?.path);
      await _delete(video?.thumbPath);
      return;
    }
    if (!mounted) return;
    if (video == null) {
      setState(() => _error = result.error ?? chatVideoUnreadable);
      return;
    }
    final player = VideoPlayerController.file(File(video.path));
    setState(() {
      _video = video;
      _player = player;
    });
    try {
      await player.initialize();
      await player.setLooping(true);
      if (mounted) setState(() {});
    } catch (e) {
      debugPrint('Previewing a video failed: $e');
    }
  }

  @override
  void dispose() {
    _closed = true;
    _caption.dispose();
    _player?.dispose();
    unawaited(_dropPickerCopy(widget.picked.path));
    if (_video == null) {
      unawaited(_tools.cancel());
    } else if (!_sent) {
      unawaited(_delete(_video?.path));
      unawaited(_delete(_video?.thumbPath));
    }
    super.dispose();
  }

  void _send() {
    final video = _video;
    if (video == null) return;
    _sent = true;
    Navigator.of(
      context,
    ).pop<ChatVideoToSend>((video: video, caption: _caption.text.trim()));
  }

  void _togglePlay() {
    final player = _player;
    if (player == null || !player.value.isInitialized) return;
    setState(() {
      player.value.isPlaying ? player.pause() : player.play();
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final ready = _video != null;
    return Scaffold(
      backgroundColor: FixedColors.photoBackdrop,
      appBar: AppBar(
        backgroundColor: FixedColors.photoBackdrop,
        foregroundColor: FixedColors.white,
        title: const Text('Send video'),
      ),
      body: Column(
        children: [
          Expanded(child: Center(child: _body())),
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
                    tooltip: ready ? 'Send' : 'Getting the video ready',
                    constraints: const BoxConstraints.tightFor(
                      width: 52,
                      height: 52,
                    ),
                    style: IconButton.styleFrom(
                      backgroundColor: colors.accent,
                      foregroundColor: colors.onAccent,
                      disabledBackgroundColor: FixedColors.onPhotoField,
                      disabledForegroundColor: FixedColors.onPhotoHint,
                    ),
                    onPressed: ready ? _send : null,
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

  Widget _body() {
    final error = _error;
    if (error != null) {
      return Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.error_outline, color: FixedColors.white, size: 40),
            const SizedBox(height: 12),
            Text(
              error,
              textAlign: TextAlign.center,
              style: TextStyles.t2.copyWith(
                fontSize: 16,
                fontWeight: FontWeight.w400,
                color: FixedColors.white,
              ),
            ),
          ],
        ),
      );
    }
    final player = _player;
    if (player == null) {
      final percent = (_progress * 100).round();
      return Semantics(
        liveRegion: true,
        label: 'Getting the video ready, $percent percent',
        child: ExcludeSemantics(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox.square(
                dimension: 56,
                child: CircularProgressIndicator(
                  value: _progress > 0 ? _progress : null,
                  strokeWidth: 4,
                  color: FixedColors.white,
                  backgroundColor: FixedColors.onPhotoTrack,
                ),
              ),
              const SizedBox(height: 16),
              Text(
                'Getting the video ready… $percent%',
                style: TextStyles.t2.copyWith(
                  fontSize: 16,
                  fontWeight: FontWeight.w400,
                  color: FixedColors.white,
                ),
              ),
            ],
          ),
        ),
      );
    }
    final value = player.value;
    if (!value.isInitialized) {
      return const CircularProgressIndicator(color: FixedColors.white);
    }
    final reduce = prefersLessMotion(context);
    return Semantics(
      button: true,
      label: value.isPlaying ? 'Pause the video' : 'Play the video',
      child: GestureDetector(
        onTap: _togglePlay,
        child: AspectRatio(
          aspectRatio: value.aspectRatio,
          child: Stack(
            fit: StackFit.expand,
            children: [
              VideoPlayer(player),
              AnimatedOpacity(
                opacity: value.isPlaying ? 0 : 1,
                duration: reduce
                    ? Duration.zero
                    : const Duration(milliseconds: 180),
                curve: Curves.easeOut,
                child: const Center(child: ChatPlayBadge(size: 64)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The round play icon on a video's preview.
class ChatPlayBadge extends StatelessWidget {
  const ChatPlayBadge({super.key, this.size = 52});

  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: const BoxDecoration(
        color: FixedColors.photoScrim,
        shape: BoxShape.circle,
      ),
      child: Icon(
        Icons.play_arrow_rounded,
        color: FixedColors.white,
        size: size * 0.62,
      ),
    );
  }
}

void _snack(BuildContext context, String words) {
  ScaffoldMessenger.maybeOf(
    context,
  )?.showSnackBar(SnackBar(content: Text(words)));
}
