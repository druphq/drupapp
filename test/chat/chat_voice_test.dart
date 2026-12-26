// Slice 5 of drupapp spec 0012: voice notes. The waveform and length
// helpers, the hold to record controller (AC-15), voice notes through the
// outbox (AC-18), the composer's mic (AC-15, AC-21, AC-42) and the bubble's
// player (AC-15).
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:drup/data/api/api_service.dart';
import 'package:drup/features/chat/model/chat.dart';
import 'package:drup/features/chat/provider/chat_sync.dart';
import 'package:drup/features/chat/repository/chat_repository.dart';
import 'package:drup/features/chat/service/chat_database.dart';
import 'package:drup/features/chat/service/chat_media_store.dart';
import 'package:drup/features/chat/service/voice_player.dart';
import 'package:drup/features/chat/service/voice_recorder.dart';
import 'package:drup/features/chat/ui/widgets/chat_composer.dart';
import 'package:drup/features/chat/ui/widgets/chat_voice_note.dart';
import 'package:drup/network/socket_client.dart';
import 'package:drup/theme/app_theme.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  group('helpers', () {
    test('loudness maps -50 dBFS and quieter to flat, 0 dBFS to full', () {
      expect(voiceLevel(-160), 0);
      expect(voiceLevel(-50), 0);
      expect(voiceLevel(-25), closeTo(0.5, 0.001));
      expect(voiceLevel(0), 1);
      expect(voiceLevel(double.nan), 0);
    });

    test('a waveform keeps the loudest reading of each of 48 shares', () {
      final levels = List<double>.generate(96, (i) => i.isEven ? 0.2 : 0.9);
      final bars = downsampleWaveform(levels);
      expect(bars, hasLength(48));
      expect(bars.every((b) => b == 0.9), isTrue);
      expect(downsampleWaveform([0.123, 0.5]), [0.12, 0.5]);
      expect(downsampleWaveform(const []), isEmpty);
    });

    test('speeds step 1x, 1.5x, 2x and back', () {
      expect(nextVoiceSpeed(1), 1.5);
      expect(nextVoiceSpeed(1.5), 2);
      expect(nextVoiceSpeed(2), 1);
      expect(voiceSpeedLabel(1), '1x');
      expect(voiceSpeedLabel(1.5), '1.5x');
      expect(voiceLength(const Duration(milliseconds: 12400)), '0:12');
      expect(voiceLength(const Duration(minutes: 2)), '2:00');
    });

    test('the model keeps a voice note length and waveform both ways', () {
      final message = ChatMessage.fromJson({
        'id': 'm1',
        'chatId': 'c1',
        'kind': 'voice',
        'media': {
          'url': 'https://res.cloudinary.com/x/video/download?sig',
          'format': 'm4a',
          'durationMs': 12400,
          'waveform': [0.1, 2, -1, 'x'],
        },
        'createdAt': '2026-12-25T10:00:00.000Z',
      });
      expect(message.media?.durationMs, 12400);
      expect(message.media?.waveform, [0.1, 1.0, 0.0]);
      // The phone's own copy keeps both through the drift round trip.
      final again = ChatMedia.fromJson(
        jsonDecode(jsonEncode(message.media!.toJson())),
      );
      expect(again, message.media);
      expect(chatPreviewLine('voice', null), '🎤 Voice note');
    });
  });

  group('hold to record (AC-15)', () {
    late _FakeRecorder recorder;
    late DateTime now;
    late VoiceNoteRecorder voice;

    setUp(() {
      recorder = _FakeRecorder();
      now = DateTime(2026, 12, 25, 10);
      voice = VoiceNoteRecorder(
        recorder: recorder,
        newPath: () async => recorder.path,
        clock: () => now,
      );
    });

    tearDown(() async {
      voice.dispose();
      await recorder.cleanUp();
    });

    test('a note under a second is dropped and its file thrown away', () async {
      expect(await voice.start(onLimit: (_) {}), isTrue);
      now = now.add(const Duration(milliseconds: 600));
      expect(await voice.finish(), isA<VoiceNoteTooShort>());
      expect(recorder.cancelled, 1);
      expect(voice.recording, isFalse);
    });

    test('a longer note comes back with its length and waveform', () async {
      expect(await voice.start(onLimit: (_) {}), isTrue);
      recorder.emit(0.3);
      recorder.emit(0.8);
      await Future<void>.delayed(Duration.zero);
      now = now.add(const Duration(milliseconds: 3200));
      final outcome = await voice.finish();
      expect(outcome, isA<VoiceNoteReady>());
      final note = (outcome as VoiceNoteReady).note;
      expect(note.path, recorder.path);
      expect(note.durationMs, 3200);
      expect(note.waveform, [0.3, 0.8]);
    });

    test('a microphone that is busy starts nothing', () async {
      recorder.startResult = false;
      expect(await voice.start(onLimit: (_) {}), isFalse);
      expect(voice.recording, isFalse);
    });

    test('cancel throws the note away', () async {
      await voice.start(onLimit: (_) {});
      await voice.cancel();
      expect(recorder.cancelled, 1);
      expect(await voice.finish(), isA<VoiceNoteNone>());
    });

    test('at two minutes it stops and hands the note over by itself', () {
      fakeAsync((async) {
        final start = now;
        final fake = VoiceNoteRecorder(
          recorder: recorder,
          newPath: () async => recorder.path,
          clock: () => start.add(async.elapsed),
        );
        VoiceNote? sent;
        fake.start(onLimit: (n) => sent = n);
        async.flushMicrotasks();
        expect(fake.recording, isTrue);
        async.elapse(const Duration(minutes: 1, seconds: 59));
        expect(sent, isNull);
        async.elapse(const Duration(seconds: 1));
        async.flushMicrotasks();
        expect(sent?.durationMs, 120000);
        expect(fake.recording, isFalse);
        fake.dispose();
      });
    });
  });

  group('voice notes through the outbox (AC-15, AC-18)', () {
    late ChatDatabase db;
    late _VoiceRepo repo;
    late ChatSync sync;
    late Directory root;

    setUp(() async {
      db = ChatDatabase(NativeDatabase.memory());
      repo = _VoiceRepo();
      root = await Directory.systemTemp.createTemp('chat_voice_test');
      sync = ChatSync(
        db: db,
        repository: repo,
        socket: SocketClient.instance,
        viewerId: 'me',
        media: ChatMediaStore(
          freshLinks: (_, _) async => null,
          root: () async => root,
        ),
        clock: () => DateTime.utc(2026, 12, 25, 10),
      );
    });

    tearDown(() async {
      sync.dispose();
      await db.close();
      if (await root.exists()) await root.delete(recursive: true);
    });

    Future<String> recorded() async {
      final file = File('${root.path}/voice_tmp.m4a');
      await file.writeAsBytes([0, 0, 0, 0x20]);
      return file.path;
    }

    Future<void> settle(bool Function() done) async {
      for (var i = 0; i < 150 && !done(); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
    }

    test(
      'a note waits from its own .m4a, uploads with its length and waveform, then sends',
      () async {
        repo.hold = true;
        final source = await recorded();
        await sync.sendVoice(
          'c1',
          path: source,
          durationMs: 4200,
          waveform: const [0.2, 0.7],
        );
        final waiting = (await sync.watchMessages('c1').first).single;
        expect(waiting.kind, 'voice');
        expect(waiting.status, ChatMessageStatus.waiting);
        expect(waiting.media?.durationMs, 4200);
        expect(waiting.media?.waveform, [0.2, 0.7]);
        // Moved into the app's own storage, named so the server takes it.
        expect(
          waiting.media?.localPath,
          '${root.path}/chat_outbox/${waiting.clientId}.m4a',
        );
        expect(File(source).existsSync(), isFalse);

        repo.hold = false;
        repo.answer = (body) => ChatSendSaved(
          ChatMessage(
            id: 'm9',
            clientId: body['clientId'] as String,
            chatId: 'c1',
            senderId: 'me',
            kind: 'voice',
            media: const ChatMedia(format: 'm4a', durationMs: 4200),
            createdAt: DateTime.utc(2026, 12, 25, 10),
          ),
        );
        await sync.retry(waiting.clientId!);
        await settle(() => repo.sends.isNotEmpty);
        await settle(() => File('${root.path}/chat_media/m9.m4a').existsSync());

        final upload = repo.voiceUploads.single;
        expect(upload.name, '${waiting.clientId}.m4a');
        expect(upload.durationMs, 4200);
        expect(upload.waveform, [0.2, 0.7]);
        expect(repo.sends.single, containsPair('kind', 'voice'));
        expect(repo.sends.single, containsPair('mediaToken', 'voice-tok'));
        expect(repo.sends.single['text'], isNull);
        // The sender's own file becomes the cached copy: no download.
        expect(File('${root.path}/chat_media/m9.m4a').existsSync(), isTrue);
      },
    );

    test('a lost recording turns red in plain words', () async {
      final source = await recorded();
      repo.hold = true;
      await sync.sendVoice('c1', path: source, durationMs: 2000);
      final waiting = (await sync.watchMessages('c1').first).single;
      await File(waiting.media!.localPath!).delete();
      repo.hold = false;
      await sync.retry(waiting.clientId!);
      await settle(() => repo.sends.isEmpty && repo.voiceUploads.isEmpty);
      await Future<void>.delayed(const Duration(milliseconds: 100));
      final failed = (await sync.watchMessages('c1').first).single;
      expect(failed.status, ChatMessageStatus.failed);
      expect(
        failed.error,
        "We couldn't find that voice note. Please record it again.",
      );
    });
  });

  group('the mic in the composer (AC-15, AC-21, AC-42)', () {
    late _FakeRecorder recorder;
    late DateTime now;
    late VoiceNoteRecorder voice;
    late List<VoiceNote> notes;
    late List<bool> recordingSignals;
    late int asked;
    late bool micReady;

    setUp(() {
      recorder = _FakeRecorder();
      now = DateTime(2026, 12, 25, 10);
      voice = VoiceNoteRecorder(
        recorder: recorder,
        newPath: () async => recorder.path,
        clock: () => now,
      );
      notes = [];
      recordingSignals = [];
      asked = 0;
      micReady = true;
    });

    tearDown(() async {
      await recorder.cleanUp();
    });

    Widget host() => MaterialApp(
      theme: AppTheme.light,
      home: Scaffold(
        body: Align(
          alignment: Alignment.bottomCenter,
          child: ChatComposer(
            onSend: (_) {},
            voice: voice,
            microphoneReady: () async => micReady,
            askMicrophone: () async => asked++,
            onVoiceNote: notes.add,
            onRecording: recordingSignals.add,
          ),
        ),
      ),
    );

    Finder mic() => find.bySemanticsLabel(RegExp('^(Record|Recording)'));

    testWidgets('hold, then release, sends the note', (tester) async {
      await tester.pumpWidget(host());
      final gesture = await tester.startGesture(tester.getCenter(mic()));
      await tester.pump();
      await tester.pump();
      expect(find.text('Slide to cancel'), findsOneWidget);
      expect(recordingSignals, [true]);

      now = now.add(const Duration(seconds: 2));
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.text('0:02'), findsOneWidget);

      await gesture.up();
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump();
      expect(notes.single.durationMs, 2000);
      expect(recordingSignals, [true, false]);
      expect(find.text('Slide to cancel'), findsNothing);
      voice.dispose();
    });

    testWidgets('a quick tap records nothing and says "Hold to record"', (
      tester,
    ) async {
      await tester.pumpWidget(host());
      final gesture = await tester.startGesture(tester.getCenter(mic()));
      await tester.pump();
      now = now.add(const Duration(milliseconds: 300));
      await gesture.up();
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump();
      await tester.pump();
      expect(notes, isEmpty);
      expect(find.text('Hold to record'), findsOneWidget);
      voice.dispose();
    });

    testWidgets('sliding left cancels the note', (tester) async {
      await tester.pumpWidget(host());
      final start = tester.getCenter(mic());
      final gesture = await tester.startGesture(start);
      await tester.pump();
      await tester.pump();
      now = now.add(const Duration(seconds: 3));
      await gesture.moveBy(const Offset(-60, 0));
      await tester.pump();
      expect(find.text('Slide to cancel'), findsOneWidget);
      await gesture.moveBy(const Offset(-80, 0));
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump();
      await gesture.up();
      await tester.pump();
      expect(notes, isEmpty);
      expect(recorder.cancelled, 1);
      expect(recordingSignals, [true, false]);
      expect(find.text('Slide to cancel'), findsNothing);
      voice.dispose();
    });

    testWidgets('without the microphone it asks first and records nothing', (
      tester,
    ) async {
      micReady = false;
      await tester.pumpWidget(host());
      final gesture = await tester.startGesture(tester.getCenter(mic()));
      await tester.pump();
      await gesture.up();
      await tester.pump();
      expect(asked, 1);
      expect(recorder.started, 0);
      expect(find.text('Slide to cancel'), findsNothing);
      voice.dispose();
    });

    testWidgets('a busy microphone says so in plain words', (tester) async {
      recorder.startResult = false;
      await tester.pumpWidget(host());
      final gesture = await tester.startGesture(tester.getCenter(mic()));
      await tester.pump();
      await tester.pump();
      await gesture.up();
      await tester.pump();
      expect(
        find.textContaining("We couldn't start recording."),
        findsOneWidget,
      );
      expect(recordingSignals, isEmpty);
      voice.dispose();
    });

    testWidgets('a hold keeps the keyboard up and the box in place', (
      tester,
    ) async {
      await tester.pumpWidget(host());
      await tester.tap(find.byType(TextField));
      await tester.pump();
      expect(tester.testTextInput.isVisible, isTrue);

      final gesture = await tester.startGesture(tester.getCenter(mic()));
      await tester.pump();
      await tester.pump();
      expect(find.text('Slide to cancel'), findsOneWidget);
      expect(tester.testTextInput.isVisible, isTrue);
      expect(find.byType(TextField), findsOneWidget);

      now = now.add(const Duration(seconds: 2));
      await gesture.up();
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump();
      expect(notes, hasLength(1));
      voice.dispose();
    });

    testWidgets('a composer taken away mid hold throws the note away', (
      tester,
    ) async {
      final show = ValueNotifier(true);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: ValueListenableBuilder<bool>(
              valueListenable: show,
              builder: (_, visible, _) => visible
                  ? Align(
                      alignment: Alignment.bottomCenter,
                      child: ChatComposer(
                        onSend: (_) {},
                        voice: voice,
                        microphoneReady: () async => true,
                        onVoiceNote: notes.add,
                        onRecording: recordingSignals.add,
                      ),
                    )
                  : const ChatClosedBar(text: 'This chat is closed.'),
            ),
          ),
        ),
      );
      final gesture = await tester.startGesture(tester.getCenter(mic()));
      await tester.pump();
      await tester.pump();
      expect(voice.recording, isTrue);

      // Sending closes: the closed bar takes the composer's place.
      show.value = false;
      await tester.pump();
      expect(voice.recording, isFalse);
      expect(recorder.cancelled, 1);
      expect(recordingSignals, [true, false]);
      await gesture.up();
      await tester.pump();
      expect(notes, isEmpty);
      voice.dispose();
    });

    testWidgets('during a call a press says why and records nothing', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: Align(
              alignment: Alignment.bottomCenter,
              child: ChatComposer(
                onSend: (_) {},
                voice: voice,
                microphoneReady: () async => true,
                onVoiceNote: notes.add,
                onRecording: recordingSignals.add,
                recordingBlocked: () =>
                    "You can't record a voice note during a call.",
              ),
            ),
          ),
        ),
      );
      final gesture = await tester.startGesture(tester.getCenter(mic()));
      await tester.pump();
      await gesture.up();
      await tester.pump();
      expect(
        find.text("You can't record a voice note during a call."),
        findsOneWidget,
      );
      expect(recorder.started, 0);
      expect(recordingSignals, isEmpty);
      voice.dispose();
    });

    testWidgets('typing swaps the mic for Send', (tester) async {
      await tester.pumpWidget(host());
      expect(mic(), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'hi');
      await tester.pump();
      expect(mic(), findsNothing);
      expect(find.byTooltip('Send'), findsOneWidget);
      voice.dispose();
    });
  });

  group('the voice note bubble (AC-15)', () {
    late _FakePlayer player;

    setUp(() => player = _FakePlayer());

    ChatMessage note({String? localPath}) => ChatMessage(
      id: 'm1',
      clientId: 'k1',
      chatId: 'c1',
      senderId: 'd1',
      kind: 'voice',
      media: ChatMedia(
        format: 'm4a',
        durationMs: 12400,
        waveform: const [0.2, 0.9, 0.4],
        localPath: localPath,
      ),
      createdAt: DateTime(2026, 12, 25, 10),
    );

    Widget host(
      ChatMessage message,
      Future<File?> Function(ChatMessage) load,
    ) => ProviderScope(
      overrides: [voicePlayerProvider.overrideWithValue(player)],
      child: MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: Center(
            child: ChatVoiceNote(
              message: message,
              load: load,
              color: Colors.black,
              playedColor: Colors.blue,
            ),
          ),
        ),
      ),
    );

    testWidgets('shows the length, plays from the file, and steps the speed', (
      tester,
    ) async {
      final file = File('/tmp/m1.m4a');
      await tester.pumpWidget(host(note(), (_) async => file));
      await tester.pump();

      expect(find.text('0:12'), findsOneWidget);
      expect(find.text('1x'), findsOneWidget);

      await tester.tap(find.bySemanticsLabel('Play voice note, 0:12'));
      await tester.pump();
      expect(player.toggled, [('k1', '/tmp/m1.m4a')]);
      expect(find.bySemanticsLabel('Pause voice note'), findsOneWidget);

      // While it plays, the length shows the place reached.
      player.set(
        player.playback.value.copyWith(position: const Duration(seconds: 5)),
      );
      await tester.pump();
      expect(find.text('0:05'), findsOneWidget);

      await tester.tap(find.bySemanticsLabel(RegExp('^Playback speed 1x')));
      await tester.pump();
      expect(find.text('1.5x'), findsOneWidget);
    });

    testWidgets('a note that did not load offers to try again', (tester) async {
      var tries = 0;
      await tester.pumpWidget(
        host(note(), (_) async {
          tries++;
          return null;
        }),
      );
      await tester.pump();
      final retry = find.bySemanticsLabel(
        "Voice note didn't load. Double tap to try again.",
      );
      expect(retry, findsOneWidget);
      await tester.tap(retry);
      await tester.pump();
      expect(tries, 2);
      expect(player.toggled, isEmpty);
    });
  });
}

