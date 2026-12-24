import 'package:drup/features/calls/model/call.dart';
import 'package:drup/utils/fare_rows.dart';
import 'package:equatable/equatable.dart';
import 'delivery_stop.dart';
import 'ride_api_models.dart';

// ============================================================================
// DELIVERY FARE ESTIMATE MODELS
// ============================================================================

/// Request model for delivery fare estimate. With no [vehicleType] the server
/// prices every vehicle for the sender's chips (spec 0002, AC-16).
class DeliveryEstimateRequest extends Equatable {
  final RideLocation pickup;
  final RideLocation dropoff;
  final String? vehicleType;
  final String? packageSize;

  /// Several stops: priced on the ordered route instead of [pickup] and
  /// [dropoff] (spec 0007, AC-3).
  final List<DeliveryStopDraft> stops;

  const DeliveryEstimateRequest({
    required this.pickup,
    required this.dropoff,
    this.vehicleType,
    this.packageSize,
    this.stops = const [],
  });

  Map<String, dynamic> toJson() => stops.isNotEmpty
      ? {
          'stops': [for (final s in stops) s.toEstimateJson()],
          if (vehicleType != null) 'vehicleType': vehicleType,
        }
      : {
          'pickup': pickup.toJson(),
          'dropoff': dropoff.toJson(),
          if (vehicleType != null) 'vehicleType': vehicleType,
          if (packageSize != null) 'packageSize': packageSize,
        };

  @override
  List<Object?> get props => [pickup, dropoff, vehicleType, packageSize, stops];
}

/// Fare breakdown for deliveries (extends ride fare with packageSurcharge)
class DeliveryFareDetails extends Equatable {
  final double baseFare;
  final double distanceFare;
  final double timeFare;
  final double surgePricing;
  final double surgeMultiplier;
  final double discount;
  final double packageSurcharge;
  final double serviceFee;
  final double tax;
  final double tip;
  final double totalFare;

  /// Multi stop deliveries (spec 0007, AC-3): the fee for each stop beyond
  /// two, and all of them together. Zero on a single delivery.
  final double stopFeeEach;
  final double stopFees;

  /// Failed pickup refunds, and the return fare charged (spec 0007, AC-16,
  /// AC-15). Zero until something failed.
  final double refunds;
  final double returnCharged;

  /// What a pricing rule adds before surge and the service fee.
  final double bookingFee;
  final double airportSurcharge;
  final double nightSurcharge;

  const DeliveryFareDetails({
    required this.baseFare,
    required this.distanceFare,
    required this.timeFare,
    required this.surgePricing,
    required this.surgeMultiplier,
    required this.discount,
    required this.packageSurcharge,
    required this.serviceFee,
    required this.tax,
    required this.tip,
    required this.totalFare,
    this.stopFeeEach = 0,
    this.stopFees = 0,
    this.refunds = 0,
    this.returnCharged = 0,
    this.bookingFee = 0,
    this.airportSurcharge = 0,
    this.nightSurcharge = 0,
  });

  factory DeliveryFareDetails.fromJson(Map<String, dynamic> json) {
    return DeliveryFareDetails(
      baseFare: (json['baseFare'] as num?)?.toDouble() ?? 0,
      distanceFare: (json['distanceFare'] as num?)?.toDouble() ?? 0,
      timeFare: (json['timeFare'] as num?)?.toDouble() ?? 0,
      surgePricing: (json['surgePricing'] as num?)?.toDouble() ?? 0,
      surgeMultiplier: (json['surgeMultiplier'] as num?)?.toDouble() ?? 1.0,
      discount: (json['discount'] as num?)?.toDouble() ?? 0,
      packageSurcharge: (json['packageSurcharge'] as num?)?.toDouble() ?? 0,
      serviceFee: (json['serviceFee'] as num?)?.toDouble() ?? 0,
      tax: (json['tax'] as num?)?.toDouble() ?? 0,
      tip: (json['tip'] as num?)?.toDouble() ?? 0,
      totalFare: (json['totalFare'] as num?)?.toDouble() ?? 0,
      stopFeeEach: (json['stopFeeEach'] as num?)?.toDouble() ?? 0,
      stopFees: (json['stopFees'] as num?)?.toDouble() ?? 0,
      refunds: (json['refunds'] as num?)?.toDouble() ?? 0,
      returnCharged: (json['returnCharged'] as num?)?.toDouble() ?? 0,
      bookingFee: (json['bookingFee'] as num?)?.toDouble() ?? 0,
      airportSurcharge: (json['airportSurcharge'] as num?)?.toDouble() ?? 0,
      nightSurcharge: (json['nightSurcharge'] as num?)?.toDouble() ?? 0,
    );
  }

