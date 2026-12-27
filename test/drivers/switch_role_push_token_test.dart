import 'package:dio/dio.dart';
import 'package:drup/core/constants/constants.dart' show UserType;
import 'package:drup/data/api/api_service.dart';
import 'package:drup/di/providers.dart';
import 'package:drup/features/ads/provider/ads_notifier.dart';
import 'package:drup/features/ads/repository/ads_repository.dart';
import 'package:drup/features/auth/model/auth_responses.dart';
import 'package:drup/features/auth/provider/auth_notifier.dart';
import 'package:drup/features/auth/repository/auth_repository.dart';
import 'package:drup/features/drivers/provider/driver_notifier.dart';
import 'package:drup/features/drivers/repository/driver_repository.dart';
import 'package:drup/features/passenger/model/user.dart' show User;
import 'package:drup/network/api_response.dart';
import 'package:drup/network/socket_client.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A push token Firebase replaced while in driver mode only reached the
/// driver endpoint. Switching back to rider mode must send it to the rider
/// endpoint, or rider pushes keep going to the old token.
class _Auth extends AuthRepository {
  int registered = 0;

  @override
  Future<void> registerDeviceToken() async => registered++;
}

class _Switches extends DriverRepository {
  _Switches() : super(authRepository: AuthRepository());

  @override
  Future<ApiResponse<SwitchRoleResponse>> switchRole(String role) async =>
      ApiResponse.success(
        data: SwitchRoleResponse(
          accessToken: 'a',
          refreshToken: 'r',
          user: User(
            id: 'u1',
            firstName: 'Ada',
            activeRole: role,
            createdAt: DateTime(2026),
            updatedAt: DateTime(2026),
          ),
        ),
      );
}

class _Socket implements SocketClient {
  @override
  Future<void> connect({required UserType userType}) async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeAuth extends StateNotifier<AsyncValue<User?>>
    implements AuthNotifier {
  _FakeAuth() : super(const AsyncData(null));

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _NoAds extends AdsRepository {
  _NoAds() : super(apiService: ApiService.withDio(Dio()));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() {
    SharedPreferences.setMockInitialValues({});
    dotenv.testLoad(fileInput: 'API_BASE_URL=http://localhost/api/v1\n');
  });

  late _Auth auth;
  late ProviderContainer container;

  setUp(() {
    auth = _Auth();
    container = ProviderContainer(
      overrides: [
        authRepositoryProvider.overrideWithValue(auth),
        driverRepositoryProvider.overrideWithValue(_Switches()),
        socketClientProvider.overrideWithValue(_Socket()),
        authNotifierProvider.overrideWith((ref) => _FakeAuth()),
        adsProvider.overrideWith(
          (ref) => AdsNotifier(
            ref,
            repository: _NoAds(),
            hasToken: () async => false,
            storedRole: () async => null,
          ),
        ),
      ],
    );
    addTearDown(container.dispose);
  });

  test('switching to rider mode registers the rider push token', () async {
    final ok = await container
        .read(driverNotifierProvider.notifier)
        .switchRole('user');

    expect(ok, isTrue);
    expect(auth.registered, 1);
  });

  test('switching to driver mode leaves the rider token alone', () async {
    await container.read(driverNotifierProvider.notifier).switchRole('driver');

    expect(auth.registered, 0);
  });
}
