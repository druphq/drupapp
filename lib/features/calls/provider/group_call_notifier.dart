import 'dart:async';

import 'package:drup/features/calls/model/call.dart';
import 'package:drup/features/calls/model/group_call.dart';
import 'package:drup/features/calls/repository/calls_repository.dart';
import 'package:drup/features/calls/service/call_media.dart';
import 'package:drup/features/calls/service/call_mesh.dart';
import 'package:drup/features/calls/service/callkit_bridge.dart';
import 'package:drup/network/socket_events.dart';
import 'package:equatable/equatable.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Where this phone is on a group call (drupapp spec 0010).
enum GroupCallPhase {
  idle,

  /// Call group was tapped; the server has not answered yet.
  starting,

  /// The group's call rings the others; nobody else is in it yet.
  calling,

  /// Another rider's group call rings this phone.
  incoming,

  /// Accepted or joining; waiting for the server.
  joining,

  /// In the call with at least one other rider.
  inCall,

  /// The call is over (or could not start); shown briefly, then idle.
  ended,
}

/// One other rider's tile on the group call screen (AC-12).
class GroupCallTile extends Equatable {
  const GroupCallTile({required this.member, this.link});

  final GroupCallMember member;

  /// This phone's connection to them, once there is one.
  final CallLinkState? link;

  GroupRider get rider => member.rider;

  bool get connected => link == CallLinkState.connected;

  /// The state words under the name (AC-12).
  String get statusText => switch (member.state) {
    GroupMemberState.ringing => member.reached ? 'Ringing…' : 'Calling…',
    GroupMemberState.joined => connected ? 'In the call' : 'Connecting…',
    GroupMemberState.declined => 'Declined',
    GroupMemberState.missed || GroupMemberState.busy => 'Missed',
    GroupMemberState.left => 'Left',
  };

  @override
  List<Object?> get props => [member, link];
}

class GroupCallState extends Equatable {
  const GroupCallState({
    this.phase = GroupCallPhase.idle,
    this.callId,
    this.rideId,
    this.starter,
    this.tiles = const [],
    this.answeredAt,
    this.answering = false,
    this.muted = false,
    this.onSpeaker = false,
    this.endedText,
    this.canCallAgain = false,
  });

  final GroupCallPhase phase;
  final String? callId;

  /// This rider's own ride id, sent to start or join (AC-2).
  final String? rideId;

  /// Who started the call ringing here.
  final GroupRider? starter;

  /// Every other rider on the call, in the server's order.
  final List<GroupCallTile> tiles;

  /// The call's first join; the timer counts from it (AC-8).
  final DateTime? answeredAt;

  /// Accept was tapped on the phone's ring: the screen checks the microphone
  /// and answers.
  final bool answering;
  final bool muted;
  final bool onSpeaker;

  /// What the ended screen says: "Call ended · 01:05", or a plain error.
  final String? endedText;

  /// The ended screen offers Call again (a start that failed).
  final bool canCallAgain;

  bool get isIdle => phase == GroupCallPhase.idle;
  bool get isLive =>
      phase == GroupCallPhase.calling ||
      phase == GroupCallPhase.joining ||
      phase == GroupCallPhase.inCall;

  /// The group call screen should be showing.
  bool get wantsScreen =>
      answering ||
      phase == GroupCallPhase.starting ||
      isLive ||
      phase == GroupCallPhase.ended;

  GroupCallState copyWith({
    GroupCallPhase? phase,
    String? callId,
    String? rideId,
    GroupRider? starter,
    List<GroupCallTile>? tiles,
    DateTime? answeredAt,
    bool? answering,
    bool? muted,
    bool? onSpeaker,
    String? endedText,
    bool? canCallAgain,
  }) => GroupCallState(
    phase: phase ?? this.phase,
    callId: callId ?? this.callId,
    rideId: rideId ?? this.rideId,
    starter: starter ?? this.starter,
    tiles: tiles ?? this.tiles,
    answeredAt: answeredAt ?? this.answeredAt,
    answering: answering ?? this.answering,
    muted: muted ?? this.muted,
    onSpeaker: onSpeaker ?? this.onSpeaker,
    endedText: endedText ?? this.endedText,
    canCallAgain: canCallAgain ?? this.canCallAgain,
  );

  @override
  List<Object?> get props => [
    phase,
    callId,
    rideId,
    starter,
    tiles,
    answeredAt,
    answering,
    muted,
    onSpeaker,
    endedText,
    canCallAgain,
  ];
}

