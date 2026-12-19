import 'ride_api_models.dart';

enum RideHistoryFilter { upcoming, completed, cancelled }

bool _isDelivery(BookedRide r) => r.rideType == 'delivery';

/// The rides of one tab and one chip. [active] is the ride the server calls
/// active (shown first under Upcoming); [history] is everything loaded.
///
/// Upcoming holds rides that are still to happen: expired ones, whose payment
/// time ran out, are over and are listed with the cancelled ones.
List<BookedRide> filterRides({
  required List<BookedRide> history,
  required List<BookedRide> active,
  required RideHistoryFilter filter,
  required bool delivery,
}) {
  bool inTab(BookedRide r) => delivery ? _isDelivery(r) : !_isDelivery(r);
  final byCategory = history.where(inTab).toList();

  switch (filter) {
    case RideHistoryFilter.upcoming:
      final activeInTab = active.where(inTab).toList();
      final seen = activeInTab.map((r) => r.id).toSet();
      final others = byCategory.where((r) {
        final s = r.status.toLowerCase();
        return s != 'completed' &&
            s != 'cancelled' &&
            s != 'expired' &&
            !seen.contains(r.id);
      });
      return [...activeInTab, ...others];
    case RideHistoryFilter.completed:
      return byCategory.where((r) => r.status == 'completed').toList();
    case RideHistoryFilter.cancelled:
      return byCategory
          .where((r) => r.status == 'cancelled' || r.status == 'expired')
          .toList();
  }
}
