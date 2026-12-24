import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:permission_handler/permission_handler.dart';

/// How the audio connection between the two phones is doing.
enum CallLinkState { connecting, connected, disconnected, failed }

/// One place the call can play: `earpiece` (the phone at your ear),
/// `speaker`, `wired-headset` or `bluetooth` (AC-15).
class AudioRoute {
  const AudioRoute(this.id, this.label);

  final String id;

  /// A Bluetooth device's own name (such as the car), or the type's.
  final String label;

  bool get isBluetooth => id == 'bluetooth';

  @override
  bool operator ==(Object other) =>
      other is AudioRoute && other.id == id && other.label == label;

  @override
  int get hashCode => Object.hash(id, label);
}

/// One reading of the connection's running totals (AC-16).
class CallStatsSample {
  const CallStatsSample({
    required this.packetsLost,
    required this.packetsReceived,
    this.roundTripSeconds,
  });

  /// Running totals for the incoming audio since the call started.
  final int packetsLost;
  final int packetsReceived;

  /// `currentRoundTripTime` on the selected candidate pair; empty when the
  /// reading has none.
  final double? roundTripSeconds;
}

/// The audio side of one call: the microphone, the WebRTC peer connection and
/// the handshake messages (spec 0009). Hidden behind this interface so the
/// call state machine can be tested without a real phone.
abstract class CallMedia {
  /// Open the microphone and the peer connection, relay only (AC-9).
  Future<void> open(List<Map<String, dynamic>> iceServers);

  /// Caller: the offer to send to the other phone.
  Future<Map<String, dynamic>> createOffer({bool iceRestart = false});

  /// Callee: take the caller's offer and return the answer to send back.
  Future<Map<String, dynamic>> answerOffer(Map<String, dynamic> offer);

  /// Caller: take the callee's answer.
  Future<void> acceptAnswer(Map<String, dynamic> answer);

  /// A network candidate from the other phone. Held until the other side's
  /// offer or answer is set.
  Future<void> addRemoteCandidate(Map<String, dynamic> candidate);

  /// Called with each local network candidate, to send to the other phone.
  void Function(Map<String, dynamic> candidate)? onLocalCandidate;

  /// Called whenever the connection state changes.
  void Function(CallLinkState state)? onLinkState;

  /// Turn the microphone off (Mute, or On hold) or back on (AC-15, AC-19).
  Future<void> setMicrophoneEnabled(bool enabled);

  /// Where the call can play right now.
  Future<List<AudioRoute>> audioRoutes();

  /// Play the call on [routeId] (an [AudioRoute.id]).
  Future<void> selectRoute(String routeId);

  /// Where the call plays now, once open.
  String? get currentRoute;

  /// The connection's running totals, or null before audio flows.
  Future<CallStatsSample?> readStats();

  /// Stop the microphone and close the connection.
  Future<void> close();
}

/// [CallMedia] backed by flutter_webrtc: one [LocalAudio] (the microphone and
/// where the call plays) feeding one [WebRtcPeerLink] (the connection).
class WebRtcCallMedia implements CallMedia {
  final _audio = LocalAudio();
  final _link = WebRtcPeerLink();

  @override
  String? get currentRoute => _audio.currentRoute;

  @override
  void Function(Map<String, dynamic> candidate)? onLocalCandidate;

  @override
  void Function(CallLinkState state)? onLinkState;

  @override
  Future<void> open(List<Map<String, dynamic>> iceServers) async {
    _link
      ..onLocalCandidate = (candidate) {
        onLocalCandidate?.call(candidate);
      }
      ..onLinkState = (state) {
        onLinkState?.call(state);
      };
    await _link.open(iceServers);
    await _link.addStream(await _audio.open());
    await _audio.startRoute();
  }

  @override
  Future<void> setMicrophoneEnabled(bool enabled) => _audio.setEnabled(enabled);

  @override
  Future<List<AudioRoute>> audioRoutes() => _audio.audioRoutes();

  @override
  Future<void> selectRoute(String routeId) => _audio.selectRoute(routeId);

  @override
  Future<CallStatsSample?> readStats() => _link.readStats();

  @override
  Future<Map<String, dynamic>> createOffer({bool iceRestart = false}) =>
      _link.createOffer(iceRestart: iceRestart);

  @override
  Future<Map<String, dynamic>> answerOffer(Map<String, dynamic> offer) =>
      _link.answerOffer(offer);

