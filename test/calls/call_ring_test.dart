import 'dart:async';

import 'package:drup/features/calls/model/call.dart';
import 'package:drup/features/calls/model/group_call.dart';
import 'package:drup/features/calls/provider/call_notifier.dart';
import 'package:drup/features/calls/repository/calls_repository.dart';
import 'package:drup/features/calls/service/call_media.dart';
import 'package:drup/features/calls/service/callkit_bridge.dart';
import 'package:drup/features/calls/ui/call_screen.dart';
import 'package:drup/network/api_response.dart';
import 'package:flutter_test/flutter_test.dart';

/// Spec 0009, Slice 3: the phone's own ring. One ring per call, Accept and
/// Decline from the ring, the plugin's echo of our own stops, Hang up from
/// the ongoing notification, a call accepted while the app was closed, and
/// the launch cleanup.
void main() {
  late _FakeRepo repo;
  late _FakeRinger ringer;
  late MemoryLiveCallStore store;
  late StreamController<CallSocketEvent> socket;
  late List<Map<String, dynamic>> sent;
  late List<bool> live;
  late CallNotifier notifier;

  setUp(() {
    repo = _FakeRepo();
    ringer = _FakeRinger();
    store = MemoryLiveCallStore();
    socket = StreamController<CallSocketEvent>.broadcast();
    sent = [];
    live = [];
    notifier = CallNotifier(
      repository: repo,
      events: socket.stream,
      emit: (event, data) => sent.add({'event': event, ...data}),
      mediaFactory: _FakeMedia.new,
      ringer: ringer,
      liveStore: store,
      onLiveChanged: live.add,
      pollEvery: const Duration(hours: 1),
      connectTimeout: const Duration(milliseconds: 50),
      endedHold: const Duration(milliseconds: 20),
    );
  });
  tearDown(() async {
    notifier.dispose();
    await socket.close();
    await ringer.controller.close();
  });

  Future<void> tick() async {
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);
  }

  Future<void> event(String type, Map<String, dynamic> data) async {
    socket.add(CallSocketEvent(type, data));
    await tick();
  }

  Future<void> ringEvent(RingAction action, String callId) async {
    ringer.controller.add(RingEvent(action, callId));
    await tick();
  }

  Map<String, dynamic> incomingPush(String callId) => {
    'type': 'incoming_call',
    'callId': callId,
    'rideId': 'r1',
    'callerId': 'u2',
    'callerName': 'Chinedu',
    'roleLabel': 'Your driver',
    'ringSecondsLeft': '28',
  };

  Map<String, dynamic> incomingEvent(String callId) => {
    'call': {
      'id': callId,
      'rideId': 'r1',
      'status': 'ringing',
      'callerRole': 'driver',
      'callerId': 'u2',
      'calleeId': 'u1',
      'ringSecondsLeft': 30,
    },
    'peer': {
      'userId': 'u2',
      'firstName': 'Chinedu',
      'roleLabel': 'Your driver',
    },
  };

  test('the socket event and the push ring once for one call (AC-7)', () async {
    await event('call:incoming', incomingEvent('c1'));
    notifier.onPush(incomingPush('c1'));
    expect(ringer.rung, ['c1']);
    expect(notifier.state.phase, CallPhase.incoming);
    // The ring is the only surface: nothing opens the call screen yet.
    expect(notifier.state.answering, isFalse);
  });

  test(
    'once the phone shows the ring it tells the caller, once (AC-6)',
    () async {
      await event('call:incoming', incomingEvent('c1'));
      notifier.onPush(incomingPush('c1'));
      await tick();
      expect(repo.reached, ['c1']);
    },
  );

  test(
    'a push that beats the socket rings with the caller from the push',
    () async {
      notifier.onPush(incomingPush('c1'));
      expect(notifier.state.peer?.displayName, 'Chinedu');
      expect(notifier.state.rideId, 'r1');
      await event('call:incoming', incomingEvent('c1'));
      expect(ringer.rung, ['c1']);
    },
  );

  test(
    'Accept on the ring opens the call screen, which answers (AC-5, AC-9)',
    () async {
      await event('call:incoming', incomingEvent('c1'));
      await ringEvent(RingAction.accept, 'c1');
      expect(notifier.state.answering, isTrue);

      await notifier.accept();
      expect(repo.accepted, ['c1']);
      expect(notifier.state.answering, isFalse);
      // The plugin already shows the ongoing call for a ring it accepted.
      expect(ringer.ongoing, isEmpty);
      expect(ringer.stopped, isEmpty);
      expect(await store.read(), 'c1');
      expect(live, [true]);
    },
  );

  test(
    'Accept on the call screen swaps the ring for the ongoing notification',
    () async {
      await event('call:incoming', incomingEvent('c1'));
      await notifier.accept();
      expect(ringer.stopped, ['c1']);
      expect(ringer.ongoing, ['c1']);
    },
  );

  test(
    "Decline on the ring declines, and the ring's echo is ignored (AC-10)",
    () async {
      await event('call:incoming', incomingEvent('c1'));
      await ringEvent(RingAction.decline, 'c1');
      expect(repo.declined, ['c1']);
      expect(notifier.state.isIdle, isTrue);

      await ringEvent(RingAction.ended, 'c1');
      expect(repo.declined, ['c1']);
      expect(repo.ended, isEmpty);
    },
  );

  test(
    'a stopped ring echoing back does not close the No answer screen',
    () async {
      await notifier.startCall(rideId: 'r1', peer: _driverPeer);
      await event('call:missed', {'callId': 'c1'});
      expect(notifier.state.outcome, CallOutcome.noAnswer);
      await ringEvent(RingAction.ended, 'c1');
      expect(notifier.state.outcome, CallOutcome.noAnswer);
    },
  );

  test(
    'the caller gets the ongoing notification; its Hang up ends the call (AC-19)',
    () async {
      await notifier.startCall(rideId: 'r1', peer: _driverPeer);
      await event('call:accepted', {'callId': 'c1'});
      expect(ringer.ongoing, ['c1']);
      expect(await store.read(), 'c1');

      await ringEvent(RingAction.ended, 'c1');
      expect(repo.ended, [('c1', 'hangup')]);
      expect(ringer.stopped, contains('c1'));
      expect(await store.read(), isNull);
      expect(live, [true, false]);
    },
  );

  test(
    'the ring running out on the phone leaves the miss to the server (AC-8)',
    () async {
      await event('call:incoming', incomingEvent('c1'));
      await ringEvent(RingAction.timedOut, 'c1');
      expect(notifier.state.isIdle, isTrue);
      expect(repo.declined, isEmpty);
    },
  );

  test('the caller giving up stops the ring by push (AC-11)', () async {
    notifier.onPush(incomingPush('c1'));
    notifier.onPush({'type': 'call_cancelled', 'callId': 'c1'});
    expect(notifier.state.isIdle, isTrue);
    expect(ringer.stopped, ['c1']);
  });

  test(
    'accepted while the app was closed: the call is picked up and answered',
    () async {
      ringer.accepted = 'c9';
      await notifier.recoverOnLaunch();
      expect(notifier.state.callId, 'c9');
      expect(notifier.state.phase, CallPhase.incoming);
      expect(notifier.state.answering, isTrue);
    },
  );

  test(
    'accepted after the ring ran out: You missed this call, with Call back (AC-5)',
    () async {
      ringer.accepted = 'c9';
      repo.onGet = (id) async =>
          ApiResponse.success(data: _session(id, status: 'missed'));
      await notifier.recoverOnLaunch();
      expect(notifier.state.outcome, CallOutcome.missedHere);
      expect(callStatusText(notifier.state), 'You missed this call.');
      expect(notifier.state.canCallAgain, isTrue);
      expect(ringer.stopped, ['c9']);

      await notifier.callAgain();
      // Calls back the person who called (u1 in the fake), on the call's ride,
      // and clears their missed call badge (AC-12).
      expect(repo.started, [('r1', 'u1')]);
      expect(repo.seen, [('r1', 'u1')]);
    },
  );

  group('the ring ends while they are answering (AC-5, found on a phone)', () {
    Future<void> answering() async {
      await event('call:incoming', incomingEvent('c1'));
      await ringEvent(RingAction.accept, 'c1');
      expect(notifier.state.answering, isTrue);
    }

    void expectMissedHere() {
      expect(notifier.state.phase, CallPhase.ended);
      expect(notifier.state.outcome, CallOutcome.missedHere);
      expect(callStatusText(notifier.state), 'You missed this call.');
      expect(notifier.state.canCallAgain, isTrue);
      expect(notifier.state.peer?.firstName, 'Chinedu');
    }

    test('nobody answered in time: the server says missed', () async {
      await answering();
      await event('call:missed', {'callId': 'c1'});
      expectMissedHere();

      // Call back calls the person who rang, on the same ride.
      await notifier.callAgain();
      expect(repo.started, [('r1', 'u2')]);
    });

    test('the caller hung up first: the socket says cancelled', () async {
      await answering();
      await event('call:cancelled', {'callId': 'c1'});
      expectMissedHere();
    });

    test('the caller hung up first: the push says cancelled', () async {
      await answering();
      notifier.onPush({'type': 'call_cancelled', 'callId': 'c1'});
      expectMissedHere();
    });

    test("the phone's own ring ran out", () async {
      await answering();
      await ringEvent(RingAction.timedOut, 'c1');
      expectMissedHere();
    });

    test('a ring nobody touched still just goes away', () async {
      await event('call:incoming', incomingEvent('c1'));
      await event('call:missed', {'callId': 'c1'});
      expect(notifier.state.isIdle, isTrue);
    });
  });

  test(
    'a call the app was swiped away from is ended as dropped on launch (AC-19)',
    () async {
      await store.save('old');
      await notifier.recoverOnLaunch();
      expect(repo.ended, [('old', 'dropped')]);
      expect(ringer.stopped, ['old']);
      expect(await store.read(), isNull);
    },
  );

  test(
    'both calling: their ring is stopped when the start joins it (AC-14)',
    () async {
      final joined = _session('theirs', status: 'active');
      repo.onStart = () async => ApiResponse.success(
        data: CallSession(
          call: joined.call,
          peer: joined.peer,
          iceServers: joined.iceServers,
          joined: true,
        ),
      );
      await notifier.startCall(rideId: 'r1', peer: _driverPeer);
      expect(ringer.stopped, ['theirs']);
      expect(ringer.ongoing, ['theirs']);
    },
  );

  test(
    'a call still listed after a swipe away is ended as dropped, not shown as missed',
    () async {
      // The plugin keeps an accepted call listed; the server still has it active.
      ringer.accepted = 'c9';
      ringer.showing.add('c9');
      repo.onGet = (id) async =>
          ApiResponse.success(data: _session(id, status: 'active'));
      await notifier.recoverOnLaunch();
      expect(repo.ended, [('c9', 'dropped')]);
      expect(notifier.state.isIdle, isTrue);
      expect(await store.read(), isNull);
    },
  );

  test(
    'both calling: the echo of their stopped ring does not hang up the joined call',
    () async {
      ringer.showing.add(
        'theirs',
      ); // their ring was up when this start went out
      final joined = _session('theirs', status: 'active');
      repo.onStart = () async => ApiResponse.success(
        data: CallSession(
          call: joined.call,
          peer: joined.peer,
          iceServers: joined.iceServers,
          joined: true,
        ),
      );
      await notifier.startCall(rideId: 'r1', peer: _driverPeer);
      // Stopping a ring nobody accepted comes back as a decline.
      await ringEvent(RingAction.decline, 'theirs');
      expect(repo.declined, isEmpty);
      expect(repo.ended, isEmpty);
      expect(notifier.state.phase, CallPhase.connecting);
    },
  );

  test(
    'after answering on the call screen, a real Hang up on the notification still works',
    () async {
      await event('call:incoming', incomingEvent('c1'));
      await notifier.accept();
      // The stopped ring echoes back as a decline, and is ignored...
      await ringEvent(RingAction.decline, 'c1');
      expect(repo.declined, isEmpty);
      // ...but Hang up on the ongoing notification ends the call.
      await ringEvent(RingAction.ended, 'c1');
      expect(repo.ended, [('c1', 'hangup')]);
    },
  );

  test('reads an incoming_call push and refuses a late or wrong one', () {
    final ring = IncomingRing.fromPush({
      'type': 'incoming_call',
      'callId': 'c1',
      'rideId': 'r1',
      'callerId': 'u2',
      'callerName': ' ',
      'roleLabel': 'Passenger',
      'ringSecondsLeft': '12',
    });
    expect(ring?.ringSeconds, 12);
    expect(ring?.displayName, 'Passenger');
    expect(
      IncomingRing.fromPush({
        'type': 'incoming_call',
        'callId': 'c1',
        'ringSecondsLeft': '0',
      }),
      isNull,
    );
    expect(
      IncomingRing.fromPush({'type': 'missed_call', 'callId': 'c1'}),
      isNull,
    );
  });
}