/// "mm:ss", for the timer and the ended line.
String formatGroupCallTime(int seconds) {
  final s = seconds < 0 ? 0 : seconds;
  final minutes = (s ~/ 60).toString().padLeft(2, '0');
  final rest = (s % 60).toString().padLeft(2, '0');
  return '$minutes:$rest';
}

/// A group audio call between the riders of one shared trip (drupapp spec
/// 0010): starting or joining it, the ring, one connection per other rider,
/// and leaving.
///
/// Who offers to whom (AC-8): a rider who joins sends `ready` to everyone in
/// the call and never offers to anyone who was already in it; each of those
/// offers to the joiner on its `ready`. So every pair has exactly one offerer.
class GroupCallNotifier extends StateNotifier<GroupCallState> {
  GroupCallNotifier({
    required CallsRepository repository,
    required Stream<CallSocketEvent> events,
    required void Function(String event, Map<String, dynamic> data) emit,
    required CallMesh Function() meshFactory,
    required String? Function() myUserId,
    CallRinger ringer = const SilentRinger(),
    void Function(bool on)? ringback,
    this.readyResendAfter = const Duration(seconds: 5),
    this.endedHold = const Duration(milliseconds: 1500),
  }) : _repository = repository,
       _emit = emit,
       _meshFactory = meshFactory,
       _myUserId = myUserId,
       _ringer = ringer,
       super(const GroupCallState()) {
    _events = events.listen(_onEvent);
    _ringEvents = ringer.events.listen(_onRingEvent);
    // The ringback plays while a rider's phone rings and nobody has joined
    // (AC-6).
    addListener((next) {
      final on =
          next.phase == GroupCallPhase.calling &&
          next.tiles.any(
            (t) =>
                t.member.state == GroupMemberState.ringing && t.member.reached,
          ) &&
          !next.tiles.any((t) => t.member.state == GroupMemberState.joined);
      if (on != _ringbackOn) {
        _ringbackOn = on;
        ringback?.call(on);
      }
    }, fireImmediately: false);
  }

  bool _ringbackOn = false;

  final CallsRepository _repository;
  final void Function(String event, Map<String, dynamic> data) _emit;
  final CallMesh Function() _meshFactory;
  final String? Function() _myUserId;
  final CallRinger _ringer;
  final Duration readyResendAfter;
  final Duration endedHold;

  late final StreamSubscription<CallSocketEvent> _events;
  late final StreamSubscription<RingEvent> _ringEvents;

  /// Group call ids this phone has seen, so the one to one call code leaves
  /// their rings alone.
  final _known = <String>{};

  /// The call whose ring showed on this phone: its phone call entry is
  /// cleared when the call ends here.
  String? _rungHere;

  /// Ring stops this notifier asked for, so their echo is not a Hang up.
  final _stoppedHere = <String>{};

  /// This rider's user id for the call in hand, read again while unknown
  /// (the profile may load after a ring from a closed app).
  String? _meValue;
  String? get _me => _meValue ??= _myUserId();
  set _me(String? value) => _meValue = value;

  CallMesh? _mesh;

  /// Resolves once the microphone is open; signals wait for it.
  Future<void>? _micReady;

  /// People already in the call when this phone joined: they offer to us.
  final _wereInCall = <String>{};

  /// People who sent us an offer since we joined.
  final _offeredUs = <String>{};

  /// People whose offer this phone answered on the current connection: a new
  /// offer from them means they rejoined, so the connection starts clean.
  final _answered = <String>{};

  /// One chain of signal work per person, so an offer is answered before
  /// that person's candidates are added.
  final _queues = <String, Future<void>>{};

  Timer? _readyResend;
  Timer? _endedTimer;

  /// Whether [callId] is a group call this phone knows about.
  bool owns(String callId) => _known.contains(callId);

  // ── Starting, answering, leaving ────────────────────────────

  /// Tap on Call group (AC-5): the screen shows at once with a tile per other
  /// rider reading "Calling…", before the server answers. Starts the group's
  /// call, or joins the one already live.
  Future<void> start({required String rideId, required RideGroup group}) =>
      _begin(
        rideId: rideId,
        me: group.members.where((m) => m.isYou).firstOrNull?.userId,
        tiles: [
          for (final rider in group.others)
            GroupCallTile(
              member: GroupCallMember(
                userId: rider.userId,
                firstName: rider.firstName,
                photoUrl: rider.photoUrl,
              ),
            ),
        ],
      );

