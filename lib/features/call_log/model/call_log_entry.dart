import 'package:drup/features/calls/model/call.dart';
import 'package:drup/features/calls/model/group_call.dart';
import 'package:equatable/equatable.dart';
import 'package:intl/intl.dart';

/// One row of the Calls screen (drupapp spec 0010, AC-19): a one to one call
/// or a group call, as the signed in person saw it.
class CallLogEntry extends Equatable {
  const CallLogEntry({
    required this.id,
    required this.isGroup,
    required this.made,
    required this.outcome,
    required this.at,
    this.durationSeconds,
    this.rideId,
    this.calleeId,
    this.peer,
    this.members = const [],
    this.canJoin = false,
    this.calling = CallingWindow.closed,
  });

  final String id;
  final bool isGroup;

  /// This person started it.
  final bool made;

  /// `answered`, `no_answer`, `missed`, `declined`, `busy`, `cancelled`,
  /// `couldnt_connect`, `no_one_joined` or `in_progress`.
  final String outcome;

  /// When it rang (UTC from the server).
  final DateTime at;

  /// Answered calls: their length; a group call: this person's own time.
  final int? durationSeconds;

  /// The ride Call back sends.
  final String? rideId;

  /// The other person of a one to one call.
  final String? calleeId;
  final CallPeer? peer;

  /// A group call's other riders.
  final List<GroupRider> members;

  /// A live group call this person is not in.
  final bool canJoin;

  /// Whether Call back may show (AC-20).
  final CallingWindow calling;

  bool get isMissed => outcome == 'missed';
  bool get inProgress => outcome == 'in_progress';

  /// "Dan · Your driver", or "Shared ride call · Ada, Chi" (AC-19).
  String get nameLine {
    if (isGroup) {
      final names = members.map((m) => m.displayName).join(', ');
      return names.isEmpty
          ? groupCallRoleLabel
          : '$groupCallRoleLabel · $names';
    }
    final p = peer;
    if (p == null) return 'Call';
    final name = (p.firstName ?? '').trim();
    return name.isEmpty ? p.roleLabel : '$name · ${p.roleLabel}';
  }

  /// How it went, in plain words (the outcome table in the spec).
  String get outcomeText => switch (outcome) {
    'answered' => 'Answered · ${_mmss(durationSeconds ?? 0)}',
    'no_answer' => 'No answer',
    'missed' => 'Missed',
    'declined' => 'Declined',
    'busy' => 'Busy',
    'cancelled' => 'Cancelled',
    'no_one_joined' => 'No one joined',
    'in_progress' => 'In progress',
    _ => "Couldn't connect",
  };

  /// "Today 14:05", "Yesterday 09:12" or "24 Dec 18:40", in the phone's time.
  String timeLabel(DateTime now) {
    final local = at.toLocal();
    final today = DateTime(now.year, now.month, now.day);
    final day = DateTime(local.year, local.month, local.day);
    final time = DateFormat('HH:mm').format(local);
    final days = today.difference(day).inDays;
    if (days == 0) return 'Today $time';
    if (days == 1) return 'Yesterday $time';
    return '${DateFormat('d MMM').format(local)} $time';
  }

  static String _mmss(int seconds) {
    final s = seconds < 0 ? 0 : seconds;
    return '${(s ~/ 60).toString().padLeft(2, '0')}:'
        '${(s % 60).toString().padLeft(2, '0')}';
  }

  factory CallLogEntry.fromJson(Map<String, dynamic> json) {
    final peer = json['peer'];
    return CallLogEntry(
      id: json['id']?.toString() ?? '',
      isGroup: json['kind'] == 'group',
      made: json['direction'] == 'made',
      outcome: json['outcome']?.toString() ?? '',
      at: DateTime.tryParse(json['at']?.toString() ?? '') ?? DateTime.now(),
      durationSeconds: (json['durationSeconds'] as num?)?.toInt(),
      rideId: json['rideId']?.toString(),
      calleeId: json['calleeId']?.toString(),
      peer: peer is Map
          ? CallPeer.fromJson(Map<String, dynamic>.from(peer))
          : null,
      members: ((json['members'] as List?) ?? const [])
          .whereType<Map>()
          .map((m) => GroupRider.fromJson(Map<String, dynamic>.from(m)))
          .toList(),
      canJoin: json['canJoin'] == true,
      calling: CallingWindow.fromJson(json['calling']),
    );
  }

  @override
  List<Object?> get props => [
    id,
    isGroup,
    made,
    outcome,
    at,
    durationSeconds,
    rideId,
    calleeId,
    peer,
    members,
    canJoin,
    calling,
  ];
}

/// One page of the log, and where the next starts (null at the end).
class CallLogPage {
  const CallLogPage(this.calls, this.nextBefore);

  final List<CallLogEntry> calls;
  final String? nextBefore;
}
