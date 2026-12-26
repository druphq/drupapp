import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:drup/features/chat/model/chat.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// Chat files on this phone (drupapp spec 0012, AC-19). Each file is
/// downloaded once into the app's own storage and shown from there, named by
/// its message id. A photo or voice note waiting to send is kept by its
/// client id until the server saves it, then moved into the cache under its
/// message id, so the sender never downloads their own file.
///
/// Downloads use a plain Dio with no login: Cloudinary's links carry their
/// own signature, and the app's client would send the login token to them.
class ChatMediaStore {
  ChatMediaStore({
    required Future<String?> Function(String chatId, String messageId)
    freshLink,
    Future<Directory> Function()? root,
    Dio? dio,
  }) : _freshLink = freshLink,
       _root = root ?? getApplicationSupportDirectory,
       _dio = dio ?? Dio();

  /// A new one hour link from the server, for when a stored one ran out.
  final Future<String?> Function(String chatId, String messageId) _freshLink;
  final Future<Directory> Function() _root;
  final Dio _dio;

  /// Downloads in flight, so two bubbles for one message share one download.
  final _fetching = <String, Future<File?>>{};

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

  /// The waiting file for [clientId], whatever its extension.
  Future<File?> _waitingFile(String clientId) async {
    final dir = await _dir(_outboxDir);
    await for (final entry in dir.list()) {
      if (entry is File &&
          entry.uri.pathSegments.last.split('.').first == clientId) {
        return entry;
      }
    }
    return null;
  }

  /// The server saved a file this phone sent: its waiting file becomes the
  /// cached copy of the saved message.
  Future<void> adopt({
    required String clientId,
    required String messageId,
    String? format,
  }) async {
    try {
      final waiting = await _waitingFile(clientId);
      if (waiting == null) return;
      final target = await _mediaFile(messageId, format);
      if (await target.exists()) {
        await waiting.delete();
      } else {
        await waiting.rename(target.path);
      }
    } catch (e) {
      debugPrint('ChatMediaStore: adopt: $e');
    }
  }

  /// A waiting photo or voice note was deleted from the outbox.
  Future<void> removeOutbox(String clientId) async {
    try {
      final file = await _waitingFile(clientId);
      if (file != null) await file.delete();
    } catch (e) {
      debugPrint('ChatMediaStore: remove: $e');
    }
  }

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

  Future<File?> _download(ChatMessage message) async {
    final id = message.id!;
    final file = await _mediaFile(id, message.media?.format);
    if (await file.exists()) return file;
    final stored = message.media?.url;
    final expires = message.media?.expiresAt;
    final usable =
        stored != null &&
        (expires == null ||
            expires.isAfter(DateTime.now().add(const Duration(minutes: 1))));
    if (usable && await _get(stored, file)) return file;
    final fresh = await _freshLink(message.chatId, id);
    if (fresh != null && await _get(fresh, file)) return file;
    return null;
  }

  Future<bool> _get(String url, File file) async {
    final part = File('${file.path}.part');
    try {
      await _dio.download(url, part.path);
      await part.rename(file.path);
      return true;
    } catch (e) {
      debugPrint('ChatMediaStore: download failed');
      if (await part.exists()) await part.delete();
      return false;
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
