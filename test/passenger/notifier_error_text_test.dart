import 'package:drup/di/notifiers.dart';
import 'package:drup/di/providers.dart';
import 'package:drup/features/drivers/provider/driver_notifier.dart';
import 'package:drup/features/drivers/repository/driver_repository.dart';
import 'package:drup/features/passenger/model/user.dart';
import 'package:drup/features/passenger/repository/user_repository.dart';
import 'package:drup/network/api_exceptions.dart';
import 'package:drup/network/api_response.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// The driver and user notifiers stored e.toString(), so a reply that failed
/// to parse reached screens as code words. They now use plainErrorMessage,
/// the same as ride history.
void main() {
  test('driver errors reach screens as plain words', () async {
    final container = ProviderContainer(
      overrides: [driverRepositoryProvider.overrideWithValue(_BrokenDriver())],
    );
    addTearDown(container.dispose);

    await container
        .read(driverNotifierProvider.notifier)
        .fetchApplicationStatus();

    expect(
      container.read(driverNotifierProvider).errorMessage,
      plainErrorFallback,
    );
  });

  test('user errors reach screens as plain words', () async {
    final container = ProviderContainer(
      overrides: [userRepositoryProvider.overrideWithValue(_BrokenUser())],
    );
    addTearDown(container.dispose);

    await container.read(userNotifierProvider.notifier).fetchUserProfile();

    expect(container.read(userNotifierProvider).errorMessage, plainErrorFallback);
  });
}

/// Throws the same kind of error the driver photo bug did.
Never _badCast() {
  final Object photo = <String, dynamic>{'url': 'x'};
  photo as String?;
  throw StateError('unreachable');
}

class _BrokenDriver implements DriverRepository {
  @override
  Future<ApiResponse<Map<String, dynamic>>> getDriverApplicationStatus() async =>
      _badCast();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _BrokenUser implements UserRepository {
  @override
  Future<User?> getCurrentUser() async => null;

  @override
  Future<ApiResponse<User>> getUserProfile() async => _badCast();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
