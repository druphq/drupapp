import 'package:drup/features/calls/model/call.dart';
import 'package:equatable/equatable.dart';

/// The role line on a group call's ring and screen (drupapp spec 0010, AC-6).
const groupCallRoleLabel = 'Shared ride call';

/// One rider of a shared trip, as another rider may see them: first name and
/// photo only (drupapp spec 0010, AC-3).
class GroupRider extends Equatable {
  const GroupRider({
    required this.userId,
    this.firstName,
    this.photoUrl,
    this.isYou = false,
  });

  final String userId;
  final String? firstName;
  final String? photoUrl;
  final bool isYou;

  String get displayName =>
      (firstName ?? '').trim().isEmpty ? 'Rider' : firstName!.trim();

  /// The first letter of the first name, for a photo that isn't there.
  String get initial => displayName.substring(0, 1).toUpperCase();

  factory GroupRider.fromJson(Map<String, dynamic> json) => GroupRider(
    userId: json['userId']?.toString() ?? '',
    firstName: json['firstName'] as String?,
    photoUrl: json['photoUrl'] as String?,
    isYou: json['isYou'] == true,
  );

  @override
  List<Object?> get props => [userId, firstName, photoUrl, isYou];
}

/// The group's call that is live now, on a ride read (drupapp spec 0010).
class LiveGroupCall extends Equatable {
  const LiveGroupCall({required this.id, this.inCall = const []});

  final String id;
  final List<String> inCall;

  factory LiveGroupCall.fromJson(Map<String, dynamic> json) => LiveGroupCall(
    id: json['id']?.toString() ?? '',
    inCall: ((json['inCall'] as List?) ?? const [])
        .map((id) => id.toString())
        .toList(),
  );

  @override
  List<Object?> get props => [id, inCall];
}

/// The riders a rider shares this trip with, from the ride read's `group`
/// (drupapp spec 0010, AC-2, AC-4). Absent when there is no group for them.
class RideGroup extends Equatable {
  const RideGroup({
    required this.id,
    required this.members,
    this.calling = CallingWindow.closed,
    this.liveCall,
  });

  /// The host ride id.
  final String id;
  final List<GroupRider> members;
  final CallingWindow calling;
  final LiveGroupCall? liveCall;

  /// Everyone but the rider looking.
  List<GroupRider> get others => members.where((m) => !m.isYou).toList();

  /// Reads `group`; null for anything unreadable or with nobody else in it.
  static RideGroup? fromJson(Object? json) {
    if (json is! Map) return null;
    final members = ((json['members'] as List?) ?? const [])
        .whereType<Map>()
        .map((m) => GroupRider.fromJson(Map<String, dynamic>.from(m)))
        .where((m) => m.userId.isNotEmpty)
        .toList();
    final id = json['id']?.toString() ?? '';
    if (id.isEmpty || members.where((m) => !m.isYou).isEmpty) return null;
    final live = json['liveCall'];
    return RideGroup(
      id: id,
      members: members,
      calling: CallingWindow.fromJson(json['calling']),
      liveCall: live is Map
          ? LiveGroupCall.fromJson(Map<String, dynamic>.from(live))
          : null,
    );
  }

  @override
  List<Object?> get props => [id, members, calling, liveCall];
}

/// Where one rider stands on a group call, from the server.
enum GroupMemberState { ringing, joined, left, declined, missed, busy }

GroupMemberState _memberState(Object? value) => GroupMemberState.values
    .firstWhere((s) => s.name == value, orElse: () => GroupMemberState.ringing);

/// One rider on a group call: who they are and their state on the server.
class GroupCallMember extends Equatable {
  const GroupCallMember({
    required this.userId,
    this.firstName,
    this.photoUrl,
    this.state = GroupMemberState.ringing,
    this.reached = false,
  });

  final String userId;
  final String? firstName;
  final String? photoUrl;
  final GroupMemberState state;

  /// Their phone shows the ring, so the tile reads "Ringing…" (AC-6).
  final bool reached;

  GroupRider get rider =>
      GroupRider(userId: userId, firstName: firstName, photoUrl: photoUrl);

  GroupCallMember withState(GroupMemberState next, {bool? reached}) =>
      GroupCallMember(
        userId: userId,
        firstName: firstName,
        photoUrl: photoUrl,
        state: next,
        reached: reached ?? this.reached,
      );

  factory GroupCallMember.fromJson(Map<String, dynamic> json) =>
      GroupCallMember(
        userId: json['userId']?.toString() ?? '',
        firstName: json['firstName'] as String?,
        photoUrl: json['photoUrl'] as String?,
        state: _memberState(json['state']),
        reached: json['reached'] == true,
      );

  @override
  List<Object?> get props => [userId, firstName, photoUrl, state, reached];
}

/// The answer to starting, joining or accepting a group call: the call, its
/// members, who is in it now and the relay credentials (drupapp spec 0010,
/// AC-8).
class GroupCallSession {
  const GroupCallSession({
    required this.call,
    required this.members,
    required this.inCall,
    this.iceServers = const [],
    this.joined = false,
  });

  final CallInfo call;
  final List<GroupCallMember> members;
  final List<String> inCall;
  final List<Map<String, dynamic>> iceServers;

  /// True when this joined a live call rather than starting one.
  final bool joined;

  factory GroupCallSession.fromJson(Map<String, dynamic> json) =>
      GroupCallSession(
        call: CallInfo.fromJson(Map<String, dynamic>.from(json['call'] as Map)),
        members: ((json['members'] as List?) ?? const [])
            .whereType<Map>()
            .map((m) => GroupCallMember.fromJson(Map<String, dynamic>.from(m)))
            .toList(),
        inCall: ((json['inCall'] as List?) ?? const [])
            .map((id) => id.toString())
            .toList(),
        iceServers: ((json['iceServers'] as List?) ?? const [])
            .whereType<Map>()
            .map((server) => Map<String, dynamic>.from(server))
            .toList(),
        joined: json['joined'] == true,
      );
}

/// A `call:group` socket event: what changed on a group call (AC-12, AC-14).
class GroupCallUpdate {
  const GroupCallUpdate({
    required this.callId,
    required this.status,
    required this.inCall,
    required this.states,
    this.reached = const {},
  });

  final String callId;
  final String status;
  final List<String> inCall;

  /// Member user id → state.
  final Map<String, GroupMemberState> states;

  /// Members whose phone shows the ring.
  final Set<String> reached;

  bool get isFinal => status != 'ringing' && status != 'active';

  factory GroupCallUpdate.fromJson(
    Map<String, dynamic> json,
  ) => GroupCallUpdate(
    callId: json['callId']?.toString() ?? '',
    status: json['status']?.toString() ?? '',
    inCall: ((json['inCall'] as List?) ?? const [])
        .map((id) => id.toString())
        .toList(),
    states: {
      for (final m in ((json['members'] as List?) ?? const []).whereType<Map>())
        m['userId'].toString(): _memberState(m['state']),
    },
    reached: {
      for (final m in ((json['members'] as List?) ?? const []).whereType<Map>())
        if (m['reached'] == true) m['userId'].toString(),
    },
  );
}
