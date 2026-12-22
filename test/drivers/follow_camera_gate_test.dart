import 'package:drup/features/drivers/model/follow_camera_gate.dart';
import 'package:flutter_test/flutter_test.dart';

/// Spec 0006, AC-7: only the driver's own touch stops the follow camera.
void main() {
  late FollowCameraGate gate;
  setUp(() => gate = FollowCameraGate());

  test('the app moving the camera never stops following', () {
    expect(gate.cameraMoveStarted(routing: true), isFalse);
    expect(gate.following, isTrue);
  });

  test('a tap, then an app move, is still following', () {
    gate.pointerDown();
    gate.pointerUp();
    expect(gate.cameraMoveStarted(routing: true), isFalse);
    expect(gate.following, isTrue);
  });

  test('a drag or pinch stops following, and Recenter resumes it', () {
    gate.pointerDown();
    expect(gate.cameraMoveStarted(routing: true), isTrue);
    expect(gate.following, isFalse);
    gate.pointerUp();
    expect(gate.resume(), isTrue);
    expect(gate.following, isTrue);
  });

  test('a cancelled touch does not stick', () {
    gate.pointerDown();
    gate.pointerUp(); // cancel
    expect(gate.cameraMoveStarted(routing: true), isFalse);
  });

  test('tapping the pickup point chip stops following, Recenter resumes', () {
    expect(gate.pause(routing: true), isTrue);
    expect(gate.following, isFalse);
    expect(gate.pause(routing: true), isFalse);
    expect(gate.resume(), isTrue);
  });

  test('without a route, tapping the pickup point chip changes nothing', () {
    expect(gate.pause(routing: false), isFalse);
    expect(gate.following, isTrue);
  });

  test('without a route, touching the map changes nothing', () {
    gate.pointerDown();
    expect(gate.cameraMoveStarted(routing: false), isFalse);
    expect(gate.following, isTrue);
  });
}