const _driverPeer = CallPeer(
  userId: '',
  firstName: 'Chinedu',
  roleLabel: 'Your driver',
);

CallSession _session(String id, {String status = 'ringing'}) => CallSession(
  call: CallInfo(
    id: id,
    rideId: 'r1',
    status: status,
    callerRole: 'rider',
    callerId: 'u1',
    calleeId: 'u2',
    ringSecondsLeft: status == 'ringing' ? 30 : 0,
  ),
  peer: _driverPeer,
  iceServers: const [
    {
      'urls': ['turn:turn.test:3478'],
      'username': '1:c',
      'credential': 'x',
    },
  ],
);

class _FakeRinger implements CallRinger {
  final controller = StreamController<RingEvent>.broadcast();
  final rung = <String>[];
  final stopped = <String>[];
  final ongoing = <String>[];
  final showing = <String>{};
  String? accepted;

  @override
  Stream<RingEvent> get events => controller.stream;
  @override
  Future<void> ring(IncomingRing ring) async {
    rung.add(ring.callId);
    showing.add(ring.callId);
  }

  @override
  Future<bool> stop(String callId) async {
    stopped.add(callId);
    return showing.remove(callId);
  }

  @override
  Future<void> showOngoing(String callId, CallPeer peer) async {
    ongoing.add(callId);
    showing.add(callId);
  }

