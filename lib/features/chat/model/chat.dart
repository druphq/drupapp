import 'package:equatable/equatable.dart';
import 'package:flutter/widgets.dart' show StringCharacters;

/// What a person sees when the server gives no usable answer (drupapp spec
/// 0012, AC-41).
const chatErrorFallback =
    'Something went wrong with the chat. Please try again.';

/// The longest text message the server takes (AC-9).
const chatTextMaxLength = 2000;

/// The longest photo or video caption the server takes (AC-14, AC-16).
const chatCaptionMaxLength = 1000;

/// What a location pin is called when the phone found no address (AC-17).
const chatLocationFallbackLabel = 'Shared location';

/// The line a list or a quote shows for a message: its text, a photo's or
/// video's caption after its icon, or the kind's label (AC-26, AC-28).
String chatPreviewLine(String kind, String? text) {
  final words = text?.trim() ?? '';
  switch (kind) {
    case 'photo':
      return words.isEmpty ? '📷 Photo' : '📷 $words';
    case 'voice':
      // The list's last message carries no length, so none is shown here.
      return '🎤 Voice note';
    case 'video':
      return words.isEmpty ? '🎥 Video' : '🎥 $words';
    case 'location':
      return '📍 Location';
    default:
      return words;
  }
}

DateTime? _date(Object? value) =>
    value == null ? null : DateTime.tryParse(value.toString())?.toLocal();

String? _text(Object? value) {
  final text = value?.toString().trim() ?? '';
  return text.isEmpty ? null : text;
}

/// A list of ids (members named with @, AC-35), skipping anything empty.
List<String> chatIdList(Object? value) => [
  for (final id in (value is List ? value : const []))
    if (_text(id) case final text?) text,
];

/// One person in a chat: first name, photo and role, never a last name or a
/// phone number (AC-6).
class ChatMember extends Equatable {
  const ChatMember({
    required this.userId,
    this.firstName,
    this.photo,
    required this.role,
    this.joinedAt,
    this.leftAt,
    this.deliveredUpTo,
    this.readUpTo,
  });

  final String userId;
  final String? firstName;
  final String? photo;

  /// `rider`, `sender` or `driver`.
  final String role;
  final DateTime? joinedAt;
  final DateTime? leftAt;

  /// The newest message id their phones have, and have shown on screen
  /// (AC-20). Message ids sort as text in time order.
  final String? deliveredUpTo;
  final String? readUpTo;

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
    joinedAt: _date(json['joinedAt']),
    leftAt: _date(json['leftAt']),
    deliveredUpTo: _text(json['deliveredUpTo']),
    readUpTo: _text(json['readUpTo']),
  );

  /// The same member with positions moved forward, never back (AC-20).
  ChatMember withPositions({String? deliveredUpTo, String? readUpTo}) =>
      ChatMember(
        userId: userId,
        firstName: firstName,
        photo: photo,
        role: role,
        joinedAt: joinedAt,
        leftAt: leftAt,
        deliveredUpTo: _later(this.deliveredUpTo, deliveredUpTo),
        readUpTo: _later(this.readUpTo, readUpTo),
      );

  Map<String, dynamic> toJson() => {
    'userId': userId,
    'firstName': firstName,
    'photo': photo,
    'role': role,
    'joinedAt': joinedAt?.toUtc().toIso8601String(),
    'leftAt': leftAt?.toUtc().toIso8601String(),
    'deliveredUpTo': deliveredUpTo,
    'readUpTo': readUpTo,
  };

  @override
  List<Object?> get props => [
    userId,
    firstName,
    photo,
    role,
    joinedAt,
    leftAt,
    deliveredUpTo,
    readUpTo,
  ];
}

/// The call a chat's Call icon may start (AC-30): the same one the ride's own
/// Call button starts. The server sends it only while calling is open.
class ChatCall extends Equatable {
  const ChatCall({required this.kind, required this.rideId, this.calleeId});

  /// `direct` (a spec 0009 call) or `group` (a spec 0010 group call).
  final String kind;

  /// The ride the call is placed on: the rider's own ride, or the ride the
  /// driver drives (the host ride on a shared trip).
  final String rideId;

  /// Who a direct call rings.
  final String? calleeId;

  bool get isGroup => kind == 'group';