  /// Join [callId] from the live call banner or a missed notice (AC-8,
  /// AC-10, AC-14). Says "That call has ended." with Call again once it has.
  Future<void> join({required String rideId, required String callId}) =>
      _begin(rideId: rideId, callId: callId, me: _myUserId(), tiles: const []);

  Future<void> _begin({
    required String rideId,
    required String? me,
    required List<GroupCallTile> tiles,
    String? callId,
  }) async {
    if (state.isLive || state.phase == GroupCallPhase.starting) return;
    // Joining by another path ends this phone's own ring for the call (AC-8).
    final ringing = state.phase == GroupCallPhase.incoming
        ? state.callId
        : null;
    if (ringing != null) unawaited(_stopRing(ringing));
    _reset();
    _me = me;
    state = GroupCallState(
      phase: GroupCallPhase.starting,
      rideId: rideId,
      tiles: tiles,
    );
    final response = await _repository.startGroup(rideId, callId: callId);
    final session = response.data;
    if (!mounted || state.phase != GroupCallPhase.starting) {
      // Hung up before the server answered: leave the call it made or joined,
      // so nobody keeps ringing for it.
      if (response.success && session != null) {
        unawaited(_repository.end(session.call.id));
      }
      return;
    }
    if (!response.success || session == null) {
      _finish(response.message ?? groupCallErrorFallback, canCallAgain: true);
      return;
    }
    await _enter(session);
  }

  /// When the app starts: a group call accepted from the ring while the app
  /// was closed opens the group call screen, which checks the microphone and
  /// answers (AC-6, AC-8). True when it was a group call, so the one to one
  /// call code leaves it alone.
  Future<bool> recoverOnLaunch() async {
    final accepted = await _ringer.acceptedCallId();
    if (accepted == null) return false;
    return _adoptAccepted(accepted);
  }

  /// Accept tapped on a group ring this notifier did not show (the push
  /// isolate did, with the app in the background or closed): read the call
  /// and open the screen to answer it. False when it is not a group call.
  Future<bool> _adoptAccepted(String accepted) async {
    final session = await _repository.groupCall(accepted);
    if (session == null || !mounted) return false;
    _known.add(accepted);
    _rungHere = accepted;
    if (session.call.isFinal || !state.isIdle) {
      await _stopRing(accepted);
      return true;
    }
    _me = _myUserId();
    final starter = session.members
        .where((m) => m.userId == session.call.callerId)
        .firstOrNull;
    state = GroupCallState(
      phase: GroupCallPhase.incoming,
      callId: accepted,
      starter: starter?.rider,
      answering: true,
    );
    _applyMembers(session.members, session.inCall);
    return true;
  }

  /// A group call push that reached the open app: ring for
  /// `incoming_group_call`, stop for `call_cancelled`. The socket event for
  /// the same call rings only once.
  void onPush(Map<String, dynamic> data) {
    final ring = IncomingRing.fromGroupPush(data);
    if (ring != null) {
      if (!state.isIdle && state.phase != GroupCallPhase.ended) return;
      _reset();
      _known.add(ring.callId);
      _me = _myUserId();
      state = GroupCallState(
        phase: GroupCallPhase.incoming,
        callId: ring.callId,
        starter: GroupRider(
          userId: ring.callerId,
          firstName: ring.callerName,
          photoUrl: ring.photoUrl,
        ),
      );
      _ringAndReport(ring);
      return;
    }
    if (data['type'] == callCancelledPush &&
        state.phase == GroupCallPhase.incoming &&
        state.callId == data['callId']?.toString()) {
      _ringGone();
    }
  }

  /// Ring this phone once for the call and tell the others it rings (AC-6).
  void _ringAndReport(IncomingRing ring) {
    _rungHere = ring.callId;
    unawaited(() async {
      await _ringer.ring(ring);
      await _repository.markReached(ring.callId);
    }());
  }

  /// Answer this phone's ring, after the screen checked the microphone (AC-8).
  Future<void> accept() async {
    final callId = state.callId;
    if (state.phase != GroupCallPhase.incoming || callId == null) return;
    state = state.copyWith(phase: GroupCallPhase.joining, answering: false);
    final response = await _repository.acceptGroup(callId);
    if (!mounted || state.callId != callId) return;
    final session = response.data;
    if (!response.success || session == null) {
      await _stopRing(callId);
      _finish(response.message ?? groupCallErrorFallback);
      return;
    }
    await _enter(session);
  }

