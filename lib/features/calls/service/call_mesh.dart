import 'dart:async';

import 'package:drup/features/calls/service/call_media.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

/// The audio side of a group call (drupapp spec 0010): one microphone, the
/// phone wide audio routing and mute, and one relay only connection per
/// other rider in the call. Hidden behind this interface so the group call
/// state machine can be tested without a real phone.
abstract class CallMesh {
  /// Capture the microphone once and pick where the call plays.
  Future<void> openMicrophone(List<Map<String, dynamic>> iceServers);

  /// Whether there is a connection to [peerId].
  bool hasPeer(String peerId);

  /// Open a fresh connection to [peerId], closing any old one (a rejoin starts
  /// clean, AC-8).
  Future<void> connect(String peerId);

  /// Close the connection to [peerId] (they left).
  Future<void> disconnect(String peerId);

  Future<Map<String, dynamic>> createOffer(
    String peerId, {
    bool iceRestart = false,
  });
  Future<Map<String, dynamic>> answerOffer(
    String peerId,
    Map<String, dynamic> offer,
  );
  Future<void> acceptAnswer(String peerId, Map<String, dynamic> answer);

  /// A network candidate from [peerId], held until that connection's offer or
  /// answer is set.
  Future<void> addRemoteCandidate(
    String peerId,
    Map<String, dynamic> candidate,
  );

  /// Each local network candidate, to send to that person.
  void Function(String peerId, Map<String, dynamic> candidate)?
  onLocalCandidate;

  /// Whenever one connection's state changes.
  void Function(String peerId, CallLinkState state)? onLinkState;

  /// One connection's running totals, for "Weak connection" (AC-15).
  Future<CallStatsSample?> readStats(String peerId);

  Future<void> setMicrophoneEnabled(bool enabled);
  Future<List<AudioRoute>> audioRoutes();
  Future<void> selectRoute(String routeId);
  String? get currentRoute;

  /// Close every connection and stop the microphone.
  Future<void> close();
}

/// [CallMesh] backed by flutter_webrtc: one [LocalAudio] shared by every
/// [WebRtcPeerLink], so the microphone is never captured twice.
class WebRtcCallMesh implements CallMesh {
  final _audio = LocalAudio();
  final _links = <String, WebRtcPeerLink>{};
  MediaStream? _local;
  List<Map<String, dynamic>> _iceServers = const [];

  @override
  void Function(String peerId, Map<String, dynamic> candidate)?
  onLocalCandidate;

  @override
  void Function(String peerId, CallLinkState state)? onLinkState;

  @override
  String? get currentRoute => _audio.currentRoute;

  @override
  Future<void> openMicrophone(List<Map<String, dynamic>> iceServers) async {
    _iceServers = iceServers;
    _local ??= await _audio.open();
    await _audio.startRoute();
  }

  @override
  bool hasPeer(String peerId) => _links.containsKey(peerId);

  @override
  Future<void> connect(String peerId) async {
    await disconnect(peerId);
    final link = WebRtcPeerLink()
      ..onLocalCandidate = (candidate) {
        onLocalCandidate?.call(peerId, candidate);
      }
      ..onLinkState = (state) {
        onLinkState?.call(peerId, state);
      };
    _links[peerId] = link;
    await link.open(_iceServers);
    final local = _local;
    if (local != null) await link.addStream(local);
  }

  @override
  Future<void> disconnect(String peerId) async {
    final link = _links.remove(peerId);
    await link?.close();
  }

  WebRtcPeerLink _link(String peerId) {
    final link = _links[peerId];
    if (link == null) throw StateError('No connection to $peerId');
    return link;
  }

  @override
  Future<Map<String, dynamic>> createOffer(
    String peerId, {
    bool iceRestart = false,
  }) => _link(peerId).createOffer(iceRestart: iceRestart);

  @override
  Future<Map<String, dynamic>> answerOffer(
    String peerId,
    Map<String, dynamic> offer,
  ) => _link(peerId).answerOffer(offer);

  @override
  Future<void> acceptAnswer(String peerId, Map<String, dynamic> answer) =>
      _link(peerId).acceptAnswer(answer);

  @override
  Future<void> addRemoteCandidate(
    String peerId,
    Map<String, dynamic> candidate,
  ) => _link(peerId).addRemoteCandidate(candidate);

  @override
  Future<CallStatsSample?> readStats(String peerId) async =>
      _links[peerId]?.readStats();

  @override
  Future<void> setMicrophoneEnabled(bool enabled) => _audio.setEnabled(enabled);

  @override
  Future<List<AudioRoute>> audioRoutes() => _audio.audioRoutes();

  @override
  Future<void> selectRoute(String routeId) => _audio.selectRoute(routeId);

  @override
  Future<void> close() async {
    onLocalCandidate = null;
    onLinkState = null;
    for (final link in _links.values.toList()) {
      await link.close();
    }
    _links.clear();
    try {
      await _audio.close();
    } catch (e) {
      debugPrint('WebRtcCallMesh.close: $e');
    }
    _local = null;
  }
}
