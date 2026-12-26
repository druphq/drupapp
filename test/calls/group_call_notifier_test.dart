import 'dart:async';

import 'package:drup/features/calls/model/call.dart';
import 'package:drup/features/calls/model/group_call.dart';
import 'package:drup/features/calls/provider/call_notifier.dart'
    show MemoryLiveCallStore;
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
  // Android can't change the ongoing notification once shown, so a starter
  // who goes live alone never sees a count that stays wrong (AC-16).
  test('the ongoing title counts only when others are already in', () {
    expect(GroupCallNotifier.ongoingCallTitle(1), 'Shared ride call');
    expect(
      GroupCallNotifier.ongoingCallTitle(3),
      'Shared ride call · 3 in call',
    );
  });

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
  late StreamController<bool> socket;
  late MemoryLiveCallStore liveStore;
  late List<bool> live;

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
    connectionChanges: socket.stream,
    liveStore: liveStore,
    onLiveChanged: live.add,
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
    socket = StreamController<bool>.broadcast();
    liveStore = MemoryLiveCallStore();
    live = [];
  });

  tearDown(() {
    events.close();
    socket.close();
  });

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

  // ── Slice 3 ──

  /// The starter in a call with Ada, whose connection [connected] or not.
  Future<GroupCallNotifier> inCallWithAda({bool connected = true}) async {
    final notifier = build();
    repo.startReply = Future.value(
      ApiResponse.success(data: session(inCall: [me])),
    );
    await notifier.start(rideId: 'my-ride', group: group);
    update([me, ada], {me: 'joined', ada: 'joined', chi: 'ringing'});
    signal(ada, 'ready');
    await pumpEventQueue();
    if (connected) mesh.onLinkState?.call(ada, CallLinkState.connected);
    return notifier;
  }

  test(
    'going live remembers the call, keeps the call task on and shows the ongoing notification (AC-16)',
    () async {
      final notifier = await inCallWithAda();
      expect(await liveStore.read(), 'call-1');
      expect(live, [true]);
      expect(ringer.ongoing.single.$1, 'call-1');
      expect(ringer.ongoing.single.$2, startsWith('Shared ride call'));

      await notifier.hangUp();
      expect(await liveStore.read(), isNull);
      expect(live, [true, false]);
      notifier.dispose();
    },
  );

  test(
    'Mute tells everyone, a Muted tile follows their signal, and a new connection hears our state (AC-12)',
    () async {
      final notifier = await inCallWithAda(connected: false);
      sent.clear();

      await notifier.toggleMute();
      expect(mesh.micEnabled, isFalse);
      final mute = signals('mute').single;
      expect(mute.containsKey('to'), isFalse);
      expect(mute['payload'], {'muted': true});

      sent.clear();
      mesh.onLinkState?.call(ada, CallLinkState.connected);
      expect(signals('mute').single['to'], ada);
      expect(signals('mute').single['payload'], {'muted': true});

      signal(ada, 'mute', {'muted': true});
      await pumpEventQueue();
      expect(notifier.state.tiles.first.statusText, 'Muted');
      notifier.dispose();
    },
  );

  test(
    "a connection not up in 15 s reads Can't connect, and the offerer tries one ICE restart (AC-15)",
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
        // Chi's connection comes up; Ada's never does
        mesh.onLinkState?.call(chi, CallLinkState.connected);
        sent.clear();

        async.elapse(const Duration(seconds: 15));

        expect(notifier.state.tiles.first.statusText, "Can't connect");
        final restart = signals('offer').single;
        expect(restart['to'], ada);
        expect((restart['payload'] as Map)['restart'], isTrue);
        // Still in the call with Chi
        expect(notifier.state.phase, GroupCallPhase.inCall);
        notifier.dispose();
      });
    },
  );

  test(
    'a dropped connection reads Reconnecting…, the answering side asks for a restart, kept on one connection (AC-15)',
    () async {
      final notifier = build();
      repo.startReply = Future.value(
        ApiResponse.success(
          data: session(inCall: [ada, me], joined: true, status: 'active'),
        ),
      );
      await notifier.start(rideId: 'my-ride', group: group);
      signal(ada, 'offer', {'type': 'offer'});
      await pumpEventQueue();
      mesh.onLinkState?.call(ada, CallLinkState.connected);
      sent.clear();

      mesh.onLinkState?.call(ada, CallLinkState.disconnected);
      expect(notifier.state.tiles.first.statusText, 'Reconnecting…');
      expect(signals('restart').single['to'], ada);

      signal(ada, 'offer', {'type': 'offer', 'restart': true});
      await pumpEventQueue();
      expect(mesh.connected, [ada]); // the same connection, repaired
      expect(signals('answer').single['to'], ada);
      notifier.dispose();
    },
  );

  test(
    "with no connection at all for 15 s this phone leaves: We couldn't connect the call (AC-15)",
    () {
      fakeAsync((async) {
        final notifier = build();
        repo.startReply = Future.value(
          ApiResponse.success(
            data: session(inCall: [ada, me], joined: true, status: 'active'),
          ),
        );
        notifier.start(rideId: 'my-ride', group: group);
        async.flushMicrotasks();

        async.elapse(const Duration(seconds: 15));
        async.flushMicrotasks();

        expect(repo.endReasons, ['failed']);
        expect(notifier.state.endedText, "We couldn't connect the call.");
        expect(notifier.state.canCallAgain, isTrue);
        notifier.dispose();
      });
    },
  );

  test(
    'losing every connection for 15 s after talking is Call dropped (AC-15)',
    () {
      fakeAsync((async) {
        final notifier = build();
        repo.startReply = Future.value(
          ApiResponse.success(data: session(inCall: [me])),
        );
        notifier.start(rideId: 'my-ride', group: group);
        async.flushMicrotasks();
        update([me, ada], {me: 'joined', ada: 'joined', chi: 'ringing'});
        signal(ada, 'ready');
        async.flushMicrotasks();
        mesh.onLinkState?.call(ada, CallLinkState.connected);
        mesh.onLinkState?.call(ada, CallLinkState.failed);

        async.elapse(const Duration(seconds: 15));
        async.flushMicrotasks();

        expect(repo.endReasons, ['dropped']);
        expect(notifier.state.endedText, 'Call dropped.');
        notifier.dispose();
      });
    },
  );

  test('two bad readings show Weak connection on that tile (AC-15)', () {
    fakeAsync((async) {
      final notifier = build();
      repo.startReply = Future.value(
        ApiResponse.success(data: session(inCall: [me])),
      );
      notifier.start(rideId: 'my-ride', group: group);
      async.flushMicrotasks();
      update([me, ada], {me: 'joined', ada: 'joined', chi: 'ringing'});
      signal(ada, 'ready');
      async.flushMicrotasks();
      mesh.onLinkState?.call(ada, CallLinkState.connected);

      var lost = 0;
      var received = 0;
      for (var i = 0; i < 3; i++) {
        lost += 20;
        received += 80;
        mesh.stats[ada] = CallStatsSample(
          packetsLost: lost,
          packetsReceived: received,
          roundTripSeconds: 0.1,
        );
        async.elapse(const Duration(seconds: 2));
        async.flushMicrotasks();
      }
      expect(notifier.state.tiles.first.statusText, 'Weak connection');
      notifier.dispose();
    });
  });

  test(
    'the socket coming back after the server took us out rejoins with a new ready (AC-16)',
    () async {
      final notifier = await inCallWithAda();
      repo.groupCallReply = session(inCall: [ada, chi], status: 'active');
      repo.acceptReply = session(
        inCall: [ada, chi, me],
        joined: true,
        status: 'active',
      );
      sent.clear();

      socket.add(false);
      socket.add(true);
      await pumpEventQueue();

      expect(repo.accepted, ['call-1']);
      expect(mesh.disconnected, [ada]);
      expect(signals('ready').first.containsKey('to'), isFalse);
      expect(notifier.state.phase, GroupCallPhase.inCall);
      notifier.dispose();
    },
  );

  test(
    'the launch after a swipe away leaves the call as dropped (AC-16)',
    () async {
      final notifier = build();
      await liveStore.save('call-1');

      expect(await notifier.recoverOnLaunch(), isTrue);

      expect(repo.ended, ['call-1']);
      expect(repo.endReasons, ['dropped']);
      expect(await liveStore.read(), isNull);
      expect(notifier.state.isIdle, isTrue);
      notifier.dispose();
    },
  );

  test(
    'a rider who became a member mid call gets a tile with their name',
    () async {
      final notifier = await inCallWithAda();
      repo.groupCallReply = GroupCallSession(
        call: const CallInfo(
          id: 'call-1',
          rideId: 'host-ride',
          status: 'active',
          callerRole: 'rider',
          callerId: me,
          calleeId: '',
        ),
        members: const [
          GroupCallMember(userId: me, state: GroupMemberState.joined),
          GroupCallMember(
            userId: ada,
            firstName: 'Ada',
            state: GroupMemberState.joined,
          ),
          GroupCallMember(
            userId: chi,
            firstName: 'Chi',
            state: GroupMemberState.ringing,
          ),
          GroupCallMember(
            userId: 'u-dee',
            firstName: 'Dee',
            state: GroupMemberState.joined,
          ),
        ],
        inCall: const [me, ada, 'u-dee'],
      );

      update(
        [me, ada, 'u-dee'],
        {me: 'joined', ada: 'joined', chi: 'ringing', 'u-dee': 'joined'},
      );
      await pumpEventQueue();

      expect(notifier.state.tiles.map((t) => t.rider.displayName), [
        'Ada',
        'Chi',
        'Dee',
      ]);
      // Ada's connection survived the refresh
      expect(notifier.state.tiles.first.connected, isTrue);
      notifier.dispose();
    },
  );

  test('Speaker tells Android\'s call system the route too (AC-12)', () async {
    final routes = <(String, String)>[];
    final notifier = GroupCallNotifier(
      repository: repo,
      events: events.stream,
      emit: (event, data) => sent.add({'event': event, ...data}),
      meshFactory: () => mesh,
      myUserId: () => me,
      callSystemRoute: (callId, route) async => routes.add((callId, route)),
    );
    repo.startReply = Future.value(
      ApiResponse.success(data: session(inCall: [me])),
    );
    await notifier.start(rideId: 'my-ride', group: group);

    await notifier.toggleSpeaker();

    expect(routes, [('call-1', 'speaker')]);
    expect(notifier.state.onSpeaker, isTrue);
    notifier.dispose();
  });
}

class _FakeRepo implements CallsRepository {
  Future<ApiResponse<GroupCallSession>>? startReply;
  String? startedWith;
  String? joinedCallId;
  GroupCallSession? groupCallReply;
  final ended = <String>[];
  final endReasons = <String>[];
  final accepted = <String>[];
  GroupCallSession? acceptReply;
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
    endReasons.add(reason);
    return ApiResponse.failure(message: '');
  }

  @override
  Future<ApiResponse<GroupCallSession>> acceptGroup(String callId) async {
    accepted.add(callId);
    final reply = acceptReply;
    return reply == null
        ? ApiResponse.failure(message: 'That call has ended.')
        : ApiResponse.success(data: reply);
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

  final stats = <String, CallStatsSample?>{};
  bool? micEnabled;

  @override
  Future<CallStatsSample?> readStats(String peerId) async => stats[peerId];

  @override
  Future<void> setMicrophoneEnabled(bool enabled) async {
    micEnabled = enabled;
  }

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

  final ongoing = <(String, String)>[];

  @override
  Future<void> showOngoing(String callId, CallPeer peer) async {
    ongoing.add((callId, peer.displayName));
  }

  @override
  Future<String?> acceptedCallId() async => accepted;

  @override
  Future<void> stopAll() async {}
}
