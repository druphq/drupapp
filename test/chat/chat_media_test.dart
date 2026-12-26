// Slice 4 of drupapp spec 0012: photos and location pins through the outbox,
// the media cache, and the previews that name them.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:drup/data/api/api_service.dart';
import 'package:drup/features/chat/model/chat.dart';
import 'package:drup/features/chat/provider/chat_sync.dart';
import 'package:drup/features/chat/repository/chat_repository.dart';
import 'package:drup/features/chat/service/chat_database.dart';
import 'package:drup/features/chat/service/chat_media_store.dart';
import 'package:drup/network/socket_client.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  group('the message model (AC-14, AC-17, AC-26)', () {
    test('reads media links and a location pin from the server', () {
      final photo = ChatMessage.fromJson({
        'id': 'm1',
        'chatId': 'c1',
        'kind': 'photo',
        'text': 'The gate',
        'media': {
          'url': 'https://res.cloudinary.com/x/image/download?sig',
          'expiresAt': '2026-12-25T11:00:00.000Z',
          'format': 'jpg',
          'width': 1600,
          'height': 1200,
        },
        'createdAt': '2026-12-25T10:00:00.000Z',
      });
      expect(photo.media?.format, 'jpg');
      expect(photo.media?.aspectRatio, closeTo(4 / 3, 0.001));
      expect(photo.location, isNull);

      final pin = ChatMessage.fromJson({
        'id': 'm2',
        'chatId': 'c1',
        'kind': 'location',
        'location': {'lat': 6.5, 'lng': '3.3'},
        'createdAt': '2026-12-25T10:00:00.000Z',
      });
      expect(
        pin.location,
        const ChatLocation(lat: 6.5, lng: 3.3, label: 'Shared location'),
      );
    });

    test('names photos and pins in previews', () {
      expect(chatPreviewLine('photo', null), '📷 Photo');
      expect(chatPreviewLine('photo', ' The gate '), '📷 The gate');
      expect(chatPreviewLine('location', null), '📍 Location');
      expect(chatPreviewLine('text', 'hi'), 'hi');
    });
  });

  group('photos and pins through the outbox (AC-14, AC-17, AC-18)', () {
    late ChatDatabase db;
    late _MediaRepo repo;
    late ChatSync sync;
    late Directory root;
    late ChatMediaStore media;
    late DateTime now;

    setUp(() async {
      db = ChatDatabase(NativeDatabase.memory());
      repo = _MediaRepo();
      root = await Directory.systemTemp.createTemp('chat_media_test');
      media = ChatMediaStore(
        freshLinks: (_, _) async => null,
        root: () async => root,
      );
      now = DateTime.utc(2026, 12, 25, 10);
      sync = ChatSync(
        db: db,
        repository: repo,
        socket: SocketClient.instance,
        viewerId: 'me',
        media: media,
        clock: () => now,
      );
    });

    tearDown(() async {
      sync.dispose();
      await db.close();
      if (await root.exists()) await root.delete(recursive: true);
    });

    Future<String> picked() async {
      final file = File('${root.path}/picked.jpg');
      await file.writeAsBytes([0xff, 0xd8, 0xff]);
      return file.path;
    }

    /// Wait for the outbox, up to 3 seconds, until [done] holds (or just a
    /// moment when nothing is named).
    Future<void> settle([bool Function()? done]) async {
      for (var i = 0; i < 150; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
        if (done == null ? i >= 2 : done()) return;
      }
    }

    test(
      'a photo waits with its own file, uploads, then sends with its token',
      () async {
        repo.upload = const ChatUploaded('tok-1');
        repo.answer = (body) => ChatSendSaved(
          ChatMessage(
            id: 'm1',
            clientId: body['clientId'] as String,
            chatId: 'c1',
            senderId: 'me',
            kind: 'photo',
            text: body['text'] as String?,
            media: const ChatMedia(format: 'jpg'),
            createdAt: now,
          ),
        );
        repo.hold = true;

        await sync.sendPhoto(
          'c1',
          path: await picked(),
          caption: ' Gate ',
          width: 1600,
          height: 1200,
        );
        final waiting = (await sync.watchMessages('c1').first).single;
        expect(waiting.status, ChatMessageStatus.waiting);
        expect(waiting.kind, 'photo');
        expect(waiting.text, 'Gate');
        // The picked file is copied into the app's own storage.
        expect(
          waiting.media?.localPath,
          '${root.path}/chat_outbox/${waiting.clientId}.jpg',
        );
        expect(waiting.media?.width, 1600);

        repo.hold = false;
        sync.retry(waiting.clientId!);
        await settle();

        expect(repo.uploads, 1);
        expect(repo.sends.single, containsPair('mediaToken', 'tok-1'));
        expect(repo.sends.single, containsPair('kind', 'photo'));
        final saved = (await sync.watchMessages('c1').first).single;
        expect(saved.id, 'm1');
        // The sender's own copy becomes the cached file: no download.
        expect(File('${root.path}/chat_media/m1.jpg').existsSync(), isTrue);
        expect(File(waiting.media!.localPath!).existsSync(), isFalse);
      },
    );

    test(
      'a token from an earlier try is reused while fresh, and uploaded again once old',
      () async {
        repo.upload = const ChatUploaded('tok-1');
        repo.answer = (_) => const ChatSendRetryLater();
        await sync.sendPhoto('c1', path: await picked());
        await settle(() => repo.sends.isNotEmpty);
        await settle();
        expect(repo.uploads, 1);

        final clientId =
            (await sync.watchMessages('c1').first).single.clientId!;
        final extra = jsonDecode((await db.outboxRow(clientId))!.extra!) as Map;
        expect(extra['mediaToken'], 'tok-1');

        // Still fresh: the send goes again without a new upload.
        now = now.add(const Duration(minutes: 10));
        sync.connectionChanged(true);
        await settle(() => repo.sends.length >= 2);
        expect(repo.uploads, 1);
        expect(repo.sends.length, greaterThanOrEqualTo(2));

        // After 50 minutes it is uploaded again.
        now = now.add(const Duration(minutes: 45));
        repo.upload = const ChatUploaded('tok-2');
        sync.connectionChanged(true);
        await settle(() => repo.sends.last['mediaToken'] == 'tok-2');
        expect(repo.uploads, 2);
        expect(repo.sends.last['mediaToken'], 'tok-2');
      },
    );

    test(
      'a refused upload turns the photo red with the server words',
      () async {
        repo.upload = const ChatUploadRefused('Photos can be up to 10 MB.');
        await sync.sendPhoto('c1', path: await picked());
        await settle(() => repo.uploads == 1);
        await settle();
        final message = (await sync.watchMessages('c1').first).single;
        expect(message.status, ChatMessageStatus.failed);
        expect(message.error, 'Photos can be up to 10 MB.');
        expect(repo.sends, isEmpty);
      },
    );

    test('retry drops the old token so the photo uploads again', () async {
      repo.upload = const ChatUploaded('tok-1');
      repo.answer = (_) => const ChatSendRefused(
        "We couldn't find that photo. Please send it again.",
      );
      await sync.sendPhoto('c1', path: await picked());
      await settle(() => repo.sends.isNotEmpty);
      await settle();
      final clientId = (await sync.watchMessages('c1').first).single.clientId!;
      expect(repo.uploads, 1);

      await sync.retry(clientId);
      await settle(() => repo.uploads == 2);
      expect(repo.uploads, 2);
    });

    test('deleting a waiting photo removes its file', () async {
      repo.hold = true;
      await sync.sendPhoto('c1', path: await picked());
      final waiting = (await sync.watchMessages('c1').first).single;
      await sync.discard(waiting.clientId!);
      expect(File(waiting.media!.localPath!).existsSync(), isFalse);
      expect(await sync.watchMessages('c1').first, isEmpty);
    });

    test('a pin sends its position and label', () async {
      repo.answer = (_) => const ChatSendRetryLater();
      await sync.sendLocation(
        'c1',
        const ChatLocation(lat: 6.52, lng: 3.37, label: 'Terminal 2'),
      );
      final waiting = (await sync.watchMessages('c1').first).single;
      expect(waiting.kind, 'location');
      expect(waiting.location?.label, 'Terminal 2');
      await settle(() => repo.sends.isNotEmpty);
      expect(repo.sends.single['location'], {
        'lat': 6.52,
        'lng': 3.37,
        'label': 'Terminal 2',
      });
    });

    test(
      'saved photos and pins keep their media and location on the phone',
      () async {
        await sync.saveMessages([
          ChatMessage.fromJson({
            'id': 'm1',
            'chatId': 'c1',
            'senderId': 'driver',
            'kind': 'photo',
            'media': {
              'url': 'https://x/y',
              'format': 'jpg',
              'width': 10,
              'height': 20,
            },
            'createdAt': '2026-12-25T10:00:00.000Z',
          }),
          ChatMessage.fromJson({
            'id': 'm2',
            'chatId': 'c1',
            'senderId': 'driver',
            'kind': 'location',
            'location': {'lat': 1, 'lng': 2, 'label': 'Here'},
            'createdAt': '2026-12-25T10:00:00.000Z',
          }),
        ]);
        final messages = await sync.watchMessages('c1').first;
        expect(messages.first.media?.url, 'https://x/y');
        expect(messages.first.media?.height, 20);
        expect(messages.last.location?.label, 'Here');
      },
    );

    test('cleanup deletes files no message on the phone owns (AC-7)', () async {
      await Directory('${root.path}/chat_media').create(recursive: true);
      await Directory('${root.path}/chat_outbox').create(recursive: true);
      final kept = File('${root.path}/chat_media/m1.jpg')
        ..writeAsBytesSync([1]);
      final orphan = File('${root.path}/chat_media/gone.jpg')
        ..writeAsBytesSync([1]);
      final orphanWaiting = File('${root.path}/chat_outbox/old.jpg')
        ..writeAsBytesSync([1]);
      await sync.saveMessages([
        ChatMessage(
          id: 'm1',
          clientId: null,
          chatId: 'c1',
          senderId: 'driver',
          kind: 'photo',
          createdAt: now,
        ),
      ]);

      await sync.cleanUp();

      expect(kept.existsSync(), isTrue);
      expect(orphan.existsSync(), isFalse);
      expect(orphanWaiting.existsSync(), isFalse);
    });
  });

  group('the media cache (AC-19)', () {
    late Directory root;
    late _Downloads downloads;
    late List<String> freshAsked;

    setUp(() async {
      root = await Directory.systemTemp.createTemp('chat_cache_test');
      downloads = _Downloads();
      freshAsked = [];
    });

    tearDown(() async {
      if (await root.exists()) await root.delete(recursive: true);
    });

    ChatMediaStore store({String? fresh}) => ChatMediaStore(
      freshLinks: (chatId, messageId) async {
        freshAsked.add(messageId);
        return fresh == null ? null : (url: fresh, thumbUrl: null);
      },
      root: () async => root,
      dio: Dio()..httpClientAdapter = downloads,
    );

    ChatMessage photo({DateTime? expiresAt}) => ChatMessage(
      id: 'm1',
      clientId: null,
      chatId: 'c1',
      kind: 'photo',
      media: ChatMedia(
        url: 'https://cdn/old',
        format: 'jpg',
        expiresAt: expiresAt ?? DateTime.now().add(const Duration(minutes: 30)),
      ),
      createdAt: DateTime.now(),
    );

    test('downloads once into the app storage, without the login', () async {
      final cache = store();
      final first = await cache.fetch(photo());
      final again = await cache.fetch(photo());
      expect(first?.path, '${root.path}/chat_media/m1.jpg');
      expect(await first!.readAsBytes(), [1, 2, 3]);
      expect(again?.path, first.path);
      expect(downloads.urls, ['https://cdn/old']);
      expect(downloads.headers.single.containsKey('Authorization'), isFalse);
    });

    test('a failed link is swapped once for a fresh one', () async {
      downloads.failing = {'https://cdn/old'};
      final file = await store(fresh: 'https://cdn/new').fetch(photo());
      expect(file, isNotNull);
      expect(freshAsked, ['m1']);
      expect(downloads.urls, ['https://cdn/old', 'https://cdn/new']);
    });

    test('a link that already ran out asks for a fresh one first', () async {
      final file = await store(fresh: 'https://cdn/new').fetch(
        photo(expiresAt: DateTime.now().subtract(const Duration(minutes: 1))),
      );
      expect(file, isNotNull);
      expect(downloads.urls, ['https://cdn/new']);
    });

    test(
      'gives up with null when nothing works, leaving no part file',
      () async {
        downloads.failing = {'https://cdn/old'};
        expect(await store().fetch(photo()), isNull);
        final left = Directory('${root.path}/chat_media').listSync();
        expect(left, isEmpty);
      },
    );

    test('wipe deletes every chat file (AC-7)', () async {
      final cache = store();
      await cache.fetch(photo());
      await cache.wipe();
      expect(Directory('${root.path}/chat_media').existsSync(), isFalse);
    });
  });
}

