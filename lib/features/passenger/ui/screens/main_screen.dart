import 'package:drup/di/notifiers.dart';
import 'package:drup/features/passenger/provider/ride_notifier.dart';
import 'package:drup/features/passenger/ui/screens/pick_delivery_location_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class MainScreen extends ConsumerStatefulWidget {
  const MainScreen({super.key, required this.child});
  final Widget child;

  @override
  ConsumerState<MainScreen> createState() => _MainScreenState();
}

class _MainScreenState extends ConsumerState<MainScreen> {
  @override
  Widget build(BuildContext context) {
    // On the delivery price sheet, Back goes to the route form with every
    // stop kept (spec 0007, AC-2), instead of closing the app. It sits here,
    // on the shell's own page, because Android only hands Back to the app
    // when the top page of the root navigator asks for it.
    final onDeliverySheet = ref.watch(
      rideNotifierProvider.select(
        (s) =>
            s.rideScheduleState == RideScheduleState.showDeliveryConfirmRoutes,
      ),
    );
    return PopScope(
      canPop: !onDeliverySheet,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && onDeliverySheet) openDeliveryRouteToEdit(context);
      },
      child: widget.child,
    );
  }
}
