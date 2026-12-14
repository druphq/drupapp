import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:drup/network/interceptors/retry_interceptor.dart';
import 'package:flutter_test/flutter_test.dart';

/// Answers every request the same way and counts how many it received.
class _CountingAdapter implements HttpClientAdapter {
  _CountingAdapter({this.dropConnection = false});

  final bool dropConnection;
  int calls = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    calls++;
    if (dropConnection) {
      throw DioException.connectionError(
        requestOptions: options,
        reason: 'no route to host',
      );
    }
    return ResponseBody.fromString(
      '{"success":false}',
      503,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

Dio _dioWith(_CountingAdapter adapter) {
  final dio = Dio(BaseOptions(baseUrl: 'http://localhost'))
    ..httpClientAdapter = adapter;
  dio.interceptors.add(RetryInterceptor(dio: dio, retryDelay: Duration.zero));
  return dio;
}

void main() {
  test('a POST that got a server error is sent once, never repeated', () async {
    final adapter = _CountingAdapter();
    await expectLater(
      _dioWith(adapter).post('/auth/user/sign-in'),
      throwsA(isA<DioException>()),
    );
    expect(adapter.calls, 1);
  });

  test('a GET that got a server error is retried', () async {
    final adapter = _CountingAdapter();
    await expectLater(
      _dioWith(adapter).get('/rides'),
      throwsA(isA<DioException>()),
    );
    expect(adapter.calls, 4); // the first try and 3 retries
  });

  test('a POST that never reached the server is retried', () async {
    final adapter = _CountingAdapter(dropConnection: true);
    await expectLater(
      _dioWith(adapter).post('/auth/user/sign-in'),
      throwsA(isA<DioException>()),
    );
    expect(adapter.calls, 4);
  });
}
