import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:smart_auth/smart_auth.dart';

/// Reads the sign in code from the text message on Android (spec 0008).
///
/// Zero tap first: the SMS Retriever hands over a text that ends with this
/// app's hash, with no prompt. When the API didn't add the hash (or the
/// retriever can't start), Android's one tap consent prompt is used instead.
/// Only one listener runs at a time, so the person never sees a prompt after
/// the code has already filled itself in. On iOS this does nothing: iOS
/// offers the code above the keyboard itself.
class SmsCodeReader {
  SmsCodeReader({SmartAuth? smartAuth, bool? isAndroid})
    : _smartAuth = smartAuth ?? SmartAuth.instance,
      _isAndroid = isAndroid ?? (!kIsWeb && Platform.isAndroid);

  static final SmsCodeReader instance = SmsCodeReader();

  /// Six digits, the length of a sign in code. The first match is the code,
  /// since the hash (if any) comes on the last line.
  static const codeMatcher = r'\d{6}';

  final SmartAuth _smartAuth;
  final bool _isAndroid;
  final _codes = StreamController<String>.broadcast();

  Future<String?>? _hash;

  /// Bumped by every start and stop, so a result from an old listener (a
  /// canceled one, or one from before Resend) is ignored.
  int _session = 0;
  String? _pendingCode;

  /// Codes read from the SMS, as they arrive.
  Stream<String> get codes => _codes.stream;

  /// A code that arrived before anyone was listening (say, while the code
  /// screen was still opening). Returns it once, then forgets it.
  String? takePendingCode() {
    final code = _pendingCode;
    _pendingCode = null;
    return code;
  }

  /// This build's SMS Retriever hash, worked out once. Null on iOS or when
  /// the device can't give one (no Google Play services, for example).
  Future<String?> appHash() {
    if (!_isAndroid) return Future.value(null);
    return _hash ??= _smartAuth.getAppSignature().then((result) {
      final hash = result.data;
      return result.hasData && hash != null && hash.length == 11 ? hash : null;
    });
  }

  /// Start the zero tap listener. Call it before the code is requested, so
  /// it's already listening when the text lands.
  void startZeroTap() {
    if (!_isAndroid) return;
    final session = _begin();
    unawaited(
      _smartAuth.getSmsWithRetrieverApi(matcher: codeMatcher).then((result) {
        if (session != _session || result.isCanceled) return;
        if (result.hasData) {
          _deliver(session, result.data?.code);
        } else {
          // The retriever couldn't start or failed: one tap still works.
          useOneTap();
        }
      }),
    );
  }

  /// Switch to Android's one tap consent prompt (the API didn't add the
  /// hash, so the zero tap listener would never fire).
  void useOneTap() {
    if (!_isAndroid) return;
    unawaited(_oneTap(_begin()));
  }

  Future<void> _oneTap(int session) async {
    await _smartAuth.removeSmsRetrieverApiListener();
    if (session != _session) return;
    final result = await _smartAuth.getSmsWithUserConsentApi(
      matcher: codeMatcher,
    );
    if (session != _session || !result.hasData) return;
    _deliver(session, result.data?.code);
  }

  /// Stop listening (the code screen closed, or the request failed). No
  /// prompt shows after this.
  Future<void> stop() async {
    if (!_isAndroid) return;
    _begin();
    await _smartAuth.removeSmsRetrieverApiListener();
    await _smartAuth.removeUserConsentApiListener();
  }

  int _begin() {
    _pendingCode = null;
    return ++_session;
  }

  void _deliver(int session, String? code) {
    // A text with no six digit code in it (null) is ignored: typing still works.
    if (code == null || session != _session) return;
    _session++; // one code per request
    if (_codes.hasListener) {
      _codes.add(code);
    } else {
      _pendingCode = code;
    }
  }
}