  @override
  Future<void> acceptAnswer(Map<String, dynamic> answer) =>
      _link.acceptAnswer(answer);

  @override
  Future<void> addRemoteCandidate(Map<String, dynamic> candidate) =>
      _link.addRemoteCandidate(candidate);

  @override
  Future<void> close() async {
    onLocalCandidate = null;
    onLinkState = null;
    await _audio.close();
    await _link.close();
  }
}

/// The phone's microphone and where calls play, owned once per call so a
/// group call with several connections never captures it twice (drupapp
/// spec 0010). Audio routing is phone wide, so it lives here too.
class LocalAudio {
  MediaStream? _local;
  String? _route;

  String? get currentRoute => _route;

  /// Capture the microphone with echo, noise and level processing (AC-15).
  Future<MediaStream> open() async {
    final local = await navigator.mediaDevices.getUserMedia({
      'audio': {
        'echoCancellation': true,
        'noiseSuppression': true,
        'autoGainControl': true,
      },
      'video': false,
    });
    _local = local;
    return local;
  }

  /// Start on a connected Bluetooth device (such as the car) when the
  /// permission allows, otherwise on the earpiece like a phone call (AC-15).
  Future<void> startRoute() async {
    final routes = await audioRoutes();
    final bluetooth = routes.where((route) => route.isBluetooth);
    if (bluetooth.isNotEmpty && await _bluetoothAllowed()) {
      await selectRoute('bluetooth');
    } else {
      await selectRoute('earpiece');
    }
  }

  static Future<bool> _bluetoothAllowed() async {
    try {
      return (await Permission.bluetoothConnect.status).isGranted;
    } catch (_) {
      return false;
    }
  }

  Future<void> setEnabled(bool enabled) async {
    for (final track
        in _local?.getAudioTracks() ?? const <MediaStreamTrack>[]) {
      track.enabled = enabled;
    }
  }

  Future<List<AudioRoute>> audioRoutes() async {
    try {
      final outputs = await Helper.audiooutputs;
      final routes = <AudioRoute>[];
      for (final output in outputs) {
        final id = output.deviceId;
        if (routes.any((route) => route.id == id)) continue;
        routes.add(AudioRoute(id, output.label));
      }
      return routes;
    } catch (e) {
      debugPrint('LocalAudio.audioRoutes: $e');
      return const [
        AudioRoute('earpiece', 'Phone'),
        AudioRoute('speaker', 'Speaker'),
      ];
    }
  }

  Future<void> selectRoute(String routeId) async {
    try {
      if (routeId == 'earpiece') {
        await Helper.setSpeakerphoneOn(false);
      }
      await Helper.selectAudioOutput(routeId);
      _route = routeId;
    } catch (e) {
      debugPrint('LocalAudio.selectRoute $routeId: $e');
    }
  }

  /// Stop the microphone.
  Future<void> close() async {
    try {
      for (final track in _local?.getTracks() ?? const <MediaStreamTrack>[]) {
        await track.stop();
      }
      await _local?.dispose();
    } catch (e) {
      debugPrint('LocalAudio.close: $e');
    }
    _local = null;
    _route = null;
  }
}

/// One WebRTC connection to one other phone, relay only, with its own queue
/// of early network candidates (spec 0009, AC-9). It never owns the
/// microphone: closing it leaves the shared [LocalAudio] alone (drupapp spec
/// 0010).
class WebRtcPeerLink {
  RTCPeerConnection? _pc;
  bool _remoteSet = false;
  final _pendingCandidates = <RTCIceCandidate>[];

  void Function(Map<String, dynamic> candidate)? onLocalCandidate;
  void Function(CallLinkState state)? onLinkState;

  Future<void> open(List<Map<String, dynamic>> iceServers) async {
    final pc = await createPeerConnection({
      'iceServers': iceServers,
      // Every call goes through the relay, so neither phone sees the other's IP.
      'iceTransportPolicy': 'relay',
      'sdpSemantics': 'unified-plan',
    });
    _pc = pc;

    pc.onIceCandidate = (candidate) {
      if (candidate.candidate == null) return;
      onLocalCandidate?.call({
        'candidate': candidate.candidate,
        'sdpMid': candidate.sdpMid,
        'sdpMLineIndex': candidate.sdpMLineIndex,
      });
    };
    pc.onIceConnectionState = (state) {
      final link = switch (state) {
        RTCIceConnectionState.RTCIceConnectionStateConnected ||
        RTCIceConnectionState.RTCIceConnectionStateCompleted =>
          CallLinkState.connected,
        RTCIceConnectionState.RTCIceConnectionStateDisconnected =>
          CallLinkState.disconnected,
        RTCIceConnectionState.RTCIceConnectionStateFailed =>
          CallLinkState.failed,
        _ => CallLinkState.connecting,
      };
      onLinkState?.call(link);
    };
  }

