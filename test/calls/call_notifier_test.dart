import 'dart:async';

import 'package:drup/features/calls/model/call.dart';
import 'package:drup/features/calls/model/group_call.dart';
import 'package:drup/features/calls/provider/call_notifier.dart';
import 'package:drup/features/calls/repository/calls_repository.dart';
import 'package:drup/features/calls/service/call_media.dart';
import 'package:drup/features/calls/ui/call_screen.dart';
import 'package:drup/network/api_response.dart';
import 'package:flutter_test/flutter_test.dart';

/// The app's call state machine (spec 0009, slice 1): start, ring, answer,
/// the handshake order, hang up, and the ways a call ends.
void main() {
  late _FakeRepo repo;
  late StreamController<CallSocketEvent> socket;
  late List<Map<String, dynamic>> sent;
  late List<_FakeMedia> medias;
  late CallNotifier notifier;
  late List<bool> ringbacks;

  setUp(() {
    repo = _FakeRepo();
    socket = StreamController<CallSocketEvent>.broadcast();
    sent = [];
    medias = [];
    ringbacks = [];
    notifier = CallNotifier(
      repository: repo,
      events: socket.stream,
      emit: (event, data) => sent.add({'event': event, ...data}),
      ringback: ringbacks.add,
      mediaFactory: () {
        final media = _FakeMedia();
        medias.add(media);
        return media;
      },
      pollEvery: const Duration(hours: 1),
      connectTimeout: const Duration(milliseconds: 50),
      endedHold: const Duration(milliseconds: 20),
    );
  });
  tearDown(() async {
    notifier.dispose();
    await socket.close();
  });

  Future<void> tick() => Future<void>.delayed(Duration.zero);
  Future<void> event(String type, Map<String, dynamic> data) async {
    socket.add(CallSocketEvent(type, data));
    await tick();
    await tick();
  }

  List<String> signals() => [
    for (final s in sent)
      if (s['event'] == 'call:signal') s['kind'] as String,
  ];

  group('caller', () {
    test(
      'shows Calling until the other phone shows the ring, then Ringing (AC-6)',
      () async {
        final started = Completer<ApiResponse<CallSession>>();
        repo.onStart = () => started.future;

        final future = notifier.startCall(rideId: 'r1', peer: _driverPeer);
        expect(notifier.state.phase, CallPhase.outgoing);
        expect(callStatusText(notifier.state), 'Calling…');
        expect(notifier.state.peer?.displayName, 'Chinedu');

        started.complete(ApiResponse.success(data: _session('c1')));
        await future;
        expect(notifier.state.callId, 'c1');
        expect(
          callStatusText(notifier.state),
          'Calling…',
          reason: 'the server has the call, but the other phone is not reached',
        );

        await event('call:ringing', {'callId': 'c1'});
        expect(callStatusText(notifier.state), 'Ringing…');
      },
    );

    test('a call the other phone already shows starts on Ringing', () async {
      repo.onStart = () async =>
          ApiResponse.success(data: _session('c1', reached: true));
      await notifier.startCall(rideId: 'r1', peer: _driverPeer);
      expect(callStatusText(notifier.state), 'Ringing…');
    });

    test('the ringback plays only while it says Ringing, and stops when they '
        'answer (AC-6)', () async {
      await notifier.startCall(rideId: 'r1', peer: _driverPeer);
      expect(ringbacks, isEmpty, reason: 'silent while Calling');
      await event('call:ringing', {'callId': 'c1'});
      expect(ringbacks, [true]);
      await event('call:ringing', {'callId': 'c1'});
      expect(ringbacks, [true], reason: 'a repeat changes nothing');
      await event('call:accepted', {'callId': 'c1'});
      expect(ringbacks, [true, false]);
    });

    test('the ringback stops when they decline, nobody answers or the caller '
        'hangs up (AC-6)', () async {
      for (final end in ['declined', 'missed', 'hangup']) {
        ringbacks.clear();
        await notifier.startCall(rideId: 'r1', peer: _driverPeer);
        await event('call:ringing', {'callId': 'c1'});
        if (end == 'hangup') {
          await notifier.hangUp();
        } else {
          await event('call:$end', {'callId': 'c1'});
        }
        await tick();
        expect(ringbacks, [true, false], reason: end);
        notifier.dismiss();
        await Future<void>.delayed(const Duration(milliseconds: 40));
      }
    });

    test("another call's ringing does not change this one", () async {
      await notifier.startCall(rideId: 'r1', peer: _driverPeer);
      await event('call:ringing', {'callId': 'other'});
      expect(callStatusText(notifier.state), 'Calling…');
      expect(ringbacks, isEmpty);
    });

    test('waits for ready before the offer, then connects (AC-9)', () async {
      await notifier.startCall(rideId: 'r1', peer: _driverPeer);
      await event('call:accepted', {'callId': 'c1'});

      expect(notifier.state.phase, CallPhase.connecting);
      expect(medias.single.openedWith, _session('c1').iceServers);
      expect(signals(), isEmpty, reason: 'no offer before the callee is ready');

      await event('call:signal', {
        'callId': 'c1',
        'kind': 'ready',
        'payload': {},
      });
      expect(signals(), ['offer']);

      await event('call:signal', {
        'callId': 'c1',
        'kind': 'answer',
        'payload': {'sdp': 'answer-sdp', 'type': 'answer'},
      });
      expect(medias.single.answer, {'sdp': 'answer-sdp', 'type': 'answer'});

      medias.single.onLinkState!(CallLinkState.connected);
      expect(notifier.state.phase, CallPhase.inCall);
      expect(
        callStatusText(notifier.state, now: notifier.state.connectedAt),
        '00:00',
      );
    });

    test('local candidates go to the other phone over the socket', () async {
      await notifier.startCall(rideId: 'r1', peer: _driverPeer);
      await event('call:accepted', {'callId': 'c1'});
      medias.single.onLocalCandidate!({
        'candidate': 'cand',
        'sdpMid': '0',
        'sdpMLineIndex': 0,
      });
      expect(sent.last, {
        'event': 'call:signal',
        'callId': 'c1',
        'kind': 'candidate',
        'payload': {'candidate': 'cand', 'sdpMid': '0', 'sdpMLineIndex': 0},
      });
    });

    test(
      'an event that beats the start response is held, then applied',
      () async {
        final started = Completer<ApiResponse<CallSession>>();
        repo.onStart = () => started.future;
        final future = notifier.startCall(rideId: 'r1', peer: _driverPeer);

        await event('call:declined', {'callId': 'c1'});
        expect(notifier.state.phase, CallPhase.outgoing);

        started.complete(ApiResponse.success(data: _session('c1')));
        await future;
        expect(notifier.state.outcome, CallOutcome.declined);
        expect(
          callStatusText(notifier.state),
          "They can't take your call right now.",
        );
      },
    );

    test(
      'no answer, and a server error in plain words (AC-11, AC-25)',
      () async {
        await notifier.startCall(rideId: 'r1', peer: _driverPeer);
        await event('call:missed', {'callId': 'c1'});
        expect(callStatusText(notifier.state), 'No answer.');

        notifier.dismiss();
        repo.onStart = () async => ApiResponse.failure(
          message: "They're on another call. Try again in a moment.",
          statusCode: 409,
        );
        await notifier.startCall(rideId: 'r1', peer: _driverPeer);
        expect(notifier.state.outcome, CallOutcome.error);
        expect(
          callStatusText(notifier.state),
          "They're on another call. Try again in a moment.",
        );
      },
    );

    test(
      'hanging up while it rings cancels it on the server and closes',
      () async {
        await notifier.startCall(rideId: 'r1', peer: _driverPeer);
        await notifier.hangUp();
        expect(repo.ended, [('c1', 'hangup')]);
        expect(notifier.state.isIdle, isTrue);
      },
    );

    test(
      'hanging up before the server answered still ends the call there',
      () async {
        final started = Completer<ApiResponse<CallSession>>();
        repo.onStart = () => started.future;
        final future = notifier.startCall(rideId: 'r1', peer: _driverPeer);
        await notifier.hangUp();
        expect(notifier.state.isIdle, isTrue);

        started.complete(ApiResponse.success(data: _session('c1')));
        await future;
        expect(repo.ended, [('c1', 'hangup')]);
        expect(notifier.state.isIdle, isTrue);
      },
    );

    test('a connection that never comes up ends as failed (AC-9)', () async {
      await notifier.startCall(rideId: 'r1', peer: _driverPeer);
      await event('call:accepted', {'callId': 'c1'});
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(notifier.state.outcome, CallOutcome.failed);
      expect(repo.ended, [('c1', 'failed')]);
      expect(medias.single.closed, isTrue);
      expect(callStatusText(notifier.state), "We couldn't connect the call.");
    });
  });

  group('callee', () {
    Future<void> ring() => event('call:incoming', {
      'call': {
        'id': 'c9',
        'rideId': 'r1',
        'status': 'ringing',
        'callerRole': 'rider',
        'callerId': 'u1',
        'calleeId': 'u2',
        'ringSecondsLeft': 30,
      },
      'peer': {
        'userId': 'u1',
        'firstName': 'Ada',
        'photoUrl': null,
        'roleLabel': 'Passenger',
      },
    });

    test(
      'rings, accepts, sends ready, then answers the offer (AC-9)',
      () async {
        await ring();
        expect(notifier.state.phase, CallPhase.incoming);
        expect(notifier.state.peer?.initial, 'A');

        await notifier.accept();
        expect(repo.accepted, ['c9']);
        expect(notifier.state.phase, CallPhase.connecting);
        expect(signals(), ['ready']);

        await event('call:signal', {
          'callId': 'c9',
          'kind': 'offer',
          'payload': {'sdp': 'offer-sdp', 'type': 'offer'},
        });
        expect(medias.single.offer, {'sdp': 'offer-sdp', 'type': 'offer'});
        expect(signals(), ['ready', 'answer']);
      },
    );

    test('a second call while one is going is ignored', () async {
      await ring();
      await event('call:incoming', {
        'call': {'id': 'other', 'status': 'ringing'},
        'peer': {'userId': 'u3', 'roleLabel': 'Passenger'},
      });
      expect(notifier.state.callId, 'c9');
    });

    test('declining tells the server and shows nothing more (AC-10)', () async {
      await ring();
      notifier.decline();
      expect(repo.declined, ['c9']);
      expect(notifier.state.isIdle, isTrue);
    });

    test('the caller giving up stops the ring (AC-11)', () async {
      await ring();
      await event('call:cancelled', {'callId': 'c9'});
      expect(notifier.state.isIdle, isTrue);
    });

    test(
      'the other side hanging up shows Call ended with the time, then closes (AC-18)',
      () async {
        await ring();
        await notifier.accept();
        medias.single.onLinkState!(CallLinkState.connected);
        await event('call:ended', {
          'callId': 'c9',
          'status': 'ended',
          'reason': 'hangup',
          'durationSeconds': 74,
        });
        expect(callStatusText(notifier.state), 'Call ended · 01:14');
        expect(medias.single.closed, isTrue);
        await Future<void>.delayed(const Duration(milliseconds: 40));
        expect(notifier.state.isIdle, isTrue);
      },
    );

    test('a call that ended before Accept says so in plain words', () async {
      await ring();
      repo.onAccept = () async =>
          ApiResponse.failure(message: 'This call has ended.', statusCode: 410);
      await notifier.accept();
      expect(callStatusText(notifier.state), 'This call has ended.');
    });
  });

  group('slice 2: outcomes, Call again, both calling', () {
    test('busy offers Call again and Call by phone (AC-13)', () async {
      repo.onStart = () async => ApiResponse.failure(
        message: "They're on another call. Try again in a moment.",
        statusCode: 409,
        errorCode: 'callee_busy',
      );
      await notifier.startCall(
        rideId: 'host',
        calleeId: 'p2',
        peer: _driverPeer,
        phone: '+2348000000000',
      );
      expect(notifier.state.outcome, CallOutcome.busy);
      expect(
        callStatusText(notifier.state),
        "They're on another call. Try again in a moment.",
      );
      expect(notifier.state.canCallAgain, isTrue);
      expect(notifier.state.peerPhone, '+2348000000000');
    });

    test('Call again calls the same passenger on the same ride', () async {
      await notifier.startCall(
        rideId: 'host',
        calleeId: 'p2',
        peer: _driverPeer,
      );
      await event('call:declined', {'callId': 'c1'});
      expect(notifier.state.outcome, CallOutcome.declined);
      expect(notifier.state.canCallAgain, isTrue);

      await notifier.callAgain();
      expect(repo.started, [('host', 'p2'), ('host', 'p2')]);
      // Calling again after a decline isn't a Call back: no badge to clear.
      expect(repo.seen, isEmpty);
      expect(callStatusText(notifier.state), 'Calling…');
    });

    test(
      'someone no longer on the ride: plain words, no Call again (AC-11)',
      () async {
        repo.onStart = () async => ApiResponse.failure(
          message: "They're no longer on this ride.",
          statusCode: 409,
          errorCode: 'not_on_ride',
        );
        await notifier.startCall(rideId: 'r1', peer: _driverPeer);
        expect(notifier.state.outcome, CallOutcome.notOnRide);
        expect(
          callStatusText(notifier.state),
          "They're no longer on this ride.",
        );
        expect(notifier.state.canCallAgain, isFalse);
      },
    );

    test(
      'a closed window or the switch off shows the server words, no Call again',
      () async {
        repo.onStart = () async => ApiResponse.failure(
          message: 'Calling is closed for this ride.',
          statusCode: 409,
          errorCode: 'calling_closed',
        );
        await notifier.startCall(rideId: 'r1', peer: _driverPeer);
        expect(notifier.state.outcome, CallOutcome.error);
        expect(
          callStatusText(notifier.state),
          'Calling is closed for this ride.',
        );
        expect(notifier.state.canCallAgain, isFalse);
      },
    );

    test(
      'joined: their ring is ignored and this phone answers with ready (AC-14)',
      () async {
        final started = Completer<ApiResponse<CallSession>>();
        repo.onStart = () => started.future;
        final future = notifier.startCall(rideId: 'r1', peer: _driverPeer);

        // Their call rings in while this start is still out: no ring here.
        await event('call:incoming', {
          'call': {
            'id': 'theirs',
            'rideId': 'r1',
            'status': 'ringing',
            'callerRole': 'driver',
            'callerId': 'u2',
            'calleeId': 'u1',
          },
          'peer': {
            'userId': 'u2',
            'firstName': 'Chinedu',
            'roleLabel': 'Your driver',
          },
        });
        expect(notifier.state.phase, CallPhase.outgoing);

        final joined = _session('theirs', status: 'active');
        started.complete(
          ApiResponse.success(
            data: CallSession(
              call: joined.call,
              peer: joined.peer,
              iceServers: joined.iceServers,
              joined: true,
            ),
          ),
        );
        await future;

        expect(notifier.state.callId, 'theirs');
        expect(notifier.state.phase, CallPhase.connecting);
        expect(notifier.state.isCaller, isFalse);
        expect(signals(), ['ready']);

        // The other phone makes the offer; this one answers it.
        await event('call:signal', {
          'callId': 'theirs',
          'kind': 'offer',
          'payload': {'sdp': 'their-offer', 'type': 'offer'},
        });
        expect(signals(), ['ready', 'answer']);
        expect(medias.single.offer?['sdp'], 'their-offer');
      },
    );
  });
}

