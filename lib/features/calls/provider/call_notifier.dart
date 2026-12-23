import 'dart:async';

import 'package:drup/features/calls/model/call.dart';
import 'package:drup/features/calls/repository/calls_repository.dart';
import 'package:drup/features/calls/service/call_media.dart';
import 'package:drup/network/socket_events.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Where a call is (spec 0009, app call state machine).
enum CallPhase { idle, outgoing, incoming, connecting, inCall, ended }

/// How a call finished, which picks the words and buttons on the call screen.
///
/// [busy] and [notOnRide] come from the start answer (AC-11, AC-13); [error]
/// covers every other refusal, shown in the server's plain words.
enum CallOutcome {
  ended,
  noAnswer,
  declined,
  failed,
  dropped,
  busy,
  notOnRide,
  error,
}

/// Outcomes after which the caller is offered Call again (AC-9 to AC-13, AC-17).
const _callAgainOutcomes = {
  CallOutcome.noAnswer,
  CallOutcome.declined,
  CallOutcome.failed,
  CallOutcome.dropped,
  CallOutcome.busy,
};

class CallState {
  const CallState({
    this.phase = CallPhase.idle,
    this.callId,
    this.rideId,
    this.calleeId,
    this.peer,
    this.peerPhone,
    this.isCaller = false,
    this.ringConfirmed = false,
    this.connectedAt,
    this.outcome,
    this.durationSeconds,
    this.message,
  });

  final CallPhase phase;
  final String? callId;
  final String? rideId;

  /// Who the caller picked (a driver on a shared ride), for Call again.
  final String? calleeId;

  /// The other person (filled from the ride at once, then from the server).
  final CallPeer? peer;

  /// The other person's phone number, for Call by phone; empty when this
  /// phone doesn't have it (AC-20).
  final String? peerPhone;
  final bool isCaller;

  /// True once the server confirmed the call is ringing ("Calling…" turns
  /// into "Ringing…", AC-6).
  final bool ringConfirmed;

  /// When the audio connected on this phone, for the on screen timer.
  final DateTime? connectedAt;
  final CallOutcome? outcome;
  final int? durationSeconds;

  /// Plain words from the server for an error outcome (AC-25).
  final String? message;

  bool get isIdle => phase == CallPhase.idle;

  /// The outcome screen offers Call again: only the caller, who knows which
  /// ride and person to call.
  bool get canCallAgain =>
      phase == CallPhase.ended &&
      isCaller &&
      rideId != null &&
      _callAgainOutcomes.contains(outcome);

  CallState copyWith({
    CallPhase? phase,
    String? callId,
    String? rideId,
    String? calleeId,
    CallPeer? peer,
    String? peerPhone,
    bool? isCaller,
    bool? ringConfirmed,
    DateTime? connectedAt,
    CallOutcome? outcome,
    int? durationSeconds,
    String? message,
  }) => CallState(
    phase: phase ?? this.phase,
    callId: callId ?? this.callId,
    rideId: rideId ?? this.rideId,
    calleeId: calleeId ?? this.calleeId,
    peer: peer ?? this.peer,
    peerPhone: peerPhone ?? this.peerPhone,
    isCaller: isCaller ?? this.isCaller,
    ringConfirmed: ringConfirmed ?? this.ringConfirmed,
    connectedAt: connectedAt ?? this.connectedAt,
    outcome: outcome ?? this.outcome,
    durationSeconds: durationSeconds ?? this.durationSeconds,
    message: message ?? this.message,
  );
}

/// Runs one call at a time: start, ring, answer, the WebRTC handshake over
/// the socket, and every way a call ends (spec 0009).
///
/// Only the caller makes the offer, and only after the callee's phone says
/// `ready` (AC-9). Events for a call this phone doesn't know yet (an event
/// that beats the start response) are held and replayed.
class CallNotifier extends StateNotifier<CallState> {
  CallNotifier({
    required CallsRepository repository,
    required Stream<CallSocketEvent> events,
    required void Function(String event, Map<String, dynamic> data) emit,
    required CallMedia Function() mediaFactory,
    this.pollEvery = const Duration(seconds: 2),
    this.connectTimeout = const Duration(seconds: 15),
    this.endedHold = const Duration(milliseconds: 1500),
  }) : _repository = repository,
       _emit = emit,
       _mediaFactory = mediaFactory,
       super(const CallState()) {
    _events = events.listen(_onEvent);
  }

  final CallsRepository _repository;
  final void Function(String event, Map<String, dynamic> data) _emit;
  final CallMedia Function() _mediaFactory;

  /// How often the caller checks a ringing call, in case it misses
  /// `call:accepted` (AC-9).
  final Duration pollEvery;