  /// The breakdown's rows, adding up to [totalFare] (stop fees included).
  List<FareRow> get rows => fareBreakdownRows(
    baseFare: baseFare,
    distanceFare: distanceFare,
    timeFare: timeFare,
    bookingFee: bookingFee,
    airportSurcharge: airportSurcharge,
    nightSurcharge: nightSurcharge,
    surgePricing: surgePricing,
    packageSurcharge: packageSurcharge,
    serviceFee: serviceFee,
    tax: tax,
    discount: discount,
    stopFees: stopFees,
    stopFeeEach: stopFeeEach,
    totalFare: totalFare,
  );

  @override
  List<Object?> get props => [
    bookingFee,
    airportSurcharge,
    nightSurcharge,
    stopFeeEach,
    stopFees,
    refunds,
    returnCharged,
    baseFare,
    distanceFare,
    timeFare,
    surgePricing,
    surgeMultiplier,
    discount,
    packageSurcharge,
    serviceFee,
    tax,
    tip,
    totalFare,
  ];
}

/// Single delivery estimate
class DeliveryEstimate extends Equatable {
  final int estimatedDistance; // metres
  final int estimatedDuration; // seconds
  final DeliveryFareDetails fare;
  final String vehicleType;
  final String packageSize;

  /// An admin pricing rule priced it (not the server's built in rates).
  final bool pricedByRule;

  /// Multi stop only (spec 0007): the stops sent, by index, in visit order,
  /// and what bringing parcels back would cost if a stop fails (AC-15).
  final List<int> orderedStops;
  final double returnFare;

  const DeliveryEstimate({
    required this.estimatedDistance,
    required this.estimatedDuration,
    required this.fare,
    required this.vehicleType,
    required this.packageSize,
    this.pricedByRule = false,
    this.orderedStops = const [],
    this.returnFare = 0,
  });

  factory DeliveryEstimate.fromJson(Map<String, dynamic> json) {
    return DeliveryEstimate(
      estimatedDistance: (json['estimatedDistance'] as num?)?.toInt() ?? 0,
      estimatedDuration: (json['estimatedDuration'] as num?)?.toInt() ?? 0,
      fare: DeliveryFareDetails.fromJson(json['fare'] as Map<String, dynamic>),
      vehicleType: json['vehicleType'] as String? ?? '',
      packageSize: json['packageSize'] as String? ?? 'small',
      pricedByRule: json['pricedByRule'] as bool? ?? false,
      orderedStops: json['orderedStops'] is List
          ? [
              for (final i in json['orderedStops'] as List)
                if (i is num) i.toInt(),
            ]
          : const [],
      returnFare: (json['returnFare'] as num?)?.toDouble() ?? 0,
    );
  }

  /// Distance in km
  double get distanceKm => estimatedDistance / 1000;

  /// Duration in minutes
  int get durationMinutes => (estimatedDuration / 60).ceil();

  @override
  List<Object?> get props => [
    estimatedDistance,
    estimatedDuration,
    fare,
    vehicleType,
    packageSize,
    pricedByRule,
    orderedStops,
    returnFare,
  ];
}

/// Response for delivery fare estimate: one estimate per vehicle when none
/// was named, or the single `estimate` an older request gets.
class DeliveryEstimateResponse extends Equatable {
  final List<DeliveryEstimate> estimates;

  const DeliveryEstimateResponse({required this.estimates});

