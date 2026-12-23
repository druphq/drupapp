import 'dart:io';

import 'package:drup/features/calls/provider/call_notifier.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Keeps the id of the call this phone is in, so the next launch can end a
/// call the app was swiped away from (spec 0009, AC-19).
class PrefsLiveCallStore implements LiveCallStore {
  static const _key = 'live_call_id';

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

/// Tells MainActivity a call is live, so swiping the app away also stops the
/// ongoing call service (Android only).
void setCallLiveOnAndroid(bool live) {
  if (!Platform.isAndroid) return;
  _callTask.invokeMethod<void>('setLive', live).catchError((Object e) {
    debugPrint('Call task channel: $e');
  });
}
