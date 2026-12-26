// Slice 6 of drupapp spec 0012: videos. The 30 second rule, shrinking and
// the preview image (AC-16), videos through the outbox with their preview
// (AC-18), the phone's copies of both (AC-19), and the bubble (AC-16).
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:dio/dio.dart';
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:drup/data/api/api_service.dart';
import 'package:drup/features/chat/model/chat.dart';
import 'package:drup/features/chat/provider/chat_sync.dart';
import 'package:drup/features/chat/repository/chat_repository.dart';
import 'package:drup/features/chat/service/chat_database.dart';
import 'package:drup/features/chat/service/chat_media_store.dart';
import 'package:drup/features/chat/ui/chat_video.dart';
import 'package:drup/features/chat/ui/widgets/chat_bubble.dart';
import 'package:drup/network/socket_client.dart';
import 'package:drup/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';

/// A real PNG of [w] by [h], so preview sizes can be read.
Future<Uint8List> _png(int w, int h) async {
  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawRect(
    Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
    Paint()..color = const Color(0xff336699),
  );
  final image = await recorder.endRecording().toImage(w, h);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return data!.buffer.asUint8List();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  group('the rules', () {
    test('a video is refused once it rounds to more than 30 seconds', () {
      expect(chatVideoTooLongFor(30000), isFalse);
      // A camera stopped a moment past 30 s still sends.
      expect(chatVideoTooLongFor(30499), isFalse);
      expect(chatVideoTooLongFor(30500), isTrue);
      expect(chatVideoTooLongFor(40000), isTrue);
    });

    test('a list or a quote shows a video by its icon and caption', () {
      expect(chatPreviewLine('video', null), '🎥 Video');
      expect(chatPreviewLine('video', '  Gate  '), '🎥 Gate');
    });

    test('the model keeps a video preview link and path both ways', () {
      final media = ChatMedia.fromJson({
        'url': 'https://cdn/v.mp4',
        'thumbUrl': 'https://cdn/v.jpg',
        'format': 'mp4',
        'durationMs': 12400,
        'width': 1280,
        'height': 720,
      })!;
      expect(media.thumbUrl, 'https://cdn/v.jpg');
      expect(media.durationMs, 12400);
      expect(ChatMedia.fromJson(media.toJson()), media);
      const waiting = ChatMedia(localPath: '/a.mp4', thumbPath: '/a.jpg');
      expect(ChatMedia.fromJson(waiting.toJson())?.thumbPath, '/a.jpg');
    });
  });

  group('getting a video ready (AC-16)', () {
    late Directory root;
    late _FakeTools tools;

    setUp(() async {
      root = await Directory.systemTemp.createTemp('chat_video_prep');
      tools = _FakeTools(root);
    });

    tearDown(() async {
      if (await root.exists()) await root.delete(recursive: true);
    });

    const picked = ChatPickedVideoFile('/picked.mp4', durationMs: 12000);

    test('shrinks it, reports progress, and takes the preview shape', () async {
      tools.thumbBytes = await _png(9, 16);
      final progress = <double>[];
      final result = await prepareChatVideo(
        tools,
        picked,
        onProgress: progress.add,
      );
      final video = result.video!;
      expect(result.error, isNull);
      expect(video.path, '${root.path}/small.mp4');
      expect(video.durationMs, 12400);
      expect(video.thumbPath, isNotNull);
      // The preview's own size: a portrait video stays portrait.
      expect((video.width, video.height), (9, 16));
      expect(progress, [0.5, 1.0]);
      expect(tools.thumbQualities, [70]);
    });

    test('a preview over 1 MB is made again smaller, then left out', () async {
      tools.thumbBytes = Uint8List(chatVideoThumbMaxBytes + 1);
      final result = await prepareChatVideo(tools, picked);
      expect(result.video?.thumbPath, isNull);
      expect(tools.thumbQualities, [70, 40]);
      // The video still goes, without a preview.
      expect(result.video?.path, '${root.path}/small.mp4');
      expect(
        root.listSync().whereType<File>().where((f) => f.path.endsWith('.jpg')),
        isEmpty,
      );
    });

    test(
      'a video still over 25 MB after shrinking is refused and thrown away',
      () async {
        tools.shrunkBytes = chatVideoMaxBytes + 1;
        final result = await prepareChatVideo(tools, picked);
        expect(result.video, isNull);
        expect(result.error, chatVideoTooBig);
        expect(File('${root.path}/small.mp4').existsSync(), isFalse);
      },
    );

    test('a shrunk copy that reads over 30 seconds is refused', () async {
      tools.shrunkMs = 41000;
      final result = await prepareChatVideo(tools, picked);
      expect(result.error, chatVideoTooLong);
      expect(File('${root.path}/small.mp4').existsSync(), isFalse);
    });

    test('a failed or stopped shrink gives nothing and no words', () async {
      tools.shrinkFails = true;
      final result = await prepareChatVideo(tools, picked);
      expect(result.video, isNull);
      expect(result.error, isNull);
    });
  });

  group('videos through the outbox (AC-16, AC-18)', () {
    late ChatDatabase db;
    late _VideoRepo repo;
    late ChatSync sync;
    late Directory root;

    setUp(() async {
      db = ChatDatabase(NativeDatabase.memory());
      repo = _VideoRepo();
      root = await Directory.systemTemp.createTemp('chat_video_test');
      sync = ChatSync(
        db: db,
        repository: repo,
        socket: SocketClient.instance,
        viewerId: 'me',
        media: ChatMediaStore(
          freshLinks: (_, _) async => null,
          root: () async => root,
        ),
        clock: () => DateTime.utc(2026, 12, 26, 10),
      );
    });

    tearDown(() async {
      sync.dispose();
      await db.close();
      if (await root.exists()) await root.delete(recursive: true);
    });

    Future<(String, String)> made() async {
      final video = File('${root.path}/small.mp4');
      final thumb = File('${root.path}/small.jpg');
      await video.writeAsBytes([0, 0, 0, 0x20]);
      await thumb.writeAsBytes([0xff, 0xd8, 0xff]);
      return (video.path, thumb.path);
    }

    Future<void> settle(bool Function() done) async {
      // Up to 6 seconds: a loaded machine can be slow with files.
      for (var i = 0; i < 300 && !done(); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
    }

    test(
      'a video waits with its preview, uploads both with its caption, then both become the cache',
      () async {
        repo.hold = true;
        final (video, thumb) = await made();
        await sync.sendVideo(
          'c1',
          path: video,
          thumbPath: thumb,
          caption: '  The gate  ',
          durationMs: 12400,
          width: 9,
          height: 16,
        );
        final waiting = (await sync.watchMessages('c1').first).single;
        final id = waiting.clientId;
        expect(waiting.kind, 'video');
        expect(waiting.text, 'The gate');
        expect(waiting.status, ChatMessageStatus.waiting);
        expect(waiting.media?.localPath, '${root.path}/chat_outbox/$id.mp4');
        expect(
          waiting.media?.thumbPath,
          '${root.path}/chat_outbox/$id.thumb.jpg',
        );
        expect(waiting.media?.durationMs, 12400);
        expect(waiting.media?.aspectRatio, 9 / 16);
        // Both copies made by the app moved into its own storage.
        expect(File(video).existsSync(), isFalse);
        expect(File(thumb).existsSync(), isFalse);

        repo.hold = false;
        repo.answer = (body) => ChatSendSaved(
          ChatMessage(
            id: 'm9',
            clientId: body['clientId'] as String,
            chatId: 'c1',
            senderId: 'me',
            kind: 'video',
            text: 'The gate',
            media: const ChatMedia(format: 'mp4', durationMs: 12400),
            createdAt: DateTime.utc(2026, 12, 26, 10),
          ),
        );
        await sync.retry(id!);
        await settle(() => repo.sends.isNotEmpty);
        // Either file may move first: wait for both.
        await settle(
          () =>
              File('${root.path}/chat_media/m9.thumb.jpg').existsSync() &&
              File('${root.path}/chat_media/m9.mp4').existsSync(),
        );

        final upload = repo.videoUploads.single;
        expect(upload.name, '$id.mp4');
        expect(upload.thumb, '$id.thumb.jpg');
        expect(upload.durationMs, 12400);
        expect((upload.width, upload.height), (9, 16));
        expect(repo.sends.single, containsPair('kind', 'video'));
        expect(repo.sends.single, containsPair('mediaToken', 'video-tok'));
        expect(repo.sends.single, containsPair('text', 'The gate'));
        // The video and its preview each became their own cached copy.
        expect(File('${root.path}/chat_media/m9.mp4').existsSync(), isTrue);
        expect(
          File('${root.path}/chat_media/m9.thumb.jpg').existsSync(),
          isTrue,
        );
        expect(Directory('${root.path}/chat_outbox').listSync(), isEmpty);
      },
    );

    test('a lost preview never blocks the video', () async {
      repo.hold = true;
      final (video, thumb) = await made();
      await sync.sendVideo('c1', path: video, thumbPath: thumb);
      await Future<void>.delayed(const Duration(milliseconds: 100));
      final waiting = (await sync.watchMessages('c1').first).single;
      await File(waiting.media!.thumbPath!).delete();
      repo.hold = false;
      await sync.retry(waiting.clientId!);
      await settle(() => repo.videoUploads.isNotEmpty);
      expect(repo.videoUploads.single.thumb, isNull);
    });

    test('a lost video turns red in plain words', () async {
      repo.hold = true;
      final (video, thumb) = await made();
      await sync.sendVideo('c1', path: video, thumbPath: thumb);
      // Let the first try (held back) finish before the file goes.
      await Future<void>.delayed(const Duration(milliseconds: 100));
      final waiting = (await sync.watchMessages('c1').first).single;
      await File(waiting.media!.localPath!).delete();
      repo.hold = false;
      await sync.retry(waiting.clientId!);
      await settle(() => repo.sends.isEmpty && repo.videoUploads.isEmpty);
      await Future<void>.delayed(const Duration(milliseconds: 100));
      final failed = (await sync.watchMessages('c1').first).single;
      expect(failed.status, ChatMessageStatus.failed);
      expect(
        failed.error,
        "We couldn't find that video. Please choose it again.",
      );
      expect(repo.videoUploads, isEmpty);
    });

    test('deleting a waiting video deletes its preview too', () async {
      repo.hold = true;
      final (video, thumb) = await made();
      await sync.sendVideo('c1', path: video, thumbPath: thumb);
      final waiting = (await sync.watchMessages('c1').first).single;
      await sync.discard(waiting.clientId!);
      expect(Directory('${root.path}/chat_outbox').listSync(), isEmpty);
    });
  });

  group("a video's preview on the phone (AC-19)", () {
    late Directory root;
    late _Downloads downloads;
    late List<String> freshAsked;

    setUp(() async {
      root = await Directory.systemTemp.createTemp('chat_video_store');
      downloads = _Downloads();
      freshAsked = [];
    });

    tearDown(() async {
      if (await root.exists()) await root.delete(recursive: true);
    });

    ChatMediaStore store() => ChatMediaStore(
      freshLinks: (chatId, messageId) async {
        freshAsked.add(messageId);
        return (url: 'https://cdn/new.mp4', thumbUrl: 'https://cdn/new.jpg');
      },
      root: () async => root,
      dio: Dio()..httpClientAdapter = downloads,
    );

    ChatMessage clip({String? thumbUrl = 'https://cdn/old.jpg'}) => ChatMessage(
      id: 'm1',
      clientId: null,
      chatId: 'c1',
      kind: 'video',
      media: ChatMedia(
        url: 'https://cdn/old.mp4',
        thumbUrl: thumbUrl,
        format: 'mp4',
        expiresAt: DateTime.now().add(const Duration(minutes: 30)),
      ),
      createdAt: DateTime.now(),
    );

    test('the preview downloads beside the video, once', () async {
      final cache = store();
      final thumb = await cache.fetchThumb(clip());
      expect(thumb?.path, '${root.path}/chat_media/m1.thumb.jpg');
      await cache.fetchThumb(clip());
      expect(downloads.urls, ['https://cdn/old.jpg']);

      final video = await cache.fetch(clip());
      expect(video?.path, '${root.path}/chat_media/m1.mp4');
      // Both belong to the message: cleanup keeps them while it exists.
      await cache.prune(messageIds: {'m1'}, clientIds: {});
      expect(File(thumb!.path).existsSync(), isTrue);
      await cache.prune(messageIds: {}, clientIds: {});
      expect(File(thumb.path).existsSync(), isFalse);
      expect(File(video!.path).existsSync(), isFalse);
    });

    test('a preview link that fails asks for fresh links once', () async {
      downloads.failing = {'https://cdn/old.jpg'};
      final thumb = await store().fetchThumb(clip());
      expect(thumb, isNotNull);
      expect(freshAsked, ['m1']);
      expect(downloads.urls, ['https://cdn/old.jpg', 'https://cdn/new.jpg']);
    });

    test('a video sent without a preview asks for none', () async {
      final thumb = await store().fetchThumb(clip(thumbUrl: null));
      expect(thumb, isNull);
      expect(downloads.urls, isEmpty);
      expect(freshAsked, isEmpty);
    });

    test('the video download reports its progress', () async {
      final cache = store();
      final message = clip();
      final progress = cache.downloadProgress(message);
      final seen = <double?>[];
      progress.addListener(() => seen.add(progress.value));
      await cache.fetch(message);
      expect(seen.first, 0);
      expect(seen.last, isNull);
    });
  });

  group('the gallery (AC-14, AC-16)', () {
    late Directory root;

    setUp(() => root = Directory.systemTemp.createTempSync('chat_gallery'));
    tearDown(() {
      if (root.existsSync()) root.deleteSync(recursive: true);
    });

    Future<ChatPicked?> pick(
      WidgetTester tester,
      XFile? file, {
      int durationMs = 12000,
    }) async {
      ChatPicked? result;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async {
                  result = await pickChatGallery(
                    context,
                    maxSide: 1600,
                    picker: _FakePicker(file),
                    tools: _FakeTools(root)..lengthMs = durationMs,
                  );
                },
                child: const Text('pick'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('pick'));
      // Reading the file is real work: step real time until it answers.
      for (
        var i = 0;
        i < 40 && result == null && find.byType(SnackBar).evaluate().isEmpty;
        i++
      ) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pump();
      }
      return result;
    }

    testWidgets('a video comes back with its length', (tester) async {
      final picked = await pick(
        tester,
        XFile('/clip.mp4', mimeType: 'video/mp4'),
      );
      expect(picked, isA<ChatPickedVideoFile>());
      expect((picked! as ChatPickedVideoFile).durationMs, 12000);
    });

    testWidgets('a video over 30 seconds is refused in plain words', (
      tester,
    ) async {
      final picked = await pick(
        tester,
        XFile('/long.mp4', mimeType: 'video/mp4'),
        durationMs: 40000,
      );
      expect(picked, isNull);
      expect(find.text(chatVideoTooLong), findsOneWidget);
    });

    testWidgets('a document is refused in plain words', (tester) async {
      final pdf = File('${root.path}/notes.pdf')
        ..writeAsBytesSync([0x25, 0x50, 0x44, 0x46]);
      final picked = await pick(
        tester,
        XFile(pdf.path, mimeType: 'application/pdf'),
      );
      expect(picked, isNull);
      expect(find.text(chatNotPhotoOrVideo), findsOneWidget);
    });

    testWidgets('a photo comes back with its size', (tester) async {
      final bytes = (await tester.runAsync(() => _png(4, 3)))!;
      final photo = File('${root.path}/photo.png')..writeAsBytesSync(bytes);
      final picked = await pick(tester, XFile(photo.path));
      expect(picked, isA<ChatPickedPhotoFile>());
      final file = picked! as ChatPickedPhotoFile;
      expect((file.width, file.height), (4, 3));
    });
  });

  group('the video send screen (AC-16)', () {
    late Directory root;

    setUp(() async {
      root = Directory.systemTemp.createTempSync('chat_video_send');
    });

    tearDown(() async {
      if (root.existsSync()) root.deleteSync(recursive: true);
    });

    testWidgets(
      'gets the video ready, then Send hands it back with the caption',
      (tester) async {
        final tools = _FakeTools(root);
        ChatVideoToSend? sent;
        await tester.pumpWidget(
          ProviderScope(
            overrides: [chatVideoToolsProvider.overrideWithValue(tools)],
            child: MaterialApp(
              theme: AppTheme.light,
              home: Builder(
                builder: (context) => TextButton(
                  onPressed: () async {
                    sent = await Navigator.of(context).push<ChatVideoToSend>(
                      MaterialPageRoute(
                        builder: (_) => const ChatVideoSendScreen(
                          picked: ChatPickedVideoFile(
                            '/picked.mp4',
                            durationMs: 12000,
                          ),
                        ),
                      ),
                    );
                  },
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('open'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.text('Send video'), findsOneWidget);
        // Getting ready does real file work: step real time until Send is on.
        for (
          var i = 0;
          i < 40 && find.byTooltip('Send').evaluate().isEmpty;
          i++
        ) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 50)),
          );
          await tester.pump();
        }
        await tester.enterText(find.byType(TextField), '  Here  ');
        await tester.tap(find.byTooltip('Send'));
        await tester.pumpAndSettle();
        expect(sent?.caption, 'Here');
        expect(sent?.video.path, '${root.path}/small.mp4');
        expect(sent?.video.durationMs, 12400);
        // Sent copies stay for the outbox to move.
        expect(File('${root.path}/small.mp4').existsSync(), isTrue);
      },
    );
  });

  group('the video bubble (AC-16)', () {
    ChatMessage clip({ChatMessageStatus status = ChatMessageStatus.sent}) =>
        ChatMessage(
          id: status == ChatMessageStatus.sent ? 'm1' : null,
          clientId: 'k1',
          chatId: 'c1',
          senderId: 'd1',
          kind: 'video',
          text: 'The gate',
          media: const ChatMedia(
            format: 'mp4',
            durationMs: 12400,
            width: 1280,
            height: 720,
          ),
          createdAt: DateTime(2026, 12, 26, 10),
          status: status,
        );

    Widget host(
      ChatMessage message, {
      required Future<File?> Function(ChatMessage) load,
      Future<File?> Function(ChatMessage)? loadThumb,
    }) => MaterialApp(
      theme: AppTheme.light,
      home: Scaffold(
        body: Center(
          child: ChatBubble(
            message: message,
            mine: false,
            loadMedia: load,
            loadThumb: loadThumb ?? (_) async => null,
          ),
        ),
      ),
    );

    testWidgets('shows a play icon, the length and the caption', (
      tester,
    ) async {
      await tester.pumpWidget(host(clip(), load: (_) async => null));
      await tester.pump();
      expect(find.text('0:12'), findsOneWidget);
      expect(find.byType(ChatPlayBadge), findsOneWidget);
      expect(find.text('The gate'), findsOneWidget);
      expect(
        find.bySemanticsLabel(
          'Video, 0:12, Double tap to play it full screen.',
        ),
        findsOneWidget,
      );
      final size = tester.getSize(find.byType(ChatPlayBadge));
      expect(size.width >= 48 && size.height >= 48, isTrue);
    });

    testWidgets('a video that did not download offers to try again', (
      tester,
    ) async {
      var tries = 0;
      await tester.pumpWidget(
        host(
          clip(),
          load: (_) async {
            tries++;
            return null;
          },
        ),
      );
      await tester.pump();
      await tester.tap(find.byType(ChatPlayBadge));
      await tester.pump();
      await tester.pump();
      expect(tries, 1);
      expect(find.text("Video didn't load. Tap to try again."), findsOneWidget);

      await tester.tap(find.text("Video didn't load. Tap to try again."));
      await tester.pump();
      await tester.pump();
      expect(tries, 2);
    });

    testWidgets('a waiting video shows its upload and does not open', (
      tester,
    ) async {
      var tries = 0;
      await tester.pumpWidget(
        host(
          clip(status: ChatMessageStatus.waiting),
          load: (_) async {
            tries++;
            return null;
          },
        ),
      );
      await tester.pump();
      expect(find.bySemanticsLabel(RegExp('Waiting to send')), findsOneWidget);
      expect(find.byType(ChatPlayBadge), findsNothing);
      await tester.tap(find.byType(ChatBubble));
      await tester.pump();
      expect(tries, 0);
    });
  });
}

class _FakeTools implements ChatVideoTools {
  _FakeTools(this.root);

  final Directory root;
  Uint8List thumbBytes = Uint8List.fromList([0xff, 0xd8, 0xff]);
  int shrunkBytes = 2 * 1024 * 1024;
  int shrunkMs = 12400;
  bool shrinkFails = false;
  final thumbQualities = <int>[];

  int lengthMs = 12000;

  @override
  Future<int?> durationMs(String path) async => lengthMs;

  @override
  Future<({String path, int sizeBytes, int? durationMs})?> shrink(
    String path, {
    void Function(double progress)? onProgress,
  }) async {
    if (shrinkFails) return null;
    onProgress?.call(0.5);
    onProgress?.call(1);
    final out = File('${root.path}/small.mp4');
    await out.writeAsBytes([0, 0, 0, 0x20]);
    return (path: out.path, sizeBytes: shrunkBytes, durationMs: shrunkMs);
  }

  @override
  Future<void> cancel() async {}

  @override
  Future<String?> thumbnail(String path, {required int quality}) async {
    thumbQualities.add(quality);
    final out = File('${root.path}/small_$quality.jpg');
    await out.writeAsBytes(thumbBytes);
    return out.path;
  }
}

class _FakePicker extends ImagePicker {
  _FakePicker(this.file);

  final XFile? file;

  @override
  Future<XFile?> pickMedia({
    double? maxWidth,
    double? maxHeight,
    int? imageQuality,
    bool requestFullMetadata = true,
  }) async => file;
}

class _VideoRepo extends ChatRepository {
  _VideoRepo() : super(apiService: ApiService.withDio(Dio()));

  ChatSendResult Function(Map<String, dynamic> body) answer = (_) =>
      const ChatSendRetryLater();
  bool hold = false;
  final videoUploads =
      <
        ({String name, String? thumb, int? durationMs, int? width, int? height})
      >[];
  final sends = <Map<String, dynamic>>[];

  @override
  Future<ChatUploadResult> uploadVideo(
    String chatId, {
    required File file,
    File? thumb,
    int? durationMs,
    int? width,
    int? height,
    void Function(double progress)? onProgress,
  }) async {
    if (hold) return const ChatUploadRetryLater();
    videoUploads.add((
      name: file.uri.pathSegments.last,
      thumb: thumb?.uri.pathSegments.last,
      durationMs: durationMs,
      width: width,
      height: height,
    ));
    onProgress?.call(1);
    return const ChatUploaded('video-tok');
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

class _Downloads implements HttpClientAdapter {
  final urls = <String>[];
  Set<String> failing = {};

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final url = options.uri.toString();
    urls.add(url);
    if (failing.contains(url)) {
      return ResponseBody.fromBytes(const [], 403);
    }
    return ResponseBody.fromBytes(const [1, 2, 3], 200);
  }

  @override
  void close({bool force = false}) {}
}
