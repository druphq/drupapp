import 'dart:async';

import 'package:drup/di/notifiers.dart';
import 'package:drup/features/calls/provider/call_notifier.dart';
import 'package:drup/features/calls/provider/group_call_notifier.dart';
import 'package:equatable/equatable.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';

/// The speeds the speed button steps through (AC-15).
const voiceSpeeds = [1.0, 1.5, 2.0];

/// The next speed after [speed]: 1x, 1.5x, 2x, then back to 1x.
double nextVoiceSpeed(double speed) {
  final i = voiceSpeeds.indexOf(speed);
  return voiceSpeeds[(i + 1) % voiceSpeeds.length];
}

/// A speed as the button shows it: "1x", "1.5x", "2x".
String voiceSpeedLabel(double speed) =>
    '${speed == speed.roundToDouble() ? speed.toInt() : speed}x';

/// What the voice note player is doing (AC-15). One note plays at a time,
/// named by its [key] (the message's key).
class VoicePlayback extends Equatable {
  const VoicePlayback({
    this.key,
    this.playing = false,
    this.position = Duration.zero,
    this.speed = 1.0,
  });

  /// The note loaded in the player; null when none is.
  final String? key;
  final bool playing;
  final Duration position;

  /// The speed for every note, kept as the person last set it.
  final double speed;

  VoicePlayback copyWith({
    String? key,
    bool clearKey = false,
    bool? playing,
    Duration? position,
    double? speed,
  }) => VoicePlayback(
    key: clearKey ? null : (key ?? this.key),
    playing: playing ?? this.playing,
    position: position ?? this.position,
    speed: speed ?? this.speed,
  );

  @override
  List<Object?> get props => [key, playing, position, speed];
}

/// Plays voice notes from their files on this phone (AC-15). The app uses
/// [JustAudioVoicePlayer]; widget tests use a fake.
abstract class VoicePlayer {
  ValueListenable<VoicePlayback> get playback;

  /// Play the note [key] from [path], or pause it if it is playing. Playing
  /// another note stops the one before. False when the file won't play.
  Future<bool> toggle(String key, String path);

  /// Step to the next speed (AC-15).
  Future<void> cycleSpeed();

  /// Pause whatever is playing (leaving a chat, starting to record).
  Future<void> pause();

  void dispose();
}

/// [VoicePlayer] on `just_audio`.
class JustAudioVoicePlayer implements VoicePlayer {
  JustAudioVoicePlayer() : _player = AudioPlayer() {
    _subs.add(
      _player.positionStream.listen((p) {
        if (_playback.value.key != null) {
          _playback.value = _playback.value.copyWith(position: p);
        }
      }),
    );
    _subs.add(
      _player.playerStateStream.listen((state) {
        if (state.processingState == ProcessingState.completed) {
          // A finished note goes back to its start, ready to play again.
          unawaited(_player.pause());
          unawaited(_player.seek(Duration.zero));
          _playback.value = _playback.value.copyWith(
            playing: false,
            position: Duration.zero,
          );
        } else {
          _playback.value = _playback.value.copyWith(playing: state.playing);
        }
      }),
    );
  }

  final AudioPlayer _player;
  final _subs = <StreamSubscription<Object?>>[];
  final _playback = ValueNotifier(const VoicePlayback());

  @override
  ValueListenable<VoicePlayback> get playback => _playback;

  @override
  Future<bool> toggle(String key, String path) async {
    final now = _playback.value;
    try {
      if (now.key == key) {
        if (now.playing) {
          await _player.pause();
        } else {
          unawaited(_player.play());
        }
        return true;
      }
      await _player.stop();
      _playback.value = now.copyWith(
        key: key,
        playing: false,
        position: Duration.zero,
      );
      await _player.setFilePath(path);
      await _player.setSpeed(now.speed);
      unawaited(_player.play());
      return true;
    } catch (e) {
      debugPrint('VoicePlayer: $e');
      _playback.value = _playback.value.copyWith(
        clearKey: true,
        playing: false,
        position: Duration.zero,
      );
      return false;
    }
  }

  @override
  Future<void> cycleSpeed() async {
    final speed = nextVoiceSpeed(_playback.value.speed);
    _playback.value = _playback.value.copyWith(speed: speed);
    try {
      await _player.setSpeed(speed);
    } catch (e) {
      debugPrint('VoicePlayer: speed: $e');
    }
  }

  @override
  Future<void> pause() async {
    try {
      await _player.pause();
    } catch (_) {}
  }

  @override
  void dispose() {
    for (final sub in _subs) {
      unawaited(sub.cancel());
    }
    unawaited(_player.dispose());
    _playback.dispose();
  }
}

/// The one voice note player for the app; overridden in widget tests. A
/// call starting (ringing out, ringing in, or a group call) pauses whatever
/// note is playing, so it never plays over the call.
final voicePlayerProvider = Provider<VoicePlayer>((ref) {
  final player = JustAudioVoicePlayer();
  ref.onDispose(player.dispose);
  void pauseFor(bool? before, bool calling) {
    if (calling && before != true) unawaited(player.pause());
  }

  ref.listen<bool>(
    callNotifierProvider.select(
      (s) => s.phase != CallPhase.idle && s.phase != CallPhase.ended,
    ),
    pauseFor,
  );
  ref.listen<bool>(
    groupCallNotifierProvider.select(
      (s) => s.phase != GroupCallPhase.idle && s.phase != GroupCallPhase.ended,
    ),
    pauseFor,
  );
  return player;
});
