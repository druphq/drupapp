import 'package:equatable/equatable.dart';

/// What a person sees when the server gives no usable answer (drupapp spec
/// 0012, AC-41).
const chatErrorFallback =
    'Something went wrong with the chat. Please try again.';

/// The longest text message the server takes (AC-9).
const chatTextMaxLength = 2000;

DateTime? _date(Object? value) =>
    value == null ? null : DateTime.tryParse(value.toString())?.toLocal();

String? _text(Object? value) {
  final text = value?.toString().trim() ?? '';
  return text.isEmpty ? null : text;
}

/// One person in a chat: first name, photo and role, never a last name or a
/// phone number (AC-6).
class ChatMember extends Equatable {
  const ChatMember({
    required this.userId,
    this.firstName,
    this.photo,
    required this.role,
    this.leftAt,
  });

  final String userId;
  final String? firstName;
  final String? photo;

  /// `rider`, `sender` or `driver`.
  final String role;
  final DateTime? leftAt;

  /// The role line under the name: "Driver", "Rider" or "Sender" (AC-6).
  String get roleLabel => switch (role) {
    'driver' => 'Driver',
    'sender' => 'Sender',
    _ => 'Rider',
  };

  /// The name to show, falling back to the role line when there is none.
  String get displayName => firstName ?? roleLabel;

  factory ChatMember.fromJson(Map<String, dynamic> json) => ChatMember(
    userId: (json['userId'] ?? '').toString(),
    firstName: _text(json['firstName']),
    photo: _text(json['photo']),
    role: (json['role'] ?? 'rider').toString(),
    leftAt: _date(json['leftAt']),
  );

  Map<String, dynamic> toJson() => {
    'userId': userId,
    'firstName': firstName,
    'photo': photo,
    'role': role,
    'leftAt': leftAt?.toUtc().toIso8601String(),
  };

  @override
  List<Object?> get props => [userId, firstName, photo, role, leftAt];
}

/// A chat as the server describes it (`GET /chats/:chatId`, AC-4, AC-31).
/// Whether sending is open is worked out by the server on every read, never
/// stored as a fact on the phone.
class ChatInfo extends Equatable {
  const ChatInfo({
    required this.id,
    required this.kind,
    required this.rideId,
    this.rideType,
    this.title,
    this.photo,
    this.members = const [],
    this.sendOpen = false,
    this.closesAt,
    this.expiresAt,
  });

  final String id;

  /// `direct` or `group`.
  final String kind;
  final String rideId;
  final String? rideType;
  final String? title;
  final String? photo;
  final List<ChatMember> members;

  /// Whether this person may send right now (AC-4).
  final bool sendOpen;

  /// When sending closes, once the trip has ended; null while it is live.
  final DateTime? closesAt;

  /// When the chat and its messages are deleted (AC-7, AC-31).
  final DateTime? expiresAt;

  /// Whether the person may still send at [now]: the server said open, and
  /// the closing time, if any, has not passed.
  bool sendOpenAt(DateTime now) =>
      sendOpen && (closesAt == null || closesAt!.isAfter(now));

  /// The other person in a one to one chat, as [viewerId] sees it.
  ChatMember? otherMember(String viewerId) {
    for (final member in members) {
      if (member.userId != viewerId) return member;
    }
    return null;
  }

  factory ChatInfo.fromJson(Map<String, dynamic> json) => ChatInfo(
    id: (json['chatId'] ?? json['id'] ?? '').toString(),
    kind: (json['kind'] ?? 'direct').toString(),
    rideId: (json['rideId'] ?? '').toString(),
    rideType: _text(json['rideType']),
    title: _text(json['title']),
    photo: _text(json['photo']),
    members: [
      for (final m in (json['members'] as List?) ?? const [])
        if (m is Map) ChatMember.fromJson(Map<String, dynamic>.from(m)),
    ],
    sendOpen: json['sendOpen'] == true,
    closesAt: _date(json['closesAt']),
    expiresAt: _date(json['expiresAt']),
  );

  /// The same shape [ChatInfo.fromJson] reads, for the phone's own copy.
  Map<String, dynamic> toJson() => {
    'chatId': id,
    'kind': kind,
    'rideId': rideId,
    'rideType': rideType,
    'title': title,
    'photo': photo,
    'members': [for (final m in members) m.toJson()],
    'sendOpen': sendOpen,
    'closesAt': closesAt?.toUtc().toIso8601String(),
    'expiresAt': expiresAt?.toUtc().toIso8601String(),
  };

  @override
  List<Object?> get props => [
    id,
    kind,
    rideId,
    rideType,
    title,
    photo,
    members,
    sendOpen,
    closesAt,
    expiresAt,
  ];
}

/// Where a message stands on this phone (AC-11).
enum ChatMessageStatus {
  /// In the outbox, waiting to send: a clock icon.
  waiting,

  /// Refused by the server: red, "Not sent. Tap to retry."
  failed,

  /// Saved on the server: one tick.
  sent,
}

/// One message in a chat, from the server or waiting in the outbox.
class ChatMessage extends Equatable {
  const ChatMessage({
    this.id,
    required this.clientId,
    required this.chatId,
    this.senderId,
    required this.kind,
    this.text,
    required this.createdAt,
    this.status = ChatMessageStatus.sent,
    this.error,
  });

  /// The server's id; null while the message waits in the outbox.
  final String? id;
  final String? clientId;
  final String chatId;

  /// Null for a system notice.
  final String? senderId;

  /// `text` or `system` in this slice.
  final String kind;
  final String? text;

  /// The server's time for a saved message; the time written for one that
  /// waits. Used for date separators and the time on the bubble only, never
  /// for order (AC-10).
  final DateTime createdAt;
  final ChatMessageStatus status;

  /// The server's plain words for a refused message.
  final String? error;

  bool get isSystem => kind == 'system';

  /// A key that stays the same when a waiting message is saved.
  String get key => clientId ?? id ?? '';

  bool isMine(String viewerId) => senderId != null && senderId == viewerId;

  factory ChatMessage.fromJson(Map<String, dynamic> json) => ChatMessage(
    id: (json['id'] ?? json['_id'])?.toString(),
    clientId: _text(json['clientId']),
    chatId: (json['chatId'] ?? '').toString(),
    senderId: _text(json['senderId']),
    kind: (json['kind'] ?? 'text').toString(),
    text: json['text']?.toString(),
    createdAt: _date(json['createdAt']) ?? DateTime.now(),
  );

  @override
  List<Object?> get props => [
    id,
    clientId,
    chatId,
    senderId,
    kind,
    text,
    createdAt,
    status,
    error,
  ];
}

/// A chat event from the live socket: `chat:message` or `chat:updated`
/// (drupapp spec 0012).
class ChatSocketEvent {
  const ChatSocketEvent(this.type, this.data);

  final String type;
  final Map<String, dynamic> data;

  String? get chatId => _text(data['chatId']);
}