class _FakeRecorder implements VoiceRecorder {
  _FakeRecorder() {
    final dir = Directory.systemTemp.createTempSync('voice_rec');
    path = '${dir.path}/note.m4a';
  }

  late final String path;
  bool startResult = true;
  int started = 0;
  int cancelled = 0;
  final _levels = StreamController<double>.broadcast();

  void emit(double level) => _levels.add(level);

  @override
  Stream<double> get levels => _levels.stream;

  @override
  Future<bool> start(String path) async {
    if (!startResult) return false;
    started++;
    File(path).writeAsBytesSync([0, 0, 0, 0x20]);
    return true;
  }

  @override
  Future<String?> stop() async => path;

  @override
  Future<void> cancel() async {
    cancelled++;
  }

  @override
  Future<void> dispose() async {}

  Future<void> cleanUp() async {
    await _levels.close();
    final dir = File(path).parent;
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  }
}

class _FakePlayer implements VoicePlayer {
  final _playback = ValueNotifier(const VoicePlayback());
  final toggled = <(String, String)>[];

  void set(VoicePlayback value) => _playback.value = value;

  @override
  ValueListenable<VoicePlayback> get playback => _playback;

  @override
  Future<bool> toggle(String key, String path) async {
    toggled.add((key, path));
    final now = _playback.value;
    _playback.value = now.key == key
        ? now.copyWith(playing: !now.playing)
        : now.copyWith(key: key, playing: true, position: Duration.zero);
    return true;
  }

