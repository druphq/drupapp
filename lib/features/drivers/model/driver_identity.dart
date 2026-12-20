/// A driver's BVN or NIN check and their free rides (spec 0005), from
/// GET /drivers/identity. The app never holds the number, only its last 4.
enum IdentityStatus { none, pending, approved, rejected }

class DriverIdentity {
  const DriverIdentity({
    this.status = IdentityStatus.none,
    this.idType,
    this.last4,
    this.rejectionReason,
    this.used = 0,
    this.limit = 5,
    this.graceUntil,
  });

  final IdentityStatus status;

  /// `bvn` or `nin`.
  final String? idType;
  final String? last4;
  final String? rejectionReason;
  final int used;
  final int limit;

  /// Set only while a launch grace period is running (AC-8).
  final DateTime? graceUntil;

  factory DriverIdentity.fromJson(Map<String, dynamic> json) {
    int asInt(Object? v, int fallback) =>
        v is num ? v.toInt() : int.tryParse('$v') ?? fallback;
    String? asText(Object? v) =>
        v is String && v.trim().isNotEmpty ? v.trim() : null;
    return DriverIdentity(
      status: IdentityStatus.values.firstWhere(
        (s) => s.name == json['status'],
        orElse: () => IdentityStatus.none,
      ),
      idType: asText(json['idType']),
      last4: asText(json['last4']),
      rejectionReason: asText(json['rejectionReason']),
      used: asInt(json['used'], 0),
      limit: asInt(json['limit'], 5),
      graceUntil: DateTime.tryParse('${json['graceUntil'] ?? ''}')?.toLocal(),
    );
  }

  bool get isApproved => status == IdentityStatus.approved;
  bool get isPending => status == IdentityStatus.pending;
  bool get isRejected => status == IdentityStatus.rejected;
  bool get inGrace => graceUntil != null && graceUntil!.isAfter(DateTime.now());

  /// The driver may send a number now (not while it is checked or approved).
  bool get canSubmit => !isPending && !isApproved;

  /// Free rides left, never below 0.
  int get left => (limit - used).clamp(0, limit);

  /// The label on the Documents checklist chip.
  String get chipLabel => switch (status) {
    IdentityStatus.none => 'Not added',
    IdentityStatus.pending => 'Checking',
    IdentityStatus.approved => 'Approved',
    IdentityStatus.rejected => 'Not approved',
  };

  /// "BVN ending 2649", or null before anything was sent.
  String? get maskedLabel =>
      last4 == null ? null : '${(idType ?? 'ID').toUpperCase()} ending $last4';

  /// The home banner text (AC-4), or null once approved, when there is none.
  String? get bannerText {
    if (isApproved) return null;
    if (isPending) return 'Your BVN or NIN is being checked.';
    if (isRejected) {
      // The admin's reason may end with its own full stop; drop it so the
      // sentence doesn't end with two.
      final reason =
          rejectionReason?.trim().replaceFirst(RegExp(r'[.!?\s]+$'), '') ??
          'please check it';
      return 'Your BVN or NIN was not approved: $reason. Fix it and send again.';
    }
    if (inGrace) {
      return 'Add your BVN or NIN by ${formatGraceDate(graceUntil!)} to keep taking rides.';
    }
    // Past the limit, "40 of 5 used" reads oddly: say they are used up.
    if (used >= limit) {
      return "You've used your $limit free rides. Add your BVN or NIN.";
    }
    return '$used of $limit free rides used. Add your BVN or NIN.';
  }
}

const _months = [
  'January', 'February', 'March', 'April', 'May', 'June', 'July', //
  'August', 'September', 'October', 'November', 'December',
];

/// "3 January", the grace end date in plain words.
String formatGraceDate(DateTime date) =>
    '${date.day} ${_months[date.month - 1]}';

/// AC-3: 11 digits, spaces and dashes allowed and removed. Returns the clean
/// number, or null when it is not 11 digits.
String? normaliseIdentityNumber(String raw) {
  final clean = raw.replaceAll(RegExp(r'[\s-]'), '');
  return RegExp(r'^\d{11}$').hasMatch(clean) ? clean : null;
}