  /// Turn this phone's ring down (AC-9).
  Future<void> decline() async {
    final callId = state.callId;
    if (callId == null || state.phase != GroupCallPhase.incoming) return;
    _reset();
    state = const GroupCallState();
    await _stopRing(callId);
    unawaited(_repository.decline(callId));
  }

  /// The red button (AC-13): leave the call. The call goes on for the others
  /// while two remain.
  Future<void> hangUp() async {
    final callId = state.callId;
    if (state.phase == GroupCallPhase.incoming) return decline();
    if (callId == null) {
      // Still starting: nothing to leave yet.
      _reset();
      state = const GroupCallState();
      return;
    }
    final answeredAt = state.answeredAt;
    unawaited(_repository.end(callId));
    await _closeMedia();
    _finish(_endedLine(answeredAt));
  }

  /// Leave the ended screen now.
  void dismiss() {
    _endedTimer?.cancel();
    _reset();
    state = const GroupCallState();
  }

  Future<void> toggleMute() async {
    final muted = !state.muted;
    state = state.copyWith(muted: muted);
    await _mesh?.setMicrophoneEnabled(!muted);
  }

  Future<void> toggleSpeaker() async {
    final mesh = _mesh;
    if (mesh == null) return;
    final on = !state.onSpeaker;
    state = state.copyWith(onSpeaker: on);
    await mesh.selectRoute(on ? 'speaker' : 'earpiece');
  }

  // ── Entering the call ───────────────────────────────────────

  Future<void> _enter(GroupCallSession session) async {
    final callId = session.call.id;
    _known.add(callId);
    _me ??= _myUserId();
    final me = _me;
    _applyMembers(session.members, session.inCall);
    state = state.copyWith(
      callId: callId,
      answeredAt: session.call.answeredAt,
      phase: _phaseFor(session.inCall),
    );

    final mesh = _meshFactory();
    _mesh = mesh;
    mesh
      ..onLocalCandidate = (peerId, candidate) {
        _signal('candidate', candidate, to: peerId);
      }
      ..onLinkState = _onLinkState;
    final mic = mesh.openMicrophone(session.iceServers);
    _micReady = mic;
    try {
      await mic;
    } catch (e) {
      debugPrint('GroupCallNotifier: microphone: $e');
      unawaited(_repository.end(callId, reason: 'failed'));
      await _closeMedia();
      _finish(groupCallErrorFallback, canCallAgain: true);
      return;
    }
    if (!mounted || state.callId != callId) return;

    if (session.joined || session.inCall.length > 1) {
      // A joiner: everyone already in the call offers to us on our `ready`.
      _wereInCall
        ..clear()
        ..addAll(session.inCall.where((id) => id != me));
      _signal('ready', const {});
      _readyResend?.cancel();
      _readyResend = Timer(readyResendAfter, _resendReady);
    }
  }

  /// Ask again anyone who was in the call and has not offered yet (AC-8).
  void _resendReady() {
    for (final id in _wereInCall.difference(_offeredUs)) {
      _signal('ready', const {}, to: id);
    }
  }

  GroupCallPhase _phaseFor(List<String> inCall) =>
      inCall.where((id) => id != _me).isEmpty
      ? GroupCallPhase.calling
      : GroupCallPhase.inCall;

  /// Tiles for everyone but this rider, keeping each connection's state.
  void _applyMembers(List<GroupCallMember> members, List<String> inCall) {
    final links = {for (final t in state.tiles) t.member.userId: t.link};
    state = state.copyWith(
      tiles: [
        for (final m in members)
          if (m.userId != _me) GroupCallTile(member: m, link: links[m.userId]),
      ],
    );
  }

  // ── Socket events ───────────────────────────────────────────

  void _onEvent(CallSocketEvent event) {
    if (event.type == SocketEvents.callGroupIncoming) {
      _onIncoming(event.data);
      return;
    }
    final callId = event.callId;
    if (callId == null || callId != state.callId) return;
    switch (event.type) {
      case SocketEvents.callGroup:
        _onUpdate(GroupCallUpdate.fromJson(event.data));
      case SocketEvents.callSignal:
        _onSignal(event.data);
      case SocketEvents.callCancelled:
        if (state.phase == GroupCallPhase.incoming) _ringGone();
      case SocketEvents.callEnded:
        if (state.isLive) unawaited(_endedByServer(event.data));
    }
  }

