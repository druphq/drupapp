import 'package:drup/utils/api_time.dart';
import 'package:flutter_test/flutter_test.dart';

/// Driver screens format times from the API straight away. The API sends UTC,
/// so a 9:12 PM Lagos pickup showed as 8:12 PM on the ride request screen.
void main() {
  // 22 Dec 2026, 9:12 PM in Lagos.
  const scheduled = '2026-12-22T20:12:00.000Z';
  final instant = DateTime.utc(2026, 12, 22, 20, 12);

  test('parseApiTime returns local time for the same moment', () {
    final time = parseApiTime(scheduled)!;
    expect(time.isUtc, isFalse);
    expect(time.isAtSameMomentAs(instant), isTrue);
    expect(time, instant.toLocal());
  });

  test('parseApiTime returns null when there is nothing to read', () {
    expect(parseApiTime(null), isNull);
    expect(parseApiTime('not a date'), isNull);
  });
}
