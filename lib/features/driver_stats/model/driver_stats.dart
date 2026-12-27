/// The four periods My Stats can show (drupapp spec 0013, AC-4). The server
/// works out where each starts, in Lagos time.
enum StatsPeriod {
  today('today', 'Today'),
  week('week', 'This week'),
  month('month', 'This month'),
  all('all', 'All time');

  const StatsPeriod(this.apiValue, this.label);

  /// What `GET /drivers/stats?period=` expects.
  final String apiValue;

  /// The tab's title.
  final String label;
}

/// One period of a driver's stats, as `GET /drivers/stats` returns it.
class DriverStats {
  const DriverStats({
    required this.period,
    required this.earningsTotal,
    required this.tripsTotal,
  });

  final StatsPeriod period;

  /// Whole Naira earned from trips finished in the period (AC-5).
  final int earningsTotal;

  /// Trips finished in the period; a shared ride counts once (AC-8).
  final int tripsTotal;

  bool get hasTrips => tripsTotal > 0;

  factory DriverStats.fromJson(Map<String, dynamic> json, StatsPeriod period) {
    int whole(Object? value) => value is num ? value.round() : 0;
    final earnings = json['earnings'];
    final trips = json['trips'];
    return DriverStats(
      period: period,
      earningsTotal: whole(earnings is Map ? earnings['total'] : null),
      tripsTotal: whole(trips is Map ? trips['total'] : null),
    );
  }
}
