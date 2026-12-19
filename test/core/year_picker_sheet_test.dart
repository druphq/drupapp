import 'package:drup/core/widgets/year_picker_sheet.dart';
import 'package:drup/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Vehicle year is chosen from a list, never typed, and only offers years
/// the server accepts (2000 to next year).
void main() {
  Future<int?> Function() openSheet(WidgetTester tester, {int? selected}) {
    late BuildContext ctx;
    int? result;
    var done = false;
    return () async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Builder(
            builder: (c) {
              ctx = c;
              return const Scaffold();
            },
          ),
        ),
      );
      showYearPickerSheet(ctx, selected: selected).then((v) {
        result = v;
        done = true;
      });
      await tester.pumpAndSettle();
      return done ? result : null;
    };
  }

  testWidgets('lists next year first and returns the tapped year', (
    tester,
  ) async {
    int? picked;
    late BuildContext ctx;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Builder(
          builder: (c) {
            ctx = c;
            return const Scaffold();
          },
        ),
      ),
    );
    showYearPickerSheet(ctx).then((v) => picked = v);
    await tester.pumpAndSettle();

    final next = DateTime.now().year + 1;
    expect(find.text('Vehicle year'), findsOneWidget);
    expect(find.text('$next'), findsOneWidget);
    expect(find.text('${next + 1}'), findsNothing);

    await tester.tap(find.text('${next - 2}'));
    await tester.pumpAndSettle();
    expect(picked, next - 2);
  });

  testWidgets('opens scrolled to the chosen year with a tick, ends at 2000', (
    tester,
  ) async {
    await openSheet(tester, selected: 2005)();
    expect(find.text('2005'), findsOneWidget);
    expect(find.byIcon(Icons.check), findsOneWidget);
    await tester.dragUntilVisible(
      find.text('2000'),
      find.byType(ListView),
      const Offset(0, -200),
    );
    expect(find.text('2000'), findsOneWidget);
    expect(find.text('1999'), findsNothing);
  });
}
