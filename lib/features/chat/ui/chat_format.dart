import 'package:intl/intl.dart';

/// Dates and times in chat, always in the phone's own time zone (drupapp spec
/// 0012, AC-31, AC-32).

bool _sameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

/// "d MMM", with the year when it is not this year.
String chatShortDate(DateTime when, DateTime now) {
  final local = when.toLocal();
  return local.year == now.year
      ? DateFormat('d MMM').format(local)
      : DateFormat('d MMM y').format(local);
}

/// A date separator: "Today", "Yesterday", then "d MMM" (AC-32).
String chatDayLabel(DateTime when, DateTime now) {
  final local = when.toLocal();
  if (_sameDay(local, now)) return 'Today';
  if (_sameDay(local, now.subtract(const Duration(days: 1)))) {
    return 'Yesterday';
  }
  return chatShortDate(local, now);
}

/// Whether two messages fall on different days, so a separator goes between.
bool chatNewDay(DateTime previous, DateTime next) =>
    !_sameDay(previous.toLocal(), next.toLocal());

/// The time on a Chats list row (AC-28): the time for today (12 or 24 hour
/// as the phone is set), "Yesterday", then "d MMM", with the year when it is
/// not this year.
String chatRowTime(DateTime when, DateTime now, {required bool use24Hour}) {
  final local = when.toLocal();
  if (_sameDay(local, now)) return chatTime(local, use24Hour: use24Hour);
  if (_sameDay(local, now.subtract(const Duration(days: 1)))) {
    return 'Yesterday';
  }
  return chatShortDate(local, now);
}

/// The time on a bubble, 12 or 24 hour as the phone is set.
String chatTime(DateTime when, {required bool use24Hour}) =>
    (use24Hour ? DateFormat.Hm() : DateFormat.jm()).format(when.toLocal());

/// The bar that replaces the composer once sending has closed (AC-31).
String chatClosedText(DateTime? expiresAt, DateTime now) => expiresAt == null
    ? 'This chat is closed.'
    : 'This chat is closed. You can read it until '
          '${chatShortDate(expiresAt, now)}.';
