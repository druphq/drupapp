import 'package:drup/features/drivers/model/ride_kind.dart';
import 'package:equatable/equatable.dart';

/// One in app audio call as the server describes it (spec 0009).
class CallInfo extends Equatable {
  const CallInfo({
    required this.id,
    required this.rideId,
    required this.status,
    required this.callerRole,
    required this.callerId,
    required this.calleeId,
    this.ringSecondsLeft = 0,
    this.durationSeconds,
    this.reached = false,
    this.answeredAt,
  });

  final String id;
  final String rideId;

  /// `ringing`, `active`, `ended`, `missed`, `declined`, `busy`, `cancelled` or `failed`.
  final String status;

  /// `rider` or `driver`.
  final String callerRole;
  final String callerId;
  final String calleeId;

  /// Seconds the ring has left, worked out on the server (AC-8).
  final int ringSecondsLeft;
  final int? durationSeconds;

  /// The callee's phone showed the ring, so the caller sees "Ringing…"
  /// rather than "Calling…" (AC-6).
  final bool reached;

  /// When the call was first answered; a group call's timer counts from it
  /// (drupapp spec 0010, AC-8).
  final DateTime? answeredAt;

  bool get isRinging => status == 'ringing';
  bool get isActive => status == 'active';
  bool get isFinal => !isRinging && !isActive;

  factory CallInfo.fromJson(Map<String, dynamic> json) => CallInfo(
    id: json['id'].toString(),
    rideId: (json['rideId'] ?? '').toString(),
    status: (json['status'] ?? '').toString(),
    callerRole: (json['callerRole'] ?? '').toString(),
    callerId: (json['callerId'] ?? '').toString(),
    calleeId: (json['calleeId'] ?? '').toString(),
    ringSecondsLeft: (json['ringSecondsLeft'] as num?)?.toInt() ?? 0,
    durationSeconds: (json['durationSeconds'] as num?)?.toInt(),
    reached: json['reachedAt'] != null,
    answeredAt: DateTime.tryParse(json['answeredAt']?.toString() ?? ''),
  );

  @override
  List<Object?> get props => [
    id,
    rideId,
    status,
    callerRole,
    callerId,
    calleeId,
    ringSecondsLeft,
    durationSeconds,
    reached,
    answeredAt,
  ];
}

/// How a driver names the person who booked: "Sender" on a delivery,
/// "Passenger" otherwise (spec 0009, AC-27). The server's `peer.roleLabel`
/// uses the same words.
String riderRoleLabel(Object? rideType) =>
    isDeliveryRideType(rideType) ? 'Sender' : 'Passenger';

/// Completes "so you can talk to …" (and other sentences naming the other
/// person) from a role label: "your driver", "the sender" or "your
/// passenger" (spec 0009, AC-5, AC-27). An incoming call knows only the
/// label, so the words key off it.
String otherPersonFor(String? roleLabel) => switch (roleLabel) {
  'Your driver' => 'your driver',
  'Sender' => 'the sender',
  'Shared ride call' => 'the other riders',
  _ => 'your passenger',
};

/// The other person on a call: first name, photo and a role label such as
/// "Your driver", "Passenger" or "Sender".
class CallPeer extends Equatable {
  const CallPeer({
    required this.userId,
    this.firstName,
    this.photoUrl,
    required this.roleLabel,
  });

  final String userId;
  final String? firstName;
  final String? photoUrl;
  final String roleLabel;

  /// What the call screen shows as the name.
  String get displayName =>
      (firstName == null || firstName!.trim().isEmpty) ? roleLabel : firstName!;

  /// The first letter of the first name, for when there is no photo (AC-7).
  String get initial {
    final name = firstName?.trim() ?? '';
    return name.isEmpty ? '' : name.substring(0, 1).toUpperCase();
  }

  factory CallPeer.fromJson(Map<String, dynamic> json) => CallPeer(
    userId: (json['userId'] ?? '').toString(),
    firstName: json['firstName'] as String?,
    photoUrl: json['photoUrl'] as String?,
    roleLabel: (json['roleLabel'] ?? '').toString(),
  );

  @override
  List<Object?> get props => [userId, firstName, photoUrl, roleLabel];
}

/// What starting or answering a call returns: the call, the other person, and
/// the relay credentials for WebRTC.
class CallSession {
  const CallSession({
    required this.call,
    required this.peer,
    this.iceServers = const [],
    this.joined = false,
  });

