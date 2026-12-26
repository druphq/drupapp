import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:drup/features/chat/model/chat.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// Chat files on this phone (drupapp spec 0012, AC-19). Each file is
/// downloaded once into the app's own storage and shown from there, named by
/// its message id. A photo, voice note or video waiting to send is kept by
/// its client id until the server saves it, then moved into the cache under
/// its message id, so the sender never downloads their own file. A video's
/// preview image sits beside it as `<id>.thumb.jpg`; everything before the
/// first dot is always the owner's id.
///
/// Downloads use a plain Dio with no login: Cloudinary's links carry their
/// own signature, and the app's client would send the login token to them.
class ChatMediaStore {
  ChatMediaStore({
    required Future<ChatMediaLinks?> Function(String chatId, String messageId)
    freshLinks,
    Future<Directory> Function()? root,
    Dio? dio,
  }) : _freshLinks = freshLinks,
       _root = root ?? getApplicationSupportDirectory,
       _dio = dio ?? Dio();

  /// New one hour links from the server, for when stored ones ran out.
  final Future<ChatMediaLinks?> Function(String chatId, String messageId)
  _freshLinks;
  final Future<Directory> Function() _root;
  final Dio _dio;

  /// Downloads in flight, so two bubbles for one message share one download.
  final _fetching = <String, Future<File?>>{};

  /// How far each download in flight has got, from 0 to 1, by file name.
  final _progress = <String, ValueNotifier<double?>>{};

  /// The second name part of a video's preview image.
  static const _thumbMark = 'thumb';

  static const _mediaDir = 'chat_media';
  static const _outboxDir = 'chat_outbox';