  /// Send the microphone on this connection.
  Future<void> addStream(MediaStream local) async {
    for (final track in local.getAudioTracks()) {
      await _connection.addTrack(track, local);
    }
  }

  Future<CallStatsSample?> readStats() async {
    final pc = _pc;
    if (pc == null) return null;
    try {
      final reports = await pc.getStats();
      String? selectedPair;
      for (final report in reports) {
        if (report.type == 'transport') {
          selectedPair = report.values['selectedCandidatePairId']?.toString();
        }
      }
      var lost = 0;
      var received = 0;
      var sawAudio = false;
      double? roundTrip;
      for (final report in reports) {
        final values = report.values;
        if (report.type == 'inbound-rtp' &&
            (values['kind'] ?? values['mediaType']) == 'audio') {
          sawAudio = true;
          lost += (values['packetsLost'] as num?)?.toInt() ?? 0;
          received += (values['packetsReceived'] as num?)?.toInt() ?? 0;
        } else if (report.type == 'candidate-pair') {
          final selected = selectedPair != null
              ? report.id == selectedPair
              : values['nominated'] == true && values['state'] == 'succeeded';
          if (selected) {
            roundTrip = (values['currentRoundTripTime'] as num?)?.toDouble();
          }
        }
      }
      if (!sawAudio) return null;
      return CallStatsSample(
        packetsLost: lost,
        packetsReceived: received,
        roundTripSeconds: roundTrip,
      );
    } catch (e) {
      debugPrint('WebRtcPeerLink.readStats: $e');
      return null;
    }
  }

  RTCPeerConnection get _connection {
    final pc = _pc;
    if (pc == null) throw StateError('Peer link used before open()');
    return pc;
  }

  Future<Map<String, dynamic>> createOffer({bool iceRestart = false}) async {
    final offer = await _connection.createOffer({
      'offerToReceiveAudio': true,
      'offerToReceiveVideo': false,
      if (iceRestart) 'iceRestart': true,
    });
    await _connection.setLocalDescription(offer);
    return {'sdp': offer.sdp, 'type': offer.type};
  }

  Future<Map<String, dynamic>> answerOffer(Map<String, dynamic> offer) async {
    await _setRemote(offer);
    final answer = await _connection.createAnswer({
      'offerToReceiveAudio': true,
      'offerToReceiveVideo': false,
    });
    await _connection.setLocalDescription(answer);
    return {'sdp': answer.sdp, 'type': answer.type};
  }

  Future<void> acceptAnswer(Map<String, dynamic> answer) => _setRemote(answer);

  Future<void> _setRemote(Map<String, dynamic> description) async {
    await _connection.setRemoteDescription(
      RTCSessionDescription(
        description['sdp'] as String?,
        description['type'] as String?,
      ),
    );
    _remoteSet = true;
    final pending = List.of(_pendingCandidates);
    _pendingCandidates.clear();
    for (final candidate in pending) {
      await _connection.addCandidate(candidate);
    }
  }

  Future<void> addRemoteCandidate(Map<String, dynamic> candidate) async {
    final ice = RTCIceCandidate(
      candidate['candidate'] as String?,
      candidate['sdpMid'] as String?,
      (candidate['sdpMLineIndex'] as num?)?.toInt(),
    );
    if (!_remoteSet || _pc == null) {
      _pendingCandidates.add(ice);
      return;
    }
    await _connection.addCandidate(ice);
  }

  /// Close this connection only.
  Future<void> close() async {
    onLocalCandidate = null;
    onLinkState = null;
    try {
      await _pc?.close();
      await _pc?.dispose();
    } catch (e) {
      debugPrint('WebRtcPeerLink.close: $e');
    }
    _pc = null;
    _remoteSet = false;
    _pendingCandidates.clear();
  }
}
