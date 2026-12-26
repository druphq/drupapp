import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:drup/core/animation/reduce_motion.dart';
import 'package:drup/di/notifiers.dart';
import 'package:drup/features/calls/provider/call_notifier.dart';
import 'package:drup/features/calls/provider/group_call_notifier.dart';
import 'package:drup/features/chat/model/chat.dart';
import 'package:drup/features/chat/service/voice_player.dart';
import 'package:drup/features/chat/ui/chat_video.dart';
import 'package:drup/features/chat/ui/widgets/chat_media_views.dart';
import 'package:drup/features/chat/ui/widgets/chat_voice_note.dart';
import 'package:drup/theme/app_style.dart';
import 'package:drup/theme/fixed_colors.dart';
import 'package:drup/utils/extension.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:video_player/video_player.dart';

/// A video inside a bubble (drupapp spec 0012, AC-16): its preview image
/// with a play icon and the length, and a progress ring while it uploads.
/// The bubble downloads only the preview; tapping it downloads the video
/// itself (with a ring) into the phone's storage and plays it full screen
/// from there (AC-19).
class ChatVideo extends StatefulWidget {
  const ChatVideo({
    super.key,
    required this.message,
    required this.load,
    required this.loadThumb,
    this.downloadProgress,
    this.progress,
  });

  final ChatMessage message;

  /// Finds or downloads the video file on this phone.
  final Future<File?> Function(ChatMessage message) load;

  /// Finds or downloads the preview image on this phone.
  final Future<File?> Function(ChatMessage message) loadThumb;

  /// How far the video's download has got.
  final ValueListenable<double?>? Function(ChatMessage message)?
  downloadProgress;

  /// The upload's progress while this video waits to send.
  final ValueListenable<double?>? progress;

  @override
  State<ChatVideo> createState() => _ChatVideoState();
}

class _ChatVideoState extends State<ChatVideo> {
  late Future<File?> _thumb;