  /// How long after accept the connection may take to come up (AC-9).
  final Duration connectTimeout;

  /// How long "Call ended · mm:ss" stays before the screen closes (AC-18).
  final Duration endedHold;

  late final StreamSubscription<CallSocketEvent> _events;
  Timer? _poll;
  Timer? _connectTimer;
  Timer? _endedTimer;
  CallMedia? _media;
  List<Map<String, dynamic>> _iceServers = const [];
  final _held = <CallSocketEvent>[];
  bool _mediaReady = false;
  bool _peerReady = false;
  bool _offerSent = false;
  bool _cancelPending = false;

  // ── Actions ─────────────────────────────────────────────────

  /// Call the other person on [rideId]. [peer] fills the screen at once from
  /// the ride the app already has (AC-6). A driver on a shared ride names the
  /// passenger with [calleeId] (AC-2); [phone] is kept for Call by phone.
  Future<void> startCall({
    required String rideId,
    String? calleeId,
    CallPeer? peer,
    String? phone,
  }) async {
    if (state.phase != CallPhase.idle && state.phase != CallPhase.ended) return;
    _clear();
    state = CallState(
      phase: CallPhase.outgoing,
      rideId: rideId,
      calleeId: calleeId,
      peer: peer,
      peerPhone: phone,
      isCaller: true,
    );

    final response = await _repository.start(rideId, calleeId: calleeId);
    if (!mounted) return;
    final session = response.data;

    if (_cancelPending) {
      // Hung up before the server answered: end it there too.
      _cancelPending = false;
      if (response.success && session != null) {
        unawaited(_repository.end(session.call.id));
      }
      return;
    }
    if (state.phase != CallPhase.outgoing) return;
    if (!response.success || session == null) {
      _finish(switch (response.errorCode) {
        'callee_busy' => CallOutcome.busy,
        'not_on_ride' => CallOutcome.notOnRide,
        _ => CallOutcome.error,
      }, message: response.message);
      return;
    }

    _iceServers = session.iceServers;
    if (session.joined) {
      await _onJoined(session);
      return;
    }
    state = state.copyWith(
      callId: session.call.id,
      peer: session.peer,
      ringConfirmed: true,
    );
    _replayHeld();
    if (state.phase == CallPhase.outgoing && session.call.isActive) {
      await _onAccepted();
    } else if (state.phase == CallPhase.outgoing) {
      _startPolling();
    }
  }

  /// Answer the ringing call (AC-9). The microphone permission is checked by
  /// the screen before this is called (AC-5).
  Future<void> accept() async {
    final callId = state.callId;
    if (state.phase != CallPhase.incoming || callId == null) return;
    state = state.copyWith(phase: CallPhase.connecting);

    final response = await _repository.accept(callId);
    if (!mounted || state.callId != callId) return;
    final session = response.data;
    if (!response.success || session == null) {
      _finish(CallOutcome.error, message: response.message);
      return;
    }
    _iceServers = session.iceServers;
    state = state.copyWith(peer: session.peer);
    _startConnectTimer();
    if (!await _openMedia()) return;
    _signal('ready', const {});
  }

  /// Decline the ringing call; the person who declined sees nothing more
  /// (AC-10).
  void decline() {
    final callId = state.callId;
    if (state.phase != CallPhase.incoming || callId == null) return;
    unawaited(_repository.decline(callId));
    _toIdle();
  }

  /// The red button: cancel while ringing, decline an incoming call, or hang
  /// up a connected one (AC-11, AC-18).
  Future<void> hangUp() async {
    final callId = state.callId;
    switch (state.phase) {
      case CallPhase.idle:
        return;
      case CallPhase.ended:
        _toIdle();
        return;
      case CallPhase.incoming:
        decline();
        return;
      case CallPhase.outgoing:
        if (callId == null) {
          _cancelPending = true;
        } else {
          unawaited(_repository.end(callId));
        }
        _toIdle(keepCancelPending: true);
        return;
      case CallPhase.connecting:
      case CallPhase.inCall:
        if (callId == null) return _toIdle();
        final localSeconds = _localDuration();
        _stopTimers();
        final response = await _repository.end(callId);
        if (!mounted || state.callId != callId) return;
        _finish(
          CallOutcome.ended,
          durationSeconds: response.data?.durationSeconds ?? localSeconds,
        );
    }
  }

  /// Close an outcome screen.
  void dismiss() => _toIdle();

  /// Call the same person on the same ride again from an outcome screen.
  Future<void> callAgain() async {
    if (!state.canCallAgain) return;
    final rideId = state.rideId!;
    await startCall(
      rideId: rideId,
      calleeId: state.calleeId,
      peer: state.peer,
      phone: state.peerPhone,
    );
  }

