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

/// One bar of the earnings chart: a Lagos day, or a month on All time (AC-6).
class EarningsBar {
  const EarningsBar({
    required this.start,
    required this.label,
    required this.amount,
  });

  /// When the bar's day or month starts (Lagos midnight, as a UTC instant).
  final DateTime start;

  /// The axis label the server chose: `Mon`, `15` or `Jan`.
  final String label;

  /// Whole Naira earned in the bar.
  final int amount;

  /// The bar's own date in Lagos (UTC+1 all year), for the tooltip.
  DateTime get lagosDate => start.toUtc().add(const Duration(hours: 1));
}

/// A rider's review of the driver: stars, comment and date, never who wrote
/// it (AC-14).
class DriverReview {
  const DriverReview({required this.rating, this.comment, this.ratedAt});

  final int rating;
  final String? comment;
  final DateTime? ratedAt;
}

/// One period of a driver's stats, as `GET /drivers/stats` returns it.
class DriverStats {
  const DriverStats({
    required this.period,
    required this.earningsTotal,
    required this.tripsTotal,
    this.bars = const [],
    this.pendingPayout = 0,
    this.rides = 0,
    this.deliveries = 0,
    this.distanceMeters = 0,
    this.durationSeconds = 0,
    this.ratingAverage = 0,
    this.ratingCount = 0,
    this.reviews = const [],
    this.offersAccepted = 0,
    this.offersDeclined = 0,
    this.offersMissed = 0,
    this.acceptanceRate,
    this.cancelled = 0,
    this.cancellationRate,
  });

  final StatsPeriod period;

  /// Whole Naira earned from trips finished in the period (AC-5).
  final int earningsTotal;

  /// Trips finished in the period; a shared ride counts once (AC-8).
  final int tripsTotal;

  /// Empty for Today, which has no chart.
  final List<EarningsBar> bars;

  /// Whole Naira not yet paid to the driver's bank, whatever the period (AC-7).
  final int pendingPayout;

  /// The trips split (AC-8): rides, and deliveries (`rideType: delivery`).
  final int rides;
  final int deliveries;

  /// About how far: the booked route distances added up (AC-9).
  final int distanceMeters;

  /// Time on trips, start to finish (AC-9).
  final int durationSeconds;

  /// The all time rating riders see, the same on every tab (AC-13).
  final double ratingAverage;
  final int ratingCount;

  /// The newest reviews, at most 5 (AC-14).
  final List<DriverReview> reviews;

  /// Ride offers in the period (AC-10): answered yes, answered no, or left to run out.
  final int offersAccepted;
  final int offersDeclined;
  final int offersMissed;

  /// Whole percent accepted, null when there were no counted offers.
  final int? acceptanceRate;

  bool get hasTrips => tripsTotal > 0;

  /// Times the driver handed a ride back in the period (AC-12).
  final int cancelled;

  /// Whole percent of cancels over finished trips plus cancels, null with neither.
  final int? cancellationRate;

  bool get hasTripsOrCancels => tripsTotal + cancelled > 0;

  bool get hasOffers => offersAccepted + offersDeclined + offersMissed > 0;

  factory DriverStats.fromJson(Map<String, dynamic> json, StatsPeriod period) {
    int whole(Object? value) => value is num ? value.round() : 0;
    final earnings = json['earnings'];
    final trips = json['trips'];
    final rawBars = earnings is Map ? earnings['bars'] : null;
    final rating = json['rating'];
    final rawReviews = json['reviews'];
    final acceptance = json['acceptance'];
    final cancellation = json['cancellation'];
    return DriverStats(
      period: period,
      earningsTotal: whole(earnings is Map ? earnings['total'] : null),
      tripsTotal: whole(trips is Map ? trips['total'] : null),
      pendingPayout: whole(json['pendingPayout']),
      rides: whole(trips is Map ? trips['rides'] : null),
      deliveries: whole(trips is Map ? trips['deliveries'] : null),
      distanceMeters: whole(trips is Map ? trips['distanceMeters'] : null),
      durationSeconds: whole(trips is Map ? trips['durationSeconds'] : null),
      ratingAverage: rating is Map && rating['average'] is num
          ? (rating['average'] as num).toDouble()
          : 0,
      ratingCount: whole(rating is Map ? rating['count'] : null),
      offersAccepted: whole(acceptance is Map ? acceptance['accepted'] : null),
      offersDeclined: whole(acceptance is Map ? acceptance['declined'] : null),
      offersMissed: whole(acceptance is Map ? acceptance['missed'] : null),
      acceptanceRate: acceptance is Map && acceptance['rate'] is num
          ? (acceptance['rate'] as num).round().clamp(0, 100)
          : null,
      cancelled: whole(cancellation is Map ? cancellation['cancelled'] : null),
      cancellationRate: cancellation is Map && cancellation['rate'] is num
          ? (cancellation['rate'] as num).round().clamp(0, 100)
          : null,
      reviews: [
        if (rawReviews is List)
          for (final review in rawReviews)
            if (review is Map && review['rating'] is num)
              DriverReview(
                rating: whole(review['rating']).clamp(1, 5),
                comment:
                    (review['comment'] as String?)?.trim().isNotEmpty == true
                    ? (review['comment'] as String).trim()
                    : null,
                ratedAt: DateTime.tryParse('${review['ratedAt']}')?.toLocal(),
              ),
      ],
      bars: [
        if (rawBars is List)
          for (final bar in rawBars)
            if (bar is Map && DateTime.tryParse('${bar['start']}') != null)
              EarningsBar(
                start: DateTime.parse('${bar['start']}'),
                label: '${bar['label'] ?? ''}',
                amount: whole(bar['amount']),
              ),
      ],
    );
  }
}
