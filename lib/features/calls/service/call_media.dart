import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

/// How the audio connection between the two phones is doing.
enum CallLinkState { connecting, connected, disconnected, failed }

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

  /// Stop the microphone and close the connection.
  Future<void> close();
}

/// [CallMedia] backed by flutter_webrtc.
class WebRtcCallMedia implements CallMedia {
  RTCPeerConnection? _pc;
  MediaStream? _local;
  bool _remoteSet = false;
  final _pendingCandidates = <RTCIceCandidate>[];

  @override
  void Function(Map<String, dynamic> candidate)? onLocalCandidate;

  @override
  void Function(CallLinkState state)? onLinkState;

  @override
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

    final local = await navigator.mediaDevices.getUserMedia({
      'audio': {
        'echoCancellation': true,
        'noiseSuppression': true,
        'autoGainControl': true,
      },
      'video': false,
    });
    _local = local;
    for (final track in local.getAudioTracks()) {
      await pc.addTrack(track, local);
    }
    // Start on the earpiece, like a phone call (AC-15).
    await Helper.setSpeakerphoneOn(false);
  }

  RTCPeerConnection get _connection {
    final pc = _pc;
    if (pc == null) throw StateError('CallMedia used before open()');
    return pc;
  }

  @override
  Future<Map<String, dynamic>> createOffer({bool iceRestart = false}) async {
    final offer = await _connection.createOffer({
      'offerToReceiveAudio': true,
      'offerToReceiveVideo': false,
      if (iceRestart) 'iceRestart': true,
    });
    await _connection.setLocalDescription(offer);
    return {'sdp': offer.sdp, 'type': offer.type};
  }

  @override
  Future<Map<String, dynamic>> answerOffer(Map<String, dynamic> offer) async {
    await _setRemote(offer);
    final answer = await _connection.createAnswer({
      'offerToReceiveAudio': true,
      'offerToReceiveVideo': false,
    });
    await _connection.setLocalDescription(answer);
    return {'sdp': answer.sdp, 'type': answer.type};
  }

  @override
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

  @override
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

  @override
  Future<void> close() async {
    onLocalCandidate = null;
    onLinkState = null;
    try {
      for (final track in _local?.getTracks() ?? const <MediaStreamTrack>[]) {
        await track.stop();
      }
      await _local?.dispose();
      await _pc?.close();
      await _pc?.dispose();
    } catch (e) {
      debugPrint('WebRtcCallMedia.close: $e');
    }
    _local = null;
    _pc = null;
    _remoteSet = false;
    _pendingCandidates.clear();
  }
}
