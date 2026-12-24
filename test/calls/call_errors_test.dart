import 'package:dio/dio.dart';
import 'package:drup/data/api/api_service.dart';
import 'package:drup/features/calls/repository/calls_repository.dart';
import 'package:drup/network/api_response.dart';
import 'package:flutter_test/flutter_test.dart';

/// Every error a person sees on a call is plain words: the server's own
/// sentence, or the call fallback (spec 0009, AC-25).
void main() {
  late _FakeApi api;
  late CallsRepository repo;

  setUp(() {
    api = _FakeApi();
    repo = CallsRepository(apiService: api);
  });

  test("keeps the server's plain words and its code", () async {
    api.reply = ApiResponse.failure(
      message: "They're on another call. Try again in a moment.",
      statusCode: 409,
      errorCode: 'callee_busy',
    );

    final response = await repo.start('r1');

    expect(response.success, isFalse);
    expect(response.message, "They're on another call. Try again in a moment.");
    expect(response.errorCode, 'callee_busy');
    expect(response.statusCode, 409);
  });

  test('keeps the plain network words from the error interceptor', () async {
    api.reply = ApiResponse.failure(
      message: 'No internet connection. Please check your network.',
    );

    final response = await repo.accept('c1');

    expect(
      response.message,
      'No internet connection. Please check your network.',
    );
  });

  for (final raw in [
    "type 'int' is not a subtype of type 'String' in type cast",
    "NoSuchMethodError: The method '[]' was called on null.",
    'FormatException: Unexpected character (at character 1)',
    'Bad state: No element',
    'RangeError (index): Invalid value: Not in inclusive range 0..2: 5',
    'call_not_found',
    '',
  ]) {
    test('raw text never shows: "$raw"', () async {
      api.reply = ApiResponse.failure(message: raw);

      expect((await repo.start('r1')).message, callErrorFallback);
      expect((await repo.end('c1')).message, callErrorFallback);
    });
  }

  test('a success with an unreadable body is the fallback, not the '
      "server's success words", () async {
    api.reply = ApiResponse.success(
      data: {'success': true, 'message': 'Call started', 'data': 'oops'},
      message: 'Call started',
      statusCode: 201,
    );

    final response = await repo.start('r1');

    expect(response.success, isFalse);
    expect(response.message, callErrorFallback);
  });

  test('a body that breaks the model is the fallback', () async {
    api.reply = ApiResponse.success(
      data: {
        'data': {'call': 42},
      },
    );

    final response = await repo.accept('c1');

    expect(response.success, isFalse);
    expect(response.message, callErrorFallback);
  });

  test('a thrown error is the fallback', () async {
    api.error = StateError('socket closed');

    expect((await repo.decline('c1')).message, callErrorFallback);
  });
}

class _FakeApi implements ApiService {
  ApiResponse<Map<String, dynamic>> reply = ApiResponse.failure(message: '');
  Object? error;

  Future<ApiResponse<T>> _answer<T>() async {
    if (error != null) throw error!;
    return reply as ApiResponse<T>;
  }

  @override
  Future<ApiResponse<T>> get<T>(
    String path, {
    Map<String, dynamic>? queryParameters,
    Map<String, dynamic>? headers,
    bool forceRefresh = false,
    bool noCache = false,
    CancelToken? cancelToken,
  }) => _answer<T>();

  @override
  Future<ApiResponse<T>> post<T>(
    String path, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    Map<String, dynamic>? headers,
    CancelToken? cancelToken,
  }) => _answer<T>();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
