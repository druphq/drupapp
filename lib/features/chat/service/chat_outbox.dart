import 'dart:async';

import 'package:drup/features/chat/model/chat.dart';
import 'package:drup/features/chat/repository/chat_repository.dart';
import 'package:flutter/foundation.dart';

/// One message waiting to send, as the outbox needs it: its [kind], the
/// text or caption in [body], and anything else the send needs as JSON in
/// [extra] (a photo's file and token, or a location pin).
typedef OutboxItem = ({
  String clientId,
  String chatId,
  String body,
  String kind,
  String? extra,
});

/// Where the outbox keeps its messages: the drift database in the app, an
/// in memory fake in tests.
abstract class OutboxStore {
  /// Messages still waiting for [ownerId], oldest first.
  Future<List<OutboxItem>> waiting(String ownerId);

  /// The server saved [message]: keep it and drop the waiting copy.
  Future<void> saved(String clientId, ChatMessage message);

  /// The server refused it for good: it turns red with [error].
  Future<void> failed(String clientId, String error);
}

/// Sends messages written on this phone, in the order written for each chat,
/// and tries again until the server answers (drupapp spec 0012, AC-11).
///
/// A send that gets no answer (offline, a server fault, 429) leaves that
/// chat's queue where it is and tries again after 2, 5, 15 and 30 seconds,
/// then every 60 seconds while online. [kick] sends at once: when a message
/// is written, and when the connection or the app comes back. A refusal (403
/// closed, 422 invalid) marks that one message failed and moves on.
class ChatOutbox {
  ChatOutbox({
    required OutboxStore store,
    required Future<ChatSendResult> Function(OutboxItem item) send,
    required String ownerId,
  }) : _store = store,
       _send = send,
       _ownerId = ownerId;

  final OutboxStore _store;
  final Future<ChatSendResult> Function(OutboxItem item) _send;
  final String _ownerId;

  /// The waits between tries, then [steadyDelay] for every later try.
  static const retryDelays = [
    Duration(seconds: 2),
    Duration(seconds: 5),
    Duration(seconds: 15),
    Duration(seconds: 30),
  ];
  static const steadyDelay = Duration(seconds: 60);

  bool _online = true;
  bool _draining = false;
  bool _again = false;
  bool _disposed = false;
  int _failures = 0;
  Timer? _timer;

  /// Whether a retry is waiting on its timer (for tests).
  @visibleForTesting
  bool get retryScheduled => _timer?.isActive ?? false;

  /// The phone lost or found its connection. Timed retries stop while
  /// offline; coming back sends at once.
  void setOnline(bool online) {
    if (_online == online) return;
    _online = online;
    if (online) {
      kick(fresh: true);
    } else {
      _timer?.cancel();
      _timer = null;
    }
  }

  /// Send what is waiting now. [fresh] restarts the wait sequence at 2
  /// seconds, for when the connection or the app comes back.
  void kick({bool fresh = false}) {
    if (_disposed) return;
    if (fresh) _failures = 0;
    _timer?.cancel();
    _timer = null;
    unawaited(_drain());
  }

  Future<void> _drain() async {
    if (_disposed) return;
    if (_draining) {
      _again = true;
      return;
    }
    _draining = true;
    var retry = false;
    try {
      do {
        _again = false;
        retry = false;
        final items = await _store.waiting(_ownerId);
        // A chat whose message got no answer waits, so its later messages
        // never overtake it.
        final held = <String>{};
        for (final item in items) {
          if (_disposed) return;
          if (held.contains(item.chatId)) continue;
          final result = await _send(item);
          if (_disposed) return;
          switch (result) {
            case ChatSendSaved(:final message):
              await _store.saved(item.clientId, message);
            case ChatSendRefused(:final message):
              await _store.failed(item.clientId, message);
            case ChatSendRetryLater():
              held.add(item.chatId);
              retry = true;
          }
        }
      } while (_again && !_disposed);
    } catch (e) {
      debugPrint('ChatOutbox: $e');
      retry = true;
    } finally {
      _draining = false;
    }
    if (_disposed) return;
    if (retry) {
      _scheduleRetry();
    } else {
      _failures = 0;
    }
  }

  void _scheduleRetry() {
    if (!_online) return;
    final delay = _failures < retryDelays.length
        ? retryDelays[_failures]
        : steadyDelay;
    _failures++;
    _timer?.cancel();
    _timer = Timer(delay, () => unawaited(_drain()));
  }

  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _timer = null;
  }
}