  factory DeliveryEstimateResponse.fromJson(Map<String, dynamic> json) {
    final list = json['estimates'];
    final single = json['estimate'];
    return DeliveryEstimateResponse(
      estimates: [
        if (list is List)
          for (final e in list.whereType<Map<String, dynamic>>())
            DeliveryEstimate.fromJson(e)
        else if (single is Map<String, dynamic>)
          DeliveryEstimate.fromJson(single),
      ],
    );
  }

  @override
  List<Object?> get props => [estimates];
}

// ============================================================================
// DELIVERY VEHICLE CHOICE (spec 0002, AC-15 to AC-17)
// ============================================================================

/// The delivery vehicles in the order the chips show them.
const deliveryVehicleOrder = ['motorcycle', 'sedan', 'suv', 'van'];

/// Package sizes the server takes, with the words the sender sees.
const deliveryPackageSizes = {
  'small': 'Small',
  'medium': 'Medium',
  'large': 'Large',
  'xl': 'Extra large',
};

/// The words for a package size, e.g. "Extra large" for `xl`.
String packageSizeLabel(String size) =>
    deliveryPackageSizes[size] ??
    (size.isEmpty ? size : '${size[0].toUpperCase()}${size.substring(1)}');

/// A motorcycle carries Small and Medium packages only.
bool motorcycleCarries(String size) => size == 'small' || size == 'medium';

/// The estimates whose vehicle gets a chip, in chip order: Motorcycle always
/// (unless the package is too big for it), and Sedan, SUV or Van only when an
/// admin pricing rule priced it (AC-16).
List<DeliveryEstimate> offeredDeliveryEstimatesFor(
  List<DeliveryEstimate> estimates,
  String size,
) => [
  for (final type in deliveryVehicleOrder)
    ...estimates
        .where(
          (e) =>
              e.vehicleType == type &&
              (type == 'motorcycle' ? motorcycleCarries(size) : e.pricedByRule),
        )
        .take(1),
];

/// Which chip is selected (AC-17): [current] if it is still shown; else
/// Motorcycle on a first load; else the cheapest shown, a tie going to the
/// first in chip order. Null when no chip is shown.
String? pickDeliveryVehicle(List<DeliveryEstimate> offered, String? current) {
  if (offered.isEmpty) return null;
  bool shown(String type) => offered.any((e) => e.vehicleType == type);
  if (current != null && shown(current)) return current;
  if (current == null && shown('motorcycle')) return 'motorcycle';
  var cheapest = offered.first;
  for (final e in offered.skip(1)) {
    if (e.fare.totalFare < cheapest.fare.totalFare) cheapest = e;
  }
  return cheapest.vehicleType;
}

// ============================================================================
// BOOK DELIVERY MODELS
// ============================================================================

/// Recipient information
class DeliveryRecipient extends Equatable {
  final String name;
  final String phone;
  final String? alternatePhone;
  final String? notes;

  const DeliveryRecipient({
    required this.name,
    required this.phone,
    this.alternatePhone,
    this.notes,
  });

  Map<String, dynamic> toJson() => {
    'name': name,
    'phone': phone,
    if (alternatePhone != null) 'alternatePhone': alternatePhone,
    if (notes != null) 'notes': notes,
  };

  factory DeliveryRecipient.fromJson(Map<String, dynamic> json) {
    return DeliveryRecipient(
      name: json['name'] as String? ?? '',
      phone: json['phone'] as String? ?? '',
      alternatePhone: json['alternatePhone'] as String?,
      notes: json['notes'] as String?,
    );
  }

  @override
  List<Object?> get props => [name, phone, alternatePhone, notes];
}

/// Package information
class DeliveryPackage extends Equatable {
  final String description;
  final String? size;
  final double? weight;
  final int? quantity;
  final bool fragile;

  const DeliveryPackage({
    required this.description,
    this.size,
    this.weight,
    this.quantity,
    this.fragile = false,
  });

  Map<String, dynamic> toJson() => {
    'description': description,
    if (size != null) 'size': size,
    if (weight != null) 'weight': weight,
    if (quantity != null) 'quantity': quantity,
    'fragile': fragile,
  };

  factory DeliveryPackage.fromJson(Map<String, dynamic> json) {
    return DeliveryPackage(
      description: json['description'] as String? ?? '',
      size: json['size'] as String?,
      weight: (json['weight'] as num?)?.toDouble(),
      quantity: json['quantity'] as int?,
      fragile: json['fragile'] as bool? ?? false,
    );
  }

