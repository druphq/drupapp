import 'package:drup/core/cache/cache_manager.dart';
import 'package:drup/features/auth/provider/auth_notifier.dart';
import 'package:drup/router/app_router.dart';
import 'package:drup/router/app_routes.dart';
import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

// Regression: once the code was accepted, the router saw a signed in driver
// on the login screen and jumped to the driver home. That closed the code
// screen before it loaded the driver's status and switched to a driver
// session, so approved drivers were shown as "pending verification".
void main() {
  setUpAll(() async {
    dotenv.testLoad(fileInput: 'API_BASE_URL=http://localhost/api/v1\n');
    SharedPreferences.setMockInitialValues({});
    await CacheManager.instance.init();
  });

  testWidgets('signing in leaves the code screen in charge of where to go', (
    tester,
  ) async {
    final signedIn = StateProvider<bool>((_) => false);
    final container = ProviderContainer(
      overrides: [
        isLoggedInProvider.overrideWith((ref) => ref.watch(signedIn)),
        isDriverProvider.overrideWith((ref) => ref.watch(signedIn)),
      ],
    );
    addTearDown(container.dispose);
    final router = container.read(routerProvider);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(routerConfig: router),
      ),
    );

    // Signed out: the splash screen sends the person to login on its own.
    await tester.pump(const Duration(seconds: 3));
    await tester.pump();
    expect(
      router.routerDelegate.currentConfiguration.last.matchedLocation,
      AppRoutes.loginRoute,
    );
    router.push(
      AppRoutes.otpRoute,
      extra: {'phoneNumber': '+2348000000009', 'isGoogleSignIn': false},
    );
    await tester.pump();

    // The code is accepted: the person is now signed in as a driver.
    container.read(signedIn.notifier).state = true;
    await tester.pump();

    final top = router.routerDelegate.currentConfiguration.last;
    expect(top.matchedLocation, AppRoutes.otpRoute);

    // Let the screens' own timers (splash delay, resend countdown) finish.
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 2));
  });
}
