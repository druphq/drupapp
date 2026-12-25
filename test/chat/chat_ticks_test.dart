import 'package:drup/features/chat/model/chat.dart';
import 'package:flutter_test/flutter_test.dart';

/// Ticks on your own messages (drupapp spec 0012, AC-20).
void main() {
  final sentAt = DateTime(2026, 12, 25, 10);

  ChatMessage mine({
    String id = 'm5',
    ChatMessageStatus status = ChatMessageStatus.sent,
  }) => ChatMessage(
    id: status == ChatMessageStatus.sent ? id : null,
    clientId: 'c-$id',
    chatId: 'c1',
    senderId: 'me',
    kind: 'text',
    text: 'hi',
    createdAt: sentAt,
    status: status,
  );

  ChatInfo chat(List<ChatMember> others) => ChatInfo(
    id: 'c1',
    kind: 'direct',
    rideId: 'r1',
    members: [
      ChatMember(userId: 'me', role: 'rider', joinedAt: DateTime(2026)),
      ...others,
    ],
  );

  ChatMember other({
    String id = 'd1',
    String? delivered,
    String? read,
    DateTime? joinedAt,
    DateTime? leftAt,
  }) => ChatMember(
    userId: id,
    role: 'driver',
    joinedAt: joinedAt ?? DateTime(2026),
    leftAt: leftAt,
    deliveredUpTo: delivered,
    readUpTo: read,
  );

  test('a clock while waiting, red when refused', () {
    expect(
      ticksFor(mine(status: ChatMessageStatus.waiting), null, 'me'),
      ChatTicks.waiting,
    );
    expect(
      ticksFor(mine(status: ChatMessageStatus.failed), null, 'me'),
      ChatTicks.failed,
    );
  });

  test('one tick once saved, two grey once delivered, blue once read', () {
    expect(ticksFor(mine(), chat([other()]), 'me'), ChatTicks.sent);
    expect(
      ticksFor(mine(), chat([other(delivered: 'm4')]), 'me'),
      ChatTicks.sent,
    );
    expect(
      ticksFor(mine(), chat([other(delivered: 'm5')]), 'me'),
      ChatTicks.delivered,
    );
    expect(
      ticksFor(mine(), chat([other(delivered: 'm9', read: 'm5')]), 'me'),
      ChatTicks.read,
    );
  });

  test('every counted member must have it', () {
    final two = chat([
      other(id: 'a', read: 'm6'),
      other(id: 'b', delivered: 'm5'),
    ]);
    expect(ticksFor(mine(), two, 'me'), ChatTicks.delivered);
  });

  test('members who joined later or left before do not count', () {
    final joinedLater = other(
      id: 'late',
      joinedAt: sentAt.add(const Duration(minutes: 1)),
    );
    final leftBefore = other(
      id: 'gone',
      leftAt: sentAt.subtract(const Duration(minutes: 1)),
    );
    expect(
      ticksFor(
        mine(),
        chat([other(read: 'm5'), joinedLater, leftBefore]),
        'me',
      ),
      ChatTicks.read,
    );
    // Nobody left to count: one tick.
    expect(
      ticksFor(mine(), chat([joinedLater, leftBefore]), 'me'),
      ChatTicks.sent,
    );
  });

  test('a member who joined in the same second still counts', () {
    // The chat opened at 10:00:00.400; the phone keeps the message's time to
    // the second, 10:00:00.000.
    final sameSecond = other(
      read: 'm5',
      joinedAt: sentAt.add(const Duration(milliseconds: 400)),
    );
    expect(ticksFor(mine(), chat([sameSecond]), 'me'), ChatTicks.read);
  });

  test('positions only move forward when merged', () {
    final member = other(delivered: 'm7', read: 'm5');
    final merged = member.withPositions(deliveredUpTo: 'm6', readUpTo: 'm6');
    expect(merged.deliveredUpTo, 'm7');
    expect(merged.readUpTo, 'm6');
  });

  test('positions and mute survive the phone copy', () {
    final info = chat([
      other(delivered: 'm7', read: 'm5'),
    ]).copyWith(muted: true);
    expect(ChatInfo.fromJson(info.toJson()), info);
  });
}