  /// Another rider's group call rings here (AC-6), unless this phone is
  /// already on a group call.
  void _onIncoming(Map<String, dynamic> data) {
    final call = data['call'];
    final peer = data['peer'];
    if (call is! Map || peer is! Map) return;
    final info = CallInfo.fromJson(Map<String, dynamic>.from(call));
    if (!info.isRinging) return;
    final starter = CallPeer.fromJson(Map<String, dynamic>.from(peer));
    final members = ((data['members'] as List?) ?? const [])
        .whereType<Map>()
        .map((m) => GroupCallMember.fromJson(Map<String, dynamic>.from(m)))
        .toList();
    // The push for this ring got here first: just fill in the tiles.
    if (state.phase == GroupCallPhase.incoming && state.callId == info.id) {
      _applyMembers(members, [info.callerId]);
      return;
    }
    if (!state.isIdle && state.phase != GroupCallPhase.ended) return;
    _reset();
    _known.add(info.id);
    _me = _myUserId();
    state = GroupCallState(
      phase: GroupCallPhase.incoming,
      callId: info.id,
      starter: GroupRider(
        userId: starter.userId,
        firstName: starter.firstName,
        photoUrl: starter.photoUrl,
      ),
    );
    _applyMembers(members, [info.callerId]);
    _ringAndReport(IncomingRing.fromCall(info, starter, isGroup: true));
  }

  void _onUpdate(GroupCallUpdate update) {
    if (state.phase == GroupCallPhase.incoming) {
      // Our own ring is over: answered elsewhere, missed, or the call ended.
      final mine = _me == null ? null : update.states[_me];
      if (update.isFinal ||
          (mine != null && mine != GroupMemberState.ringing)) {
        _ringGone();
      }
      return;
    }
    if (!state.isLive) return;

    final members = [
      for (final tile in state.tiles)
        tile.member.withState(
          update.states[tile.member.userId] ?? tile.member.state,
          reached: update.reached.contains(tile.member.userId),
        ),
    ];
    // Anyone no longer in the call: close our connection to them. A rejoin
    // starts clean with a new `ready` (AC-8).
    for (final tile in state.tiles) {
      final id = tile.member.userId;
      if (!update.inCall.contains(id) && (_mesh?.hasPeer(id) ?? false)) {
        _wereInCall.remove(id);
        _offeredUs.remove(id);
        _answered.remove(id);
        unawaited(_enqueue(id, () async => _mesh?.disconnect(id)));
      }
    }
    final links = {
      for (final t in state.tiles)
        t.member.userId: update.inCall.contains(t.member.userId)
            ? t.link
            : null,
    };
    state = state.copyWith(
      tiles: [
        for (final m in members)
          GroupCallTile(member: m, link: links[m.userId]),
      ],
      phase: update.isFinal ? state.phase : _phaseFor(update.inCall),
    );
    if (update.status == 'active' && state.answeredAt == null) {
      state = state.copyWith(answeredAt: DateTime.now());
    }
    if (update.isFinal) unawaited(_endedByServer({'status': update.status}));
  }

  /// The call ended on the server: only this rider was left (AC-13).
  Future<void> _endedByServer(Map<String, dynamic> data) async {
    if (!state.isLive) return;
    final seconds = (data['durationSeconds'] as num?)?.toInt();
    final answeredAt = state.answeredAt;
    await _closeMedia();
    // Nobody joined in 30 seconds (AC-11).
    if (data['status'] == 'missed') {
      _finish('No one joined the call.', canCallAgain: true);
      return;
    }
    _finish(
      seconds != null
          ? 'Call ended · ${formatGroupCallTime(seconds)}'
          : _endedLine(answeredAt),
    );
  }

  String _endedLine(DateTime? answeredAt) => answeredAt == null
      ? 'Call ended'
      : 'Call ended · ${formatGroupCallTime(DateTime.now().difference(answeredAt).inSeconds)}';

  // ── Signals ─────────────────────────────────────────────────

  void _signal(String kind, Map<String, dynamic> payload, {String? to}) {
    final callId = state.callId;
    if (callId == null) return;
    _emit(SocketEvents.callSignal, {
      'callId': callId,
      'kind': kind,
      'to': ?to,
      'payload': payload,
    });
  }

  Future<void> _enqueue(String peerId, Future<void> Function() work) {
    final next = (_queues[peerId] ?? Future<void>.value()).then((_) async {
      try {
        await work();
      } catch (e) {
        debugPrint('GroupCallNotifier: signal for $peerId: $e');
      }
    });
    _queues[peerId] = next;
    return next;
  }

