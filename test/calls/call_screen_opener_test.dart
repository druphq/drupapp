import 'package:drup/features/calls/provider/call_notifier.dart';
import 'package:drup/features/calls/provider/group_call_notifier.dart';
import 'package:drup/features/calls/ui/call_screen_opener.dart';
import 'package:drup/router/app_routes.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

// Answering from a closed app (spec 0009, AC-7, found on a phone): the app
// starts on the splash, which moves on with go() and used to wipe the call
// screen, leaving the call running with nothing on screen.
void main() {
  const home = '/driver-home';
  late GoRouter router;
  late CallState call;
  late CallScreenOpener opener;

  Future<void> start(WidgetTester tester, String at) async {
    call = const CallState();
    router = GoRouter(
      initialLocation: at,
      routes: [
        GoRoute(
          path: AppRoutes.splashRoute,
          builder: (_, _) => const Text('Splash'),
        ),
        GoRoute(path: home, builder: (_, _) => const Text('Driver home')),
        GoRoute(
          path: AppRoutes.callRoute,
          builder: (_, _) => const Text('Call screen'),
        ),
      ],
    );
    opener = CallScreenOpener(router, () => call);
    addTearDown(opener.dispose);
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
  }

  String path() => router.routerDelegate.currentConfiguration.uri.path;

  testWidgets('answered on the splash: the call screen opens once the splash '
      'moves on, over the home screen', (tester) async {
    await start(tester, AppRoutes.splashRoute);
    call = const CallState(phase: CallPhase.incoming, answering: true);
    opener.check();
    await tester.pumpAndSettle();
    expect(path(), AppRoutes.splashRoute, reason: 'waits for the splash');

    router.go(home);
    await tester.pumpAndSettle();
    expect(find.text('Call screen'), findsOneWidget);

    // The call screen closes once the call is over: home is underneath.
    call = const CallState();
    router.pop();
    await tester.pumpAndSettle();
    expect(find.text('Driver home'), findsOneWidget);
  });

  testWidgets('a navigation that replaces the call screen mid call opens it '
      'again', (tester) async {
    await start(tester, home);
    call = const CallState(phase: CallPhase.inCall, callId: 'c1');
    opener.check();
    await tester.pumpAndSettle();
    expect(find.text('Call screen'), findsOneWidget);

    router.go(home);
    await tester.pumpAndSettle();
    expect(find.text('Call screen'), findsOneWidget);
  });

  testWidgets('a ring that ran out while answering still opens it, to say the '
      'call was missed', (tester) async {
    await start(tester, home);
    call = const CallState(
      phase: CallPhase.ended,
      outcome: CallOutcome.missedHere,
    );
    opener.check();
    await tester.pumpAndSettle();
    expect(find.text('Call screen'), findsOneWidget);
  });

  testWidgets('leaving the missed call screen with Back does not bring it '
      'back', (tester) async {
    await start(tester, home);
    call = const CallState(
      phase: CallPhase.ended,
      callId: 'c1',
      outcome: CallOutcome.missedHere,
    );
    opener.check();
    await tester.pumpAndSettle();
    expect(find.text('Call screen'), findsOneWidget);

    router.pop();
    await tester.pumpAndSettle();
    expect(find.text('Driver home'), findsOneWidget);
  });

  testWidgets('no call, an outgoing call or a finished call never opens it', (
    tester,
  ) async {
    await start(tester, home);
    for (final state in const [
      CallState(),
      CallState(phase: CallPhase.outgoing),
      CallState(phase: CallPhase.ended, outcome: CallOutcome.ended),
    ]) {
      call = state;
      opener.check();
      router.go(home);
      await tester.pumpAndSettle();
      expect(find.text('Driver home'), findsOneWidget, reason: '$state');
    }
  });

  testWidgets('a group ring answered on the splash opens the group call '
      'screen once the splash moves on (drupapp spec 0010)', (tester) async {
    var group = const GroupCallState();
    final groupRouter = GoRouter(
      initialLocation: AppRoutes.splashRoute,
      routes: [
        GoRoute(
          path: AppRoutes.splashRoute,
          builder: (_, _) => const Text('Splash'),
        ),
        GoRoute(path: home, builder: (_, _) => const Text('Rider home')),
        GoRoute(
          path: AppRoutes.groupCallRoute,
          builder: (_, _) => const Text('Group call screen'),
        ),
      ],
    );
    final groupOpener = CallScreenOpener.group(groupRouter, () => group);
    addTearDown(groupOpener.dispose);
    await tester.pumpWidget(MaterialApp.router(routerConfig: groupRouter));

    group = const GroupCallState(
      phase: GroupCallPhase.incoming,
      callId: 'call-1',
      answering: true,
    );
    groupOpener.check();
    await tester.pumpAndSettle();
    expect(find.text('Splash'), findsOneWidget);

    groupRouter.go(home);
    await tester.pumpAndSettle();
    expect(find.text('Group call screen'), findsOneWidget);

    // Left with Back once over: idle, so it never comes back.
    group = const GroupCallState();
    groupRouter.pop();
    await tester.pumpAndSettle();
    groupOpener.check();
    await tester.pumpAndSettle();
    expect(find.text('Rider home'), findsOneWidget);
  });
}
