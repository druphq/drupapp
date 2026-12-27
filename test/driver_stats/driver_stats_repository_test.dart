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
        'earnings': {
          'total': 40000,
          'bars': [
            {'start': '2026-12-27T23:00:00.000Z', 'label': 'Mon', 'amount': 0},
            {
              'start': '2026-12-28T23:00:00.000Z',
              'label': 'Tue',
              'amount': 2000,
            },
          ],
        },
        'trips': {
          'total': 9,
          'rides': 7,
          'deliveries': 2,
          'distanceMeters': 42500,
          'durationSeconds': 9000,
        },
        'pendingPayout': 7300,
        'rating': {'average': 4.7, 'count': 3},
        'acceptance': {'accepted': 8, 'declined': 1, 'missed': 1, 'rate': 80},
        'cancellation': {'cancelled': 1, 'rate': 10},
        'reviews': [
          {
            'rating': 5,
            'comment': '  Great  ',
            'ratedAt': '2026-12-24T10:00:00.000Z',
          },
          {'rating': 4, 'comment': '', 'ratedAt': null},
        ],
      },
    }).fetch(StatsPeriod.week);

    expect(stats.period, StatsPeriod.week);
    expect(stats.earningsTotal, 40000);
    expect(stats.tripsTotal, 9);
    expect(stats.rides, 7);
    expect(stats.deliveries, 2);
    expect(stats.distanceMeters, 42500);
    expect(stats.durationSeconds, 9000);
    expect(stats.pendingPayout, 7300);
    expect(stats.ratingAverage, 4.7);
    expect(stats.ratingCount, 3);
    expect(stats.offersAccepted, 8);
    expect(stats.offersDeclined, 1);
    expect(stats.offersMissed, 1);
    expect(stats.acceptanceRate, 80);
    expect(stats.hasOffers, isTrue);
    expect(stats.cancelled, 1);
    expect(stats.cancellationRate, 10);
    expect(stats.reviews.first.comment, 'Great');
    expect(stats.reviews.last.comment, isNull);
    expect(stats.reviews.last.ratedAt, isNull);
    expect(stats.bars.map((b) => b.label), ['Mon', 'Tue']);
    expect(stats.bars[1].amount, 2000);
    expect(stats.bars[1].lagosDate.day, 29);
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
