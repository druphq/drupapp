/// What the rider sees for the state of their trip, in plain words.
enum RiderTripPhase { finding, matched, arrived, inProgress, completed, cancelled }

class RiderTripStatus {
  final RiderTripPhase phase;
  final String title;
  final String subtitle;

  const RiderTripStatus(this.phase, this.title, this.subtitle);

  bool get isFinished =>
      phase == RiderTripPhase.completed || phase == RiderTripPhase.cancelled;
}

/// Words for the ride status the server sends. Null (ride still loading) reads
/// as the quiet first step, never as a started trip.
RiderTripStatus riderTripStatus(String? status) {
  switch ((status ?? '').toLowerCase()) {
    case 'matched':
      return const RiderTripStatus(
        RiderTripPhase.matched,
        'Driver on the way',
        'Your driver is heading to your pickup.',
      );
    case 'driver_arriving':
    case 'arrived':
      return const RiderTripStatus(
        RiderTripPhase.arrived,
        'Driver has arrived',
        'Your driver is at your pickup.',
      );
    case 'in_progress':
    case 'picked_up':
      return const RiderTripStatus(
        RiderTripPhase.inProgress,
        'Trip in progress',
        'Heading to your destination.',
      );
    case 'completed':
      return const RiderTripStatus(
        RiderTripPhase.completed,
        'Trip complete',
        'Thank you for riding with Drup.',
      );
    case 'cancelled':
    case 'expired':
      return const RiderTripStatus(
        RiderTripPhase.cancelled,
        'Trip cancelled',
        'This trip is no longer active.',
      );
    default:
      return const RiderTripStatus(
        RiderTripPhase.finding,
        'Getting your trip',
        'Checking on your driver.',
      );
  }
}

/// True only while a ride or delivery is waiting for its payment: booked (or
/// the older "pending") and not paid yet. Cancelled and expired ones are not.
bool isAwaitingPayment(String status, String paymentStatus) {
  final s = status.toLowerCase();
  return (s == 'booked' || s == 'pending') &&
      paymentStatus.toLowerCase() != 'paid' &&
      paymentStatus.toLowerCase() != 'completed';
}
