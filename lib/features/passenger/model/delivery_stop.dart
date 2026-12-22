import 'package:equatable/equatable.dart';

/// What a stop of a multi stop delivery is (spec 0007, `DeliveryStop`).
enum DeliveryStopKind {
  pickup,
  dropoff,
  // A stop added after a failed drop or pickup, to bring parcels back.
  returning;

  static DeliveryStopKind parse(Object? raw) => switch (raw) {
    'pickup' => DeliveryStopKind.pickup,
    'return' => DeliveryStopKind.returning,
    _ => DeliveryStopKind.dropoff,
  };
}

/// Where a stop is in its own life: waiting, the driver is there, finished.
enum DeliveryStopStatus {
  pending,
  arrived,
  done,
  failed;

  static DeliveryStopStatus parse(Object? raw) => switch (raw) {
    'arrived' => DeliveryStopStatus.arrived,
    'done' => DeliveryStopStatus.done,
    'failed' => DeliveryStopStatus.failed,
    _ => DeliveryStopStatus.pending,
  };
}

/// One stop of a multi stop delivery, as the server sends it. A driver never
/// gets [deliveryCode]; the sender does (spec 0007, AC-10).
class DeliveryStop extends Equatable {
  const DeliveryStop({
    required this.id,
    required this.kind,
    required this.order,
    required this.address,
    required this.latitude,
    required this.longitude,
    required this.status,
    this.contactName,
    this.contactPhone,
    this.notes,
    this.packageDescription,
    this.packageSize,
    this.waitSecondsLeft,
    this.deliveryCode,
    this.receivedBy,
    this.failReason,
    this.helpRequestedAt,
    this.helpClosedAt,
  });

  final String id;
  final DeliveryStopKind kind;
  final int order;
  final String address;
  final double latitude;
  final double longitude;
  final DeliveryStopStatus status;
  final String? contactName;
  final String? contactPhone;
  final String? notes;
  final String? packageDescription;
  final String? packageSize;

  /// Seconds left of the wait at this stop, on the server's clock (AC-12).
  final int? waitSecondsLeft;
  final String? deliveryCode;
  final String? receivedBy;
  final String? failReason;

  /// A return stop whose driver asked support for help, and when it was
  /// closed (spec 0007, AC-12).
  final DateTime? helpRequestedAt;
  final DateTime? helpClosedAt;

  /// A finished stop has no open request, even if no one closed it.
  bool get hasOpenHelpRequest =>
      helpRequestedAt != null &&
      helpClosedAt == null &&
      (status == DeliveryStopStatus.pending ||
          status == DeliveryStopStatus.arrived);

  bool get isOpen =>
      status == DeliveryStopStatus.pending ||
      status == DeliveryStopStatus.arrived;

  /// A stop, or null when the JSON isn't one we can work with.
  static DeliveryStop? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final json = Map<String, dynamic>.from(raw);
    final id = json['_id'] ?? json['id'];
    final location = json['location'];
    if (id is! String || location is! Map) return null;
    final coords = (location['coordinates'] is Map)
        ? (location['coordinates'] as Map)['coordinates']
        : null;
    if (coords is! List || coords.length != 2) return null;
    final contact = json['contact'] is Map ? json['contact'] as Map : const {};
    final package = json['package'] is Map ? json['package'] as Map : const {};
    final proof = json['proof'] is Map ? json['proof'] as Map : const {};
    return DeliveryStop(
      id: id,
      kind: DeliveryStopKind.parse(json['kind']),
      order: (json['order'] as num?)?.toInt() ?? 0,
      address: location['address'] as String? ?? '',
      latitude: (coords[1] as num).toDouble(),
      longitude: (coords[0] as num).toDouble(),
      status: DeliveryStopStatus.parse(json['status']),
      contactName: contact['name'] as String?,
      contactPhone: contact['phone'] as String?,
      notes: contact['notes'] as String?,
      packageDescription: package['description'] as String?,
      packageSize: package['size'] as String?,
      waitSecondsLeft: (json['waitSecondsLeft'] as num?)?.toInt(),
      deliveryCode: json['deliveryCode'] as String?,
      receivedBy: proof['receivedBy'] as String?,
      failReason: json['failReason'] as String?,
      helpRequestedAt: _date(json['helpRequestedAt']),
      helpClosedAt: _date(json['helpClosedAt']),
    );
  }

  static DateTime? _date(Object? raw) =>
      raw is String ? DateTime.tryParse(raw)?.toLocal() : null;

  /// Every stop in [raw] that parses, in visit order.
  static List<DeliveryStop> listFrom(Object? raw) {
    if (raw is! List) return const [];
    final stops = raw.map(tryParse).whereType<DeliveryStop>().toList()
      ..sort((a, b) => a.order.compareTo(b.order));
    return List.unmodifiable(stops);
  }

  @override
  List<Object?> get props => [
    id,
    kind,
    order,
    address,
    latitude,
    longitude,
    status,
    contactName,
    contactPhone,
    notes,
    packageDescription,
    packageSize,
    waitSecondsLeft,
    deliveryCode,
    receivedBy,
    failReason,
    helpRequestedAt,
    helpClosedAt,
  ];
}

/// The current stop: the first in order that is neither done nor failed
/// (spec 0007, AC-10). Null once every stop is finished.
DeliveryStop? currentDeliveryStop(List<DeliveryStop> stops) {
  for (final stop in stops) {
    if (stop.isOpen) return stop;
  }
  return null;
}

/// A stop the sender is entering, before booking (spec 0007, AC-7).
class DeliveryStopDraft extends Equatable {
  const DeliveryStopDraft({
    required this.kind,
    required this.address,
    required this.name,
    required this.latitude,
    required this.longitude,
    this.placeId,
    this.contactName = '',
    this.contactPhone = '',
    this.packageDescription,
    this.packageSize,
  });

  final DeliveryStopKind kind;
  final String address;
  final String name;
  final double latitude;
  final double longitude;
  final String? placeId;
  final String contactName;
  final String contactPhone;
  final String? packageDescription;
  final String? packageSize;

  String get _kind => kind == DeliveryStopKind.pickup ? 'pickup' : 'dropoff';

  Map<String, dynamic> get _location => {
    'address': address.isNotEmpty ? address : name,
    'coordinates': {'latitude': latitude, 'longitude': longitude},
    if (placeId != null && placeId!.isNotEmpty) 'placeId': placeId,
  };

  /// The stop as the estimate takes it.
  Map<String, dynamic> toEstimateJson() => {
    'kind': _kind,
    'location': _location,
    if (packageSize != null) 'packageSize': packageSize,
  };

  /// The stop as a booking takes it.
  Map<String, dynamic> toBookJson() => {
    'kind': _kind,
    'location': _location,
    'contact': {'name': contactName, 'phone': contactPhone},
    if (packageDescription != null || packageSize != null)
      'package': {
        if (packageDescription != null) 'description': packageDescription,
        if (packageSize != null) 'size': packageSize,
      },
  };

  DeliveryStopDraft withContact({
    required String name,
    required String phone,
    String? packageDescription,
  }) => DeliveryStopDraft(
    kind: kind,
    address: address,
    name: this.name,
    latitude: latitude,
    longitude: longitude,
    placeId: placeId,
    contactName: name,
    contactPhone: phone,
    packageDescription: packageDescription ?? this.packageDescription,
    packageSize: packageSize,
  );

  @override
  List<Object?> get props => [
    kind,
    address,
    name,
    latitude,
    longitude,
    placeId,
    contactName,
    contactPhone,
    packageDescription,
    packageSize,
  ];
}
