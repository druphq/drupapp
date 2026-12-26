import 'package:drup/features/auth/provider/auth_notifier.dart';
import 'package:drup/features/passenger/model/user.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// The mode the app is in, not what the account can do: a rider whose account
/// can also drive must still get rider behaviour, such as a missed group call
/// notice opening their trip (drupapp spec 0010, AC-10).
class _FakeAuth extends StateNotifier<AsyncValue<User?>>
    implements AuthNotifier {
  _FakeAuth(User? user) : super(AsyncData(user));

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

User _user({List<String> roles = const ['user'], String? activeRole}) =>
    User.fromJson({
      'id': 'ada',
      'phone': '+2348000000000',
      'fullName': 'Ada',
      'roles': roles,
      'activeRole': ?activeRole,
      'createdAt': '2026-01-01T00:00:00.000Z',
      'updatedAt': '2026-01-01T00:00:00.000Z',
    });

bool _inDriverMode(User? user) {
  final container = ProviderContainer(
    overrides: [authNotifierProvider.overrideWith((ref) => _FakeAuth(user))],
  );
  addTearDown(container.dispose);
  return container.read(isInDriverModeProvider);
}

void main() {
  test('a rider whose account can also drive is in rider mode', () {
    final ada = _user(roles: ['user', 'driver'], activeRole: 'user');
    expect(_inDriverMode(ada), isFalse);
  });

  test('switching to driver mode is driver mode', () {
    final ada = _user(roles: ['user', 'driver'], activeRole: 'driver');
    expect(_inDriverMode(ada), isTrue);
  });

  test('a rider with no stored mode is in rider mode', () {
    expect(_inDriverMode(_user()), isFalse);
  });

  test('signed out is not driver mode', () {
    expect(_inDriverMode(null), isFalse);
  });
}