/// Upload and send answers set by each test.
class _MediaRepo extends ChatRepository {
  _MediaRepo() : super(apiService: ApiService.withDio(Dio()));

  ChatUploadResult upload = const ChatUploadRetryLater();
  ChatSendResult Function(Map<String, dynamic> body) answer = (_) =>
      const ChatSendRetryLater();

  /// While true, nothing is sent or uploaded (the phone is "offline").
  bool hold = false;
  int uploads = 0;
  final sends = <Map<String, dynamic>>[];

  @override
  Future<ChatUploadResult> uploadPhoto(
    String chatId, {
    required File file,
    int? width,
    int? height,
    void Function(double progress)? onProgress,
  }) async {
    if (hold) return const ChatUploadRetryLater();
    uploads++;
    onProgress?.call(1);
    return upload;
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
      if (location != null) 'location': location.toJson(),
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

/// Answers downloads with three bytes, or 403 for a failing link.
class _Downloads implements HttpClientAdapter {
  final urls = <String>[];
  final headers = <Map<String, dynamic>>[];
  Set<String> failing = {};

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final url = options.uri.toString();
    urls.add(url);
    headers.add(options.headers);
    if (failing.contains(url)) {
      return ResponseBody.fromBytes(const [], 403);
    }
    return ResponseBody.fromBytes(const [1, 2, 3], 200);
  }

  @override
  void close({bool force = false}) {}
}
