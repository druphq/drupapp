import 'package:drup/features/passenger/model/schedule_rules.dart';
import 'package:flutter_test/flutter_test.dart';

/// A ride can be booked from 5 minutes ahead. The app only allowed tomorrow
/// onwards, so a same day ride could not be booked at all.
void main() {
  final now = DateTime(2026, 12, 18, 14, 0);

  test('a pickup later today is allowed', () {
    expect(schedulePickupProblem(DateTime(2026, 12, 18, 14, 5), now: now), isNull);
    expect(schedulePickupProblem(DateTime(2026, 12, 18, 18, 30), now: now), isNull);
  });

  test('a pickup under 5 minutes away is refused in plain words', () {
    expect(
      schedulePickupProblem(DateTime(2026, 12, 18, 14, 4), now: now),
      'Pick a time at least 5 minutes from now.',
    );
    expect(
      schedulePickupProblem(DateTime(2026, 12, 18, 13, 30), now: now),
      isNotNull,
    );
  });
}
