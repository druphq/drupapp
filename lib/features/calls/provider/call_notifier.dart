import 'dart:async';

import 'package:drup/features/calls/model/call.dart';
import 'package:drup/features/calls/repository/calls_repository.dart';
import 'package:drup/features/calls/service/call_media.dart';
import 'package:drup/features/calls/service/call_quality.dart';
import 'package:drup/features/calls/service/callkit_bridge.dart';
import 'package:drup/network/socket_events.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Where a call is (spec 0009, app call state machine).
enum CallPhase {
  idle,
  outgoing,
  incoming,
  connecting,
  inCall,
  reconnecting,
  ended,
}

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

  /// This phone accepted from the ring after it had already stopped (AC-5).
  missedHere,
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
    this.answering = false,
    this.muted = false,
    this.held = false,
    this.weakConnection = false,
    this.audioRoute,
    this.bluetoothAudio = false,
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

  /// The person tapped Accept on the phone's ring: the call screen opens,
  /// asks for the microphone, then answers (AC-5, AC-9).
  final bool answering;

  /// The person turned their microphone off (AC-15).
  final bool muted;

  /// A normal phone call took the audio: the microphone is off and the
  /// screen says "On hold" until it comes back (AC-19).
  final bool held;

  /// Two bad readings in a row (AC-16).
  final bool weakConnection;

  /// Where the call plays: an [AudioRoute.id] (AC-15).
  final String? audioRoute;

  /// A Bluetooth car kit or headset is connected: the Audio button opens the
  /// list. Without one it is a one tap Speaker switch (AC-15).
  final bool bluetoothAudio;

  /// The call plays on the loudspeaker.
  bool get onSpeaker => audioRoute == 'speaker';

  /// The call has sound on the earpiece, so the phone is held to the ear:
  /// the screen goes dark near the face (AC-15).
  /// The caller's screen says "Ringing…": the ringback plays (AC-6).
  bool get ringingThere => phase == CallPhase.outgoing && ringConfirmed;

  bool get atEar =>
      hasAudio && (audioRoute == null || audioRoute == 'earpiece');

  bool get isIdle => phase == CallPhase.idle;

  /// The audio is set up: Mute and Audio output apply.
  bool get hasAudio =>
      phase == CallPhase.connecting ||
      phase == CallPhase.inCall ||
      phase == CallPhase.reconnecting;

  /// The outcome screen offers Call again: only the caller, who knows which
  /// ride and person to call.
  bool get canCallAgain =>
      phase == CallPhase.ended &&
      rideId != null &&
      (((isCaller || calleeId != null) &&
              _callAgainOutcomes.contains(outcome)) ||
          outcome == CallOutcome.missedHere);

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
    bool? answering,
    bool? muted,
    bool? held,
    bool? weakConnection,
    String? audioRoute,
    bool? bluetoothAudio,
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
    answering: answering ?? this.answering,
    muted: muted ?? this.muted,
    held: held ?? this.held,
    weakConnection: weakConnection ?? this.weakConnection,
    audioRoute: audioRoute ?? this.audioRoute,
    bluetoothAudio: bluetoothAudio ?? this.bluetoothAudio,
  );
}

/// Remembers the call this phone is in, so the next launch can end a call
/// the app was swiped away from (AC-19).
abstract class LiveCallStore {
  Future<String?> read();
  Future<void> save(String? callId);
}