  void _onSignal(Map<String, dynamic> data) {
    final from = data['from']?.toString();
    final kind = data['kind']?.toString();
    final payload = data['payload'];
    if (from == null || from.isEmpty || from == _me || !state.isLive) return;
    final body = payload is Map
        ? Map<String, dynamic>.from(payload)
        : <String, dynamic>{};
    unawaited(
      _enqueue(from, () async {
        await _micReady;
        final mesh = _mesh;
        if (mesh == null || !state.isLive) return;
        switch (kind) {
          case 'ready':
            // Someone joined after us: we offer to them (AC-8).
            if (_wereInCall.contains(from)) return;
            await mesh.connect(from);
            _signal('offer', await mesh.createOffer(from), to: from);
          case 'offer':
            _offeredUs.add(from);
            // Their candidates can beat their offer here: keep the connection
            // those made, unless this offer is from a rejoin.
            if (!mesh.hasPeer(from) || _answered.contains(from)) {
              await mesh.connect(from);
            }
            _answered.add(from);
            _signal('answer', await mesh.answerOffer(from, body), to: from);
          case 'answer':
            if (mesh.hasPeer(from)) await mesh.acceptAnswer(from, body);
          case 'candidate':
            if (!mesh.hasPeer(from)) await mesh.connect(from);
            await mesh.addRemoteCandidate(from, body);
        }
      }),
    );
  }

  void _onLinkState(String peerId, CallLinkState link) {
    if (!mounted) return;
    state = state.copyWith(
      tiles: [
        for (final tile in state.tiles)
          tile.member.userId == peerId
              ? GroupCallTile(member: tile.member, link: link)
              : tile,
      ],
    );
  }

  // ── The phone's ring ────────────────────────────────────────

  void _onRingEvent(RingEvent event) {
    if (!mounted) return;
    if (event.callId != state.callId) {
      // A group ring the push isolate showed while the app was away.
      if (!event.isGroup) return;
      if (event.action == RingAction.accept &&
          (state.isIdle || state.phase == GroupCallPhase.ended)) {
        unawaited(_adoptAccepted(event.callId));
      } else if (event.action == RingAction.decline) {
        unawaited(_repository.decline(event.callId));
      }
      return;
    }
    switch (event.action) {
      case RingAction.accept:
        if (state.phase == GroupCallPhase.incoming) {
          state = state.copyWith(answering: true);
        }
      case RingAction.decline:
        if (state.phase == GroupCallPhase.incoming) unawaited(decline());
      case RingAction.timedOut:
        if (state.phase == GroupCallPhase.incoming) _ringGone();
      case RingAction.ended:
        // Our own stop coming back, or Hang up on the phone's call entry.
        if (_stoppedHere.remove(event.callId)) return;
        if (state.isLive) unawaited(hangUp());
      case RingAction.callBack:
      case RingAction.hold:
      case RingAction.unhold:
        break;
    }
  }

  /// The ring here is over without an answer.
  void _ringGone() {
    final callId = state.callId;
    _reset();
    state = const GroupCallState();
    if (callId != null) unawaited(_stopRing(callId));
  }

  /// Clear this call's ring or phone call entry, if it showed here.
  Future<void> _stopRing(String callId) async {
    if (_rungHere != callId) return;
    _rungHere = null;
    _stoppedHere.add(callId);
    final wasShowing = await _ringer.stop(callId);
    if (!wasShowing) _stoppedHere.remove(callId);
  }

  // ── Ending ──────────────────────────────────────────────────

  void _finish(String text, {bool canCallAgain = false}) {
    _readyResend?.cancel();
    state = GroupCallState(
      phase: GroupCallPhase.ended,
      callId: state.callId,
      rideId: state.rideId,
      tiles: state.tiles,
      endedText: text,
      canCallAgain: canCallAgain,
    );
    _endedTimer?.cancel();
    if (!canCallAgain) {
      _endedTimer = Timer(endedHold, () {
        if (mounted && state.phase == GroupCallPhase.ended) dismiss();
      });
    }
  }

  Future<void> _closeMedia() async {
    final callId = state.callId;
    if (callId != null) unawaited(_stopRing(callId));
    final mesh = _mesh;
    _mesh = null;
    _micReady = null;
    await mesh?.close();
  }

  void _reset() {
    _readyResend?.cancel();
    _endedTimer?.cancel();
    _wereInCall.clear();
    _offeredUs.clear();
    _answered.clear();
    _queues.clear();
    final mesh = _mesh;
    _mesh = null;
    _micReady = null;
    if (mesh != null) unawaited(mesh.close());
  }

  @override
  void dispose() {
    _reset();
    _events.cancel();
    _ringEvents.cancel();
    super.dispose();
  }
}
