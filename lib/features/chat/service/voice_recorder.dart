import 'dart:async';
import 'dart:math' as math;

import 'package:drup/features/chat/model/chat.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';
import 'package:uuid/uuid.dart';

/// The phone's microphone, recording AAC into an `.m4a` file (drupapp spec
/// 0012, AC-15). The app uses [RecordVoiceRecorder]; tests use a fake.
abstract class VoiceRecorder {
  /// Start recording into [path]. False when the microphone can't be used
  /// (another app or a call holds it).
  Future<bool> start(String path);

  /// How loud it is right now, from 0 to 1, about every 100 ms while
  /// recording.
  Stream<double> get levels;

  /// Stop and keep the file. Null when nothing was recorded.
  Future<String?> stop();

  /// Stop and delete the file.
  Future<void> cancel();

  Future<void> dispose();
}

/// The quietest sound that still draws a bar: anything at or under this
/// many dBFS draws flat, and 0 dBFS (as loud as the microphone goes) draws a
/// full bar.
const voiceLevelFloorDb = -50.0;

/// One loudness reading in dBFS (`record` reports -160 to 0) as a bar
/// height from 0 to 1.
double voiceLevel(double db) {
  if (!db.isFinite) return 0;
  return ((db - voiceLevelFloorDb) / -voiceLevelFloorDb).clamp(0.0, 1.0);
}

/// Squeeze a recording's loudness readings into [count] bars (AC-15): each
/// bar is the loudest reading in its share, rounded to two places, so short
/// shouts still show. Fewer readings than bars keeps them as they are.
List<double> downsampleWaveform(
  List<double> levels, {
  int count = chatWaveformMax,
}) {
  double round(double v) => (v.clamp(0.0, 1.0) * 100).round() / 100;
  if (levels.length <= count) return [for (final v in levels) round(v)];
  final n = levels.length;
  final bars = <double>[];
  for (var i = 0; i < count; i++) {
    final from = i * n ~/ count;
    final to = math.max(from + 1, (i + 1) * n ~/ count);
    bars.add(round(levels.sublist(from, to).reduce(math.max)));
  }
  return bars;
}

/// [VoiceRecorder] on the `record` plugin: AAC LC, mono, 64 kbps, 44.1 kHz,
/// which keeps two minutes near 1 MB.
class RecordVoiceRecorder implements VoiceRecorder {
  RecordVoiceRecorder() : _recorder = AudioRecorder();

  final AudioRecorder _recorder;
  StreamSubscription<Amplitude>? _amplitudes;
  final _levels = StreamController<double>.broadcast();

  @override
  Stream<double> get levels => _levels.stream;

  @override
  Future<bool> start(String path) async {
    try {
      await _recorder.start(
        const RecordConfig(
          encoder: AudioEncoder.aacLc,
          bitRate: 64000,
          sampleRate: 44100,
          numChannels: 1,
          autoGain: true,
          noiseSuppress: true,
        ),
        path: path,
      );
      await _amplitudes?.cancel();
      _amplitudes = _recorder
          .onAmplitudeChanged(const Duration(milliseconds: 100))
          .listen((a) {
            if (!_levels.isClosed) _levels.add(voiceLevel(a.current));
          });
      return true;
    } catch (e) {
      debugPrint('VoiceRecorder: start failed: $e');
      return false;
    }
  }

  @override
  Future<String?> stop() async {
    await _amplitudes?.cancel();
    _amplitudes = null;
    try {
      return await _recorder.stop();
    } catch (e) {
      debugPrint('VoiceRecorder: stop failed: $e');
      return null;
    }
  }

  @override
  Future<void> cancel() async {
    await _amplitudes?.cancel();
    _amplitudes = null;
    try {
      // The plugin deletes the file on cancel.
      await _recorder.cancel();
    } catch (e) {
      debugPrint('VoiceRecorder: cancel failed: $e');
    }
  }

  @override
  Future<void> dispose() async {
    await _amplitudes?.cancel();
    await _levels.close();
    await _recorder.dispose();
  }
}

/// A finished voice note, ready to send (AC-15).
typedef VoiceNote = ({String path, int durationMs, List<double> waveform});

/// How a hold on the mic button ended (AC-15).
sealed class VoiceNoteOutcome {
  const VoiceNoteOutcome();
}

/// Long enough: send it.
class VoiceNoteReady extends VoiceNoteOutcome {
  const VoiceNoteReady(this.note);
  final VoiceNote note;
}