class MemoryLiveCallStore implements LiveCallStore {
  String? _callId;
  @override
  Future<String?> read() async => _callId;
  @override
  Future<void> save(String? callId) async => _callId = callId;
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
    CallRinger ringer = const SilentRinger(),
    LiveCallStore? liveStore,
    void Function(bool live)? onLiveChanged,
    Stream<bool> holdChanges = const Stream.empty(),
    Future<bool> Function()? bluetoothAudio,
    Future<void> Function(String callId, String routeId)? callSystemRoute,
    void Function(bool on)? screenOffNearEar,
    void Function(bool on)? ringback,
    Stream<void> networkChanges = const Stream.empty(),
    void Function()? reconnectSocket,
    bool Function(String callId)? isGroupCall,
    this.statsEvery = const Duration(seconds: 2),
    this.reconnectTimeout = const Duration(seconds: 15),
    this.pollEvery = const Duration(seconds: 2),
    this.connectTimeout = const Duration(seconds: 15),
    this.endedHold = const Duration(milliseconds: 1500),
  }) : _repository = repository,
       _emit = emit,
       _mediaFactory = mediaFactory,
       _ringer = ringer,
       _liveStore = liveStore ?? MemoryLiveCallStore(),
       _onLiveChanged = onLiveChanged,
       _reconnectSocket = reconnectSocket,
       _isGroupCall = isGroupCall,
       _bluetoothAudio = bluetoothAudio ?? _noBluetooth,
       _callSystemRoute = callSystemRoute,
       _screenOffNearEar = screenOffNearEar,
       _ringback = ringback,
       super(const CallState()) {
    _events = events.listen(_onEvent);
    _ringEvents = ringer.events.listen(_onRingEvent);
    _holdChanges = holdChanges.listen((held) => _setHeld(focus: held));
    _networkChanges = networkChanges.listen((_) => _onNetworkChange());
    addListener((next) {
      if (next.atEar != _atEar) {
        _atEar = next.atEar;
        _screenOffNearEar?.call(_atEar);
      }
      if (next.ringingThere != _ringbackOn) {
        _ringbackOn = next.ringingThere;
        _ringback?.call(_ringbackOn);
      }
    }, fireImmediately: false);
  }

  final void Function(bool on)? _ringback;

  /// What the ringback was last told.
  bool _ringbackOn = false;

  final void Function(bool on)? _screenOffNearEar;

  /// What the screen off near the ear was last told.
  bool _atEar = false;

  final void Function()? _reconnectSocket;

  /// A group call's ring belongs to the group call code (drupapp spec 0010).
  final bool Function(String callId)? _isGroupCall;
  final Future<bool> Function() _bluetoothAudio;
  final Future<void> Function(String callId, String routeId)? _callSystemRoute;
  static Future<bool> _noBluetooth() async => false;

  /// Where the call played before the speaker went on, to go back to.
  String? _routeBeforeSpeaker;
  late final StreamSubscription<bool> _holdChanges;
  late final StreamSubscription<void> _networkChanges;

  /// How often the connection quality is read while connected (AC-16).
  final Duration statsEvery;

  /// How long a dropped connection may take to come back (AC-17).
  final Duration reconnectTimeout;

  Timer? _statsTimer;
  Timer? _reconnectTimer;
  final _quality = CallQualityTracker();
  bool _restartInFlight = false;

  /// Held by Android's audio focus or by the phone's call system (Telecom);
  /// either one holds the call.
  bool _heldByFocus = false;
  bool _heldByTelecom = false;

  final CallsRepository _repository;
  final void Function(String event, Map<String, dynamic> data) _emit;
  final CallMedia Function() _mediaFactory;
  final CallRinger _ringer;
  final LiveCallStore _liveStore;
  final void Function(bool live)? _onLiveChanged;
  late final StreamSubscription<RingEvent> _ringEvents;

  /// Calls this phone already rang for: one ring per call (AC-7).
  final _rung = <String>{};

  /// Calls whose ring or ongoing notification this phone stopped itself; the
  /// plugin reports those back as ended, and that echo is ignored.
  final _stoppedHere = <String>{};

  /// The call the phone's ring was accepted for (its ongoing notification is
  /// already up; an Accept on the call screen needs one shown).
  String? _acceptedOnRing;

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
      // "Calling…" until the other phone shows the ring (AC-6).
      ringConfirmed: session.call.reached,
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
    state = state.copyWith(peer: session.peer, answering: false);
    _goLive(callId);
    if (_acceptedOnRing != callId) {
      // Answered on the call screen, not the ring: swap the ring for the
      // ongoing call notification.
      await _stopRing(callId);
      if (!mounted || state.callId != callId) return;
      unawaited(_ringer.showOngoing(callId, session.peer));
    }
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
      case CallPhase.reconnecting:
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

  /// Mute or unmute the microphone (AC-15). On hold keeps it off either way.
  Future<void> toggleMute() async {
    if (!state.hasAudio) return;
    state = state.copyWith(muted: !state.muted);
    await _applyMicrophone();
  }

  /// Where the call can play now, for the Audio output list (AC-15).
  Future<List<AudioRoute>> audioRoutes() async =>
      await _media?.audioRoutes() ?? const [];

  /// Play the call on [routeId] (AC-15).
  Future<void> selectAudioRoute(String routeId) async {
    final media = _media;
    if (media == null || !state.hasAudio) return;
    await media.selectRoute(routeId);
    // Android's call system owns the route of the call it hosts; without
    // this the speaker switch is ignored on a real phone.
    final callId = state.callId;
    if (callId != null) await _callSystemRoute?.call(callId, routeId);
    if (mounted)
      state = state.copyWith(audioRoute: media.currentRoute ?? routeId);
  }

  /// Checks again whether a Bluetooth car kit or headset is connected, for
  /// the Audio button (AC-15).
  Future<bool> refreshBluetoothAudio() async {
    final connected = await _bluetoothAudio();
    if (mounted && connected != state.bluetoothAudio) {
      state = state.copyWith(bluetoothAudio: connected);
    }
    return connected;
  }

  /// Turns the loudspeaker on, or off back to where the call played before
  /// (the earpiece unless headphones were in) (AC-15).
  Future<void> toggleSpeaker() async {
    if (!state.hasAudio) return;
    if (state.onSpeaker) {
      final back = _routeBeforeSpeaker;
      _routeBeforeSpeaker = null;
      await selectAudioRoute(
        back == null || back == 'speaker' ? 'earpiece' : back,
      );
    } else {
      _routeBeforeSpeaker = state.audioRoute;
      await selectAudioRoute('speaker');
    }
  }

  Future<void> _applyMicrophone() async {
    await _media?.setMicrophoneEnabled(!(state.muted || state.held));
  }

  void _setHeld({bool? focus, bool? telecom}) {
    if (focus != null) _heldByFocus = focus;
    if (telecom != null) _heldByTelecom = telecom;
    if (!mounted || !state.hasAudio) return;
    final held = _heldByFocus || _heldByTelecom;
    if (held == state.held) return;
    state = state.copyWith(held: held);
    unawaited(_applyMicrophone());
    // The phone call may have moved the sound; put it back where it was.
    final route = state.audioRoute;
    if (!held && route != null) unawaited(_media?.selectRoute(route));
  }

  /// The phone changed networks: bring the socket back at once rather than
  /// waiting for it to notice (AC-17).
  void _onNetworkChange() {
    if (state.hasAudio) _reconnectSocket?.call();
  }

  /// Call the same person on the same ride again from an outcome screen.
  Future<void> callAgain() async {
    if (!state.canCallAgain) return;
    final rideId = state.rideId!;
    final callerId = state.calleeId;
    if (state.outcome == CallOutcome.missedHere && callerId != null) {
      // Call back is looking at their missed calls (AC-12).
      unawaited(_repository.markMissedSeen(rideId, callerId));
    }
    await startCall(
      rideId: rideId,
      calleeId: state.calleeId,
      peer: state.peer,
      phone: state.peerPhone,
    );
  }

  /// A call push that reached the open app (spec 0009, App push handling):
  /// ring for `incoming_call`, stop for `call_cancelled`. The socket event
  /// for the same call rings only once.
  void onPush(Map<String, dynamic> data) {
    final ring = IncomingRing.fromPush(data);
    if (ring != null) {
      _onRing(ring);
      return;
    }
    if (data['type'] == callCancelledPush) {
      final callId = data['callId']?.toString();
      if (callId == null) return;
      if (state.phase == CallPhase.incoming && state.callId == callId) {
        _ringGone();
      } else {
        unawaited(_stopRing(callId));
      }
    }
  }

  /// When the app starts: answer a call accepted from the ring while the app
  /// was closed, or end on the server a call the app was swiped away from
  /// (AC-5, AC-19).
  Future<void> recoverOnLaunch() async {
    final accepted = await _ringer.acceptedCallId();
    if (accepted != null) {
      await _resumeAccepted(accepted);
      return;
    }
    final stale = await _liveStore.read();
    if (stale != null && state.isIdle) await _endDropped(stale);
  }

  /// End on the server, as dropped, a call this phone is no longer in.
  Future<void> _endDropped(String callId) async {
    unawaited(_repository.end(callId, reason: 'dropped'));
    await _stopRing(callId);
    await _liveStore.save(null);
  }

  // ── The phone's ring ────────────────────────────────────────

  /// Show the call as ringing here and ring the phone once.
  void _onRing(IncomingRing ring) {
    final known = state.callId == ring.callId;
    if (!known) {
      if (state.phase != CallPhase.idle && state.phase != CallPhase.ended) {
        return; // Already on a call; the server keeps one live call per person.
      }
      _clear();
      state = CallState(
        phase: CallPhase.incoming,
        callId: ring.callId,
        rideId: ring.rideId,
        // Call again from this side calls the caller back (AC-9, AC-17).
        calleeId: ring.callerId.isEmpty ? null : ring.callerId,
        peer: ring.peer,
      );
    }
    if (state.phase == CallPhase.incoming && _rung.add(ring.callId)) {
      unawaited(_ringAndReport(ring));
    }
  }

  /// Ring the phone, then tell the caller it rings here (AC-6).
  Future<void> _ringAndReport(IncomingRing ring) async {
    await _ringer.ring(ring);
    await _repository.markReached(ring.callId);
  }

  /// Caller: the other phone shows the ring: "Ringing…" and the ringback.
  void _onReached() {
    if (state.isCaller &&
        state.phase == CallPhase.outgoing &&
        !state.ringConfirmed) {
      state = state.copyWith(ringConfirmed: true);
    }
  }

  /// Stop this call's ring or ongoing notification. The plugin reports a
  /// stop back (as declined or ended) only when something was showing, so
  /// only then is the echo expected and ignored.
  Future<void> _stopRing(String callId) async {
    _rung.remove(callId);
    _stoppedHere.add(callId); // before the echo can arrive
    final wasShowing = await _ringer.stop(callId);
    if (!wasShowing) _stoppedHere.remove(callId);
  }

  void _onRingEvent(RingEvent event) {
    if (!mounted) return;
    if (event.isGroup || (_isGroupCall?.call(event.callId) ?? false)) return;
    final callId = event.callId;
    final current = state.callId == callId;
    switch (event.action) {
      case RingAction.accept:
        _acceptedOnRing = callId;
        if (current && state.phase == CallPhase.incoming) {
          state = state.copyWith(answering: true);
        } else if (state.isIdle || state.phase == CallPhase.ended) {
          unawaited(_resumeAccepted(callId));
        }
      case RingAction.decline:
        if (current && state.phase == CallPhase.incoming) {
          decline();
        } else if (!_stoppedHere.remove(callId)) {
          // Declined on a ring this app wasn't following yet.
          unawaited(_repository.decline(callId));
        }
      case RingAction.timedOut:
        // The server marks it missed on its own clock (AC-8).
        if (current && state.phase == CallPhase.incoming) _ringGone();
      case RingAction.ended:
        // Our own stop coming back, or Hang up on the ongoing notification.
        if (_stoppedHere.remove(callId)) return;
        if (!current) return;
        switch (state.phase) {
          case CallPhase.outgoing:
          case CallPhase.connecting:
          case CallPhase.inCall:
          case CallPhase.reconnecting:
            unawaited(hangUp());
          case CallPhase.incoming:
            _ringGone();
          case CallPhase.idle:
          case CallPhase.ended:
            break;
        }
      case RingAction.callBack:
        // The plugin's missed call notice is off: drup-api sends its own,
        // whose Call back the app handles (spec 0009, AC-11).
        break;
      case RingAction.hold:
        if (current) _setHeld(telecom: true);
      case RingAction.unhold:
        if (current) _setHeld(telecom: false);
    }
  }

  /// Accepted on the ring while the app wasn't following the call: ask the
  /// server whether it still rings (AC-5).
  Future<void> _resumeAccepted(String callId) async {
    _acceptedOnRing = callId;
    final response = await _repository.get(callId);
    if (!mounted) return;
    final session = response.data;
    if (session == null) {
      await _stopRing(callId);
      return;
    }
    if (session.call.isActive) {
      // The plugin still lists a call this phone was in when the app was
      // swiped away: it is over here, so end it (AC-19).
      _acceptedOnRing = null;
      await _endDropped(callId);
      return;
    }
    if (session.call.isRinging) {
      _clear();
      _acceptedOnRing = callId;
      state = CallState(
        phase: CallPhase.incoming,
        callId: callId,
        rideId: session.call.rideId,
        calleeId: session.call.callerId.isEmpty ? null : session.call.callerId,
        peer: session.peer,
        answering: true,
      );
      return;
    }
    // The ring ran out (or the caller gave up) while they were deciding.
    await _stopRing(callId);
    state = CallState(
      phase: CallPhase.ended,
      callId: callId,
      rideId: session.call.rideId,
      calleeId: session.call.callerId,
      peer: session.peer,
      outcome: CallOutcome.missedHere,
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
      case SocketEvents.callRinging:
        _onReached();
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
          _ringGone();
        }
      case SocketEvents.callCancelled:
        if (state.phase == CallPhase.incoming) _ringGone();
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
    _onRing(
      IncomingRing.fromCall(
        info,
        CallPeer.fromJson(Map<String, dynamic>.from(peer)),
      ),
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
    await _stopRing(session.call.id);
    if (!mounted || state.phase != CallPhase.outgoing) return;
    state = state.copyWith(
      callId: session.call.id,
      peer: session.peer,
      isCaller: false,
      ringConfirmed: true,
      phase: CallPhase.connecting,
    );
    _replayHeld();
    if (state.phase != CallPhase.connecting) return;
    _goLive(session.call.id);
    unawaited(_ringer.showOngoing(session.call.id, session.peer));
    _startConnectTimer();
    if (!await _openMedia()) return;
    _signal('ready', const {});
  }

  /// Caller: the callee answered. Open the audio and wait for their `ready`.
  Future<void> _onAccepted() async {
    if (state.phase != CallPhase.outgoing) return;
    _poll?.cancel();
    state = state.copyWith(phase: CallPhase.connecting);
    final callId = state.callId;
    if (callId != null) {
      _goLive(callId);
      final peer = state.peer;
      if (peer != null) unawaited(_ringer.showOngoing(callId, peer));
    }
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
        case 'restart':
          // The callee asks; only the caller ever makes an offer (AC-17).
          if (state.isCaller) await _sendRestartOffer();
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
    _routeBeforeSpeaker = null;
    media.onLocalCandidate = (candidate) => _signal('candidate', candidate);
    media.onLinkState = _onLinkState;
    try {
      await media.open(_iceServers);
      _mediaReady = true;
      if (mounted) {
        state = state.copyWith(audioRoute: media.currentRoute);
        unawaited(refreshBluetoothAudio());
        // A phone call may already hold the audio.
        _setHeld();
      }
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
          _startStats();
        } else if (state.phase == CallPhase.reconnecting) {
          // Back: the timer carries on from the first connection.
          _reconnectTimer?.cancel();
          _quality.reset();
          state = state.copyWith(
            phase: CallPhase.inCall,
            weakConnection: false,
          );
          _startStats();
        }
      case CallLinkState.disconnected:
      case CallLinkState.failed:
        if (state.phase == CallPhase.inCall) _startReconnecting();
      case CallLinkState.connecting:
        break;
    }
  }

  /// The connection dropped mid call (AC-17): say so, bring the socket back,
  /// ask for (or make) a fresh path, and give up after 15 seconds. A socket
  /// drop on its own never ends a call; only this timer, a hang up or the
  /// server's sweep does.
  void _startReconnecting() {
    _statsTimer?.cancel();
    state = state.copyWith(
      phase: CallPhase.reconnecting,
      weakConnection: false,
    );
    _reconnectTimer?.cancel();
    _reconnectTimer = Timer(reconnectTimeout, () {
      if (state.phase == CallPhase.reconnecting) {
        unawaited(_endWith('dropped', CallOutcome.dropped));
      }
    });
    _reconnectSocket?.call();
    // Sent once this phone's socket is back (the signals wait for it).
    if (!state.isCaller) _signal('restart', const {});
  }

  /// The caller's fresh offer with an ICE restart, one at a time.
  Future<void> _sendRestartOffer() async {
    final media = _media;
    if (media == null || _restartInFlight || !state.hasAudio) return;
    _restartInFlight = true;
    try {
      _signal('offer', await media.createOffer(iceRestart: true));
    } catch (e) {
      debugPrint('CallNotifier: restart offer failed: $e');
    } finally {
      _restartInFlight = false;
    }
  }

  void _startStats() {
    _statsTimer?.cancel();
    _statsTimer = Timer.periodic(statsEvery, (_) => _readQuality());
  }

  Future<void> _readQuality() async {
    final media = _media;
    if (media == null || state.phase != CallPhase.inCall) return;
    final sample = await media.readStats();
    if (!mounted || state.phase != CallPhase.inCall) return;
    final weak = _quality.add(sample);
    if (weak != state.weakConnection) {
      state = state.copyWith(weakConnection: weak);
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
    if (call.reached) _onReached();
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

  /// The call is connecting or connected: remember it for the launch
  /// cleanup, and tell Android a call is live (AC-19).
  void _goLive(String callId) {
    unawaited(_liveStore.save(callId));
    _onLiveChanged?.call(true);
  }

  /// The call is over on this phone: stop its ring or ongoing notification.
  void _endHere() {
    final callId = state.callId;
    if (callId != null && state.phase != CallPhase.ended) {
      unawaited(_stopRing(callId));
    }
    unawaited(_liveStore.save(null));
    _onLiveChanged?.call(false);
    _acceptedOnRing = null;
  }

  void _finish(CallOutcome outcome, {int? durationSeconds, String? message}) {
    _endHere();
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

  /// The ring stopped before this phone answered: nobody picked up in time,
  /// or the caller gave up. Someone who already tapped Accept (and may still
  /// be deciding about the microphone) sees "You missed this call." with
  /// Call back, never an empty screen (AC-5). A ring nobody touched just
  /// goes away.
  void _ringGone() {
    if (!state.answering) {
      _toIdle();
      return;
    }
    _endHere();
    _stopTimers();
    state = CallState(
      phase: CallPhase.ended,
      callId: state.callId,
      rideId: state.rideId,
      calleeId: state.calleeId,
      peer: state.peer,
      outcome: CallOutcome.missedHere,
    );
  }

  void _toIdle({bool keepCancelPending = false}) {
    final cancelPending = keepCancelPending && _cancelPending;
    _endHere();
    _clear();
    _cancelPending = cancelPending;
    state = const CallState();
  }

  void _stopTimers() {
    _poll?.cancel();
    _connectTimer?.cancel();
    _endedTimer?.cancel();
    _statsTimer?.cancel();
    _reconnectTimer?.cancel();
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
    _restartInFlight = false;
    _quality.reset();
  }

  Future<void> _closeMedia() async {
    final media = _media;
    _media = null;
    await media?.close();
  }

  @override
  void dispose() {
    _events.cancel();
    _ringEvents.cancel();
    _holdChanges.cancel();
    _networkChanges.cancel();
    _stopTimers();
    unawaited(_closeMedia());
    if (_atEar) _screenOffNearEar?.call(false);
    if (_ringbackOn) _ringback?.call(false);
    super.dispose();
  }
}
