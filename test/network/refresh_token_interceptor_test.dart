import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:drup/core/cache/cache_manager.dart';
import 'package:drup/network/interceptors/error_interceptor.dart';
import 'package:drup/network/interceptors/refresh_token_interceptor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Answers by a function of the request, and counts calls.
class _Adapter implements HttpClientAdapter {
  _Adapter(this.answer);

  final ResponseBody Function(RequestOptions options) answer;
  int calls = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    calls++;
    return answer(options);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _json(int status, Map<String, dynamic> body) =>
    ResponseBody.fromString(
      jsonEncode(body),
      status,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );

// Regression (A14): any refresh error, even a timeout, wiped the tokens while
// the router still thought the person was signed in.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late int expired;
  late _Adapter api;

  setUp(() async {
    SharedPreferences.setMockInitialValues({
      'access_token': 'old-access',
      'refresh_token': 'old-refresh',
    });
    await CacheManager.instance.init();
    expired = 0;
  });

  /// A Dio like the app's: errors turned into plain exceptions first, then
  /// the refresh interceptor. [refreshAnswer] is what the refresh call gets.
  Dio build(
    ResponseBody Function(RequestOptions) apiAnswer,
    ResponseBody Function(RequestOptions) refreshAnswer,
  ) {
    api = _Adapter(apiAnswer);
    final dio = Dio(BaseOptions(baseUrl: 'http://localhost/api/v1'))
      ..httpClientAdapter = api;
    dio.interceptors
      ..add(ErrorInterceptor())
      ..add(
        RefreshTokenInterceptor(
          dio: dio,
          baseUrl: 'http://localhost/api/v1',
          onTokenExpired: () => expired++,
          refreshDioFactory: () =>
              Dio(BaseOptions(baseUrl: 'http://localhost/api/v1'))
                ..httpClientAdapter = _Adapter(refreshAnswer),
        ),
      );
    return dio;
  }

  Future<dynamic> pref(String key) => CacheManager.instance.getPref(key);

  test('a lost connection while refreshing keeps the tokens', () async {
    final dio = build(
      (_) => _json(401, {'message': 'Token expired'}),
      (o) => throw DioException.connectionError(
        requestOptions: o,
        reason: 'no route to host',
      ),
    );

    await expectLater(dio.get('/rides/active'), throwsA(isA<DioException>()));

    expect(expired, 0);
    expect(await pref('access_token'), 'old-access');
    expect(await pref('refresh_token'), 'old-refresh');
  });

  test('a server fault while refreshing keeps the tokens', () async {
    final dio = build(
      (_) => _json(401, {'message': 'Token expired'}),
      (_) => _json(503, {'message': 'Try later'}),
    );

    await expectLater(dio.get('/rides/active'), throwsA(isA<DioException>()));

    expect(expired, 0);
    expect(await pref('refresh_token'), 'old-refresh');
  });

  test('a 401 from the refresh call ends the session', () async {
    final dio = build(
      (_) => _json(401, {'message': 'Token expired'}),
      (_) => _json(401, {'message': 'Invalid refresh token'}),
    );

    await expectLater(dio.get('/rides/active'), throwsA(isA<DioException>()));

    expect(expired, 1);
    expect(await pref('access_token'), isNull);
    expect(await pref('refresh_token'), isNull);
  });

  test('a 403 from the refresh call ends the session', () async {
    final dio = build(
      (_) => _json(401, {'message': 'Token expired'}),
      (_) => _json(403, {'message': 'Not allowed'}),
    );

    await expectLater(dio.get('/rides/active'), throwsA(isA<DioException>()));

    expect(expired, 1);
    expect(await pref('refresh_token'), isNull);
  });

  test(
    'a good refresh stores the new tokens and retries the request',
    () async {
      final dio = build(
        (o) => o.headers['Authorization'] == 'Bearer new-access'
            ? _json(200, {
                'data': {'ride': null},
              })
            : _json(401, {'message': 'Token expired'}),
        (_) => _json(200, {
          'data': {'token': 'new-access', 'refreshToken': 'new-refresh'},
        }),
      );

      final response = await dio.get('/rides/active');

      expect(response.statusCode, 200);
      expect(expired, 0);
      expect(await pref('access_token'), 'new-access');
      expect(await pref('refresh_token'), 'new-refresh');
    },
  );

  test('a 404 on the retried request does not end the session', () async {
    final dio = build(
      (o) => o.headers['Authorization'] == 'Bearer new-access'
          ? _json(404, {'message': 'Ride not found'})
          : _json(401, {'message': 'Token expired'}),
      (_) => _json(200, {
        'data': {'token': 'new-access', 'refreshToken': 'new-refresh'},
      }),
    );

    await expectLater(
      dio.get('/rides/abc'),
      throwsA(
        isA<DioException>().having(
          (e) => e.response?.statusCode,
          'status',
          404,
        ),
      ),
    );

    expect(expired, 0);
    expect(await pref('refresh_token'), 'new-refresh');
  });

  test('a second 401 after a good refresh does not refresh again', () async {
    final dio = build(
      (_) => _json(401, {'message': 'Token expired'}),
      (_) => _json(200, {
        'data': {'token': 'new-access', 'refreshToken': 'new-refresh'},
      }),
    );

    await expectLater(dio.get('/rides/active'), throwsA(isA<DioException>()));

    // First try plus one retry, no loop.
    expect(api.calls, 2);
    expect(expired, 0);
  });
}
