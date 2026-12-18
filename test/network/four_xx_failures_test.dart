import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:drup/core/cache/cache_manager.dart';
import 'package:drup/data/api/api_service.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Answers every request with one status and body.
class _Reply implements HttpClientAdapter {
  _Reply(this.status, this.body);

  final int status;
  final Map<String, dynamic> body;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async => ResponseBody.fromString(
    jsonEncode(body),
    status,
    headers: {
      Headers.contentTypeHeader: ['application/json'],
    },
  );

  @override
  void close({bool force = false}) {}
}

// Regression (A13): every status below 500 counted as success, so a 400 on
// "resend code" said "OTP resent successfully" and a 403 on delete account
// signed the person out.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    dotenv.testLoad(fileInput: 'API_BASE_URL=http://localhost/api/v1\n');
    SharedPreferences.setMockInitialValues({});
    await CacheManager.instance.init();
  });

  Future<ApiResponse<Map<String, dynamic>>> call(
    int status,
    Map<String, dynamic> body,
  ) {
    final dio = DioClient.instance.dio;
    dio.httpClientAdapter = _Reply(status, body);
    return ApiService.withDio(dio).get<Map<String, dynamic>>('/users/profile');
  }

  for (final status in [400, 403, 404, 409, 422, 429]) {
    test('a $status is a failure carrying the server words', () async {
      final response = await call(status, {
        'success': false,
        'message': 'That code has expired. Please ask for a new one.',
      });

      expect(response.success, isFalse);
      expect(response.statusCode, status);
      expect(
        response.message,
        'That code has expired. Please ask for a new one.',
      );
    });
  }

  test('a 200 is still a success', () async {
    final response = await call(200, {
      'success': true,
      'data': {'a': 1},
    });

    expect(response.success, isTrue);
    expect(response.data!['data'], {'a': 1});
  });

  test('a 200 with no ride (active ride) is still a success', () async {
    final response = await call(200, {
      'success': true,
      'message': 'No active ride',
      'data': {'ride': null},
    });

    expect(response.success, isTrue);
    expect((response.data!['data'] as Map)['ride'], isNull);
  });

  test('server words that look like code never reach the screen', () async {
    final response = await call(400, {
      'success': false,
      'message': 'ValidationError: user_id is required at /src/x.js',
    });

    expect(response.success, isFalse);
    expect(response.message, isNot(contains('_')));
    expect(response.message, 'Invalid request. Please check your input.');
  });
}
