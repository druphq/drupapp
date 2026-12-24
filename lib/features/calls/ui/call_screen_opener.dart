import 'package:drup/features/calls/provider/call_notifier.dart';
import 'package:drup/router/app_routes.dart';
import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

/// The call needs its screen: it was answered, its audio is up, or it was
/// missed while being answered (AC-5, AC-9). An outgoing call opens the
/// screen itself from the Call button, so it is not counted here.
bool callScreenWanted(CallState state) =>
    state.answering ||
    state.hasAudio ||
    (state.phase == CallPhase.ended && state.outcome == CallOutcome.missedHere);

/// Keeps the call screen on top while a call needs it (spec 0009, AC-7).
///
/// Answering from a closed app starts the app on the splash screen, which
/// then moves on with `go()`; that replaces every screen, the call screen
/// included, and left the call running with nothing on screen. So this
/// opens the call screen when the call needs it, and again whenever a
/// navigation took it away. It waits while [waitOn] (the splash) shows,
/// since that screen is about to be replaced anyway.
class CallScreenOpener {
  CallScreenOpener(
    this.router,
    this.readState, {
    this.waitOn = const {AppRoutes.splashRoute},
  }) {
    router.routerDelegate.addListener(check);
  }

  final GoRouter router;
  final CallState Function() readState;
  final Set<String> waitOn;
  bool _pending = false;

  RouteMatchList get _config => router.routerDelegate.currentConfiguration;

  /// The base location; a pushed screen does not change it.
  String get _path => _config.uri.path;

  /// The call screen is in the stack, pushed or not.
  bool get _callShowing => _config.matches.any(
    (match) =>
        (match is ImperativeRouteMatch
            ? match.matches.uri.path
            : match.matchedLocation) ==
        AppRoutes.callRoute,
  );

  /// The ended call whose screen was already shown: leaving it with Back
  /// must not bring it back.
  String? _seenEnded;

  bool get _needed {
    final state = readState();
    if (!callScreenWanted(state) || _callShowing || waitOn.contains(_path)) {
      return false;
    }
    return !(state.phase == CallPhase.ended &&
        _seenEnded != null &&
        state.callId == _seenEnded);
  }

  /// Call when the call state changes; navigation changes call it too.
  void check() {
    final state = readState();
    if (state.phase == CallPhase.ended && _callShowing) {
      _seenEnded = state.callId;
    }
    if (_pending || !_needed) return;
    _pending = true;
    // Never navigate in the middle of a build or another navigation.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _pending = false;
      if (_needed) router.push(AppRoutes.callRoute);
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void dispose() => router.routerDelegate.removeListener(check);
}
