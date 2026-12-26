import 'dart:io';

import 'package:drup/core/animation/reduce_motion.dart';
import 'package:drup/features/chat/model/chat.dart';
import 'package:drup/features/chat/service/voice_player.dart';
import 'package:drup/resources/app_dimen.dart';
import 'package:drup/theme/app_style.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The width of a voice note inside a bubble.
const chatVoiceWidth = 236.0;

/// A length as m:ss, such as 0:07 or 2:00.
String voiceLength(Duration d) {
  final total = d.inMilliseconds < 0 ? 0 : (d.inMilliseconds / 1000).round();
  return '${total ~/ 60}:${(total % 60).toString().padLeft(2, '0')}';
}

/// A voice note inside a bubble (drupapp spec 0012, AC-15): play and pause,
/// the waveform filling as it plays, the length (the place reached while it
/// plays), and the 1x, 1.5x, 2x speed button. It plays from the phone's own
/// copy, downloaded the first time (AC-19); a waiting one shows its upload.
class ChatVoiceNote extends ConsumerStatefulWidget {
  const ChatVoiceNote({
    super.key,
    required this.message,
    required this.load,
    required this.color,
    required this.playedColor,
    this.progress,
  });

  final ChatMessage message;

  /// Finds or downloads the file on this phone.
  final Future<File?> Function(ChatMessage message) load;

  /// Icons, text and the bars not yet played.
  final Color color;

  /// The bars already played.
  final Color playedColor;

  /// The upload's progress while this note waits to send.
  final ValueListenable<double?>? progress;

  @override
  ConsumerState<ChatVoiceNote> createState() => _ChatVoiceNoteState();
}

class _ChatVoiceNoteState extends ConsumerState<ChatVoiceNote> {
  late Future<File?> _file;

  @override
  void initState() {
    super.initState();
    _file = widget.load(widget.message);
  }

  @override
  void didUpdateWidget(ChatVoiceNote old) {
    super.didUpdateWidget(old);
    if (old.message.id != widget.message.id ||
        old.message.media?.localPath != widget.message.media?.localPath) {
      _file = widget.load(widget.message);
    }
  }

  void _retry() {
    final next = widget.load(widget.message);
    setState(() {
      _file = next;
    });
  }