  // ── Socket events ───────────────────────────────────────────

  void _onEvent(CallSocketEvent event) {
    if (event.type == SocketEvents.callIncoming) {
      _onIncoming(event);
      return;
    }
    // The start request is still out: hold events until we know the call id.
    if (state.phase == CallPhase.outgoing && state.callId == null) {
      _held.add(event);
      return;
    }
    if (event.callId == null || event.callId != state.callId) return;

    switch (event.type) {
      case SocketEvents.callAccepted:
        if (state.isCaller && state.phase == CallPhase.outgoing) {
          unawaited(_onAccepted());
        }
      case SocketEvents.callDeclined:
        if (state.phase == CallPhase.outgoing) _finish(CallOutcome.declined);
      case SocketEvents.callMissed:
        if (state.phase == CallPhase.outgoing) {
          _finish(CallOutcome.noAnswer);
        } else if (state.phase == CallPhase.incoming) {
          _toIdle();
        }
      case SocketEvents.callCancelled:
        if (state.phase == CallPhase.incoming) _toIdle();
      case SocketEvents.callEnded:
        _onRemoteEnded(event.data);
      case SocketEvents.callSignal:
        unawaited(_onSignal(event.data));
    }
  }

  void _onIncoming(CallSocketEvent event) {
    if (state.phase != CallPhase.idle && state.phase != CallPhase.ended) {
      return; // Already on a call; the server keeps one live call per person.
    }
    final call = event.data['call'];
    final peer = event.data['peer'];
    if (call is! Map || peer is! Map) return;
    final info = CallInfo.fromJson(Map<String, dynamic>.from(call));
    if (!info.isRinging) return;
    _clear();
    state = CallState(
      phase: CallPhase.incoming,
      callId: info.id,
      rideId: info.rideId,
      peer: CallPeer.fromJson(Map<String, dynamic>.from(peer)),
    );
  }

  void _replayHeld() {
    final held = List.of(_held);
    _held.clear();
    for (final event in held) {
      _onEvent(event);
    }
  }

  /// Both called at once and the server joined this start to their ringing
  /// call (AC-14): their ring is already ignored here, and this phone answers,
  /// so it sends `ready` and the other phone makes the offer.
  Future<void> _onJoined(CallSession session) async {
    state = state.copyWith(
      callId: session.call.id,
      peer: session.peer,
      isCaller: false,
      ringConfirmed: true,
      phase: CallPhase.connecting,
    );
    _replayHeld();
    if (state.phase != CallPhase.connecting) return;
    _startConnectTimer();
    if (!await _openMedia()) return;
    _signal('ready', const {});
  }

  /// Caller: the callee answered. Open the audio and wait for their `ready`.
  Future<void> _onAccepted() async {
    if (state.phase != CallPhase.outgoing) return;
    _poll?.cancel();
    state = state.copyWith(phase: CallPhase.connecting);
    _startConnectTimer();
    if (!await _openMedia()) return;
    if (_peerReady) await _sendOffer();
  }

  Future<void> _onSignal(Map<String, dynamic> data) async {
    final kind = data['kind'];
    final payload = data['payload'] is Map
        ? Map<String, dynamic>.from(data['payload'] as Map)
        : const <String, dynamic>{};
    final media = _media;
    try {
      switch (kind) {
        case 'ready':
          if (!state.isCaller) return;
          _peerReady = true;
          if (_mediaReady) await _sendOffer();
        case 'offer':
          if (state.isCaller || media == null) return;
          final answer = await media.answerOffer(payload);
          _signal('answer', answer);
        case 'answer':
          if (!state.isCaller || media == null) return;
          await media.acceptAnswer(payload);
        case 'candidate':
          await media?.addRemoteCandidate(payload);
      }
    } catch (e) {
      debugPrint('CallNotifier: signal $kind failed: $e');
    }
  }

  void _onRemoteEnded(Map<String, dynamic> data) {
    if (state.phase == CallPhase.idle || state.phase == CallPhase.ended) return;
    final status = data['status'];
    final reason = data['reason'];
    final outcome = status == 'failed'
        ? CallOutcome.failed
        : reason == 'dropped'
        ? CallOutcome.dropped
        : CallOutcome.ended;
    _finish(
      outcome,
      durationSeconds:
          (data['durationSeconds'] as num?)?.toInt() ?? _localDuration(),
    );
  }

  // ── Media ───────────────────────────────────────────────────

  Future<bool> _openMedia() async {
    final media = _mediaFactory();
    _media = media;
    media.onLocalCandidate = (candidate) => _signal('candidate', candidate);
    media.onLinkState = _onLinkState;
    try {
      await media.open(_iceServers);
      _mediaReady = true;
      return true;
    } catch (e) {
      debugPrint('CallNotifier: opening audio failed: $e');
      await _endWith('failed', CallOutcome.failed);
      return false;
    }
  }