  static ChatCall? fromJson(Object? json) {
    if (json is! Map) return null;
    final rideId = _text(json['rideId']);
    if (rideId == null) return null;
    return ChatCall(
      kind: (json['kind'] ?? 'direct').toString(),
      rideId: rideId,
      calleeId: _text(json['calleeId']),
    );
  }

  Map<String, dynamic> toJson() => {
    'kind': kind,
    'rideId': rideId,
    'calleeId': calleeId,
  };

  @override
  List<Object?> get props => [kind, rideId, calleeId];
}

/// The short copy of a chat's last message for the Chats list (AC-28).
class ChatLastMessage extends Equatable {
  const ChatLastMessage({
    this.id,
    required this.kind,
    this.text,
    this.senderId,
    this.senderName,
  });

  /// The message's id, for the ticks on your own last message.
  final String? id;
  final String kind;
  final String? text;
  final String? senderId;
  final String? senderName;

  static ChatLastMessage? fromJson(Object? json) {
    if (json is! Map) return null;
    return ChatLastMessage(
      id: _text(json['id']),
      kind: (json['kind'] ?? 'text').toString(),
      text: json['text']?.toString(),
      senderId: _text(json['senderId']),
      senderName: _text(json['senderName']),
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'kind': kind,
    'text': text,
    'senderId': senderId,
    'senderName': senderName,
  };

  @override
  List<Object?> get props => [id, kind, text, senderId, senderName];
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
    this.muted = false,
    this.lastMessage,
    this.lastMessageAt,
    this.unreadCount = 0,
    this.call,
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

  /// Whether this person muted the chat's pushes (AC-27).
  final bool muted;

  /// The last message and when it was sent, for the Chats list (AC-28).
  final ChatLastMessage? lastMessage;
  final DateTime? lastMessageAt;

  /// Messages from others this person hasn't read; the server stops at 100.
  /// Only the Chats list and `rideIds` reads carry it (AC-28, AC-29).
  final int unreadCount;

  /// What the Call icon may start; null while calling is closed (AC-30).
  final ChatCall? call;

  ChatInfo copyWith({List<ChatMember>? members, bool? muted}) => ChatInfo(
    id: id,
    kind: kind,
    rideId: rideId,
    rideType: rideType,
    title: title,
    photo: photo,
    members: members ?? this.members,
    sendOpen: sendOpen,
    closesAt: closesAt,
    expiresAt: expiresAt,
    muted: muted ?? this.muted,
    lastMessage: lastMessage,
    lastMessageAt: lastMessageAt,
    unreadCount: unreadCount,
    call: call,
  );

  /// A shared trip's group chat (AC-3).
  bool get isGroup => kind == 'group';

  /// The members who haven't left (AC-33), the ones `@` can name (AC-35).
  List<ChatMember> get currentMembers => [
    for (final m in members)
      if (m.leftAt == null) m,
  ];

  /// A member by id, or null.
  ChatMember? memberById(String? userId) {
    for (final m in members) {
      if (m.userId == userId) return m;
    }
    return null;
  }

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
    muted: json['muted'] == true,
    lastMessage: ChatLastMessage.fromJson(json['lastMessage']),
    lastMessageAt: _date(json['lastMessageAt']),
    unreadCount: (json['unreadCount'] as num?)?.toInt() ?? 0,
    call: ChatCall.fromJson(json['call']),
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
    'muted': muted,
    'lastMessage': lastMessage?.toJson(),
    'lastMessageAt': lastMessageAt?.toUtc().toIso8601String(),
    'unreadCount': unreadCount,
    'call': call?.toJson(),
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
    muted,
    lastMessage,
    lastMessageAt,
    unreadCount,
    call,
  ];
}