  @override
  List<Object?> get props => [description, size, weight, quantity, fragile];
}

/// Request model for booking a delivery
class BookDeliveryRequest extends Equatable {
  final RideLocation pickup;
  final RideLocation dropoff;
  final String vehicleType;
  final DeliveryRecipient recipient;
  final DeliveryPackage package;
  final DateTime? scheduledTime;
  final String? paymentMethod;
  final String? userNotes;

  /// The rider's yes to booking near another of their bookings (spec 0003).
  final bool allowNearby;

  /// Several stops, each with its contact and package, and the total the
  /// sender saw, which the server holds the booking to (spec 0007, AC-7).
  final List<DeliveryStopDraft> stops;
  final double? expectedTotal;

  const BookDeliveryRequest({
    required this.pickup,
    required this.dropoff,
    required this.vehicleType,
    required this.recipient,
    required this.package,
    this.scheduledTime,
    this.paymentMethod,
    this.userNotes,
    this.allowNearby = false,
    this.stops = const [],
    this.expectedTotal,
  });

  Map<String, dynamic> toJson() => {
    if (stops.isNotEmpty) ...{
      'stops': [for (final s in stops) s.toBookJson()],
      'expectedTotal': expectedTotal,
    } else ...{
      'pickup': pickup.toJson(),
      'dropoff': dropoff.toJson(),
      'recipient': recipient.toJson(),
      'package': package.toJson(),
    },
    'vehicleType': vehicleType,
    'rideType': 'delivery',
    if (scheduledTime != null)
      'scheduledTime': scheduledTime!.toUtc().toIso8601String(),
    if (paymentMethod != null) 'paymentMethod': paymentMethod,
    if (userNotes != null) 'userNotes': userNotes,
    if (allowNearby) 'allowNearby': true,
  };

  @override
  List<Object?> get props => [
    pickup,
    dropoff,
    vehicleType,
    recipient,
    package,
    scheduledTime,
    paymentMethod,
    userNotes,
    allowNearby,
    stops,
    expectedTotal,
  ];
}

/// Booked delivery details (response)
class BookedDelivery extends Equatable {
  final String id;
  final String rideNumber;
  final String rideType;
  final String? userId;
  final String vehicleType;
  final RideLocation pickup;
  final RideLocation dropoff;
  final DeliveryRecipient recipient;
  final DeliveryPackage package;
  final String deliveryCode;
  final int estimatedDistance;
  final int estimatedDuration;
  final DeliveryFareDetails fare;
  final bool isScheduled;
  final DateTime? scheduledTime;
  final String status;
  final String paymentStatus;
  final String paymentMethod;

  /// When an unpaid delivery is cancelled (set by drup-api at booking).
  final DateTime? paymentDeadline;
  final String? userNotes;
  final DateTime bookedAt;
  final DateTime createdAt;

  /// Multi stop only: every stop in visit order, with its code (spec 0007).
  final List<DeliveryStop> deliveryStops;

  /// The driver went silent with parcels on board (spec 0007, AC-23).
  final DateTime? stalledAt;

  /// The driver who accepted it, once one has (spec 0009, AC-28). Missing on
  /// replies that send the driver as a bare id, or none.
  final DriverInfo? driver;

  /// When the sender and the driver may call each other in the app, worked
  /// out by the server; closed when absent (spec 0009, AC-3, AC-28).
  final CallingWindow calling;

  const BookedDelivery({
    required this.id,
    required this.rideNumber,
    required this.rideType,
    this.userId,
    required this.vehicleType,
    required this.pickup,
    required this.dropoff,
    required this.recipient,
    required this.package,
    required this.deliveryCode,
    required this.estimatedDistance,
    required this.estimatedDuration,
    required this.fare,
    required this.isScheduled,
    this.scheduledTime,
    required this.status,
    required this.paymentStatus,
    required this.paymentMethod,
    this.paymentDeadline,
    this.userNotes,
    required this.bookedAt,
    required this.createdAt,
    this.deliveryStops = const [],
    this.stalledAt,
    this.driver,
    this.calling = CallingWindow.closed,
  });