/// Under a second: dropped, with the hint "Hold to record".
class VoiceNoteTooShort extends VoiceNoteOutcome {
  const VoiceNoteTooShort();
}

/// Nothing to send: not recording, cancelled, or the file was lost.
class VoiceNoteNone extends VoiceNoteOutcome {
  const VoiceNoteNone();
}

/// One hold to record at a time (AC-15): starts the microphone, keeps the
/// loudness readings and the time, drops anything under a second, and stops
/// by itself at two minutes, handing the note to [start]'s `onLimit`.
class VoiceNoteRecorder extends ChangeNotifier {
  VoiceNoteRecorder({
    required VoiceRecorder recorder,
    Future<String> Function()? newPath,
    DateTime Function()? clock,
  }) : _recorder = recorder,
       _newPath = newPath ?? _tempPath,
       _clock = clock ?? DateTime.now;

  /// A note stops and sends by itself at this length.
  static const maxLength = Duration(minutes: 2);

  /// A note shorter than this is dropped.
  static const minLength = Duration(seconds: 1);

  final VoiceRecorder _recorder;
  final Future<String> Function() _newPath;
  final DateTime Function() _clock;

  DateTime? _startedAt;
  final _levels = <double>[];
  StreamSubscription<double>? _levelSub;
  Timer? _ticker;
  Timer? _limit;
  bool _busy = false;
  bool _disposed = false;

  /// Whether a note is being recorded right now.
  bool get recording => _startedAt != null;

  /// How long the note has run.
  Duration get elapsed {
    final at = _startedAt;
    return at == null ? Duration.zero : _clock().difference(at);
  }

  /// The latest loudness, from 0 to 1, for the recording dot.
  double get level => _levels.isEmpty ? 0 : _levels.last;

  static Future<String> _tempPath() async {
    final dir = await getTemporaryDirectory();
    return '${dir.path}/voice_${const Uuid().v4()}.m4a';
  }

  /// Start recording. False when the microphone can't be used. [onLimit]
  /// gets the note if it reaches two minutes before it is finished.
  Future<bool> start({required ValueChanged<VoiceNote> onLimit}) async {
    if (recording || _busy || _disposed) return false;
    _busy = true;
    try {
      final path = await _newPath();
      if (!await _recorder.start(path)) return false;
      if (_disposed) {
        await _recorder.cancel();
        return false;
      }
      _levels.clear();
      _startedAt = _clock();
      _levelSub = _recorder.levels.listen(_levels.add);
      _ticker = Timer.periodic(const Duration(milliseconds: 200), (_) {
        if (!_disposed) notifyListeners();
      });
      _limit = Timer(maxLength, () async {
        final outcome = await finish();
        if (outcome is VoiceNoteReady) onLimit(outcome.note);
      });
      notifyListeners();
      return true;
    } finally {
      _busy = false;
    }
  }

  /// Stop and keep the note, unless it is under a second.
  Future<VoiceNoteOutcome> finish() async {
    if (!recording) return const VoiceNoteNone();
    final length = elapsed;
    final levels = List<double>.of(_levels);
    _stopTimers();
    if (length < minLength) {
      await _recorder.cancel();
      return const VoiceNoteTooShort();
    }
    // A file that went missing after this is caught by the outbox, which
    // turns the note red in plain words.
    final path = await _recorder.stop();
    if (path == null) return const VoiceNoteNone();
    final ms = math.min(length.inMilliseconds, maxLength.inMilliseconds);
    return VoiceNoteReady((
      path: path,
      durationMs: ms,
      waveform: downsampleWaveform(levels),
    ));
  }

  /// Stop and throw the note away (slide to cancel, leaving the chat).
  Future<void> cancel() async {
    if (!recording) return;
    _stopTimers();
    await _recorder.cancel();
  }

  void _stopTimers() {
    _startedAt = null;
    _ticker?.cancel();
    _ticker = null;
    _limit?.cancel();
    _limit = null;
    unawaited(_levelSub?.cancel());
    _levelSub = null;
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    final wasRecording = recording;
    _disposed = true;
    _stopTimers();
    if (wasRecording) unawaited(_recorder.cancel());
    super.dispose();
  }
}

/// The microphone for voice notes, kept for the app's life like the player;
/// overridden with a fake in widget tests.
final voiceRecorderProvider = Provider<VoiceRecorder>((ref) {
  final recorder = RecordVoiceRecorder();
  ref.onDispose(recorder.dispose);
  return recorder;
});