  /// The preview's own shape, once read; it beats the stored size, which
  /// can ignore a phone video's rotation.
  double? _ratio;
  bool _opening = false;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _thumb = _loadThumb();
  }

  @override
  void didUpdateWidget(ChatVideo old) {
    super.didUpdateWidget(old);
    // A waiting video becomes the saved one: same preview, new source.
    if (old.message.id != widget.message.id ||
        old.message.media?.thumbPath != widget.message.media?.thumbPath) {
      _thumb = _loadThumb();
    }
  }

  Future<File?> _loadThumb() async {
    final file = await widget.loadThumb(widget.message);
    if (file != null) {
      final ratio = await _imageRatio(file);
      if (ratio != null && mounted) setState(() => _ratio = ratio);
    }
    return file;
  }

  double get _height {
    final ratio = _ratio ?? widget.message.media?.aspectRatio ?? 16 / 9;
    return (chatMediaWidth / ratio).clamp(150.0, 320.0);
  }

  Future<void> _open() async {
    if (_opening) return;
    setState(() {
      _opening = true;
      _failed = false;
    });
    final file = await widget.load(widget.message);
    if (!mounted) return;
    setState(() => _opening = false);
    if (file == null) {
      setState(() => _failed = true);
      return;
    }
    await openChatVideo(context, file: file, caption: widget.message.text);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final waiting = widget.message.status == ChatMessageStatus.waiting;
    final ms = widget.message.media?.durationMs;
    final length = ms == null ? null : voiceLength(Duration(milliseconds: ms));
    final download = widget.downloadProgress?.call(widget.message);
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: SizedBox(
        width: chatMediaWidth,
        height: _height,
        child: Semantics(
          button: !waiting,
          label: [
            'Video',
            ?length,
            if (_failed)
              "didn't load. Double tap to try again."
            else if (!waiting)
              'Double tap to play it full screen.',
          ].join(', '),
          child: GestureDetector(
            onTap: waiting ? null : _open,
            child: Stack(
              fit: StackFit.expand,
              children: [
                ExcludeSemantics(
                  child: FutureBuilder<File?>(
                    future: _thumb,
                    builder: (context, snapshot) {
                      final file = snapshot.data;
                      final blank = ColoredBox(color: colors.surfaceMuted);
                      if (file == null) return blank;
                      return Image.file(
                        file,
                        fit: BoxFit.cover,
                        cacheWidth: (chatMediaWidth * 3).round(),
                        errorBuilder: (_, _, _) => blank,
                      );
                    },
                  ),
                ),
                if (waiting)
                  ChatUploadRing(progress: widget.progress)
                else
                  Center(
                    child: _opening
                        ? _DownloadRing(progress: download)
                        : _failed
                        ? const _RetryBadge()
                        : const ChatPlayBadge(),
                  ),
                if (length != null)
                  Positioned(
                    left: 8,
                    bottom: 8,
                    child: ExcludeSemantics(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: FixedColors.captionScrim,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.videocam_rounded,
                              size: 16,
                              color: FixedColors.white,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              length,
                              style: TextStyles.t3.copyWith(
                                color: FixedColors.white,
                                fontFeatures: const [
                                  ui.FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

Future<double?> _imageRatio(File file) async {
  try {
    final buffer = await ui.ImmutableBuffer.fromUint8List(
      await file.readAsBytes(),
    );
    final descriptor = await ui.ImageDescriptor.encoded(buffer);
    final w = descriptor.width, h = descriptor.height;
    descriptor.dispose();
    buffer.dispose();
    return w > 0 && h > 0 ? w / h : null;
  } catch (_) {
    return null;
  }
}

/// The ring while a video downloads before it plays.
class _DownloadRing extends StatelessWidget {
  const _DownloadRing({required this.progress});

  final ValueListenable<double?>? progress;

  Widget _ring(double? value) => Container(
    width: 56,
    height: 56,
    padding: const EdgeInsets.all(8),
    decoration: const BoxDecoration(
      color: FixedColors.photoScrim,
      shape: BoxShape.circle,
    ),
    child: CircularProgressIndicator(
      value: value,
      strokeWidth: 3.5,
      color: FixedColors.white,
      backgroundColor: FixedColors.onPhotoTrack,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final listenable = progress;
    return listenable == null
        ? _ring(null)
        : ValueListenableBuilder<double?>(
            valueListenable: listenable,
            builder: (context, value, _) => _ring(value),
          );
  }
}

/// Shown on the preview when the video didn't download; tap to try again.
class _RetryBadge extends StatelessWidget {
  const _RetryBadge();

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(maxWidth: chatMediaWidth - 32),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: FixedColors.captionScrim,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.refresh, size: 24, color: FixedColors.white),
          const SizedBox(height: 4),
          Text(
            "Video didn't load. Tap to try again.",
            textAlign: TextAlign.center,
            style: TextStyles.t3.copyWith(color: FixedColors.white),
          ),
        ],
      ),
    );
  }
}

/// Opens a video full screen and plays it (AC-16).
Future<void> openChatVideo(
  BuildContext context, {
  required File file,
  String? caption,
}) {
  final reduce = prefersLessMotion(context);
  return Navigator.of(context).push(
    PageRouteBuilder<void>(
      opaque: true,
      transitionDuration: reduce
          ? Duration.zero
          : const Duration(milliseconds: 200),
      reverseTransitionDuration: reduce
          ? Duration.zero
          : const Duration(milliseconds: 160),
      pageBuilder: (_, _, _) =>
          ChatVideoPlayerScreen(file: file, caption: caption),
      transitionsBuilder: (_, animation, _, child) => FadeTransition(
        opacity: CurvedAnimation(
          parent: animation,
          curve: Curves.easeOut,
          reverseCurve: Curves.easeIn,
        ),
        child: child,
      ),
    ),
  );
}

/// A video full screen on black (AC-16): it starts playing, a tap shows or
/// hides the controls (play or pause, a bar to move through it, the time),
/// and its caption shows below. A voice note playing stops, and a call
/// starting pauses the video, so nothing plays over the call.
class ChatVideoPlayerScreen extends ConsumerStatefulWidget {
  const ChatVideoPlayerScreen({super.key, required this.file, this.caption});

  final File file;
  final String? caption;

  @override
  ConsumerState<ChatVideoPlayerScreen> createState() =>
      _ChatVideoPlayerScreenState();
}

class _ChatVideoPlayerScreenState extends ConsumerState<ChatVideoPlayerScreen> {
  late final VideoPlayerController _player;
  bool _controls = true;
  bool _broken = false;

  @override
  void initState() {
    super.initState();
    unawaited(ref.read(voicePlayerProvider).pause());
    _player = VideoPlayerController.file(widget.file)..addListener(_changed);
    unawaited(_start());
  }

  Future<void> _start() async {
    try {
      await _player.initialize();
      if (!mounted) return;
      final callOn =
          _callOn(ref.read(callNotifierProvider).phase) ||
          _groupCallOn(ref.read(groupCallNotifierProvider).phase);
      if (!callOn) await _player.play();
    } catch (e) {
      debugPrint('Playing a video failed: $e');
      if (mounted) setState(() => _broken = true);
    }
  }

  static bool _callOn(CallPhase p) =>
      p != CallPhase.idle && p != CallPhase.ended;
  static bool _groupCallOn(GroupCallPhase p) =>
      p != GroupCallPhase.idle && p != GroupCallPhase.ended;

  void _callStarted(bool? before, bool on) {
    if (on && before != true) unawaited(_player.pause());
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _player
      ..removeListener(_changed)
      ..dispose();
    super.dispose();
  }

  void _togglePlay() {
    final value = _player.value;
    if (!value.isInitialized) return;
    if (value.isPlaying) {
      unawaited(_player.pause());
    } else {
      // At the end, play from the start again.
      if (value.position >= value.duration) {
        unawaited(_player.seekTo(Duration.zero));
      }
      unawaited(_player.play());
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<bool>(
      callNotifierProvider.select((s) => _callOn(s.phase)),
      _callStarted,
    );
    ref.listen<bool>(
      groupCallNotifierProvider.select((s) => _groupCallOn(s.phase)),
      _callStarted,
    );
    final value = _player.value;
    final words = widget.caption?.trim() ?? '';
    final reduce = prefersLessMotion(context);
    final fade = reduce ? Duration.zero : const Duration(milliseconds: 180);
    return Scaffold(
      backgroundColor: FixedColors.photoBackdrop,
      body: Stack(
        fit: StackFit.expand,
        children: [
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => setState(() => _controls = !_controls),
            child: Center(
              child: _broken
                  ? Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        "We couldn't play this video. Please try again.",
                        textAlign: TextAlign.center,
                        style: TextStyles.t2.copyWith(
                          fontSize: 16,
                          fontWeight: FontWeight.w400,
                          color: FixedColors.white,
                        ),
                      ),
                    )
                  : value.isInitialized
                  ? AspectRatio(
                      aspectRatio: value.aspectRatio,
                      child: VideoPlayer(_player),
                    )
                  : const CircularProgressIndicator(color: FixedColors.white),
            ),
          ),
          Positioned(
            left: 0,
            top: 0,
            child: SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(4),
                child: IconButton(
                  tooltip: 'Close',
                  constraints: const BoxConstraints.tightFor(
                    width: 48,
                    height: 48,
                  ),
                  color: FixedColors.white,
                  onPressed: () => Navigator.of(context).maybePop(),
                  icon: const Icon(Icons.close, size: 26),
                ),
              ),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: AnimatedOpacity(
              opacity: _controls || !value.isPlaying ? 1 : 0,
              duration: fade,
              curve: Curves.easeOut,
              child: IgnorePointer(
                ignoring: !(_controls || !value.isPlaying),
                child: Container(
                  color: FixedColors.captionScrim,
                  child: SafeArea(
                    top: false,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(8, 8, 16, 12),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (words.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.fromLTRB(12, 4, 0, 8),
                              child: Text(
                                words,
                                style: TextStyles.t2.copyWith(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w400,
                                  color: FixedColors.white,
                                ),
                              ),
                            ),
                          if (value.isInitialized)
                            Row(
                              children: [
                                IconButton(
                                  tooltip: value.isPlaying ? 'Pause' : 'Play',
                                  constraints: const BoxConstraints.tightFor(
                                    width: 48,
                                    height: 48,
                                  ),
                                  color: FixedColors.white,
                                  onPressed: _togglePlay,
                                  icon: Icon(
                                    value.isPlaying
                                        ? Icons.pause_rounded
                                        : Icons.play_arrow_rounded,
                                    size: 30,
                                  ),
                                ),
                                Expanded(
                                  child: SizedBox(
                                    height: 48,
                                    child: Center(
                                      child: VideoProgressIndicator(
                                        _player,
                                        allowScrubbing: true,
                                        padding: const EdgeInsets.symmetric(
                                          vertical: 18,
                                        ),
                                        colors: const VideoProgressColors(
                                          playedColor: FixedColors.white,
                                          bufferedColor:
                                              FixedColors.onPhotoTrack,
                                          backgroundColor:
                                              FixedColors.onPhotoField,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Text(
                                  '${voiceLength(value.position)} / '
                                  '${voiceLength(value.duration)}',
                                  style: TextStyles.t3.copyWith(
                                    color: FixedColors.white,
                                    fontFeatures: const [
                                      ui.FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
