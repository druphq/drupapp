import 'dart:async';

import 'package:drup/features/calls/model/call.dart';
import 'package:drup/features/calls/provider/missed_calls_notifier.dart';
import 'package:drup/features/calls/repository/calls_repository.dart';
import 'package:drup/network/socket_events.dart';
import 'package:flutter_test/flutter_test.dart';

/// Spec 0009, AC-12: the missed call badges per caller, what reloads them,
/// and clearing one.
void main() {
  group('MissedCalls', () {
    test('reads byCaller and skips empty or zero entries', () {
      final missed = MissedCalls.fromJson({
        'byCaller': [
          {'callerId': 'd1', 'count': 2},
          {'callerId': 'p2', 'count': 1},
          {'callerId': '', 'count': 4},
          {'callerId': 'p3', 'count': 0},
        ],
      });
      expect(missed.byCaller, {'d1': 2, 'p2': 1});
      expect(MissedCalls.fromJson(null), MissedCalls.none);
      expect(MissedCalls.fromJson({'byCaller': 'nope'}), MissedCalls.none);
    });

    test("one caller's badge, or every caller's when the id is unknown", () {
      const missed = MissedCalls({'d1': 2, 'd2': 1});
      expect(missed.countFrom('d1'), 2);
      expect(missed.countFrom('x'), 0);
      // A rider's screen has no driver user id: it counts every caller.
      expect(missed.countFrom(''), 3);
      expect(missed.countFrom(null), 3);
      expect(missed.callersFor(''), ['d1', 'd2']);
      expect(missed.callersFor('x'), isEmpty);
      expect(missed.without(['d1']).byCaller, {'d2': 1});
    });
  });

  group('MissedCallsNotifier', () {
    late _FakeRepo repo;
    late StreamController<CallSocketEvent> events;
    late MissedCallsNotifier notifier;

    setUp(() {
      repo = _FakeRepo();
      events = StreamController<CallSocketEvent>.broadcast();
      repo.next = const MissedCalls({'p1': 1, 'p2': 2});
      notifier = MissedCallsNotifier(
        repository: repo,
        events: events.stream,
        rideId: 'host',
      );
    });

    tearDown(() {
      notifier.dispose();
      events.close();
    });

    test('loads when the screen opens', () async {
      await pumpEventQueue();
      expect(repo.reads, ['host']);
      expect(notifier.state.countFrom('p2'), 2);
    });

    test(
      'reloads on call:missed, call:cancelled and a missed call push',
      () async {
        await pumpEventQueue();
        repo.next = const MissedCalls({'p1': 2, 'p2': 2});
        events.add(const CallSocketEvent(SocketEvents.callMissed, {}));
        await pumpEventQueue();
        expect(notifier.state.countFrom('p1'), 2);

        events.add(const CallSocketEvent(SocketEvents.callCancelled, {}));
        await pumpEventQueue();
        repo.missedChanged(); // the push, or the app coming back
        await pumpEventQueue();
        expect(repo.reads, hasLength(4));

        // Other call events don't touch the badges.
        events.add(const CallSocketEvent(SocketEvents.callAccepted, {}));
        await pumpEventQueue();
        expect(repo.reads, hasLength(4));
      },
    );

    test(
      "tapping a passenger's Call clears only that badge, at once",
      () async {
        await pumpEventQueue();
        final seen = notifier.markSeen('p2');
        expect(notifier.state.countFrom('p2'), 0);
        expect(notifier.state.countFrom('p1'), 1);
        await seen;
        expect(repo.seen, [('host', 'p2')]);
      },
    );

    test("a rider's Call clears every caller on their ride", () async {
      await pumpEventQueue();
      await notifier.markSeen('');
      expect(notifier.state.countFrom(''), 0);
      expect(repo.seen, [('host', 'p1'), ('host', 'p2')]);
    });

    test('nothing to clear sends nothing', () async {
      await pumpEventQueue();
      await notifier.markSeen('nobody');
      expect(repo.seen, isEmpty);
    });

    test('a slow read that started before the clear does not bring the '
        'badge back', () async {
      await pumpEventQueue();
      final slow = Completer<MissedCalls>();
      repo.pending = slow;
      final read = notifier.refresh();
      final seen = notifier.markSeen('p2');
      slow.complete(const MissedCalls({'p1': 1, 'p2': 2}));
      await read;
      await seen;
      expect(notifier.state.countFrom('p2'), 0);
    });
  });
}

class _FakeRepo implements CallsRepository {
  MissedCalls next = MissedCalls.none;
  Completer<MissedCalls>? pending;
  final reads = <String>[];
  final seen = <(String, String)>[];
  final _changes = StreamController<void>.broadcast();

  @override
  Future<MissedCalls> missed(String rideId) {
    reads.add(rideId);
    final wait = pending;
    pending = null;
    return wait?.future ?? Future.value(next);
  }

  @override
  Future<void> markMissedSeen(String rideId, String callerId) async =>
      seen.add((rideId, callerId));

  @override
  Stream<void> get missedChanges => _changes.stream;

  @override
  void missedChanged() => _changes.add(null);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
