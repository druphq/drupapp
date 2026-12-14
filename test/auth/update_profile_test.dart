import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:drup/core/cache/cache_manager.dart';
import 'package:drup/data/api/api_service.dart';
import 'package:drup/features/auth/repository/auth_repository.dart';
import 'package:drup/features/passenger/model/user.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Answers the profile save the way drup-api does.
class _ProfileAdapter implements HttpClientAdapter {
  _ProfileAdapter({required this.emailVerificationSent});

  final bool emailVerificationSent;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final body = {
      'success': true,
      'message': 'Profile updated',
      'data': {
        'user': {
          'id': 'u1',
          'phone': '+2348000000000',
          'email': 'ada@example.com',
        },
        'emailVerificationSent': emailVerificationSent,
      },
    };
    return ResponseBody.fromString(
      jsonEncode(body),
      200,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

AuthRepository _repoAnswering({required bool emailVerificationSent}) {
  final dio = Dio(BaseOptions(baseUrl: 'http://localhost'))
    ..httpClientAdapter = _ProfileAdapter(
      emailVerificationSent: emailVerificationSent,
    );
  return AuthRepository(apiService: ApiService.withDio(dio));
}

User get _user => User.fromJson({
  'id': 'u1',
  'phone': '+2348000000000',
}).copyWith(email: 'ada@example.com');

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await CacheManager.instance.init();
  });

  test('passes on that the server already emailed a code', () async {
    final result = await _repoAnswering(
      emailVerificationSent: true,
    ).updateProfile(_user);
    expect(result.success, isTrue);
    expect(result.meta?['emailVerificationSent'], isTrue);
  });

  test('passes on that no code was sent, so the app asks for one', () async {
    final result = await _repoAnswering(
      emailVerificationSent: false,
    ).updateProfile(_user);
    expect(result.success, isTrue);
    expect(result.meta?['emailVerificationSent'], isFalse);
  });
}