  @override
  Future<String?> acceptedCallId() async => accepted;
  @override
  Future<void> stopAll() async {}
}

class _FakeRepo implements CallsRepository {
  // Group calls are not exercised here (drupapp spec 0010).
  @override
  Future<ApiResponse<GroupCallSession>> startGroup(
    String rideId, {
    String? callId,
  }) async => ApiResponse.failure(message: groupCallErrorFallback);

  @override
  Future<ApiResponse<GroupCallSession>> acceptGroup(String callId) async =>
      ApiResponse.failure(message: groupCallErrorFallback);

  @override
  Future<GroupCallSession?> groupCall(String callId) async => null;

  @override
  Future<void> markGroupMissedSeen(String rideId) async {}
  final reached = <String>[];

  @override
  Future<ApiResponse<CallInfo>> markReached(String callId) async {
    reached.add(callId);
    return ApiResponse.success(data: null);
  }

  Future<ApiResponse<CallSession>> Function()? onStart;
  Future<ApiResponse<CallSession>> Function(String callId)? onGet;
  final accepted = <String>[];
  final declined = <String>[];
  final ended = <(String, String)>[];
  final started = <(String, String?)>[];

  @override
  Future<ApiResponse<CallSession>> start(String rideId, {String? calleeId}) {
    started.add((rideId, calleeId));
    return onStart?.call() ??
        Future.value(ApiResponse.success(data: _session('c1')));
  }

