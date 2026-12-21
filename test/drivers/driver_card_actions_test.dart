import 'package:drup/features/drivers/ui/widgets/driver_route_bits.dart';
import 'package:drup/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

/// Spec 0006, AC-8: the "Google Maps" label is never cut off on a narrow
/// phone (the S25 Ultra's card is 320 dp wide inside), even with a larger
/// font setting, and both buttons stay 48 high.
void main() {
  Future<void> pump(WidgetTester tester, {required double textScale}) =>
      tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: MediaQuery(
            data: MediaQueryData(
              size: const Size(384, 800),
              textScaler: TextScaler.linear(textScale),
            ),
            child: Scaffold(
              body: Center(
                child: SizedBox(
                  width: 320,
                  child: DriverCardActions(
                    onOpenMaps: () {},
                    details: ElevatedButton(
                      onPressed: () {},
                      child: const Text('View Details'),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );

  for (final scale in [1.0, 1.3, 1.6]) {
    testWidgets('label fits at text scale $scale', (tester) async {
      await pump(tester, textScale: scale);
      final paragraph = tester.renderObject<RenderParagraph>(
        find.text('Google Maps'),
      );
      expect(paragraph.didExceedMaxLines, isFalse);
      // Fully drawn inside its button, not clipped.
      final label = tester.getRect(find.text('Google Maps'));
      final button = tester.getRect(find.byType(OutlinedButton));
      expect(button.contains(label.topLeft), isTrue);
      expect(
        button.contains(label.bottomRight - const Offset(0.01, 0.01)),
        isTrue,
      );
      expect(button.height, greaterThanOrEqualTo(48));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('read as "Open in Google Maps" and tappable', (tester) async {
    var opened = false;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: SizedBox(
            width: 320,
            child: DriverCardActions(
              onOpenMaps: () => opened = true,
              details: const SizedBox(),
            ),
          ),
        ),
      ),
    );
    final handle = tester.ensureSemantics();
    expect(find.bySemanticsLabel('Open in Google Maps'), findsOneWidget);
    await tester.tap(find.byType(OutlinedButton));
    expect(opened, isTrue);
    handle.dispose();
  });

  testWidgets('no stop: only the details button, full width', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: const Scaffold(
          body: SizedBox(
            width: 320,
            child: DriverCardActions(details: Text('View Details')),
          ),
        ),
      ),
    );
    expect(find.byType(OutlinedButton), findsNothing);
    expect(find.text('View Details'), findsOneWidget);
  });
}
