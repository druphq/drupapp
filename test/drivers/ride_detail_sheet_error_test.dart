import 'package:drup/features/drivers/ui/widgets/ride_detail_sheet.dart';
import 'package:drup/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// The map's ride sheet is a modal: a SnackBar would open behind it, so a
/// failed Accept looked like nothing happened. The reason now shows inside
/// the sheet, where the driver can see it.
void main() {
  const ride = <String, dynamic>{
    '_id': 'ride1',
    'rideType': 'individual',
    'vehicleType': 'sedan',
    'pickup': {'address': 'Umueze Road'},
    'dropoff': {'address': 'Port Harcourt International Airport'},
  };

  Future<void> openSheet(WidgetTester tester, {String? error}) async {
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
    showModalBottomSheet<void>(
      context: ctx,
      isScrollControlled: true,
      builder: (_) => RideDetailSheet(
        ride: ride,
        onAccept: () {},
        onDecline: () {},
        errorMessage: error,
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('shows why Accept failed, on top of the sheet', (tester) async {
    const reason =
        'This ride needs a sedan. Your vehicle is not registered as one.';
    await openSheet(tester, error: reason);

    expect(find.text(reason).hitTestable(), findsOneWidget);
    expect(find.byIcon(Icons.error_outline), findsOneWidget);
    expect(find.text('Accept Ride'), findsOneWidget);
  });

  testWidgets('shows no error line when nothing failed', (tester) async {
    await openSheet(tester);

    expect(find.byIcon(Icons.error_outline), findsNothing);
    expect(find.text('Accept Ride'), findsOneWidget);
  });
}
