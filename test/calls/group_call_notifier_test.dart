import 'dart:async';

import 'package:drup/features/calls/model/call.dart';
import 'package:drup/features/calls/model/group_call.dart';
import 'package:drup/features/calls/provider/group_call_notifier.dart';
import 'package:drup/features/calls/repository/calls_repository.dart';
import 'package:drup/features/calls/service/call_media.dart';
import 'package:drup/features/calls/service/call_mesh.dart';
import 'package:drup/features/calls/service/callkit_bridge.dart';
import 'package:drup/network/api_response.dart';
import 'package:drup/network/socket_events.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';

/// Group calls, slice 1 (drupapp spec 0010): the screen state on Call group,
/// who offers to whom in the mesh (AC-8), and leaving (AC-13).
const me = 'u-me';
const ada = 'u-ada';
const chi = 'u-chi';

void main() {
  late StreamController<CallSocketEvent> events;
  Map<String, dynamic> ringData() => {
    'call': {
      'id': 'call-1',
      'rideId': 'host-ride',
      'status': 'ringing',
      'callerRole': 'rider',
      'callerId': ada,
      'ringSecondsLeft': 30,
    },
    'peer': {
      'userId': ada,
      'firstName': 'Ada',
      'roleLabel': 'Shared ride call',
    },
    'members': [
      {'userId': ada, 'firstName': 'Ada', 'state': 'joined'},
      {'userId': me, 'firstName': 'Bola', 'state': 'ringing'},
      {'userId': chi, 'firstName': 'Chi', 'state': 'ringing'},
    ],
  };
  late List<Map<String, dynamic>> sent;
  late _FakeRepo repo;
  late _FakeMesh mesh;
  late _Ringer ringer;
  late List<bool> ringback;

  const group = RideGroup(
    id: 'host-ride',
    members: [
      GroupRider(userId: me, firstName: 'Bola', isYou: true),
      GroupRider(userId: ada, firstName: 'Ada'),
      GroupRider(userId: chi, firstName: 'Chi'),
    ],
  );

  GroupCallNotifier build() => GroupCallNotifier(
    repository: repo,
    events: events.stream,
    emit: (event, data) => sent.add({'event': event, ...data}),
    meshFactory: () => mesh,
    myUserId: () => me,
    ringer: ringer,
    ringback: ringback.add,
    readyResendAfter: const Duration(seconds: 5),
    endedHold: const Duration(milliseconds: 1500),
  );

  GroupCallSession session({
    required List<String> inCall,
    bool joined = false,
    String status = 'ringing',
  }) => GroupCallSession(
    call: CallInfo(
      id: 'call-1',
      rideId: 'host-ride',
      status: status,
      callerRole: 'rider',
      callerId: inCall.first,
      calleeId: '',
    ),
    members: [
      for (final id in [me, ada, chi])
        GroupCallMember(
          userId: id,
          state: inCall.contains(id)
              ? GroupMemberState.joined
              : GroupMemberState.ringing,
        ),
    ],
    inCall: inCall,
    iceServers: const [
      {'urls': 'turn:relay'},
    ],
    joined: joined,
  );

  void signal(String from, String kind, [Map<String, dynamic>? payload]) =>
      events.add(
        CallSocketEvent(SocketEvents.callSignal, {
          'callId': 'call-1',
          'kind': kind,
          'from': from,
          'payload': payload,
        }),
      );

  void update(
    List<String> inCall,
    Map<String, String> states, [
    String status = 'active',
  ]) => events.add(
    CallSocketEvent(SocketEvents.callGroup, {
      'callId': 'call-1',
      'status': status,
      'inCall': inCall,
      'members': [
        for (final e in states.entries) {'userId': e.key, 'state': e.value},
      ],
    }),
  );

  List<Map<String, dynamic>> signals(String kind) => sent
      .where((s) => s['event'] == SocketEvents.callSignal && s['kind'] == kind)
      .toList();

  setUp(() {
    events = StreamController<CallSocketEvent>.broadcast();
    sent = [];
    repo = _FakeRepo();
    mesh = _FakeMesh();
    ringer = _Ringer();
    ringback = [];
  });

  tearDown(() => events.close());

  test(
    'Call group shows a Calling… tile per other rider before the server answers (AC-5)',
    () async {
      final notifier = build();
      final reply = Completer<ApiResponse<GroupCallSession>>();
      repo.startReply = reply.future;

      unawaited(notifier.start(rideId: 'my-ride', group: group));

      expect(notifier.state.phase, GroupCallPhase.starting);
      expect(
        notifier.state.tiles.map((t) => (t.rider.displayName, t.statusText)),
        [('Ada', 'Calling…'), ('Chi', 'Calling…')],
      );
      reply.complete(ApiResponse.success(data: session(inCall: [me])));
      await pumpEventQueue();
      expect(notifier.state.phase, GroupCallPhase.calling);
      expect(repo.startedWith, 'my-ride');
      expect(mesh.openedWith, isNotEmpty);
      // The starter is alone: nobody to tell `ready` yet
      expect(signals('ready'), isEmpty);
      notifier.dispose();
    },
  );

  test(
    'the starter offers to each rider who joins, on their ready (AC-8)',
    () async {
      final notifier = build();
      repo.startReply = Future.value(
        ApiResponse.success(data: session(inCall: [me])),
      );
      await notifier.start(rideId: 'my-ride', group: group);

      update([me, ada], {me: 'joined', ada: 'joined', chi: 'ringing'});
      signal(ada, 'ready');
      await pumpEventQueue();

      expect(notifier.state.phase, GroupCallPhase.inCall);
      expect(mesh.connected, [ada]);
      final offer = signals('offer').single;
      expect(offer['to'], ada);
      expect(offer['payload'], {'type': 'offer', 'to': ada});
      expect(notifier.state.tiles.first.statusText, 'Connecting…');

      signal(ada, 'answer', {'type': 'answer'});
      await pumpEventQueue();
      expect(mesh.answersAccepted, [ada]);
      mesh.onLinkState?.call(ada, CallLinkState.connected);
      expect(notifier.state.tiles.first.statusText, 'In the call');
      notifier.dispose();
    },
  );

  test(
    'a joiner says ready to everyone and never offers to those already in the call (AC-8)',
    () {
      fakeAsync((async) {
        final notifier = build();
        repo.startReply = Future.value(
          ApiResponse.success(
            data: session(
              inCall: [ada, chi, me],
              joined: true,
              status: 'active',
            ),
          ),
        );
        notifier.start(rideId: 'my-ride', group: group);
        async.flushMicrotasks();

        final ready = signals('ready').single;
        expect(ready.containsKey('to'), isFalse);

        // Ada was already in the call: her ready (a resend) makes no offer here
        signal(ada, 'ready');
        async.flushMicrotasks();
        expect(signals('offer'), isEmpty);

        // Ada offers; we answer her
        signal(ada, 'offer', {'type': 'offer'});
        async.flushMicrotasks();
        expect(signals('answer').single['to'], ada);

        // Chi has not offered after 5 seconds: ask Chi again, and only Chi
        async.elapse(const Duration(seconds: 5));
        final again = signals('ready').skip(1).toList();
        expect(again.map((s) => s['to']), [chi]);
        notifier.dispose();
      });
    },
  );

  test(
    'candidates that beat the offer are kept on the same connection',
    () async {
      final notifier = build();
      repo.startReply = Future.value(
        ApiResponse.success(
          data: session(inCall: [ada, me], joined: true, status: 'active'),
        ),
      );
      await notifier.start(rideId: 'my-ride', group: group);

      signal(ada, 'candidate', {'candidate': 'c1'});
      signal(ada, 'offer', {'type': 'offer'});
      await pumpEventQueue();

      expect(mesh.connected, [ada]);
      expect(mesh.candidates, [(ada, 'c1')]);
      expect(signals('answer'), hasLength(1));
      notifier.dispose();
    },
  );

  test(
    'someone leaving closes our connection to them; the end shows Call ended (AC-13)',
    () {
      fakeAsync((async) {
        final notifier = build();
        repo.startReply = Future.value(
          ApiResponse.success(data: session(inCall: [me])),
        );
        notifier.start(rideId: 'my-ride', group: group);
        async.flushMicrotasks();
        update([me, ada, chi], {me: 'joined', ada: 'joined', chi: 'joined'});
        signal(ada, 'ready');
        signal(chi, 'ready');
        async.flushMicrotasks();

        // Ada leaves; the call goes on with Chi
        update([me, chi], {me: 'joined', ada: 'left', chi: 'joined'});
        async.flushMicrotasks();
        expect(mesh.disconnected, [ada]);
        expect(notifier.state.phase, GroupCallPhase.inCall);
        expect(notifier.state.tiles.first.statusText, 'Left');

        // Chi leaves: only this rider is left, the call is over
        update([], {me: 'left', ada: 'left', chi: 'left'}, 'ended');
        async.flushMicrotasks();
        expect(mesh.closed, isTrue);
        expect(notifier.state.phase, GroupCallPhase.ended);
        expect(notifier.state.endedText, startsWith('Call ended'));
        async.elapse(const Duration(milliseconds: 1500));
        expect(notifier.state.isIdle, isTrue);
        notifier.dispose();
      });
    },
  );

  test('Hang up leaves on the server and closes the microphone', () async {
    final notifier = build();
    repo.startReply = Future.value(
      ApiResponse.success(data: session(inCall: [me])),
    );
    await notifier.start(rideId: 'my-ride', group: group);

    await notifier.hangUp();

    expect(repo.ended, ['call-1']);
    expect(mesh.closed, isTrue);
    expect(notifier.state.phase, GroupCallPhase.ended);
    notifier.dispose();
  });

  test(
    'a refused start shows the server words with Call again, never Call by phone (AC-24)',
    () async {
      final notifier = build();
      repo.startReply = Future.value(
        ApiResponse.failure(
          message: 'You can only call riders on your shared ride.',
        ),
      );
      await notifier.start(rideId: 'my-ride', group: group);

      expect(notifier.state.phase, GroupCallPhase.ended);
      expect(
        notifier.state.endedText,
        'You can only call riders on your shared ride.',
      );
      expect(notifier.state.canCallAgain, isTrue);
      expect(mesh.openedWith, isEmpty);
      notifier.dispose();
    },
  );

  // ── Slice 2 ──
  test(
    'a tile reads Ringing… once that phone rings, and the ringback plays until someone joins (AC-6)',
    () async {
      final notifier = build();
      repo.startReply = Future.value(
        ApiResponse.success(data: session(inCall: [me])),
      );
      await notifier.start(rideId: 'my-ride', group: group);

      update([me], {me: 'joined', ada: 'ringing', chi: 'ringing'}, 'ringing');
      events.add(
        CallSocketEvent(SocketEvents.callGroup, {
          'callId': 'call-1',
          'status': 'ringing',
          'inCall': [me],
          'members': [
            {'userId': me, 'state': 'joined'},
            {'userId': ada, 'state': 'ringing', 'reached': true},
            {'userId': chi, 'state': 'ringing'},
          ],
        }),
      );
      await pumpEventQueue();
      expect(notifier.state.tiles.map((t) => t.statusText), [
        'Ringing…',
        'Calling…',
      ]);
      expect(ringback, [true]);

      update([me, ada], {me: 'joined', ada: 'joined', chi: 'ringing'});
      await pumpEventQueue();
      expect(ringback, [true, false]);
      notifier.dispose();
    },
  );

  test(
    'nobody joined in time: No one joined the call, with Call again (AC-11)',
    () async {
      final notifier = build();
      repo.startReply = Future.value(
        ApiResponse.success(data: session(inCall: [me])),
      );
      await notifier.start(rideId: 'my-ride', group: group);

      update([], {me: 'left', ada: 'missed', chi: 'missed'}, 'missed');
      await pumpEventQueue();

      expect(notifier.state.phase, GroupCallPhase.ended);
      expect(notifier.state.endedText, 'No one joined the call.');
      expect(notifier.state.canCallAgain, isTrue);
      notifier.dispose();
    },
  );

  test(
    'joining a call that has ended says so, with Call again (AC-8, AC-10)',
    () async {
      final notifier = build();
      repo.startReply = Future.value(
        ApiResponse.failure(message: 'That call has ended.'),
      );
      await notifier.join(rideId: 'my-ride', callId: 'old-call');

      expect(repo.joinedCallId, 'old-call');
      expect(notifier.state.endedText, 'That call has ended.');
      expect(notifier.state.canCallAgain, isTrue);
      notifier.dispose();
    },
  );

  test(
    'the push and the socket ring once, and the ring is reported (AC-6)',
    () async {
      final notifier = build();
      notifier.onPush({
        'type': 'incoming_group_call',
        'callId': 'call-1',
        'rideId': 'my-ride',
        'callerId': ada,
        'callerName': 'Ada',
        'roleLabel': 'Shared ride call',
        'ringSecondsLeft': '30',
      });
      events.add(CallSocketEvent(SocketEvents.callGroupIncoming, ringData()));
      await pumpEventQueue();

      expect(ringer.rung.map((r) => (r.callId, r.isGroup, r.roleLabel)), [
        ('call-1', true, 'Shared ride call'),
      ]);
      expect(repo.reached, ['call-1']);
      expect(notifier.state.phase, GroupCallPhase.incoming);
      expect(notifier.state.starter?.displayName, 'Ada');
      // The socket filled in the other tiles, never this rider's own
      expect(notifier.state.tiles.map((t) => t.rider.userId), [ada, chi]);
      expect(notifier.owns('call-1'), isTrue);
      notifier.dispose();
    },
  );

  test(
    'tapping Call group while rung joins that call and stops the ring (AC-8)',
    () async {
      final notifier = build();
      events.add(CallSocketEvent(SocketEvents.callGroupIncoming, ringData()));
      await pumpEventQueue();
      repo.startReply = Future.value(
        ApiResponse.success(
          data: session(inCall: [ada, me], joined: true, status: 'active'),
        ),
      );

      await notifier.start(rideId: 'my-ride', group: group);

      expect(ringer.stopped, ['call-1']);
      expect(notifier.state.phase, GroupCallPhase.inCall);
      notifier.dispose();
    },
  );

  test(
    'Accept from a closed app opens the group call to answer (AC-6, AC-8)',
    () async {
      final notifier = build();
      ringer.accepted = 'call-1';
      repo.groupCallReply = session(inCall: [ada]);

      expect(await notifier.recoverOnLaunch(), isTrue);

      expect(notifier.state.phase, GroupCallPhase.incoming);
      expect(notifier.state.answering, isTrue);
      expect(notifier.state.starter?.userId, ada);
      expect(notifier.owns('call-1'), isTrue);
      notifier.dispose();
    },
  );

  test(
    'a one to one call accepted from a closed app is left to the call code',
    () async {
      final notifier = build();
      ringer.accepted = 'direct-call';
      repo.groupCallReply = null;
      expect(await notifier.recoverOnLaunch(), isFalse);
      expect(notifier.state.isIdle, isTrue);
      notifier.dispose();
    },
  );

  test('Decline on the ring turns it down on the server (AC-9)', () async {
    final notifier = build();
    events.add(CallSocketEvent(SocketEvents.callGroupIncoming, ringData()));
    await pumpEventQueue();

    ringer.emit(const RingEvent(RingAction.decline, 'call-1'));
    await pumpEventQueue();

    expect(repo.declined, ['call-1']);
    expect(notifier.state.isIdle, isTrue);
    notifier.dispose();
  });

  test(
    'Accept on a group ring the app never saw opens the call to answer (AC-6, AC-8)',
    () async {
      final notifier = build();
      repo.groupCallReply = session(inCall: [ada]);

      ringer.emit(const RingEvent(RingAction.accept, 'call-1', isGroup: true));
      await pumpEventQueue();

      expect(notifier.state.phase, GroupCallPhase.incoming);
      expect(notifier.state.answering, isTrue);
      expect(notifier.owns('call-1'), isTrue);

      // A one to one ring's accept is not ours
      final other = build();
      ringer.emit(const RingEvent(RingAction.accept, 'direct-call'));
      await pumpEventQueue();
      expect(other.state.isIdle, isTrue);
      notifier.dispose();
      other.dispose();
    },
  );

  test('Decline on a group ring the app never saw turns it down', () async {
    final notifier = build();
    ringer.emit(const RingEvent(RingAction.decline, 'call-9', isGroup: true));
    await pumpEventQueue();
    expect(repo.declined, ['call-9']);
    notifier.dispose();
  });
}