  final CallInfo call;
  final CallPeer peer;

  /// Passed to WebRTC as is: `[{urls, username, credential}]` (AC-24).
  final List<Map<String, dynamic>> iceServers;

  /// True when this start joined a call already ringing the other way (AC-14).
  final bool joined;

  factory CallSession.fromJson(Map<String, dynamic> json) => CallSession(
    call: CallInfo.fromJson(Map<String, dynamic>.from(json['call'] as Map)),
    peer: CallPeer.fromJson(Map<String, dynamic>.from(json['peer'] as Map)),
    iceServers: ((json['iceServers'] as List?) ?? const [])
        .whereType<Map>()
        .map((server) => Map<String, dynamic>.from(server))
        .toList(),
    joined: json['joined'] == true,
  );
}

/// When this ride's people may call each other in the app, worked out by the
/// server on every ride read (spec 0009, AC-3).
class CallingWindow extends Equatable {
  const CallingWindow({this.open = false, this.closesAt});

  static const closed = CallingWindow();

  final bool open;

  /// Empty while the trip is live; the closing time once it has ended.
  final DateTime? closesAt;

  /// Show the in app Call button only while this is true.
  bool isOpenAt(DateTime now) =>
      open && (closesAt == null || closesAt!.isAfter(now));

  /// Reads `calling` from a ride or passenger; anything unreadable is closed.
  static CallingWindow fromJson(Object? json) {
    if (json is! Map) return closed;
    return CallingWindow(
      open: json['open'] == true,
      closesAt: DateTime.tryParse(
        json['closesAt']?.toString() ?? '',
      )?.toLocal(),
    );
  }

  @override
  List<Object?> get props => [open, closesAt];
}

/// Missed calls on a ride this person hasn't looked at yet, counted per
/// caller, for the badges on the Call buttons (spec 0009, AC-12).
class MissedCalls extends Equatable {
  const MissedCalls([this.byCaller = const {}, this.groupCount = 0]);

  static const none = MissedCalls();

  /// Caller's user id → how many of their calls were missed.
  final Map<String, int> byCaller;

  /// This rider's unseen missed or busy group calls in their shared trip's
  /// group, for the Call group badge (drupapp spec 0010, AC-10).
  final int groupCount;

  /// The badge for calls from [callerId]. A rider's screen doesn't know its
  /// driver's user id, and only drivers call a rider on their own ride, so an
  /// empty id counts every caller.
  int countFrom(String? callerId) => (callerId == null || callerId.isEmpty)
      ? byCaller.values.fold(0, (sum, count) => sum + count)
      : byCaller[callerId] ?? 0;

  /// The callers whose calls [countFrom] counts, for clearing that badge.
  List<String> callersFor(String? callerId) =>
      (callerId == null || callerId.isEmpty)
      ? byCaller.keys.toList()
      : [if ((byCaller[callerId] ?? 0) > 0) callerId];

  MissedCalls without(Iterable<String> callerIds) => MissedCalls(
    Map.of(byCaller)..removeWhere((id, _) => callerIds.contains(id)),
    groupCount,
  );

  /// The Call group badge cleared.
  MissedCalls withoutGroup() => MissedCalls(byCaller, 0);

  /// Reads `{byCaller: [{callerId, count}]}`; anything unreadable is none.
  factory MissedCalls.fromJson(Object? json) {
    if (json is! Map) return none;
    final list = json['byCaller'];
    final group = (json['groupCount'] as num?)?.toInt() ?? 0;
    return MissedCalls({
      if (list is List)
        for (final entry in list.whereType<Map>())
          if ((entry['callerId'] ?? '').toString().isNotEmpty &&
              ((entry['count'] as num?)?.toInt() ?? 0) > 0)
            entry['callerId'].toString(): (entry['count'] as num).toInt(),
    }, group > 0 ? group : 0);
  }

  @override
  List<Object?> get props => [byCaller, groupCount];
}

/// A call event from the socket: its name (such as `call:accepted`) and data.
class CallSocketEvent {
  const CallSocketEvent(this.type, this.data);

  final String type;
  final Map<String, dynamic> data;

  String? get callId => data['callId']?.toString() ?? _nestedCallId;

  String? get _nestedCallId {
    final call = data['call'];
    return call is Map ? call['id']?.toString() : null;
  }
}