/// The later of two message ids (ids sort as text in time order).
String? _later(String? a, String? b) {
  if (a == null) return b;
  if (b == null) return a;
  return a.compareTo(b) >= 0 ? a : b;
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

/// The ticks on your own message (AC-20).
enum ChatTicks {
  /// A clock: still waiting to send.
  waiting,

  /// Red: refused.
  failed,

  /// One grey tick: saved on the server.
  sent,

  /// Two grey ticks: on every other member's phone.
  delivered,

  /// Two blue ticks: every other member has seen it.
  read,
}

/// The ticks for [message] as [viewerId] sees them in [chat] (AC-20). The
/// members who count are the others who were in the chat when it was sent:
/// joined at or before it and not left before it. With none of them left,
/// the message keeps one tick.
ChatTicks ticksFor(ChatMessage message, ChatInfo? chat, String viewerId) {
  switch (message.status) {
    case ChatMessageStatus.waiting:
      return ChatTicks.waiting;
    case ChatMessageStatus.failed:
      return ChatTicks.failed;
    case ChatMessageStatus.sent:
      break;
  }
  final id = message.id;
  if (id == null || chat == null) return ChatTicks.sent;
  // Whole seconds: the phone keeps a saved message's time to the second.
  int seconds(DateTime d) => d.millisecondsSinceEpoch ~/ 1000;
  final sentAt = seconds(message.createdAt);
  final counted = [
    for (final m in chat.members)
      if (m.userId != viewerId &&
          (m.joinedAt == null || seconds(m.joinedAt!) <= sentAt) &&
          (m.leftAt == null || seconds(m.leftAt!) >= sentAt))
        m,
  ];
  if (counted.isEmpty) return ChatTicks.sent;
  bool reached(String? upTo) => upTo != null && upTo.compareTo(id) >= 0;
  if (counted.every((m) => reached(m.readUpTo))) return ChatTicks.read;
  if (counted.every((m) => reached(m.deliveredUpTo) || reached(m.readUpTo))) {
    return ChatTicks.delivered;
  }
  return ChatTicks.sent;
}

int? _int(Object? value) =>
    value is num ? value.toInt() : int.tryParse(value?.toString() ?? '');

double? _double(Object? value) =>
    value is num ? value.toDouble() : double.tryParse(value?.toString() ?? '');

/// A message's file (AC-18, AC-19): links that work for an hour from the
/// server, or, while it waits to send, the photo, voice note or video on
/// this phone.
class ChatMedia extends Equatable {
  const ChatMedia({
    this.url,
    this.thumbUrl,
    this.expiresAt,
    this.format,
    this.width,
    this.height,
    this.localPath,
    this.thumbPath,
    this.durationMs,
    this.waveform = const [],
  });

  /// The one hour download link; null while waiting to send.
  final String? url;

  /// A video's preview image link, good for the same hour (AC-16).
  final String? thumbUrl;
  final DateTime? expiresAt;

  /// The stored format, such as `jpg`; names the file in the phone's cache.
  final String? format;
  final int? width;
  final int? height;

  /// The file on this phone while it waits to send.
  final String? localPath;

  /// A waiting video's preview image on this phone (AC-16).
  final String? thumbPath;

  /// A voice note's or video's length (AC-15, AC-16).
  final int? durationMs;

  /// A voice note's loudness over time, up to 48 values from 0 to 1 (AC-15).
  final List<double> waveform;

  /// Width over height, for a placeholder of the right shape.
  double? get aspectRatio {
    final w = width, h = height;
    if (w == null || h == null || w <= 0 || h <= 0) return null;
    return w / h;
  }

  static ChatMedia? fromJson(Object? json) {
    if (json is! Map) return null;
    return ChatMedia(
      url: _text(json['url']),
      thumbUrl: _text(json['thumbUrl']),
      expiresAt: _date(json['expiresAt']),
      format: _text(json['format']),
      width: _int(json['width']),
      height: _int(json['height']),
      localPath: _text(json['localPath']),
      thumbPath: _text(json['thumbPath']),
      durationMs: _int(json['durationMs']),
      waveform: chatWaveform(json['waveform']),
    );
  }

  Map<String, dynamic> toJson() => {
    'url': url,
    'thumbUrl': ?thumbUrl,
    'expiresAt': expiresAt?.toUtc().toIso8601String(),
    'format': format,
    'width': width,
    'height': height,
    'localPath': localPath,
    'thumbPath': ?thumbPath,
    'durationMs': durationMs,
    if (waveform.isNotEmpty) 'waveform': waveform,
  };

  @override
  List<Object?> get props => [
    url,
    thumbUrl,
    expiresAt,
    format,
    width,
    height,
    localPath,
    thumbPath,
    durationMs,
    waveform,
  ];
}

/// Fresh one hour links for a message's file and, for a video, its preview
/// image (AC-19).
typedef ChatMediaLinks = ({String? url, String? thumbUrl});

/// The most values a voice note's waveform holds (AC-15).
const chatWaveformMax = 48;

/// A waveform from JSON: numbers clamped to 0..1, at most 48; anything else
/// gives an empty one, and the bubble draws a flat line.
List<double> chatWaveform(Object? json) {
  if (json is! List) return const [];
  return [
    for (final v in json.take(chatWaveformMax))
      if (_double(v) case final n?) n.clamp(0.0, 1.0),
  ];
}

/// A location pin (AC-17).
class ChatLocation extends Equatable {
  const ChatLocation({
    required this.lat,
    required this.lng,
    required this.label,
  });

  final double lat;
  final double lng;
  final String label;

  static ChatLocation? fromJson(Object? json) {
    if (json is! Map) return null;
    final lat = _double(json['lat']);
    final lng = _double(json['lng']);
    if (lat == null || lng == null) return null;
    return ChatLocation(
      lat: lat,
      lng: lng,
      label: _text(json['label']) ?? chatLocationFallbackLabel,
    );
  }

  Map<String, dynamic> toJson() => {'lat': lat, 'lng': lng, 'label': label};

  @override
  List<Object?> get props => [lat, lng, label];
}

/// The six reactions, in the order the long press menu shows them (AC-23).
/// They must match the server's list exactly: ❤️ is U+2764 with U+FE0F.
const chatReactions = ['👍', '❤️', '😂', '😮', '😢', '🙏'];

/// A copy of the message a reply quotes, taken when the reply is saved
/// (AC-22). [text] is already masked for this viewer unless they wrote the
/// quoted message (AC-25); null for a voice note or location.
class ChatReplyTo extends Equatable {
  const ChatReplyTo({
    required this.messageId,
    this.senderId,
    this.senderName,
    required this.kind,
    this.text,
  });

  /// The quoted message's server id.
  final String messageId;
  final String? senderId;
  final String? senderName;
  final String kind;
  final String? text;

  /// The longest quote the server keeps (AC-22).
  static const textMax = 200;

  /// The quote of [message], for the bar above the composer and the waiting
  /// bubble; null when it can't be quoted (waiting, or a system notice).
  static ChatReplyTo? of(ChatMessage message, {String? senderName}) {
    final id = message.id;
    if (id == null || message.isSystem) return null;
    final hasText = const {'text', 'photo', 'video'}.contains(message.kind);
    final chars = (message.text ?? '').characters;
    return ChatReplyTo(
      messageId: id,
      senderId: message.senderId,
      senderName: senderName,
      kind: message.kind,
      text: hasText && chars.isNotEmpty ? chars.take(textMax).toString() : null,
    );
  }

  static ChatReplyTo? fromJson(Object? json) {
    if (json is! Map) return null;
    final id = _text(json['messageId']);
    if (id == null) return null;
    return ChatReplyTo(
      messageId: id,
      senderId: _text(json['senderId']),
      senderName: _text(json['senderName']),
      kind: (json['kind'] ?? 'text').toString(),
      text: json['text']?.toString(),
    );
  }

  Map<String, dynamic> toJson() => {
    'messageId': messageId,
    'senderId': senderId,
    'senderName': senderName,
    'kind': kind,
    'text': text,
  };

  @override
  List<Object?> get props => [messageId, senderId, senderName, kind, text];
}

/// One person's reaction to a message (AC-23).
class ChatReaction extends Equatable {
  const ChatReaction({required this.userId, required this.emoji});

  final String userId;
  final String emoji;

  Map<String, dynamic> toJson() => {'userId': userId, 'emoji': emoji};

  @override
  List<Object?> get props => [userId, emoji];
}

/// Reactions from JSON, one per person, only the six (AC-23).
List<ChatReaction> chatReactionsFrom(Object? json) {
  if (json is! List) return const [];
  final seen = <String>{};
  return [
    for (final r in json)
      if (r is Map)
        if (_text(r['userId']) case final userId?)
          if (chatReactions.contains(r['emoji']) && seen.add(userId))
            ChatReaction(userId: userId, emoji: r['emoji'] as String),
  ];
}

/// Each reaction with how many people picked it, in the menu's order
/// (AC-23).
List<({String emoji, int count})> chatReactionCounts(
  List<ChatReaction> reactions,
) => [
  for (final emoji in chatReactions)
    if (reactions.where((r) => r.emoji == emoji).length case final n when n > 0)
      (emoji: emoji, count: n),
];

/// One message in a chat, from the server or waiting in the outbox.
class ChatMessage extends Equatable {
  const ChatMessage({
    this.id,
    required this.clientId,
    required this.chatId,
    this.senderId,
    required this.kind,
    this.text,
    this.media,
    this.location,
    required this.createdAt,
    this.status = ChatMessageStatus.sent,
    this.error,
    this.replyTo,
    this.reactions = const [],
    this.mentions = const [],
  });

  /// The server's id; null while the message waits in the outbox.
  final String? id;
  final String? clientId;
  final String chatId;

  /// Null for a system notice.
  final String? senderId;

  /// `text`, `photo`, `voice`, `location` or `system`.
  final String kind;

  /// The text, a notice, or a photo's caption.
  final String? text;
  final ChatMedia? media;
  final ChatLocation? location;

  /// The server's time for a saved message; the time written for one that
  /// waits. Used for date separators and the time on the bubble only, never
  /// for order (AC-10).
  final DateTime createdAt;
  final ChatMessageStatus status;

  /// The server's plain words for a refused message.
  final String? error;

  /// The message this one replies to (AC-22).
  final ChatReplyTo? replyTo;

  /// One reaction per person (AC-23).
  final List<ChatReaction> reactions;

  /// Group only: the members named with @, whose names are highlighted
  /// (AC-35).
  final List<String> mentions;

  /// [viewerId]'s own reaction, if any.
  String? reactionOf(String viewerId) {
    for (final r in reactions) {
      if (r.userId == viewerId) return r.emoji;
    }
    return null;
  }

  /// The same message with its reactions replaced.
  ChatMessage withReactions(List<ChatReaction> reactions) => ChatMessage(
    id: id,
    clientId: clientId,
    chatId: chatId,
    senderId: senderId,
    kind: kind,
    text: text,
    media: media,
    location: location,
    createdAt: createdAt,
    status: status,
    error: error,
    replyTo: replyTo,
    reactions: reactions,
    mentions: mentions,
  );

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
    media: ChatMedia.fromJson(json['media']),
    location: ChatLocation.fromJson(json['location']),
    createdAt: _date(json['createdAt']) ?? DateTime.now(),
    replyTo: ChatReplyTo.fromJson(json['replyTo']),
    reactions: chatReactionsFrom(json['reactions']),
    mentions: chatIdList(json['mentions']),
  );

  /// The media, location, quote and mentions as the phone keeps them beside
  /// a message. Reactions change, so they are kept apart.
  Map<String, dynamic>? get extraJson =>
      media == null && location == null && replyTo == null && mentions.isEmpty
      ? null
      : {
          if (media != null) 'media': media!.toJson(),
          if (location != null) 'location': location!.toJson(),
          if (replyTo != null) 'replyTo': replyTo!.toJson(),
          if (mentions.isNotEmpty) 'mentions': mentions,
        };

  @override
  List<Object?> get props => [
    id,
    clientId,
    chatId,
    senderId,
    kind,
    text,
    media,
    location,
    createdAt,
    status,
    error,
    replyTo,
    reactions,
    mentions,
  ];
}

/// A chat event from the live socket: `chat:message`, `chat:reaction` or
/// `chat:updated`
/// (drupapp spec 0012).
class ChatSocketEvent {
  const ChatSocketEvent(this.type, this.data);

  final String type;
  final Map<String, dynamic> data;

  String? get chatId => _text(data['chatId']);
}

/// Someone else in a chat is typing or recording (AC-21).
class ChatTyping {
  const ChatTyping({
    required this.chatId,
    required this.userId,
    this.firstName,
    required this.state,
  });

  final String chatId;
  final String userId;
  final String? firstName;

  /// `typing`, `recording` or `idle`.
  final String state;

  bool get isIdle => state == 'idle';

  static ChatTyping? fromJson(Map<String, dynamic> json) {
    final chatId = _text(json['chatId']);
    final userId = _text(json['userId']);
    final state = _text(json['state']);
    if (chatId == null || userId == null || state == null) return null;
    return ChatTyping(
      chatId: chatId,
      userId: userId,
      firstName: _text(json['firstName']),
      state: state,
    );
  }
}
