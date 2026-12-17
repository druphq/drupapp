import 'package:drup/core/cache/cache_manager.dart';
import 'package:drup/di/providers.dart';
import 'package:drup/features/auth/model/auth_responses.dart';
import 'package:drup/features/auth/provider/auth_notifier.dart';
import 'package:drup/features/auth/repository/auth_repository.dart';
import 'package:drup/features/drivers/repository/driver_repository.dart';
import 'package:drup/features/passenger/model/user.dart';
import 'package:drup/network/api_response.dart';
import 'package:drup/router/app_router.dart';
import 'package:drup/router/app_routes.dart';
import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Opening the app in passenger mode switches the session to passenger. Any
/// failure there, even a dropped connection, signed the person out and said
/// "Your account is currently suspended".
class _SwitchFails extends DriverRepository {
  _SwitchFails(this.statusCode, this.message)
    : super(authRepository: AuthRepository());

  final int? statusCode;
  final String message;

  @override
  Future<ApiResponse<Map<String, dynamic>>> getDriverApplicationStatus() async =>
      ApiResponse.failure(message: 'No application', statusCode: 404);

  @override
  Future<ApiResponse<SwitchRoleResponse>> switchRole(String role) async =>
      ApiResponse.failure(message: message, statusCode: statusCode);
}

Future<GoRouterProbe> _openApp(WidgetTester tester, DriverRepository repo) async {
  SharedPreferences.setMockInitialValues({
    'access_token': 'still-signed-in',
    'user_mode': 'passenger',
  });
  await CacheManager.instance.init();

  final container = ProviderContainer(
    overrides: [
      driverRepositoryProvider.overrideWithValue(repo),
      isLoggedInProvider.overrideWithValue(true),
      currentUserProvider.overrideWithValue(
        User(
          id: 'u1',
          firstName: 'Ada',
          createdAt: DateTime(2026),
          updatedAt: DateTime(2026),
        ),
      ),
    ],
  );
  addTearDown(container.dispose);
  final router = container.read(routerProvider);
  // Stop at the decision: don't build the real home or login screens.
  final visited = <String>[];
  router.routerDelegate.addListener(
    () => visited.add(router.routerDelegate.currentConfiguration.uri.path),
  );

  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(routerConfig: router),
    ),
  );
  await tester.pump(const Duration(seconds: 2));
  await tester.pump();
  return GoRouterProbe(visited);
}

class GoRouterProbe {
  GoRouterProbe(this.visited);
  final List<String> visited;
}

void main() {
  setUpAll(() {
    dotenv.testLoad(fileInput: 'API_BASE_URL=http://localhost/api/v1\n');
  });

  testWidgets('a dropped connection keeps the person signed in', (tester) async {
    final probe = await _openApp(tester, _SwitchFails(null, 'SocketException'));

    expect(await CacheManager.instance.getPref('access_token'), 'still-signed-in');
    expect(probe.visited, isNot(contains(AppRoutes.loginRoute)));
    expect(find.text('Your account is currently suspended.'), findsNothing);
    expect(
      find.text(
        "We couldn't switch modes right now. Please check your connection and try again.",
      ),
      findsOneWidget,
    );
  });

  testWidgets('a blocked account is signed out with the server reason', (tester) async {
    final probe = await _openApp(
      tester,
      _SwitchFails(403, 'Your account has been suspended or deactivated'),
    );

    expect(probe.visited, isNotEmpty);
    expect(await CacheManager.instance.getPref('access_token'), isNull);
    expect(find.text('Your account has been suspended or deactivated'), findsOneWidget);
  });
}