  Future<void> _sendOffer() async {
    final media = _media;
    if (_offerSent || media == null) return;
    _offerSent = true;
    try {
      _signal('offer', await media.createOffer());
    } catch (e) {
      debugPrint('CallNotifier: offer failed: $e');
      await _endWith('failed', CallOutcome.failed);
    }
  }

  void _onLinkState(CallLinkState link) {
    if (!mounted) return;
    switch (link) {
      case CallLinkState.connected:
        if (state.phase == CallPhase.connecting) {
          _connectTimer?.cancel();
          state = state.copyWith(
            phase: CallPhase.inCall,
            connectedAt: DateTime.now(),
          );
        }
      case CallLinkState.failed:
        if (state.phase == CallPhase.inCall) {
          unawaited(_endWith('dropped', CallOutcome.dropped));
        }
      case CallLinkState.connecting:
      case CallLinkState.disconnected:
        break; // Reconnecting comes in slice 4 (AC-17).
    }
  }

  void _signal(String kind, Map<String, dynamic> payload) {
    final callId = state.callId;
    if (callId == null) return;
    _emit(SocketEvents.callSignal, {
      'callId': callId,
      'kind': kind,
      'payload': payload,
    });
  }

  // ── Timers and endings ──────────────────────────────────────

  void _startPolling() {
    _poll?.cancel();
    _poll = Timer.periodic(pollEvery, (_) => _checkRinging());
  }

  Future<void> _checkRinging() async {
    final callId = state.callId;
    if (state.phase != CallPhase.outgoing || callId == null) {
      _poll?.cancel();
      return;
    }
    final response = await _repository.get(callId);
    final call = response.data?.call;
    if (!mounted || call == null || state.callId != callId) return;
    if (state.phase != CallPhase.outgoing) return;
    switch (call.status) {
      case 'active':
        await _onAccepted();
      case 'declined':
        _finish(CallOutcome.declined);
      case 'missed':
        _finish(CallOutcome.noAnswer);
      case 'cancelled':
        _toIdle();
      case 'ended':
      case 'failed':
        _finish(
          call.status == 'failed' ? CallOutcome.failed : CallOutcome.ended,
        );
    }
  }

  void _startConnectTimer() {
    _connectTimer?.cancel();
    _connectTimer = Timer(connectTimeout, () {
      if (state.phase == CallPhase.connecting) {
        unawaited(_endWith('failed', CallOutcome.failed));
      }
    });
  }

  Future<void> _endWith(String reason, CallOutcome outcome) async {
    final callId = state.callId;
    final seconds = _localDuration();
    _stopTimers();
    if (callId != null) {
      unawaited(_repository.end(callId, reason: reason));
    }
    if (mounted) _finish(outcome, durationSeconds: seconds);
  }

  int? _localDuration() {
    final connectedAt = state.connectedAt;
    return connectedAt == null
        ? null
        : DateTime.now().difference(connectedAt).inSeconds;
  }

  void _finish(CallOutcome outcome, {int? durationSeconds, String? message}) {
    _stopTimers();
    unawaited(_closeMedia());
    state = CallState(
      phase: CallPhase.ended,
      callId: state.callId,
      rideId: state.rideId,
      calleeId: state.calleeId,
      peer: state.peer,
      peerPhone: state.peerPhone,
      isCaller: state.isCaller,
      outcome: outcome,
      durationSeconds: durationSeconds,
      message:
          message ?? (outcome == CallOutcome.error ? callErrorFallback : null),
    );
    if (outcome == CallOutcome.ended) {
      _endedTimer = Timer(endedHold, () {
        if (mounted && state.phase == CallPhase.ended) _toIdle();
      });
    }
  }

  void _toIdle({bool keepCancelPending = false}) {
    final cancelPending = keepCancelPending && _cancelPending;
    _clear();
    _cancelPending = cancelPending;
    state = const CallState();
  }

  void _stopTimers() {
    _poll?.cancel();
    _connectTimer?.cancel();
    _endedTimer?.cancel();
  }

  void _clear() {
    _stopTimers();
    unawaited(_closeMedia());
    _held.clear();
    _iceServers = const [];
    _mediaReady = false;
    _peerReady = false;
    _offerSent = false;
    _cancelPending = false;
  }

  Future<void> _closeMedia() async {
    final media = _media;
    _media = null;
    await media?.close();
  }

  @override
  void dispose() {
    _events.cancel();
    _stopTimers();
    unawaited(_closeMedia());
    super.dispose();
  }
}
