import 'dart:async';
import 'dart:io';

import 'package:drup/features/calls/provider/call_notifier.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Keeps the id of the call this phone is in, so the next launch can end a
/// call the app was swiped away from (spec 0009, AC-19).
class PrefsLiveCallStore implements LiveCallStore {
  /// [key] keeps a group call's id apart from a one to one call's (drupapp
  /// spec 0010).
  PrefsLiveCallStore({String key = 'live_call_id'}) : _key = key;

  final String _key;

  @override
  Future<String?> read() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getString(_key);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> save(String? callId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (callId == null) {
        await prefs.remove(_key);
      } else {
        await prefs.setString(_key, callId);
      }
    } catch (_) {}
  }
}

const _callTask = MethodChannel('drup/call_task');

final _holdController = StreamController<bool>.broadcast();
var _holdListening = false;

/// True when a normal phone call (or another call app) takes the audio from
/// a live Drup call, false when it gives it back (spec 0009, AC-19). Read
/// from Android's audio focus in MainActivity; empty elsewhere.
Stream<bool> androidHoldChanges() {
  if (!Platform.isAndroid) return const Stream.empty();
  if (!_holdListening) {
    _holdListening = true;
    _callTask.setMethodCallHandler((call) async {
      if (call.method == 'holdChanged' && call.arguments is bool) {
        _holdController.add(call.arguments as bool);
      }
    });
  }
  return _holdController.stream;
}

/// Tells MainActivity a call is live, so swiping the app away also stops the
/// ongoing call service (Android only).
void setCallLiveOnAndroid(bool live) {
  if (!Platform.isAndroid) return;
  _callTask.invokeMethod<void>('setLive', live).catchError((Object e) {
    debugPrint('Call task channel: $e');
  });
}

/// True when a Bluetooth car kit, headset or speaker is connected, so the
/// Audio button opens the list instead of switching the speaker (AC-15).
/// Read from Android's audio system, which needs no Bluetooth permission.
Future<bool> bluetoothAudioOnAndroid() async {
  if (!Platform.isAndroid) return false;
  try {
    return await _callTask.invokeMethod<bool>('hasBluetoothAudio') ?? false;
  } catch (e) {
    debugPrint('Call task channel: $e');
    return false;
  }
}

/// Moves a call's sound to [routeId] (earpiece, speaker, bluetooth or
/// wired-headset) through Android's call system, which owns the route of a
/// call it hosts and ignores the app's own speaker switch (AC-15).
Future<void> setCallRouteOnAndroid(String callId, String routeId) async {
  if (!Platform.isAndroid) return;
  try {
    await _callTask.invokeMethod<bool>('setCallRoute', {
      'callId': callId,
      'route': routeId,
    });
  } catch (e) {
    debugPrint('Call task channel: $e');
  }
}

/// Turns the screen off while the phone is at the ear during a call, like a
/// phone call, so a cheek can't press anything (AC-15). Android only.
void setScreenOffNearEarOnAndroid(bool on) {
  if (!Platform.isAndroid) return;
  _callTask.invokeMethod<void>('setScreenOffNearEar', on).catchError((
    Object e,
  ) {
    debugPrint('Call task channel: $e');
  });
}

/// Plays the ringback ("ring ring … ring ring") the caller hears while the
/// other phone rings, or stops it (AC-6). Android only.
void setRingbackOnAndroid(bool on) {
  if (!Platform.isAndroid) return;
  _callTask.invokeMethod<void>('setRingback', on).catchError((Object e) {
    debugPrint('Call task channel: $e');
  });
}