class _FakeRepo implements CallsRepository {
  Future<ApiResponse<GroupCallSession>>? startReply;
  String? startedWith;
  String? joinedCallId;
  GroupCallSession? groupCallReply;
  final ended = <String>[];
  final reached = <String>[];
  final declined = <String>[];

  @override
  Future<ApiResponse<GroupCallSession>> startGroup(
    String rideId, {
    String? callId,
  }) {
    startedWith = rideId;
    joinedCallId = callId;
    return startReply!;
  }

  @override
  Future<GroupCallSession?> groupCall(String callId) async => groupCallReply;

  @override
  Future<ApiResponse<CallInfo>> markReached(String callId) async {
    reached.add(callId);
    return ApiResponse.failure(message: '');
  }

  @override
  Future<ApiResponse<CallInfo>> decline(String callId) async {
    declined.add(callId);
    return ApiResponse.failure(message: '');
  }

  @override
  Future<ApiResponse<CallInfo>> end(
    String callId, {
    String reason = 'hangup',
  }) async {
    ended.add(callId);
    return ApiResponse.failure(message: '');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeMesh implements CallMesh {
  List<Map<String, dynamic>> openedWith = const [];
  final connected = <String>[];
  final disconnected = <String>[];
  final answersAccepted = <String>[];
  final candidates = <(String, String)>[];
  final _peers = <String>{};
  bool closed = false;

  @override
  void Function(String peerId, Map<String, dynamic> candidate)?
  onLocalCandidate;

  @override
  void Function(String peerId, CallLinkState state)? onLinkState;

  @override
  Future<void> openMicrophone(List<Map<String, dynamic>> iceServers) async {
    openedWith = iceServers;
  }

  @override
  bool hasPeer(String peerId) => _peers.contains(peerId);

  @override
  Future<void> connect(String peerId) async {
    _peers.add(peerId);
    connected.add(peerId);
  }

  @override
  Future<void> disconnect(String peerId) async {
    if (_peers.remove(peerId)) disconnected.add(peerId);
  }

  @override
  Future<Map<String, dynamic>> createOffer(
    String peerId, {
    bool iceRestart = false,
  }) async => {'type': 'offer', 'to': peerId};

  @override
  Future<Map<String, dynamic>> answerOffer(
    String peerId,
    Map<String, dynamic> offer,
  ) async => {'type': 'answer', 'to': peerId};

  @override
  Future<void> acceptAnswer(String peerId, Map<String, dynamic> answer) async {
    answersAccepted.add(peerId);
  }

  @override
  Future<void> addRemoteCandidate(
    String peerId,
    Map<String, dynamic> candidate,
  ) async {
    candidates.add((peerId, candidate['candidate'] as String));
  }

  @override
  Future<void> setMicrophoneEnabled(bool enabled) async {}

  @override
  Future<List<AudioRoute>> audioRoutes() async => const [];

  @override
  Future<void> selectRoute(String routeId) async {}

  @override
  String? get currentRoute => null;

  @override
  Future<void> close() async {
    closed = true;
  }
}

class _Ringer implements CallRinger {
  final _events = StreamController<RingEvent>.broadcast();
  final rung = <IncomingRing>[];
  final stopped = <String>[];
  final _showing = <String>{};
  String? accepted;

  void emit(RingEvent event) => _events.add(event);

  @override
  Stream<RingEvent> get events => _events.stream;

  @override
  Future<void> ring(IncomingRing ring) async {
    if (!_showing.add(ring.callId)) return;
    rung.add(ring);
  }

  @override
  Future<bool> stop(String callId) async {
    stopped.add(callId);
    return _showing.remove(callId);
  }

  @override
  Future<void> showOngoing(String callId, CallPeer peer) async {}

  @override
  Future<String?> acceptedCallId() async => accepted;

  @override
  Future<void> stopAll() async {}
}