  @override
  Future<ApiResponse<CallSession>> get(String callId) =>
      onGet?.call(callId) ??
      Future.value(ApiResponse.success(data: _session(callId)));

  @override
  Future<ApiResponse<CallSession>> accept(String callId) async {
    accepted.add(callId);
    return ApiResponse.success(data: _session(callId, status: 'active'));
  }

  @override
  Future<ApiResponse<CallInfo>> decline(String callId) async {
    declined.add(callId);
    return ApiResponse.success(data: _session(callId, status: 'declined').call);
  }

  @override
  Future<ApiResponse<CallInfo>> end(
    String callId, {
    String reason = 'hangup',
  }) async {
    ended.add((callId, reason));
    return ApiResponse.success(data: _session(callId, status: 'ended').call);
  }

  final seen = <(String, String)>[];

  @override
  Future<MissedCalls> missed(String rideId) async => MissedCalls.none;

  @override
  Future<void> markMissedSeen(String rideId, String callerId) async =>
      seen.add((rideId, callerId));

  @override
  Stream<void> get missedChanges => const Stream.empty();

  @override
  void missedChanged() {}

  @override
  Future<CallingWindow> callingFor(String rideId) async => CallingWindow.closed;
}

class _FakeMedia implements CallMedia {
  @override
  void Function(Map<String, dynamic> candidate)? onLocalCandidate;
  @override
  void Function(CallLinkState state)? onLinkState;
  @override
  Future<void> open(List<Map<String, dynamic>> iceServers) async {}
  @override
  Future<Map<String, dynamic>> createOffer({bool iceRestart = false}) async => {
    'sdp': 'offer',
    'type': 'offer',
  };
  @override
  Future<Map<String, dynamic>> answerOffer(Map<String, dynamic> offer) async =>
      {'sdp': 'answer', 'type': 'answer'};
  @override
  Future<void> acceptAnswer(Map<String, dynamic> answer) async {}
  @override
  Future<void> addRemoteCandidate(Map<String, dynamic> candidate) async {}
  @override
  Future<void> setMicrophoneEnabled(bool enabled) async {}
  @override
  Future<List<AudioRoute>> audioRoutes() async => const [];
  @override
  Future<void> selectRoute(String routeId) async {}
  @override
  String? get currentRoute => null;
  @override
  Future<CallStatsSample?> readStats() async => null;
  @override
  Future<void> close() async {}
}