  Future<Directory> _dir(String name) async {
    final dir = Directory('${(await _root()).path}/$name');
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  static String _format(String? format) {
    final f = (format ?? '').toLowerCase().replaceAll(RegExp('[^a-z0-9]'), '');
    return f.isEmpty ? 'jpg' : f;
  }

  Future<File> _mediaFile(String messageId, String? format) async =>
      File('${(await _dir(_mediaDir)).path}/$messageId.${_format(format)}');

  Future<File> _thumbFile(String messageId) async =>
      File('${(await _dir(_mediaDir)).path}/$messageId.$_thumbMark.jpg');

  static bool _isThumb(String name) => name.split('.').contains(_thumbMark);

  /// Copy a picked photo into the app's own storage, where it waits to send
  /// (the picker's copy may be cleared by the phone).
  Future<String> keepOutboxPhoto(String clientId, String sourcePath) =>
      keepOutboxFile(clientId, sourcePath, 'jpg');

  /// Keep a file waiting to send as `<clientId>.<extension>`. With [move],
  /// the source (a recording of this app's own) is deleted after the copy.
  Future<String> keepOutboxFile(
    String clientId,
    String sourcePath,
    String extension, {
    bool move = false,
  }) async {
    final target = File(
      '${(await _dir(_outboxDir)).path}/$clientId.${_format(extension)}',
    );
    final source = File(sourcePath);
    await source.copy(target.path);
    if (move) {
      try {
        await source.delete();
      } catch (_) {}
    }
    return target.path;
  }

  /// Keep a video's preview image waiting to send as
  /// `<clientId>.thumb.jpg`; the source (made by this app) is deleted.
  Future<String> keepOutboxThumb(String clientId, String sourcePath) async {
    final target = File(
      '${(await _dir(_outboxDir)).path}/$clientId.$_thumbMark.jpg',
    );
    final source = File(sourcePath);
    await source.copy(target.path);
    try {
      await source.delete();
    } catch (_) {}
    return target.path;
  }

  /// Every waiting file for [clientId]: its media, and a video's preview.
  Future<List<File>> _waitingFiles(String clientId) async {
    final dir = await _dir(_outboxDir);
    // The outbox holds a few files at most; a plain read is far quicker
    // than waiting on a directory stream, and a send waits on this.
    return [
      for (final entry in dir.listSync())
        if (entry is File &&
            entry.uri.pathSegments.last.split('.').first == clientId)
          entry,
    ];
  }

  /// The server saved a file this phone sent: its waiting file becomes the
  /// cached copy of the saved message.
  Future<void> adopt({
    required String clientId,
    required String messageId,
    String? format,
  }) async {
    try {
      for (final waiting in await _waitingFiles(clientId)) {
        final target = _isThumb(waiting.uri.pathSegments.last)
            ? await _thumbFile(messageId)
            : await _mediaFile(messageId, format);
        if (await target.exists()) {
          await waiting.delete();
        } else {
          await waiting.rename(target.path);
        }
      }
    } catch (e) {
      debugPrint('ChatMediaStore: adopt: $e');
    }
  }

  /// A waiting photo, voice note or video was deleted from the outbox.
  Future<void> removeOutbox(String clientId) async {
    try {
      for (final file in await _waitingFiles(clientId)) {
        await file.delete();
      }
    } catch (e) {
      debugPrint('ChatMediaStore: remove: $e');
    }
  }

  /// How far the download of [message]'s file has got, from 0 to 1; null
  /// when nothing is downloading.
  ValueListenable<double?> downloadProgress(ChatMessage message) =>
      _progress.putIfAbsent(
        message.id ?? message.clientId ?? '',
        () => ValueNotifier<double?>(null),
      );

  /// The message's file on this phone, downloading it the first time. A link
  /// that fails (most often one that ran out) is swapped once for a fresh one
  /// from the server. Null when it can't be had right now.
  Future<File?> fetch(ChatMessage message) {
    final local = message.media?.localPath;
    if (local != null) return Future.value(File(local));
    final id = message.id;
    if (id == null || message.media == null) return Future.value(null);
    // The block body matters: `remove` returns this same future, and handing
    // it back to `whenComplete` would make the download wait on itself.
    return _fetching[id] ??= _download(message).whenComplete(() {
      _fetching.remove(id);
    });
  }

  /// A video's preview image on this phone, downloading it the first time
  /// (AC-16). Null when there is none or it can't be had right now.
  Future<File?> fetchThumb(ChatMessage message) {
    final local = message.media?.thumbPath;
    if (local != null) return Future.value(File(local));
    final id = message.id;
    if (id == null || message.media == null) return Future.value(null);
    final key = '$id.$_thumbMark';
    return _fetching[key] ??= _download(message, thumb: true).whenComplete(() {
      _fetching.remove(key);
    });
  }

  Future<File?> _download(ChatMessage message, {bool thumb = false}) async {
    final id = message.id!;
    final file = thumb
        ? await _thumbFile(id)
        : await _mediaFile(id, message.media?.format);
    if (await file.exists()) return file;
    final stored = thumb ? message.media?.thumbUrl : message.media?.url;
    final expires = message.media?.expiresAt;
    final usable =
        stored != null &&
        (expires == null ||
            expires.isAfter(DateTime.now().add(const Duration(minutes: 1))));
    final progress = thumb ? null : _progress[id];
    if (usable && await _get(stored, file, progress)) return file;
    // A video sent with no preview has none to ask for.
    if (thumb && message.media?.thumbUrl == null) return null;
    final fresh = await _freshLinks(message.chatId, id);
    final link = thumb ? fresh?.thumbUrl : fresh?.url;
    if (link != null && await _get(link, file, progress)) return file;
    return null;
  }

  Future<bool> _get(
    String url,
    File file, [
    ValueNotifier<double?>? progress,
  ]) async {
    final part = File('${file.path}.part');
    try {
      progress?.value = 0;
      await _dio.download(
        url,
        part.path,
        onReceiveProgress: progress == null
            ? null
            : (received, total) {
                if (total > 0) progress.value = received / total;
              },
      );
      await part.rename(file.path);
      return true;
    } catch (e) {
      debugPrint('ChatMediaStore: download failed');
      if (await part.exists()) await part.delete();
      return false;
    } finally {
      progress?.value = null;
    }
  }

  /// Delete files that no message or waiting message on the phone still
  /// owns: the 30 day rule and expired chats remove their rows first (AC-7).
  Future<void> prune({
    required Set<String> messageIds,
    required Set<String> clientIds,
  }) async {
    Future<void> sweep(String dirName, Set<String> keep) async {
      final dir = await _dir(dirName);
      await for (final entry in dir.list()) {
        if (entry is! File) continue;
        final name = entry.uri.pathSegments.last;
        final owner = name.split('.').first;
        if (!keep.contains(owner)) await entry.delete();
      }
    }

    try {
      await sweep(_mediaDir, messageIds);
      await sweep(_outboxDir, clientIds);
    } catch (e) {
      debugPrint('ChatMediaStore: prune: $e');
    }
  }

  /// Signing out deletes every chat file on the phone (AC-7).
  Future<void> wipe() async {
    for (final name in [_mediaDir, _outboxDir]) {
      try {
        final dir = Directory('${(await _root()).path}/$name');
        if (await dir.exists()) await dir.delete(recursive: true);
      } catch (e) {
        debugPrint('ChatMediaStore: wipe: $e');
      }
    }
  }
}
