import 'package:drup/core/cache/cache_manager.dart';
import 'package:drup/di/notifiers.dart';
import 'package:drup/features/auth/provider/auth_notifier.dart';
import 'package:drup/features/drivers/model/driver.dart';
import 'package:drup/features/drivers/provider/driver_notifier.dart';
import 'package:drup/features/passenger/model/user.dart';
import 'package:drup/features/passenger/provider/user_notifier.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

// Regression: signing out kept the last person's details in memory. The next
// person to sign in then saw the previous driver's name in the driver menu.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    dotenv.testLoad(fileInput: 'API_BASE_URL=http://localhost/api/v1\n');
    SharedPreferences.setMockInitialValues({});
    await CacheManager.instance.init();
  });

  test('signing out forgets the last person', () async {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    // Someone is signed in, with their profile and driver details in memory.
    // ignore: invalid_use_of_protected_member
    container.read(userNotifierProvider.notifier).state = UserState(
      user: User(
        id: 'u1',
        firstName: 'Diego',
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      ),
    );
    // ignore: invalid_use_of_protected_member
    container.read(driverNotifierProvider.notifier).state = DriverState(
      driver: Driver(
        id: 'd1',
        firstName: 'Diego',
        lastName: 'Driver',
        phone: '+2348000000001',
      ),
      applicationStatus: {'status': 'active'},
    );

    await container.read(authNotifierProvider.notifier).logout();

    expect(container.read(userNotifierProvider).user, isNull);
    expect(container.read(driverNotifierProvider).driver, isNull);
    expect(container.read(driverNotifierProvider).applicationStatus, isNull);
  });
}