  Future<void> _toggle(VoicePlayer player, File file) async {
    final played = await player.toggle(widget.message.key, file.path);
    if (!played && mounted) {
      ScaffoldMessenger.maybeOf(context)
        ?..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text(
              "We couldn't play that voice note. Please try again.",
            ),
          ),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final player = ref.watch(voicePlayerProvider);
    final media = widget.message.media;
    final total = Duration(milliseconds: media?.durationMs ?? 0);
    final waiting = widget.message.status == ChatMessageStatus.waiting;
    return SizedBox(
      width: chatVoiceWidth,
      child: FutureBuilder<File?>(
        future: _file,
        builder: (context, snapshot) {
          final file = snapshot.data;
          final loading = snapshot.connectionState != ConnectionState.done;
          return ValueListenableBuilder<VoicePlayback>(
            valueListenable: player.playback,
            builder: (context, playback, _) {
              final mine = playback.key == widget.message.key;
              final playing = mine && playback.playing;
              final position = mine ? playback.position : Duration.zero;
              final fraction = total.inMilliseconds <= 0
                  ? 0.0
                  : (position.inMilliseconds / total.inMilliseconds).clamp(
                      0.0,
                      1.0,
                    );
              final shown = mine && position > Duration.zero ? position : total;
              return Row(
                children: [
                  _PlayButton(
                    color: widget.color,
                    loading: loading,
                    failed: !loading && file == null,
                    playing: playing,
                    length: voiceLength(total),
                    progress: waiting ? widget.progress : null,
                    onPressed: loading
                        ? null
                        : file == null
                        ? _retry
                        : () => _toggle(player, file),
                  ),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(left: 2, top: 6),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          ExcludeSemantics(
                            child: SizedBox(
                              height: 26,
                              width: double.infinity,
                              child: CustomPaint(
                                painter: VoiceWaveformPainter(
                                  bars: media?.waveform ?? const [],
                                  played: fraction,
                                  color: widget.color.withValues(alpha: 0.45),
                                  playedColor: widget.playedColor,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            voiceLength(shown),
                            style: TextStyles.body1.copyWith(
                              fontSize: 12,
                              color: widget.color.withValues(alpha: 0.85),
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  _SpeedButton(
                    color: widget.color,
                    speed: playback.speed,
                    onPressed: player.cycleSpeed,
                  ),
                ],
              );
            },
          );
        },
      ),
    );
  }
}

class _PlayButton extends StatelessWidget {
  const _PlayButton({
    required this.color,
    required this.loading,
    required this.failed,
    required this.playing,
    required this.length,
    required this.progress,
    required this.onPressed,
  });

  final Color color;
  final bool loading;
  final bool failed;
  final bool playing;
  final String length;
  final ValueListenable<double?>? progress;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final reduce = prefersLessMotion(context);
    final (IconData icon, String label) = failed
        ? (Icons.refresh, "Voice note didn't load. Double tap to try again.")
        : playing
        ? (Icons.pause_rounded, 'Pause voice note')
        : (Icons.play_arrow_rounded, 'Play voice note, $length');
    final Widget glyph = loading
        ? SizedBox.square(
            dimension: 22,
            child: CircularProgressIndicator(strokeWidth: 2.5, color: color),
          )
        : reduce
        ? Icon(icon, key: ValueKey(icon), size: 32, color: color)
        // Play and pause swap with a quick scale, so the change is seen.
        : AnimatedSwitcher(
            duration: DurationsConfig.fastest,
            switchInCurve: Curves.easeOutBack,
            switchOutCurve: Curves.easeIn,
            transitionBuilder: (child, animation) =>
                ScaleTransition(scale: animation, child: child),
            child: Icon(icon, key: ValueKey(icon), size: 32, color: color),
          );
    final ring = progress;
    return Semantics(
      button: true,
      label: loading ? 'Loading voice note' : label,
      excludeSemantics: true,
      child: SizedBox.square(
        dimension: 48,
        child: Stack(
          alignment: Alignment.center,
          children: [
            if (ring != null)
              ValueListenableBuilder<double?>(
                valueListenable: ring,
                builder: (context, value, _) => SizedBox.square(
                  dimension: 42,
                  child: CircularProgressIndicator(
                    value: value,
                    strokeWidth: 2.5,
                    color: color,
                    backgroundColor: color.withValues(alpha: 0.25),
                  ),
                ),
              ),
            InkResponse(
              onTap: onPressed,
              radius: 24,
              child: SizedBox.square(
                dimension: 48,
                child: Center(child: glyph),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SpeedButton extends StatelessWidget {
  const _SpeedButton({
    required this.color,
    required this.speed,
    required this.onPressed,
  });

  final Color color;
  final double speed;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final label = voiceSpeedLabel(speed);
    return Semantics(
      button: true,
      label: 'Playback speed $label. Double tap to change it.',
      excludeSemantics: true,
      child: InkResponse(
        onTap: onPressed,
        radius: 24,
        child: SizedBox(
          width: 48,
          height: 48,
          child: Center(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                label,
                style: TextStyles.body1.copyWith(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: color,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Draws a voice note's bars, the played share in [playedColor] (AC-15).
/// With no waveform it draws a low flat line, so the bubble keeps its shape.
class VoiceWaveformPainter extends CustomPainter {
  VoiceWaveformPainter({
    required this.bars,
    required this.played,
    required this.color,
    required this.playedColor,
  });

  final List<double> bars;

  /// How much has played, from 0 to 1.
  final double played;
  final Color color;
  final Color playedColor;

  @override
  void paint(Canvas canvas, Size size) {
    final values = bars.isEmpty
        ? List<double>.filled(chatWaveformMax, 0)
        : bars;
    final count = values.length;
    final step = size.width / count;
    final barWidth = (step * 0.6).clamp(1.5, 4.0);
    final paint = Paint()
      ..strokeCap = StrokeCap.round
      ..strokeWidth = barWidth;
    for (var i = 0; i < count; i++) {
      final height = (values[i].clamp(0.0, 1.0) * size.height).clamp(
        barWidth,
        size.height,
      );
      final x = step * i + step / 2;
      paint.color = (i + 0.5) / count <= played ? playedColor : color;
      canvas.drawLine(
        Offset(x, (size.height - height) / 2 + barWidth / 2),
        Offset(x, (size.height + height) / 2 - barWidth / 2),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(VoiceWaveformPainter old) =>
      old.played != played ||
      old.color != color ||
      old.playedColor != playedColor ||
      !listEquals(old.bars, bars);
}
