import 'package:drup/core/cache/cache_manager.dart';
import 'package:drup/features/auth/provider/auth_notifier.dart';
import 'package:drup/features/passenger/model/user.dart';
import 'package:drup/network/dio_client.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

// A14: when the server refuses the refresh token the router must see a signed
// out person, and the login screen gets a plain message.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    dotenv.testLoad(fileInput: 'API_BASE_URL=http://localhost/api/v1\n');
  });

  test('an ended session signs out and leaves a plain message', () async {
    SharedPreferences.setMockInitialValues({'access_token': 'a'});
    await CacheManager.instance.init();
    final container = ProviderContainer();
    addTearDown(container.dispose);

    final auth = container.read(authNotifierProvider.notifier);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    auth.updateUser(
      User(
        id: 'u1',
        firstName: 'Diego',
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      ),
    );
    expect(container.read(isLoggedInProvider), isTrue);

    DioClient.onSessionEnded!.call();
    await Future<void>.delayed(const Duration(milliseconds: 50));

    expect(container.read(isLoggedInProvider), isFalse);
    expect(
      container.read(sessionEndedMessageProvider),
      'Your session has ended. Please sign in again.',
    );
  });
}
