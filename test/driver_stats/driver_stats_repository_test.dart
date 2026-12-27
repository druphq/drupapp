import 'package:dio/dio.dart';
import 'package:drup/data/api/api_service.dart';
import 'package:drup/features/driver_stats/model/driver_stats.dart';
import 'package:drup/features/driver_stats/repository/driver_stats_repository.dart';
import 'package:flutter_test/flutter_test.dart';

/// What the stats call turns server answers into (drupapp spec 0013).
DriverStatsRepository _repo(int status, Object? body) {
  final dio = Dio()
    ..interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          final response = Response(
            requestOptions: options,
            statusCode: status,
            data: body,
          );
          if (status >= 400) {
            handler.reject(
              DioException(
                requestOptions: options,
                response: response,
                type: DioExceptionType.badResponse,
              ),
            );
          } else {
            handler.resolve(response);
          }
        },
      ),
    );
  return DriverStatsRepository(apiService: ApiService.withDio(dio));
}

void main() {
  test('reads the earnings and trips for the period', () async {
    final stats = await _repo(200, {
      'success': true,
      'data': {
        'period': 'week',
        'earnings': {'total': 40000},
        'trips': {'total': 9},
      },
    }).fetch(StatsPeriod.week);

    expect(stats.period, StatsPeriod.week);
    expect(stats.earningsTotal, 40000);
    expect(stats.tripsTotal, 9);
  });

  test('an older server without the endpoint says stats are not available yet '
      '(AC-3)', () async {
    expect(
      () => _repo(404, {
        'success': false,
        'message': 'Route not found',
      }).fetch(StatsPeriod.today),
      throwsA(
        isA<DriverStatsException>().having(
          (e) => e.message,
          'message',
          DriverStatsRepository.notAvailableYet,
        ),
      ),
    );
  });

  test('never shows raw server text', () async {
    expect(
      () => _repo(500, {
        'success': false,
        'message': 'E11000 driver_id_1',
      }).fetch(StatsPeriod.today),
      throwsA(
        isA<DriverStatsException>().having(
          (e) => e.message,
          'message',
          DriverStatsRepository.couldNotLoad,
        ),
      ),
    );
  });
}