  factory BookedDelivery.fromJson(Map<String, dynamic> json) {
    return BookedDelivery(
      id: json['_id'] as String? ?? json['id'] as String? ?? '',
      rideNumber: json['rideNumber'] as String? ?? '',
      rideType: json['rideType'] as String? ?? 'delivery',
      userId: json['user'] is Map<String, dynamic>
          ? (json['user'] as Map<String, dynamic>)['id'] as String?
          : json['user'] as String?,
      vehicleType: json['vehicleType'] as String? ?? '',
      pickup: RideLocation.fromJson(json['pickup'] as Map<String, dynamic>),
      dropoff: RideLocation.fromJson(json['dropoff'] as Map<String, dynamic>),
      recipient: DeliveryRecipient.fromJson(
        json['recipient'] as Map<String, dynamic>,
      ),
      package: DeliveryPackage.fromJson(
        json['package'] as Map<String, dynamic>,
      ),
      deliveryCode: json['deliveryCode'] as String? ?? '',
      estimatedDistance: json['estimatedDistance'] as int? ?? 0,
      estimatedDuration: json['estimatedDuration'] as int? ?? 0,
      fare: DeliveryFareDetails.fromJson(json['fare'] as Map<String, dynamic>),
      isScheduled: json['isScheduled'] as bool? ?? false,
      scheduledTime: json['scheduledTime'] != null
          ? DateTime.parse(json['scheduledTime'] as String).toLocal()
          : null,
      status: json['status'] as String? ?? 'booked',
      paymentStatus: json['paymentStatus'] as String? ?? 'pending',
      paymentMethod: json['paymentMethod'] as String? ?? '',
      paymentDeadline: json['paymentDeadline'] != null
          ? DateTime.parse(json['paymentDeadline'] as String).toLocal()
          : null,
      userNotes: json['userNotes'] as String?,
      bookedAt: json['bookedAt'] != null
          ? DateTime.parse(json['bookedAt'] as String).toLocal()
          : DateTime.now(),
      createdAt: json['createdAt'] != null
          ? DateTime.parse(json['createdAt'] as String).toLocal()
          : DateTime.now(),
      deliveryStops: DeliveryStop.listFrom(json['deliveryStops']),
      stalledAt: json['stalledAt'] is String
          ? DateTime.tryParse(json['stalledAt'] as String)?.toLocal()
          : null,
      driver: switch (json['driver']) {
        Map driver => DriverInfo.fromJson(Map<String, dynamic>.from(driver)),
        _ => null,
      },
      calling: CallingWindow.fromJson(json['calling']),
    );
  }

  /// Distance in km
  double get distanceKm => estimatedDistance / 1000;

  /// Duration in minutes
  int get durationMinutes => (estimatedDuration / 60).ceil();

  bool get isMultiStop => deliveryStops.isNotEmpty;

  /// "We're checking on your delivery." shows while the driver went silent or
  /// a return stop asked support for help (spec 0007, AC-12, AC-23).
  bool get isBeingChecked =>
      stalledAt != null || deliveryStops.any((s) => s.hasOpenHelpRequest);

  @override
  List<Object?> get props => [
    deliveryStops,
    stalledAt,
    driver,
    calling,
    id,
    rideNumber,
    rideType,
    userId,
    vehicleType,
    pickup,
    dropoff,
    recipient,
    package,
    deliveryCode,
    estimatedDistance,
    estimatedDuration,
    fare,
    isScheduled,
    scheduledTime,
    status,
    paymentStatus,
    paymentMethod,
    paymentDeadline,
    userNotes,
    bookedAt,
    createdAt,
  ];
}

/// Response model for booking a delivery
class BookDeliveryResponse extends Equatable {
  final BookedDelivery delivery;

  const BookDeliveryResponse({required this.delivery});

  factory BookDeliveryResponse.fromJson(Map<String, dynamic> json) {
    return BookDeliveryResponse(
      delivery: BookedDelivery.fromJson(
        json['delivery'] as Map<String, dynamic>,
      ),
    );
  }

  @override
  List<Object?> get props => [delivery];
}