  @override
  Future<void> cycleSpeed() async => _playback.value = _playback.value.copyWith(
    speed: nextVoiceSpeed(_playback.value.speed),
  );

  @override
  Future<void> pause() async =>
      _playback.value = _playback.value.copyWith(playing: false);

  @override
  void dispose() {}
}

class _VoiceRepo extends ChatRepository {
  _VoiceRepo() : super(apiService: ApiService.withDio(Dio()));

  ChatSendResult Function(Map<String, dynamic> body) answer = (_) =>
      const ChatSendRetryLater();
  bool hold = false;
  final voiceUploads =
      <({String name, int durationMs, List<double> waveform})>[];
  final sends = <Map<String, dynamic>>[];

  @override
  Future<ChatUploadResult> uploadVoice(
    String chatId, {
    required File file,
    required int durationMs,
    List<double> waveform = const [],
    void Function(double progress)? onProgress,
  }) async {
    if (hold) return const ChatUploadRetryLater();
    voiceUploads.add((
      name: file.uri.pathSegments.last,
      durationMs: durationMs,
      waveform: waveform,
    ));
    onProgress?.call(1);
    return const ChatUploaded('voice-tok');
  }

  @override
  Future<ChatSendResult> send(
    String chatId, {
    required String clientId,
    required String kind,
    String? text,
    String? mediaToken,
    ChatLocation? location,
    String? replyTo,
    List<String> mentions = const [],
  }) async {
    if (hold) return const ChatSendRetryLater();
    final body = {
      'clientId': clientId,
      'kind': kind,
      'text': text,
      'mediaToken': mediaToken,
    };
    sends.add(body);
    return answer(body);
  }

  @override
  Future<ApiResponse<List<ChatMessage>>> messages(
    String chatId, {
    String? after,
    String? before,
    int limit = 50,
  }) async => ApiResponse.success(data: const []);
}
