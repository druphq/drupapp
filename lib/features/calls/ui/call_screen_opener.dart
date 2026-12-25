import 'package:drup/features/calls/provider/call_notifier.dart';
import 'package:drup/features/calls/provider/group_call_notifier.dart';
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
  /// The one to one call screen (spec 0009).
  CallScreenOpener(
    GoRouter router,
    CallState Function() readState, {
    Set<String> waitOn = const {AppRoutes.splashRoute},
  }) : this._(
         router,
         route: AppRoutes.callRoute,
         wanted: () => callScreenWanted(readState()),
         ended: () => readState().phase == CallPhase.ended,
         callId: () => readState().callId,
         waitOn: waitOn,
       );

  /// The group call screen (drupapp spec 0010): answering, in the call, or
  /// its ended line.
  CallScreenOpener.group(
    GoRouter router,
    GroupCallState Function() readState, {
    Set<String> waitOn = const {AppRoutes.splashRoute},
  }) : this._(
         router,
         route: AppRoutes.groupCallRoute,
         wanted: () => readState().wantsScreen,
         ended: () => readState().phase == GroupCallPhase.ended,
         callId: () => readState().callId,
         waitOn: waitOn,
       );

  CallScreenOpener._(
    this.router, {
    required this.route,
    required bool Function() wanted,
    required bool Function() ended,
    required String? Function() callId,
    required this.waitOn,
  }) : _wanted = wanted,
       _ended = ended,
       _callId = callId {
    router.routerDelegate.addListener(check);
  }

  final GoRouter router;

  /// The screen this opener keeps on top.
  final String route;
  final Set<String> waitOn;
  final bool Function() _wanted;
  final bool Function() _ended;
  final String? Function() _callId;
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
        route,
  );

  /// The ended call whose screen was already shown: leaving it with Back
  /// must not bring it back.
  String? _seenEnded;

  bool get _needed {
    if (!_wanted() || _callShowing || waitOn.contains(_path)) {
      return false;
    }
    return !(_ended() && _seenEnded != null && _callId() == _seenEnded);
  }

  /// Call when the call state changes; navigation changes call it too.
  void check() {
    if (_ended() && _callShowing) {
      _seenEnded = _callId();
    }
    if (_pending || !_needed) return;
    _pending = true;
    // Never navigate in the middle of a build or another navigation.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _pending = false;
      if (_needed) router.push(route);
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void dispose() => router.routerDelegate.removeListener(check);
}