const _driverPeer = CallPeer(
  userId: '',
  firstName: 'Chinedu',
  roleLabel: 'Your driver',
);

CallSession _session(
  String id, {
  String status = 'ringing',
  bool reached = false,
}) => CallSession(
  call: CallInfo(
    id: id,
    rideId: 'r1',
    status: status,
    callerRole: 'rider',
    callerId: 'u1',
    calleeId: 'u2',
    ringSecondsLeft: 30,
    reached: reached,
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
  Future<ApiResponse<CallSession>> Function()? onAccept;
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

  @override
  Future<ApiResponse<CallSession>> get(String callId) async =>
      ApiResponse.success(data: _session(callId));

  @override
  Future<ApiResponse<CallSession>> accept(String callId) {
    accepted.add(callId);
    return onAccept?.call() ??
        Future.value(
          ApiResponse.success(data: _session(callId, status: 'active')),
        );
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
}

class _FakeMedia implements CallMedia {
  List<Map<String, dynamic>>? openedWith;
  Map<String, dynamic>? offer;
  Map<String, dynamic>? answer;
  final candidates = <Map<String, dynamic>>[];
  bool closed = false;

  @override
  void Function(Map<String, dynamic> candidate)? onLocalCandidate;

  @override
  void Function(CallLinkState state)? onLinkState;

  @override
  Future<void> open(List<Map<String, dynamic>> iceServers) async =>
      openedWith = iceServers;

  @override
  Future<Map<String, dynamic>> createOffer({bool iceRestart = false}) async => {
    'sdp': 'offer-sdp',
    'type': 'offer',
  };

  @override
  Future<Map<String, dynamic>> answerOffer(Map<String, dynamic> offer) async {
    this.offer = offer;
    return {'sdp': 'answer-sdp', 'type': 'answer'};
  }

  @override
  Future<void> acceptAnswer(Map<String, dynamic> answer) async =>
      this.answer = answer;

  @override
  Future<void> addRemoteCandidate(Map<String, dynamic> candidate) async =>
      candidates.add(candidate);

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
  Future<void> close() async => closed = true;
}
