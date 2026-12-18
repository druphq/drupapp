/// How soon a scheduled ride can start. The server checks the same rule.
const minScheduleLead = Duration(minutes: 5);

/// How far ahead the date picker goes. The server allows up to 7 days.
const maxScheduleDays = 6;

/// Plain words for why [pickup] cannot be booked, or null when it can.
String? schedulePickupProblem(DateTime pickup, {DateTime? now}) {
  final earliest = (now ?? DateTime.now()).add(minScheduleLead);
  if (pickup.isBefore(earliest)) {
    return 'Pick a time at least ${minScheduleLead.inMinutes} minutes from now.';
  }
  return null;
}
