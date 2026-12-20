import 'package:drup/core/animation/reduce_motion.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// Spec 0004, AC-2: the car jumps instead of gliding when the person asked for
/// less motion. iOS Reduce Motion only sets `reduceMotion`, Android's
/// "Remove animations" only sets `disableAnimations`; both must count.
void main() {
  Future<bool> lessMotionWith(WidgetTester tester, MediaQueryData data) async {
    late bool result;
    await tester.pumpWidget(
      MediaQuery(
        data: data,
        child: Builder(
          builder: (context) {
            result = prefersLessMotion(context);
            return const SizedBox();
          },
        ),
      ),
    );
    return result;
  }

  testWidgets('iOS Reduce Motion counts as less motion', (tester) async {
    expect(
      await lessMotionWith(tester, const MediaQueryData(reduceMotion: true)),
      isTrue,
    );
  });

  testWidgets('Android Remove animations counts as less motion', (
    tester,
  ) async {
    expect(
      await lessMotionWith(
        tester,
        const MediaQueryData(disableAnimations: true),
      ),
      isTrue,
    );
  });

  testWidgets('neither setting means the car glides', (tester) async {
    expect(await lessMotionWith(tester, const MediaQueryData()), isFalse);
  });
}
