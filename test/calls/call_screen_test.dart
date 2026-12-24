import 'dart:async';

import 'package:drup/di/notifiers.dart';
import 'package:drup/features/calls/model/call.dart';
import 'package:drup/features/calls/provider/call_notifier.dart';
import 'package:drup/features/calls/repository/calls_repository.dart';
import 'package:drup/features/calls/service/call_media.dart';
import 'package:drup/features/calls/ui/call_screen.dart';
import 'package:drup/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

/// The call screen in each state of a call (spec 0009, slice 7): the words
/// under the name, which buttons show, and that they are big enough.
void main() {
  const driver = CallPeer(
    userId: 'd1',
    firstName: 'Chinedu',
    roleLabel: 'Your driver',
  );

  late _StubNotifier stub;
  late GoRouter router;

  Future<void> open(WidgetTester tester, CallState state) async {
    stub = _StubNotifier();
    router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (_, _) => const Text('Ride screen')),
        GoRoute(path: '/call', builder: (_, _) => const CallScreen()),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [callNotifierProvider.overrideWith((ref) => stub)],
        child: MaterialApp.router(theme: AppTheme.light, routerConfig: router),
      ),
    );
    stub.show(state);
    router.push('/call');
    await tester.pumpAndSettle();
  }

  Future<void> show(WidgetTester tester, CallState state) async {
    stub.show(state);
    await tester.pumpAndSettle();
  }

  /// The round button drawn around [icon]: the part a finger taps.
  Size circle(WidgetTester tester, IconData icon) => tester.getSize(
    find.ancestor(of: find.byIcon(icon), matching: find.byType(AnimatedScale)),
  );

  double weakOpacity(WidgetTester tester) => tester
      .widget<AnimatedOpacity>(
        find.ancestor(
          of: find.text('Weak connection'),
          matching: find.byType(AnimatedOpacity),
        ),
      )
      .opacity;

  const calling = CallState(
    phase: CallPhase.outgoing,
    rideId: 'r1',
    peer: driver,
    isCaller: true,
  );

  testWidgets('calling: the name, the role, Calling then Ringing, and only '
      'Hang up (AC-6)', (tester) async {
    await open(tester, calling);

    expect(find.text('Chinedu'), findsOneWidget);
    expect(find.text('Your driver'), findsOneWidget);
    expect(find.text('C'), findsOneWidget, reason: 'no photo: the initial');
    expect(find.text('Calling…'), findsOneWidget);
    expect(find.text('Hang up'), findsOneWidget);
    expect(find.text('Mute'), findsNothing);
    expect(CallScreen.isShowing, isTrue);

    await show(tester, calling.copyWith(callId: 'c1', ringConfirmed: true));
    expect(find.text('Ringing…'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.call_end));
    expect(stub.taps, ['hangUp']);
  });

  testWidgets('everything sits in the middle of the screen, even with no '
      'wide button (found on a phone)', (tester) async {
    await open(tester, calling);
    final middle = tester.getSize(find.byType(CallScreen)).width / 2;

    for (final finder in [
      find.text('Chinedu'),
      find.text('Calling…'),
      find.byIcon(Icons.call_end),
    ]) {
      expect(tester.getCenter(finder).dx, moreOrLessEquals(middle, epsilon: 1));
    }
  });

  testWidgets('connecting: Mute, Speaker and Hang up, every one past 48 px and '
      'Hang up the biggest (AC-9, AC-15)', (tester) async {
    await open(
      tester,
      calling.copyWith(phase: CallPhase.connecting, callId: 'c1'),
    );

    expect(find.text('Connecting…'), findsOneWidget);
    expect(find.text('Mute'), findsOneWidget);
    expect(find.text('Speaker'), findsOneWidget);
    for (final icon in [Icons.mic, Icons.volume_up, Icons.call_end]) {
      final size = circle(tester, icon);
      expect(size.width, greaterThanOrEqualTo(48), reason: '$icon');
      expect(size.height, greaterThanOrEqualTo(48), reason: '$icon');
    }
    expect(
      circle(tester, Icons.call_end).width,
      greaterThan(circle(tester, Icons.mic).width),
    );
    expect(
      tester.getCenter(find.text('Hang up')).dy,
      greaterThan(tester.getCenter(find.text('Mute')).dy),
      reason: 'Hang up sits at the bottom',
    );
  });

  /// The Audio list first asks the permission plugin, whose answer needs
  /// real time in a test.
  Future<void> tapAndWaitForPlugins(WidgetTester tester, Finder target) async {
    await tester.tap(target);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pumpAndSettle();
  }

  group('the Speaker button (AC-15)', () {
    final inCall = calling.copyWith(
      phase: CallPhase.inCall,
      callId: 'c1',
      connectedAt: DateTime.now(),
    );
    final toggledOn = find.byWidgetPredicate(
      (widget) => widget is Semantics && widget.properties.toggled == true,
    );

    testWidgets('no car or headset: one tap switches the loudspeaker, and '
        'the button is lit while it is on', (tester) async {
      await open(tester, inCall);
      expect(find.text('Speaker'), findsOneWidget);
      expect(find.text('Audio'), findsNothing);
      expect(toggledOn, findsNothing);

      await tester.tap(find.byIcon(Icons.volume_up));
      await tester.pumpAndSettle();
      expect(stub.taps, ['toggleSpeaker']);
      expect(find.text('Play the call on'), findsNothing);

      await show(tester, inCall.copyWith(audioRoute: 'speaker'));
      expect(toggledOn, findsOneWidget);
    });

    testWidgets('a car or headset connected: Audio opens the list', (
      tester,
    ) async {
      await open(tester, inCall.copyWith(bluetoothAudio: true));
      expect(find.text('Audio'), findsOneWidget);
      expect(find.text('Speaker'), findsNothing);

      await tapAndWaitForPlugins(tester, find.byIcon(Icons.phone_in_talk));
      expect(find.text('Play the call on'), findsOneWidget);
      expect(stub.taps, isEmpty);
    });

    testWidgets('a car that connects mid call: tapping Speaker opens the '
        'list instead', (tester) async {
      await open(tester, inCall);
      stub.bluetoothOnTap = true;

      await tapAndWaitForPlugins(tester, find.byIcon(Icons.volume_up));
      expect(find.text('Play the call on'), findsOneWidget);
      expect(stub.taps, isEmpty);
    });
  });

  testWidgets('in call: the running timer, and Mute turns into Unmute '
      '(AC-9, AC-15)', (tester) async {
    final inCall = calling.copyWith(
      phase: CallPhase.inCall,
      callId: 'c1',
      connectedAt: DateTime.now().subtract(const Duration(seconds: 65)),
    );
    await open(tester, inCall);

    expect(find.textContaining(RegExp(r'^01:0[56]$')), findsOneWidget);

    await tester.tap(find.byIcon(Icons.mic));
    expect(stub.taps, ['toggleMute']);

    await show(tester, inCall.copyWith(muted: true));
    expect(find.text('Unmute'), findsOneWidget);
    expect(find.byIcon(Icons.mic_off), findsOneWidget);
  });

  testWidgets('weak connection shows only while in call (AC-16)', (
    tester,
  ) async {
    final inCall = calling.copyWith(
      phase: CallPhase.inCall,
      callId: 'c1',
      connectedAt: DateTime.now(),
    );
    await open(tester, inCall);
    expect(weakOpacity(tester), 0);

    await show(tester, inCall.copyWith(weakConnection: true));
    expect(weakOpacity(tester), 1);

    await show(
      tester,
      inCall.copyWith(phase: CallPhase.reconnecting, weakConnection: true),
    );
    expect(find.text('Reconnecting…'), findsOneWidget);
    expect(weakOpacity(tester), 0);
    expect(find.text('Hang up'), findsOneWidget);
  });

  testWidgets('a normal phone call taking the audio shows On hold (AC-19)', (
    tester,
  ) async {
    await open(
      tester,
      calling.copyWith(
        phase: CallPhase.inCall,
        callId: 'c1',
        connectedAt: DateTime.now(),
        held: true,
      ),
    );

    expect(find.text('On hold'), findsOneWidget);
  });

  testWidgets('incoming before Accept: only Decline (AC-10)', (tester) async {
    await open(
      tester,
      const CallState(
        phase: CallPhase.incoming,
        callId: 'c1',
        rideId: 'r1',
        peer: CallPeer(userId: 'u1', firstName: 'Ada', roleLabel: 'Passenger'),
      ),
    );

    expect(find.text('Incoming call'), findsOneWidget);
    expect(find.text('Hang up'), findsNothing);
    expect(find.text('Decline'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.call_end));
    expect(stub.taps, ['decline']);
  });

  group('how a call ended', () {
    CallState ended(
      CallOutcome outcome, {
      bool isCaller = true,
      String? phone = '+2348000000000',
      String? message,
      int? duration,
    }) => CallState(
      phase: CallPhase.ended,
      callId: 'c1',
      rideId: 'r1',
      peer: driver,
      peerPhone: phone,
      isCaller: isCaller,
      outcome: outcome,
      message: message,
      durationSeconds: duration,
    );

    final cases = <String, (CallState, String, List<String>)>{
      'no answer': (
        ended(CallOutcome.noAnswer),
        'No answer.',
        ['Call again', 'Call by phone', 'Close'],
      ),
      'declined': (
        ended(CallOutcome.declined),
        "They can't take your call right now.",
        ['Call again', 'Call by phone', 'Close'],
      ),
      'busy': (
        ended(CallOutcome.busy),
        "They're on another call. Try again in a moment.",
        ['Call again', 'Call by phone', 'Close'],
      ),
      "couldn't connect": (
        ended(CallOutcome.failed),
        "We couldn't connect the call.",
        ['Call again', 'Call by phone', 'Close'],
      ),
      'dropped': (
        ended(CallOutcome.dropped),
        'Call dropped.',
        ['Call again', 'Call by phone', 'Close'],
      ),
      'dropped, for the person who was called': (
        ended(CallOutcome.dropped, isCaller: false),
        'Call dropped.',
        ['Call by phone', 'Close'],
      ),
      'no longer on the ride': (
        ended(CallOutcome.notOnRide),
        "They're no longer on this ride.",
        ['Close'],
      ),
      'the ring ran out while deciding': (
        ended(CallOutcome.missedHere, isCaller: false),
        'You missed this call.',
        ['Call back', 'Call by phone', 'Close'],
      ),
      'a refusal in the server words': (
        ended(
          CallOutcome.error,
          phone: null,
          message: 'Calling is closed for this ride.',
        ),
        'Calling is closed for this ride.',
        ['Close'],
      ),
      'an error with no words of its own (AC-25)': (
        ended(CallOutcome.error, phone: null),
        callErrorFallback,
        ['Close'],
      ),
    };

    const allButtons = ['Call again', 'Call back', 'Call by phone', 'Close'];

    cases.forEach((name, test) {
      final (state, words, buttons) = test;
      testWidgets('$name: "$words" with ${buttons.join(', ')}', (tester) async {
        await open(tester, state);

        expect(find.text(words), findsOneWidget);
        for (final button in allButtons) {
          expect(
            find.text(button),
            buttons.contains(button) ? findsOneWidget : findsNothing,
            reason: button,
          );
        }
        for (final button in buttons) {
          expect(
            tester
                .getSize(
                  find.ancestor(
                    of: find.text(button),
                    matching: find.byWidgetPredicate(
                      (w) => w is ButtonStyleButton,
                    ),
                  ),
                )
                .height,
            greaterThanOrEqualTo(48),
            reason: button,
          );
        }
        expect(find.text('Hang up'), findsNothing);
      });
    });

    testWidgets('Call again and Close do what they say', (tester) async {
      await open(tester, ended(CallOutcome.noAnswer));

      await tester.tap(find.text('Call again'));
      await tester.tap(find.text('Close'));
      expect(stub.taps, ['callAgain', 'dismiss']);
    });

    testWidgets('hung up: "Call ended · mm:ss" and no buttons (AC-18)', (
      tester,
    ) async {
      await open(tester, ended(CallOutcome.ended, duration: 75));

      expect(find.text('Call ended · 01:15'), findsOneWidget);
      for (final button in [...allButtons, 'Hang up']) {
        expect(find.text(button), findsNothing, reason: button);
      }
    });
  });

  testWidgets('a live call is never left by going back; an ended one is', (
    tester,
  ) async {
    await open(tester, calling);
    expect(tester.widget<PopScope>(find.byType(PopScope)).canPop, isFalse);

    await show(
      tester,
      calling.copyWith(phase: CallPhase.ended, outcome: CallOutcome.noAnswer),
    );
    expect(tester.widget<PopScope>(find.byType(PopScope)).canPop, isTrue);
  });

  testWidgets('closing takes a sheet open over the call with it, never '
      'leaving an empty call screen (found on a phone)', (tester) async {
    await open(tester, calling);
    unawaited(
      showModalBottomSheet<bool>(
        context: tester.element(find.byType(CallScreen)),
        builder: (_) => const Text('Allow your microphone'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Allow your microphone'), findsOneWidget);

    await show(tester, const CallState());

    expect(find.text('Allow your microphone'), findsNothing);
    expect(find.byType(CallScreen), findsNothing);
    expect(find.text('Ride screen'), findsOneWidget);
  });

  testWidgets('a ring that runs out while a sheet is open closes the sheet '
      'and says You missed this call (AC-5, found on a phone)', (tester) async {
    const ringing = CallState(
      phase: CallPhase.incoming,
      callId: 'c1',
      rideId: 'r1',
      calleeId: 'u2',
      peer: driver,
    );
    await open(tester, ringing);
    unawaited(
      showModalBottomSheet<bool>(
        context: tester.element(find.byType(CallScreen)),
        builder: (_) => const Text('Allow your microphone'),
      ),
    );
    await tester.pumpAndSettle();

    await show(
      tester,
      ringing.copyWith(phase: CallPhase.ended, outcome: CallOutcome.missedHere),
    );

    expect(find.text('Allow your microphone'), findsNothing);
    expect(find.text('You missed this call.'), findsOneWidget);
    expect(find.text('Call back'), findsOneWidget);
  });

  testWidgets('the screen closes itself when the call goes back to idle', (
    tester,
  ) async {
    await open(tester, calling);
    expect(find.text('Ride screen'), findsNothing);

    await show(tester, const CallState());

    expect(find.byType(CallScreen), findsNothing);
    expect(find.text('Ride screen'), findsOneWidget);
    expect(CallScreen.isShowing, isFalse);
  });
}

/// A call notifier whose state the test sets, and which only records taps.
class _StubNotifier extends CallNotifier {
  _StubNotifier()
    : super(
        repository: _NoRepo(),
        events: const Stream.empty(),
        emit: (_, _) {},
        mediaFactory: () => throw UnimplementedError(),
      );

  final taps = <String>[];

  /// What the Bluetooth check finds on a tap; null keeps the state's value.
  bool? bluetoothOnTap;

  void show(CallState next) => state = next;

  @override
  Future<bool> refreshBluetoothAudio() async =>
      bluetoothOnTap ?? state.bluetoothAudio;

  @override
  Future<void> toggleSpeaker() async => taps.add('toggleSpeaker');

  @override
  Future<void> hangUp() async => taps.add('hangUp');

  @override
  void decline() => taps.add('decline');

  @override
  Future<void> toggleMute() async => taps.add('toggleMute');

  @override
  void dismiss() => taps.add('dismiss');

  @override
  Future<void> callAgain() async => taps.add('callAgain');

  @override
  Future<List<AudioRoute>> audioRoutes() async => const [];
}

class _NoRepo implements CallsRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
