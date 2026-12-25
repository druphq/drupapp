import 'dart:async';

import 'package:drup/features/calls/model/call.dart';
import 'package:drup/features/calls/model/group_call.dart';
import 'package:drup/features/calls/provider/call_notifier.dart';
import 'package:drup/features/calls/repository/calls_repository.dart';
import 'package:drup/features/calls/service/call_media.dart';
import 'package:drup/features/calls/service/call_quality.dart';
import 'package:drup/features/calls/service/callkit_bridge.dart';
import 'package:drup/features/calls/ui/call_screen.dart';
import 'package:drup/network/api_response.dart';
import 'package:flutter_test/flutter_test.dart';

/// Spec 0009, Slice 4: the in call experience. Mute, Audio output, the weak
/// connection warning, reconnecting after a drop, and On hold.
void main() {
  group('weak connection readings (AC-16)', () {
    CallStatsSample sample(int lost, int received, [double? rtt = 0.1]) =>
        CallStatsSample(
          packetsLost: lost,
          packetsReceived: received,
          roundTripSeconds: rtt,
        );

    test('two bad readings in a row show it; one does not', () {
      final tracker = CallQualityTracker();
      expect(tracker.add(sample(0, 100)), isFalse); // base
      expect(tracker.add(sample(10, 190)), isFalse); // 10% loss, once
      expect(tracker.add(sample(10, 290)), isFalse); // good again
      expect(tracker.add(sample(20, 380)), isFalse); // bad
      expect(tracker.add(sample(20, 480, 0.5)), isTrue); // bad (slow): shown
    });

    test('two good readings in a row hide it', () {
      final tracker = CallQualityTracker();
      tracker.add(sample(0, 100));
      tracker.add(sample(0, 200, 0.6));
      expect(tracker.add(sample(0, 300, 0.6)), isTrue);
      expect(tracker.add(sample(0, 400)), isTrue);
      expect(tracker.add(sample(0, 500)), isFalse);
    });

    test(
      'a reading with no round trip, or with nothing new, is no reading',
      () {
        final tracker = CallQualityTracker();
        tracker.add(sample(0, 100));
        tracker.add(sample(0, 200, 0.6));
        expect(tracker.add(sample(0, 300, null)), isFalse);
        expect(
          tracker.add(sample(0, 200, 0.6)),
          isFalse,
        ); // nothing new arrived
        expect(tracker.add(sample(0, 300, 0.6)), isTrue); // the second bad one
      },
    );
  });

  group('the call notifier', () {
    late _FakeRepo repo;
    late StreamController<CallSocketEvent> socket;
    late StreamController<bool> hold;
    late StreamController<void> network;
    late StreamController<RingEvent> ring;
    late List<Map<String, dynamic>> sent;
    late List<_FakeMedia> medias;
    late int socketReconnects;
    late bool carConnected;
    late List<String> callSystemRoutes;
    late List<bool> screenOff;
    late CallNotifier notifier;

    setUp(() {
      repo = _FakeRepo();
      socket = StreamController<CallSocketEvent>.broadcast();
      hold = StreamController<bool>.broadcast();
      network = StreamController<void>.broadcast();
      ring = StreamController<RingEvent>.broadcast();
      sent = [];
      medias = [];
      socketReconnects = 0;
      carConnected = false;
      callSystemRoutes = [];
      screenOff = [];
      notifier = CallNotifier(
        repository: repo,
        events: socket.stream,
        emit: (event, data) => sent.add({'event': event, ...data}),
        mediaFactory: () {
          final media = _FakeMedia();
          medias.add(media);
          return media;
        },
        ringer: _Ringer(ring.stream),
        holdChanges: hold.stream,
        bluetoothAudio: () async => carConnected,
        callSystemRoute: (callId, routeId) async =>
            callSystemRoutes.add('$callId $routeId'),
        screenOffNearEar: screenOff.add,
        networkChanges: network.stream,
        reconnectSocket: () => socketReconnects++,
        statsEvery: const Duration(milliseconds: 10),
        reconnectTimeout: const Duration(milliseconds: 60),
        pollEvery: const Duration(hours: 1),
        connectTimeout: const Duration(seconds: 5),
        endedHold: const Duration(milliseconds: 20),
      );
    });
    tearDown(() async {
      notifier.dispose();
      await socket.close();
      await hold.close();
      await network.close();
      await ring.close();
    });

    Future<void> tick() async {
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
    }

    Future<void> event(String type, Map<String, dynamic> data) async {
      socket.add(CallSocketEvent(type, data));
      await tick();
    }

    List<String> signals() => [
      for (final s in sent)
        if (s['event'] == 'call:signal') s['kind'] as String,
    ];

    /// A rider's call to the driver, connected.
    Future<_FakeMedia> callerInCall() async {
      await notifier.startCall(rideId: 'r1', peer: _driverPeer);
      await event('call:accepted', {'callId': 'c1'});
      final media = medias.single;
      media.link(CallLinkState.connected);
      await tick();
      expect(notifier.state.phase, CallPhase.inCall);
      return media;
    }

    /// The driver answering the rider's call, connected.
    Future<_FakeMedia> calleeInCall() async {
      await event('call:incoming', {
        'call': {
          'id': 'c1',
          'rideId': 'r1',
          'status': 'ringing',
          'callerRole': 'rider',
          'callerId': 'u2',
          'calleeId': 'u1',
          'ringSecondsLeft': 30,
        },
        'peer': {'userId': 'u2', 'firstName': 'Ada', 'roleLabel': 'Passenger'},
      });
      await notifier.accept();
      final media = medias.single;
      media.link(CallLinkState.connected);
      await tick();
      return media;
    }

    test(
      'a drop shows Reconnecting, and the call carries on when it comes back (AC-17)',
      () async {
        final media = await callerInCall();
        final connectedAt = notifier.state.connectedAt;

        media.link(CallLinkState.disconnected);
        await tick();
        expect(notifier.state.phase, CallPhase.reconnecting);
        expect(callStatusText(notifier.state), 'Reconnecting…');
        expect(socketReconnects, 1);

        media.link(CallLinkState.connected);
        await tick();
        expect(notifier.state.phase, CallPhase.inCall);
        expect(notifier.state.connectedAt, connectedAt);

        await Future<void>.delayed(const Duration(milliseconds: 90));
        expect(repo.ended, isEmpty);
      },
    );

    test(
      'not back within the time: Call dropped, ended as dropped (AC-17)',
      () async {
        final media = await callerInCall();
        media.link(CallLinkState.failed);
        await tick();
        // Another failure doesn't restart the clock.
        await Future<void>.delayed(const Duration(milliseconds: 30));
        media.link(CallLinkState.disconnected);
        await Future<void>.delayed(const Duration(milliseconds: 50));

        expect(repo.ended, [('c1', 'dropped')]);
        expect(notifier.state.outcome, CallOutcome.dropped);
        expect(callStatusText(notifier.state), 'Call dropped.');
        expect(notifier.state.canCallAgain, isTrue);
      },
    );

    test(
      'the callee asks for a restart; only the caller makes the new offer',
      () async {
        final media = await calleeInCall();
        media.link(CallLinkState.disconnected);
        await tick();
        expect(signals(), contains('restart'));

        // A restart reaching the callee (it never should) makes no offer.
        await event('call:signal', {'callId': 'c1', 'kind': 'restart'});
        expect(media.offers, isEmpty);
      },
    );

    test('the caller answers a restart with one ICE restart offer', () async {
      final media = await callerInCall();
      sent.clear();
      await event('call:signal', {'callId': 'c1', 'kind': 'restart'});
      expect(media.offers, [true]);
      expect(signals(), ['offer']);
      // The caller never asks for a restart itself.
      media.link(CallLinkState.disconnected);
      await tick();
      expect(signals(), ['offer']);
    });

    test('the callee can call back after a dropped call', () async {
      final media = await calleeInCall();
      media.link(CallLinkState.disconnected);
      await Future<void>.delayed(const Duration(milliseconds: 90));
      expect(notifier.state.outcome, CallOutcome.dropped);
      expect(notifier.state.canCallAgain, isTrue);
      await notifier.callAgain();
      expect(repo.started.last, ('r1', 'u2'));
    });

    test(
      'Weak connection shows after two bad readings and hides after two good',
      () async {
        final media = await callerInCall();
        media.samples.addAll([
          const CallStatsSample(
            packetsLost: 0,
            packetsReceived: 100,
            roundTripSeconds: 0.1,
          ),
          const CallStatsSample(
            packetsLost: 20,
            packetsReceived: 180,
            roundTripSeconds: 0.1,
          ),
          const CallStatsSample(
            packetsLost: 40,
            packetsReceived: 260,
            roundTripSeconds: 0.1,
          ),
        ]);
        await Future<void>.delayed(const Duration(milliseconds: 60));
        expect(notifier.state.weakConnection, isTrue);

        media.samples.addAll([
          const CallStatsSample(
            packetsLost: 40,
            packetsReceived: 360,
            roundTripSeconds: 0.1,
          ),
          const CallStatsSample(
            packetsLost: 40,
            packetsReceived: 460,
            roundTripSeconds: 0.1,
          ),
        ]);
        await Future<void>.delayed(const Duration(milliseconds: 60));
        expect(notifier.state.weakConnection, isFalse);
      },
    );

    test('Mute turns the microphone off and on (AC-15)', () async {
      final media = await callerInCall();
      await notifier.toggleMute();
      expect(notifier.state.muted, isTrue);
      expect(media.micEnabled, isFalse);
      await notifier.toggleMute();
      expect(media.micEnabled, isTrue);
    });

    test(
      'On hold mutes, and coming back keeps a mute the person chose (AC-19)',
      () async {
        final media = await callerInCall();
        hold.add(true);
        await tick();
        expect(notifier.state.held, isTrue);
        expect(callStatusText(notifier.state), 'On hold');
        expect(media.micEnabled, isFalse);

        hold.add(false);
        await tick();
        expect(notifier.state.held, isFalse);
        expect(media.micEnabled, isTrue);
        // The sound goes back where it was.
        expect(media.selected.last, 'earpiece');

        await notifier.toggleMute();
        hold.add(true);
        await tick();
        hold.add(false);
        await tick();
        expect(notifier.state.muted, isTrue);
        expect(media.micEnabled, isFalse);
      },
    );

    test("Android's call system holding the call works the same", () async {
      final media = await callerInCall();
      ring.add(const RingEvent(RingAction.hold, 'c1'));
      await tick();
      expect(notifier.state.held, isTrue);
      expect(media.micEnabled, isFalse);
      ring.add(const RingEvent(RingAction.unhold, 'c1'));
      await tick();
      expect(notifier.state.held, isFalse);
    });

    test('Audio output switches where the call plays (AC-15)', () async {
      final media = await callerInCall();
      expect(notifier.state.audioRoute, 'earpiece');
      expect(await notifier.audioRoutes(), media.routes);
      await notifier.selectAudioRoute('speaker');
      expect(notifier.state.audioRoute, 'speaker');
      expect(audioRouteLabel(media.routes.last), 'Car audio');
    });

    test('Speaker goes on in one tap, and off back to the earpiece '
        '(AC-15)', () async {
      final media = await callerInCall();
      await notifier.toggleSpeaker();
      expect(notifier.state.audioRoute, 'speaker');
      expect(notifier.state.onSpeaker, isTrue);
      await notifier.toggleSpeaker();
      expect(notifier.state.audioRoute, 'earpiece');
      expect(notifier.state.onSpeaker, isFalse);
      expect(media.selected.sublist(media.selected.length - 2), [
        'speaker',
        'earpiece',
      ]);
    });

    test("the speaker switch also goes through Android's call system, which "
        'owns the route on a real phone (AC-15, found on a phone)', () async {
      await callerInCall();
      await notifier.toggleSpeaker();
      await notifier.toggleSpeaker();
      expect(callSystemRoutes.sublist(callSystemRoutes.length - 2), [
        'c1 speaker',
        'c1 earpiece',
      ]);
    });

    test('the screen goes dark at the ear only while the call plays on the '
        'earpiece, and that stops when it ends (AC-15)', () async {
      await callerInCall();
      expect(screenOff, [true], reason: 'on the earpiece once the audio opens');
      await notifier.toggleSpeaker();
      expect(screenOff, [true, false], reason: 'on speaker it stays lit');
      await notifier.toggleSpeaker();
      expect(screenOff, [true, false, true]);
      await notifier.selectAudioRoute('bluetooth');
      expect(screenOff, [true, false, true, false], reason: 'car or headset');
      await notifier.selectAudioRoute('earpiece');
      await notifier.hangUp();
      await tick();
      expect(screenOff.last, isFalse, reason: 'off once the call is over');
    });

    test('Speaker off goes back to the headphones the call was on', () async {
      await callerInCall();
      await notifier.selectAudioRoute('wired-headset');
      await notifier.toggleSpeaker();
      expect(notifier.state.audioRoute, 'speaker');
      await notifier.toggleSpeaker();
      expect(notifier.state.audioRoute, 'wired-headset');
    });

    test('the call knows when a car or headset is connected, checked when '
        'the audio opens and again on request (AC-15)', () async {
      carConnected = true;
      await callerInCall();
      await tick();
      expect(notifier.state.bluetoothAudio, isTrue);
      carConnected = false;
      expect(await notifier.refreshBluetoothAudio(), isFalse);
      expect(notifier.state.bluetoothAudio, isFalse);
    });

    test(
      'a network change during a call reconnects the socket at once',
      () async {
        await callerInCall();
        network.add(null);
        await tick();
        expect(socketReconnects, 1);
      },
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
  iceServers: const [],
);

class _Ringer extends SilentRinger {
  const _Ringer(this._events);

  final Stream<RingEvent> _events;

  @override
  Stream<RingEvent> get events => _events;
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
  @override
  Future<ApiResponse<CallInfo>> markReached(String callId) async =>
      ApiResponse.success(data: null);

  final accepted = <String>[];
  final ended = <(String, String)>[];
  final started = <(String, String?)>[];

  @override
  Future<ApiResponse<CallSession>> start(
    String rideId, {
    String? calleeId,
  }) async {
    started.add((rideId, calleeId));
    return ApiResponse.success(data: _session('c1'));
  }

  @override
  Future<ApiResponse<CallSession>> get(String callId) async =>
      ApiResponse.success(data: _session(callId));

  @override
  Future<ApiResponse<CallSession>> accept(String callId) async {
    accepted.add(callId);
    return ApiResponse.success(data: _session(callId, status: 'active'));
  }

  @override
  Future<ApiResponse<CallInfo>> decline(String callId) async =>
      ApiResponse.success(data: _session(callId, status: 'declined').call);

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
  final offers = <bool>[];
  final selected = <String>[];
  final samples = <CallStatsSample>[];
  bool micEnabled = true;
  String? _route;
  final routes = const [
    AudioRoute('earpiece', 'Earpiece'),
    AudioRoute('speaker', 'Speakerphone'),
    AudioRoute('bluetooth', 'Car audio'),
  ];

  void link(CallLinkState state) => onLinkState?.call(state);

  @override
  void Function(Map<String, dynamic> candidate)? onLocalCandidate;
  @override
  void Function(CallLinkState state)? onLinkState;

  @override
  Future<void> open(List<Map<String, dynamic>> iceServers) async =>
      _route = 'earpiece';
  @override
  Future<Map<String, dynamic>> createOffer({bool iceRestart = false}) async {
    offers.add(iceRestart);
    return {'sdp': 'offer', 'type': 'offer'};
  }

  @override
  Future<Map<String, dynamic>> answerOffer(Map<String, dynamic> offer) async =>
      {'sdp': 'answer', 'type': 'answer'};
  @override
  Future<void> acceptAnswer(Map<String, dynamic> answer) async {}
  @override
  Future<void> addRemoteCandidate(Map<String, dynamic> candidate) async {}
  @override
  Future<void> setMicrophoneEnabled(bool enabled) async => micEnabled = enabled;
  @override
  Future<List<AudioRoute>> audioRoutes() async => routes;
  @override
  Future<void> selectRoute(String routeId) async {
    selected.add(routeId);
    _route = routeId;
  }

  @override
  String? get currentRoute => _route;
  @override
  Future<CallStatsSample?> readStats() async =>
      samples.isEmpty ? null : samples.removeAt(0);
  @override
  Future<void> close() async {}
}
