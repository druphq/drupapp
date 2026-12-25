import 'package:drup/features/chat/ui/chat_format.dart';
import 'package:flutter_test/flutter_test.dart';

/// Dates in chat use the phone's own time zone (drupapp spec 0012, AC-31,
/// AC-32).
void main() {
  final now = DateTime(2026, 12, 25, 15);

  test('separators read Today, Yesterday, then d MMM', () {
    expect(chatDayLabel(DateTime(2026, 12, 25, 1), now), 'Today');
    expect(chatDayLabel(DateTime(2026, 12, 24, 23, 59), now), 'Yesterday');
    expect(chatDayLabel(DateTime(2026, 12, 20), now), '20 Dec');
  });

  test('a date from another year carries the year', () {
    expect(chatDayLabel(DateTime(2025, 12, 31), now), '31 Dec 2025');
  });

  test('a new day starts a separator', () {
    expect(
      chatNewDay(DateTime(2026, 12, 24, 23, 59), DateTime(2026, 12, 25)),
      isTrue,
    );
    expect(
      chatNewDay(DateTime(2026, 12, 25, 1), DateTime(2026, 12, 25, 23)),
      isFalse,
    );
  });

  test('bubble times follow the 12 or 24 hour setting', () {
    final when = DateTime(2026, 12, 25, 14, 5);
    expect(chatTime(when, use24Hour: true), '14:05');
    expect(chatTime(when, use24Hour: false), '2:05\u202fPM');
  });

  test('the closed bar names the day the chat is deleted', () {
    expect(
      chatClosedText(DateTime(2027, 1, 24, 10), DateTime(2027, 1, 2)),
      'This chat is closed. You can read it until 24 Jan.',
    );
    expect(chatClosedText(null, now), 'This chat is closed.');
  });

  test('Chats list row times: the time today, Yesterday, then d MMM, with '
      'the year when not this year (AC-28)', () {
    final today = DateTime(2026, 12, 25, 18);
    expect(
      chatRowTime(DateTime(2026, 12, 25, 9, 7), today, use24Hour: true),
      '09:07',
    );
    expect(
      chatRowTime(DateTime(2026, 12, 25, 21, 7), today, use24Hour: false),
      '9:07\u202fPM',
    );
    expect(
      chatRowTime(DateTime(2026, 12, 24, 23), today, use24Hour: true),
      'Yesterday',
    );
    expect(chatRowTime(DateTime(2026, 12, 2), today, use24Hour: true), '2 Dec');
    expect(
      chatRowTime(DateTime(2025, 12, 30), today, use24Hour: true),
      '30 Dec 2025',
    );
  });
}
