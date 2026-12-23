import 'package:drup/core/notifications/push_notifications.dart';
import 'package:drup/features/calls/service/missed_call_tap.dart';
import 'package:flutter_test/flutter_test.dart';

/// Spec 0009, AC-11 and AC-12: tapping a missed call notice, or its Call
/// back, from an open app or one it just started.
void main() {
  late List<(String, String)> seen;
  late List<String> opened;
  late List<MissedCallBack> calledBack;
  late bool driver;

  const data = {
    'type': missedCallType,
    'callId': 'c1',
    'rideId': 'r1',
    'callerId': 'u1',
  };

  void tap({bool callBack = false, Map<String, dynamic> push = data}) =>
      handleMissedCallTap(
        push,
        callBack: callBack,
        isDriver: () => driver,
        markSeen: (rideId, callerId) async => seen.add((rideId, callerId)),
        openRoute: opened.add,
        callBackTo: calledBack.add,
      );

  void settle({bool signedIn = true}) =>
      PendingPush.settle(signedIn: signedIn, open: (_) {});

  setUp(() {
    PendingPush.reset();
    seen = [];
    opened = [];
    calledBack = [];
    driver = false;
  });

  test(
    "a rider's tap opens that ride's trip screen and clears the badge",
    () async {
      settle();
      tap();
      await pumpEventQueue();
      expect(seen, [('r1', 'u1')]);
      expect(opened, ['/ride-status?rideId=r1']);
      expect(calledBack, isEmpty);
    },
  );

  test("a driver's tap clears the badge and just opens the app", () async {
    settle();
    driver = true;
    tap();
    await pumpEventQueue();
    expect(seen, [('r1', 'u1')]);
    expect(opened, isEmpty);
  });

  test('Call back calls the original caller on the same ride', () async {
    settle();
    driver = true;
    tap(callBack: true);
    await pumpEventQueue();
    expect(seen, [('r1', 'u1')]);
    expect(calledBack, [(rideId: 'r1', callerId: 'u1', asDriver: true)]);
    expect(opened, isEmpty);
  });

  test('a tap that opened a closed app waits for sign in, and reads the mode '
      'only then', () async {
    driver = false; // what the mode reads before sign in loads
    tap();
    await pumpEventQueue();
    expect(seen, isEmpty);
    expect(opened, isEmpty);

    driver = true; // signed in as a driver
    settle();
    await pumpEventQueue();
    expect(seen, [('r1', 'u1')]);
    expect(opened, isEmpty, reason: "a driver isn't sent to a rider screen");
  });

  test('Call back from a closed app waits for sign in too', () async {
    tap(callBack: true);
    expect(calledBack, isEmpty);
    settle();
    expect(calledBack, [(rideId: 'r1', callerId: 'u1', asDriver: false)]);
  });

  test('nothing happens when nobody signs in', () async {
    tap();
    settle(signedIn: false);
    await pumpEventQueue();
    expect(seen, isEmpty);
    expect(opened, isEmpty);
  });

  test('a push with no ride does nothing', () async {
    settle();
    tap(push: const {'type': missedCallType, 'callerId': 'u1'});
    await pumpEventQueue();
    expect(seen, isEmpty);
    expect(opened, isEmpty);
  });
}
