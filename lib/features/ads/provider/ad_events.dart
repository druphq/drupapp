import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/repository/auth_repository.dart';
import '../repository/ads_repository.dart';

/// What happened to a banner: it was seen, or tapped.
abstract final class AdEventType {
  static const view = 'view';
  static const tap = 'tap';
}

class _AdEvent {
  const _AdEvent(this.adId, this.type, this.placement, {this.attempts = 0});

  final String adId;
  final String type;
  final String placement;

  /// How many times this event already failed to send.
  final int attempts;

  _AdEvent retried() => _AdEvent(adId, type, placement, attempts: attempts + 1);

  Map<String, dynamic> toJson() => {
    'adId': adId,
    'type': type,
    'placement': placement,
  };
}

/// Counts banner views and taps and sends them in batches (spec 0010, AC-15,
/// AC-18).
///
/// A view counts once per ad per slot per app session, a tap every time. The
/// queue goes out at 10 events, 30 seconds after the first waiting event, and
/// when the app goes to the background, at most 20 events a batch. A batch
/// that fails is tried once more with the next send, then dropped. Nothing is
/// sent without a token, and signing out forgets the queue and the views
/// already counted. A failure never reaches the person.
class AdEvents {
  AdEvents({
    required Future<bool> Function(List<Map<String, dynamic>> events) send,
    required Future<bool> Function() hasToken,
  }) : _send = send,
       _hasToken = hasToken;

  /// The most events one request carries (the server's limit).
  static const batchSize = 20;

  /// How many waiting events send at once without waiting for the timer.
  static const sendAt = 10;

  /// How long the first waiting event waits before the queue goes out.
  static const sendEvery = Duration(seconds: 30);

  final Future<bool> Function(List<Map<String, dynamic>> events) _send;
  final Future<bool> Function() _hasToken;

  /// `adId:placement` pairs whose view this app session already counted.
  final _viewed = <String>{};
  final _queue = <_AdEvent>[];
  Timer? _timer;
  Future<void>? _sending;

  /// Bumped on sign out, so a send already running keeps nothing for later.
  int _generation = 0;

  /// True after a send that did not go out (no token, offline, refused), so
  /// new events wait for the timer instead of trying again on every one.
  bool _holding = false;

  /// Events waiting to go out, for tests.
  int get waiting => _queue.length;

  /// The banner of [adId] first painted in [placement].
  void view(String adId, String placement) {
    if (!_viewed.add('$adId:$placement')) return;
    _add(_AdEvent(adId, AdEventType.view, placement));
  }

  /// The banner of [adId] in [placement] was tapped.
  void tap(String adId, String placement) =>
      _add(_AdEvent(adId, AdEventType.tap, placement));

  void _add(_AdEvent event) {
    _queue.add(event);
    if (_queue.length >= sendAt && !_holding) {
      flush();
    } else {
      _timer ??= Timer(sendEvery, flush);
    }
  }

  /// Send what is waiting now, one batch at a time.
  Future<void> flush() {
    _timer?.cancel();
    _timer = null;
    return _sending ??= _sendBatch().then((sent) {
      _sending = null;
      _holding = !sent;
      // Keep going while batches go out; after a miss, wait for the timer.
      if (sent && _queue.length >= sendAt) {
        flush();
      } else if (_queue.isNotEmpty) {
        _timer ??= Timer(sendEvery, flush);
      }
    });
  }

  /// Send one batch; true when it went out, or there was nothing to send.
  Future<bool> _sendBatch() async {
    if (_queue.isEmpty) return true;
    final generation = _generation;
    final bool hasToken;
    try {
      hasToken = await _hasToken();
    } catch (_) {
      return false;
    }
    if (!hasToken) return false;
    if (generation != _generation) return true;
    final batch = _queue.take(batchSize).toList(growable: false);
    _queue.removeRange(0, batch.length);
    bool sent;
    try {
      sent = await _send(batch.map((e) => e.toJson()).toList());
    } catch (_) {
      sent = false;
    }
    if (sent || generation != _generation) return true;
    // Back to the front once; an event that already failed once is dropped.
    _queue.insertAll(
      0,
      batch.where((e) => e.attempts == 0).map((e) => e.retried()),
    );
    return false;
  }

  /// Forget every waiting event and every counted view (sign out).
  void clear() {
    _generation++;
    _timer?.cancel();
    _timer = null;
    _holding = false;
    _queue.clear();
    _viewed.clear();
  }

  void dispose() {
    _timer?.cancel();
    _timer = null;
  }
}

/// The view and tap counter for this app session.
final adEventsProvider = Provider<AdEvents>((ref) {
  final repository = AdsRepository();
  final events = AdEvents(
    send: repository.sendEvents,
    hasToken: AuthRepository().isAuthenticated,
  );
  ref.onDispose(events.dispose);
  return events;
});
