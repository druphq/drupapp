import 'dart:async';
import 'package:drup/core/constants/constants.dart';
import 'package:drup/features/passenger/model/delivery_api_models.dart';
import 'package:drup/features/passenger/model/delivery_stop.dart';
import 'package:drup/features/passenger/repository/delivery_repository.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import '../model/ride.dart';
import '../model/ride_api_models.dart';
import '../../drivers/model/ride_request.dart';
import '../model/location_model.dart';
import '../repository/ride_repository.dart';
import '../repository/user_repository.dart';
import '../../../di/providers.dart';
import '../../../network/api_exceptions.dart'
    show plainErrorMessage, plainServerMessage;
import '../../../network/api_response.dart';

class RideState {
  final Ride? currentRide;
  final BookedRide? bookedRide;
  final RideType rideType;
  final RideRequest? currentRequest;
  final List<LatLng> routePoints;
  final LocationModel? pickupLocation;
  final LocationModel? dropoffLocation;
  final DateTime? scheduleTime;
  final bool isLoading;
  final String? errorMessage;

  /// The server's machine code for [errorMessage] when it gave one, such as
  /// `wallet_owed` (spec 0007, AC-8), so a screen can offer the next step.
  final String? errorCode;
  final double? estimatedDistance;
  final int? estimatedDuration;
  final RideScheduleState rideScheduleState;
  final double? estimatedFare;
  final LocationModel? driverLocation;
  final RideSlot? selectedRideSlot;
  final List<VehicleEstimate> fareEstimates;
  final List<SavedCard> savedCards;
  final WalletBalanceResponse? walletBalance;
  final List<BookedRide> rideHistory;
  final List<RideSlot> rideSlots;
  final String? recipientName;
  final String? recipientPhone;
  final String? packageDescription;
  final String? comment;

  /// The search for available rides failed: the sheet shows a retry.
  final bool searchFailed;

  /// More pages of ride history are waiting on the server.
  final bool historyHasMore;

  /// The vehicle the rider picked on the ride options sheet (spec 0002).
  final String selectedVehicleType;

  /// The package size the sender picked on the delivery sheet (spec 0002).
  final String deliverySize;

  /// The delivery vehicle chip selected; null while no chip is shown.
  final String? deliveryVehicle;

  /// Every vehicle's price for [deliverySize] on this route.
  final List<DeliveryEstimate> deliveryEstimates;

  /// Delivery prices are on their way.
  final bool deliveryPricesLoading;

  /// The last delivery prices request failed: the sheet offers Try again.
  final bool deliveryPricesFailed;

  /// Why the last delivery prices request failed, in the server's plain
  /// words, when it said (spec 0007, AC-5: "We couldn't plan this route").
  final String? deliveryPricesError;

  /// More drops after [dropoffLocation], in the order the sender added them
  /// (spec 0007). Empty for a single delivery.
  final List<LocationModel> extraDrops;

  /// More pickups before [pickupLocation]'s drop, in the order the sender
  /// added them (spec 0007, `many_pickups`). Only one of [extraPickups] and
  /// [extraDrops] is ever non empty (AC-2).
  final List<LocationModel> extraPickups;

  RideState({
    this.currentRide,
    this.bookedRide,
    this.rideType = RideType.ride,
    this.currentRequest,
    this.routePoints = const [],
    this.pickupLocation,
    this.dropoffLocation,
    this.scheduleTime,
    this.isLoading = false,
    this.errorMessage,
    this.errorCode,
    this.estimatedDistance,
    this.estimatedDuration,
    this.estimatedFare,
    this.driverLocation,
    this.selectedRideSlot,
    this.fareEstimates = const [],
    this.savedCards = const [],
    this.walletBalance,
    this.rideHistory = const [],
    this.rideSlots = const [],
    this.recipientName,
    this.recipientPhone,
    this.packageDescription,
    this.comment,
    this.rideScheduleState = RideScheduleState.idle,
    this.searchFailed = false,
    this.historyHasMore = false,
    this.selectedVehicleType = 'sedan',
    this.deliverySize = 'small',
    this.deliveryVehicle,
    this.deliveryEstimates = const [],
    this.deliveryPricesLoading = false,
    this.deliveryPricesFailed = false,
    this.deliveryPricesError,
    this.extraDrops = const [],
    this.extraPickups = const [],
  });

  RideState copyWith({
    Ride? currentRide,
    BookedRide? bookedRide,
    RideRequest? currentRequest,
    List<LatLng>? routePoints,
    LocationModel? pickupLocation,
    LocationModel? dropoffLocation,
    DateTime? scheduleTime,
    bool? isLoading,
    String? errorMessage,
    String? errorCode,
    double? estimatedDistance,
    int? estimatedDuration,
    double? estimatedFare,
    LocationModel? driverLocation,
    List<VehicleEstimate>? fareEstimates,
    List<SavedCard>? savedCards,
    WalletBalanceResponse? walletBalance,
    List<BookedRide>? rideHistory,
    RideSlot? selectedRideSlot,
    List<RideSlot>? rideSlots,
    RideScheduleState? rideScheduleState,
    RideType? rideType,
    String? recipientName,
    String? recipientPhone,
    String? packageDescription,
    String? comment,
    bool? searchFailed,
    bool? historyHasMore,
    String? selectedVehicleType,
    String? deliverySize,
    String? deliveryVehicle,
    List<DeliveryEstimate>? deliveryEstimates,
    bool? deliveryPricesLoading,
    bool? deliveryPricesFailed,
    String? deliveryPricesError,
    List<LocationModel>? extraDrops,
    List<LocationModel>? extraPickups,
    // Unselects the delivery vehicle (no chip is left for this size).
    bool clearDeliveryVehicle = false,
    // Unselects the ride option (a vehicle change prices every option again).
    bool clearSelectedSlot = false,
    // Drops every fare, route and slot worked out for the old pickup/drop-off.
    bool clearEstimates = false,
  }) {
    return RideState(
      currentRide: currentRide ?? this.currentRide,
      bookedRide: bookedRide ?? this.bookedRide,
      rideType: rideType ?? this.rideType,
      currentRequest: currentRequest ?? this.currentRequest,
      routePoints: clearEstimates
          ? const []
          : (routePoints ?? this.routePoints),
      pickupLocation: pickupLocation ?? this.pickupLocation,
      dropoffLocation: dropoffLocation ?? this.dropoffLocation,
      scheduleTime: scheduleTime ?? this.scheduleTime,
      isLoading: isLoading ?? this.isLoading,
      errorMessage: errorMessage,
      errorCode: errorCode,
      estimatedDistance: clearEstimates
          ? null
          : (estimatedDistance ?? this.estimatedDistance),
      estimatedDuration: clearEstimates
          ? null
          : (estimatedDuration ?? this.estimatedDuration),
      estimatedFare: clearEstimates
          ? null
          : (estimatedFare ?? this.estimatedFare),
      driverLocation: driverLocation ?? this.driverLocation,
      fareEstimates: clearEstimates
          ? const []
          : (fareEstimates ?? this.fareEstimates),
      savedCards: savedCards ?? this.savedCards,
      selectedRideSlot: clearEstimates || clearSelectedSlot
          ? null
          : (selectedRideSlot ?? this.selectedRideSlot),
      walletBalance: walletBalance ?? this.walletBalance,
      rideHistory: rideHistory ?? this.rideHistory,
      rideSlots: clearEstimates ? const [] : (rideSlots ?? this.rideSlots),
      rideScheduleState: rideScheduleState ?? this.rideScheduleState,
      searchFailed: searchFailed ?? this.searchFailed,
      historyHasMore: historyHasMore ?? this.historyHasMore,
      selectedVehicleType: clearEstimates
          ? 'sedan'
          : (selectedVehicleType ?? this.selectedVehicleType),
      // A new pickup or drop off starts the delivery choice again.
      deliverySize: clearEstimates
          ? 'small'
          : (deliverySize ?? this.deliverySize),
      deliveryVehicle: clearEstimates || clearDeliveryVehicle
          ? null
          : (deliveryVehicle ?? this.deliveryVehicle),
      deliveryEstimates: clearEstimates
          ? const []
          : (deliveryEstimates ?? this.deliveryEstimates),
      deliveryPricesLoading: clearEstimates
          ? false
          : (deliveryPricesLoading ?? this.deliveryPricesLoading),
      deliveryPricesFailed: clearEstimates
          ? false
          : (deliveryPricesFailed ?? this.deliveryPricesFailed),
      // Only the request that failed sets it; any other change clears it.
      deliveryPricesError: deliveryPricesError,
      extraDrops: extraDrops ?? this.extraDrops,
      extraPickups: extraPickups ?? this.extraPickups,
    );
  }

  /// A delivery with more than one drop or more than one pickup (spec 0007).
  bool get isMultiStop => extraDrops.isNotEmpty || extraPickups.isNotEmpty;

  /// A delivery collecting from several places for one drop (spec 0007).
  bool get isManyPickups => extraPickups.isNotEmpty;

  /// Every stop of a multi stop delivery in the order the sender entered
  /// them: the pickup, the extra pickups, the drop, then the extra drops.
  /// Empty otherwise.
  List<DeliveryStopDraft> get stopDrafts {
    final pickup = pickupLocation;
    final drop = dropoffLocation;
    if (!isMultiStop || pickup == null || drop == null) return const [];
    // The place name leads, so a driver reads "Ikeja City Mall, Ojodu",
    // not only the area a search result gives as its address.
    String addressOf(LocationModel l) {
      final name = (l.name ?? '').trim();
      final area = (l.address ?? '').trim();
      if (name.isEmpty) return area;
      if (area.isEmpty || area.startsWith(name))
        return area.isEmpty ? name : area;
      return '$name, $area';
    }

    final manySide = isManyPickups
        ? DeliveryStopKind.pickup
        : DeliveryStopKind.dropoff;
    DeliveryStopDraft draft(DeliveryStopKind kind, LocationModel l) =>
        DeliveryStopDraft(
          kind: kind,
          address: addressOf(l),
          name: l.name ?? l.address ?? '',
          latitude: l.latitude,
          longitude: l.longitude,
          placeId: l.placeId,
          // Every stop on the "many" side carries the size the sender
          // picked: the sheet's size is the largest parcel's, which prices
          // the whole run (AC-6, AC-7).
          packageSize: kind == manySide ? deliverySize : null,
        );
    return [
      draft(DeliveryStopKind.pickup, pickup),
      for (final p in extraPickups) draft(DeliveryStopKind.pickup, p),
      draft(DeliveryStopKind.dropoff, drop),
      for (final d in extraDrops) draft(DeliveryStopKind.dropoff, d),
    ];
  }

  /// The delivery vehicles with a chip, in chip order (spec 0002, AC-16).
  List<DeliveryEstimate> get offeredDeliveryEstimates =>
      offeredDeliveryEstimatesFor(deliveryEstimates, deliverySize);

  /// The selected delivery vehicle's price, distance and time, for the
  /// selected size; null until it has one (AC-17).
  DeliveryEstimate? get deliveryEstimate {
    if (deliveryPricesLoading || deliveryPricesFailed) return null;
    for (final e in offeredDeliveryEstimates) {
      if (e.vehicleType == deliveryVehicle) return e;
    }
    return null;
  }

  /// The vehicles a rider may pick: Sedan always, and SUV, Van or Luxury only
  /// when an admin pricing rule prices them on this route (spec 0002, AC-1).
  List<String> get offeredVehicleTypes => [
    'sedan',
    for (final type in const ['suv', 'van', 'luxury'])
      if (fareEstimates.any((e) => e.vehicleType == type && e.pricedByRule))
        type,
  ];

  bool get hasActiveRoutes => pickupLocation != null && dropoffLocation != null;

  bool get hasActiveRide => currentRide != null || bookedRide != null;
}

enum RideScheduleState {
  showRideConfirmRoutes,
  showDeliveryConfirmRoutes,
  showSearchingRide,
  showAvailableRides,
  // showRideBooked,
  showConnectingDriver,
  showDriverMatched,
  idle,
}

/// Adds a freshly loaded page of rides after the ones already shown, without
/// repeating any ride that is already there.
List<BookedRide> mergeRidePage(List<BookedRide> shown, List<BookedRide> page) {
  final ids = shown.map((r) => r.id).toSet();
  return [...shown, ...page.where((r) => ids.add(r.id))];
}

/// Goes up by one each time a booking (single, shared or delivery) succeeds.
/// Home listens to put away its Getting started card (spec 0004, AC-15).
final bookingSucceededProvider = StateProvider<int>((ref) => 0);

/// The server's code for "you already have a ride within the hour" (spec 0003).
const nearbyBookingCode = 'nearby_booking';

/// Asks the rider the server's near booking question. True means book anyway.
typedef ConfirmNearbyBooking = Future<bool> Function(String question);

/// What the rider just booked, kept past the state reset so **Book another
/// car** can reopen the ride options for the same trip (spec 0003, AC-6).
class LastRideBooking {
  final String rideId;
  final LocationModel pickup;
  final LocationModel dropoff;
  final DateTime scheduleTime;
  final String vehicleType;

  /// The route's prices, which decide the vehicles offered (spec 0002).
  final List<VehicleEstimate> fareEstimates;

  const LastRideBooking({
    required this.rideId,
    required this.pickup,
    required this.dropoff,
    required this.scheduleTime,
    required this.vehicleType,
    this.fareEstimates = const [],
  });
}

class RideNotifier extends StateNotifier<RideState> {
  final Ref ref;
  StreamSubscription? _driverLocationSubscription;
  StreamSubscription? _activeRideSubscription;
  LastRideBooking? _lastRideBooking;

  /// The ride just booked, if [rideId] is it.
  LastRideBooking? lastRideBookingFor(String rideId) =>
      _lastRideBooking?.rideId == rideId ? _lastRideBooking : null;

  /// Pickup and drop-off an answer was asked for, so a slow answer for an old
  /// route never lands on a new one.
  String _pairKey() {
    final a = state.pickupLocation;
    final b = state.dropoffLocation;
    final more = [
      for (final p in state.extraPickups) 'p${p.latitude},${p.longitude}',
      for (final d in state.extraDrops) '${d.latitude},${d.longitude}',
    ].join('>');
    return '${a?.latitude},${a?.longitude}>${b?.latitude},${b?.longitude}>$more';
  }

  RideRepository get _repository => ref.read(rideRepositoryProvider);

  DeliveryRepository get _deliveryRepository =>
      ref.read(deliveryRepositoryProvider);

  RideNotifier(this.ref) : super(RideState()) {
    _listenToActiveRide();
  }

  @override
  void dispose() {
    _driverLocationSubscription?.cancel();
    _activeRideSubscription?.cancel();
    super.dispose();
  }

  void _listenToActiveRide() {
    _activeRideSubscription = _repository.activeRideStream.listen((ride) {
      state = state.copyWith(currentRide: ride);

      if (ride != null && ride.driver?.currentLocation != null) {
        state = state.copyWith(driverLocation: ride.driver!.currentLocation);
      }
    });
  }

  void setScheduledDate(DateTime date) async {
    state = state.copyWith(scheduleTime: date);
  }

  void setRideScheduleState(RideScheduleState scheduleState) {
    state = state.copyWith(rideScheduleState: scheduleState);
  }

  void setSelectedRideSlot(RideSlot? slot) {
    state = state.copyWith(selectedRideSlot: slot);
  }

  /// The rider picked another vehicle: unselect the option and price every
  /// option again for it, staying on the options sheet (spec 0002, AC-2).
  Future<void> selectVehicleType(String vehicleType) async {
    if (vehicleType == state.selectedVehicleType &&
        state.rideSlots.isNotEmpty) {
      return;
    }
    state = state.copyWith(
      selectedVehicleType: vehicleType,
      clearSelectedSlot: true,
    );
    await getAvailableSlots(keepSheet: true);
  }

  // ===========================================================================
  // LOCATION MANAGEMENT
  // ===========================================================================

  Future<void> setPickupLocation(LocationModel location) async {
    state = state.copyWith(pickupLocation: location, clearEstimates: true);
    if (state.dropoffLocation != null) {
      bool isDelivery = state.rideType == RideType.delivery;

      // show the confirm buttom.
      state = state.copyWith(
        rideScheduleState: isDelivery
            ? RideScheduleState.showDeliveryConfirmRoutes
            : RideScheduleState.showRideConfirmRoutes,
      );
      Future.wait([
        calculateRoute(),
        if (isDelivery) ...[calculateDeliveryFare()] else ...[calculateFare()],
      ]);
    }
  }

  Future<void> setDropoffLocation(LocationModel location) async {
    state = state.copyWith(dropoffLocation: location, clearEstimates: true);
    if (state.pickupLocation != null) {
      bool isDelivery = state.rideType == RideType.delivery;

      state = state.copyWith(
        rideScheduleState: isDelivery
            ? RideScheduleState.showDeliveryConfirmRoutes
            : RideScheduleState.showRideConfirmRoutes,
      );

      Future.wait([
        calculateRoute(),
        if (isDelivery) ...[calculateDeliveryFare()] else ...[calculateFare()],
      ]);
    }
  }

  /// The drops after the first, set before the pickup and first drop so
  /// the price asked for then covers every stop (spec 0007). Clears any
  /// extra pickups: a delivery has many drops or many pickups, never both.
  void setExtraDrops(List<LocationModel> drops) {
    state = state.copyWith(
      extraDrops: List.unmodifiable(drops),
      extraPickups: const [],
    );
  }

  /// The pickups after the first (spec 0007, `many_pickups`), set like
  /// [setExtraDrops]. Clears any extra drops (AC-2).
  void setExtraPickups(List<LocationModel> pickups) {
    state = state.copyWith(
      extraPickups: List.unmodifiable(pickups),
      extraDrops: const [],
    );
  }

  void setIsDelivery(bool isDelivery) {
    state = state.copyWith(
      rideType: isDelivery ? RideType.delivery : RideType.ride,
    );
  }

  Future<void> setRecipientContact(String contact) async {}

  void clearPickupLocation() {
    state = RideState(
      currentRide: state.currentRide,
      bookedRide: state.bookedRide,
      currentRequest: state.currentRequest,
      pickupLocation: null,
      dropoffLocation: state.dropoffLocation,
      scheduleTime: state.scheduleTime,
      isLoading: state.isLoading,
      errorMessage: state.errorMessage,
      estimatedDistance: state.estimatedDistance,
      estimatedDuration: state.estimatedDuration,
      estimatedFare: state.estimatedFare,
      driverLocation: state.driverLocation,
      fareEstimates: state.fareEstimates,
      savedCards: state.savedCards,
      walletBalance: state.walletBalance,
      rideHistory: state.rideHistory,
    );
  }

  void clearDropoffLocation() {
    state = RideState(
      currentRide: state.currentRide,
      bookedRide: state.bookedRide,
      currentRequest: state.currentRequest,
      pickupLocation: state.pickupLocation,
      dropoffLocation: null,
      scheduleTime: state.scheduleTime,
      isLoading: state.isLoading,
      errorMessage: state.errorMessage,
      estimatedDistance: state.estimatedDistance,
      estimatedDuration: state.estimatedDuration,
      estimatedFare: state.estimatedFare,
      driverLocation: state.driverLocation,
      fareEstimates: state.fareEstimates,
      savedCards: state.savedCards,
      walletBalance: state.walletBalance,
      rideHistory: state.rideHistory,
    );
  }

  // ===========================================================================
  // ROUTE CALCULATION
  // ===========================================================================

  /// Calculate route polyline from Google Maps Directions API
  Future<bool> calculateRoute() async {
    if (state.pickupLocation == null || state.dropoffLocation == null) {
      return false;
    }

    final asked = _pairKey();
    try {
      final mapsService = ref.read(googleMapsServiceProvider);
      final directions = await mapsService.getDirections(
        state.pickupLocation!,
        state.dropoffLocation!,
      );
      if (asked != _pairKey()) return false;

      if (directions != null) {
        final distance = directions['distance'] ?? 0.0;
        final duration = (directions['duration'] ?? 0.0).toInt();
        final polylinePointsString = directions['polylinePoints'] ?? '';

        // Decode polyline points
        final polylinePoints = polylinePointsString.isNotEmpty
            ? mapsService.decodePolyline(polylinePointsString)
            : <LatLng>[];

        state = state.copyWith(
          routePoints: polylinePoints,
          estimatedDistance: distance,
          estimatedDuration: duration,
        );
        return polylinePoints.isNotEmpty;
      }
      return false;
    } catch (e) {
      state = state.copyWith(errorMessage: plainErrorMessage(e));
      return false;
    }
  }

  // ===========================================================================
  // FARE ESTIMATES
  // ===========================================================================

  /// Fetch fare estimates from API
  Future<bool> calculateFare() async {
    if (state.pickupLocation == null || state.dropoffLocation == null) {
      state = state.copyWith(
        errorMessage: 'Please select pickup and destination',
      );
      return false;
    }

    state = state.copyWith(isLoading: true, errorMessage: null);

    try {
      final request = FareEstimateRequest(
        pickup: RideLocation(
          address: state.pickupLocation!.address ?? '',
          name: state.pickupLocation!.name ?? '',
          placeId: state.pickupLocation!.placeId ?? '',
          coordinates: RideCoordinates(
            latitude: state.pickupLocation!.latitude,
            longitude: state.pickupLocation!.longitude,
          ),
        ),
        dropoff: RideLocation(
          address: state.dropoffLocation!.address ?? '',
          name: state.dropoffLocation!.name ?? '',
          placeId: state.dropoffLocation!.placeId ?? '',
          coordinates: RideCoordinates(
            latitude: state.dropoffLocation!.latitude,
            longitude: state.dropoffLocation!.longitude,
          ),
        ),
      );

      final asked = _pairKey();
      final response = await _repository.getFareEstimates(request);
      if (asked != _pairKey()) return false;

      if (response.success && response.data != null) {
        state = state.copyWith(
          fareEstimates: response.data!.estimates,
          isLoading: false,
        );
        return true;
      } else {
        state = state.copyWith(
          errorMessage: response.message ?? 'Failed to get fare estimates',
          isLoading: false,
        );
        return false;
      }
    } catch (e) {
      state = state.copyWith(
        errorMessage: plainErrorMessage(e),
        isLoading: false,
      );
      return false;
    }
  }

  /// Prices every delivery vehicle for the selected package size in one
  /// request, then shows and selects the chips (spec 0002, AC-15 to AC-17, AC-20).
  Future<bool> calculateDeliveryFare() async {
    if (state.pickupLocation == null || state.dropoffLocation == null) {
      state = state.copyWith(
        errorMessage: 'Please select pickup and destination',
      );
      return false;
    }

    // A reply for a route or size the sender has since changed is dropped.
    final size = state.deliverySize;
    final asked = '${_pairKey()}#$size';
    bool stale() => asked != '${_pairKey()}#${state.deliverySize}';

    state = state.copyWith(
      deliveryPricesLoading: true,
      deliveryPricesFailed: false,
      errorMessage: null,
    );

    try {
      final request = DeliveryEstimateRequest(
        pickup: RideLocation(
          address: state.pickupLocation!.address ?? '',
          name: state.pickupLocation!.name ?? '',
          placeId: state.pickupLocation!.placeId ?? '',
          coordinates: RideCoordinates(
            latitude: state.pickupLocation!.latitude,
            longitude: state.pickupLocation!.longitude,
          ),
        ),
        dropoff: RideLocation(
          address: state.dropoffLocation!.address ?? '',
          name: state.dropoffLocation!.name ?? '',
          placeId: state.dropoffLocation!.placeId ?? '',
          coordinates: RideCoordinates(
            latitude: state.dropoffLocation!.latitude,
            longitude: state.dropoffLocation!.longitude,
          ),
        ),
        packageSize: size,
        stops: state.stopDrafts,
      );

      final response = await _deliveryRepository.getDeliveryEstimate(request);
      if (stale()) return false;

      if (response.success && response.data != null) {
        final estimates = response.data!.estimates;
        final vehicle = pickDeliveryVehicle(
          offeredDeliveryEstimatesFor(estimates, size),
          state.deliveryVehicle,
        );
        state = state.copyWith(
          deliveryEstimates: estimates,
          deliveryVehicle: vehicle,
          clearDeliveryVehicle: vehicle == null,
          deliveryPricesLoading: false,
        );
        return true;
      }
      // The sheet says "Couldn't load prices" with Try again. A multi stop
      // route that couldn't be planned says so, in the server's words (AC-5).
      state = state.copyWith(
        deliveryPricesLoading: false,
        deliveryPricesFailed: true,
        deliveryPricesError: state.isMultiStop ? response.message : null,
      );
      return false;
    } catch (_) {
      if (stale()) return false;
      state = state.copyWith(
        deliveryPricesLoading: false,
        deliveryPricesFailed: true,
      );
      return false;
    }
  }

  /// The sender picked another package size: price every vehicle again.
  Future<void> setDeliverySize(String size) async {
    if (size == state.deliverySize) return;
    // The old size's prices go, so none of them is ever shown for this size.
    state = state.copyWith(deliverySize: size, deliveryEstimates: const []);
    await calculateDeliveryFare();
  }

  /// The sender picked another vehicle chip.
  void selectDeliveryVehicle(String vehicleType) {
    state = state.copyWith(deliveryVehicle: vehicleType);
  }

  // ===========================================================================
  // RIDE BOOKING
  // ===========================================================================

  /// Get available slots for shared rides on a specific date
  Future<void> getAvailableSlots({bool keepSheet = false}) async {
    if (state.pickupLocation == null ||
        state.dropoffLocation == null ||
        state.scheduleTime == null) {
      state = state.copyWith(
        errorMessage: 'Please select pickup, destination, and date',
      );
      return;
    }

    state = state.copyWith(
      isLoading: true,
      rideScheduleState: keepSheet ? null : RideScheduleState.showSearchingRide,
      searchFailed: false,
      errorMessage: null,
    );

    final askedFor = state.selectedVehicleType;
    try {
      final response = await _repository.getAvailableSlots(
        AvailableSlotsRequest(
          pickup: RideLocation(
            name: state.pickupLocation!.name ?? '',
            address: state.pickupLocation!.address ?? '',
            coordinates: RideCoordinates(
              latitude: state.pickupLocation!.latitude,
              longitude: state.pickupLocation!.longitude,
            ),
          ),
          dropoff: RideLocation(
            name: state.dropoffLocation!.name ?? '',
            address: state.dropoffLocation!.address ?? '',
            coordinates: RideCoordinates(
              latitude: state.dropoffLocation!.latitude,
              longitude: state.dropoffLocation!.longitude,
            ),
          ),
          scheduledTime: state.scheduleTime ?? DateTime.now(),
          vehicleType: askedFor,
        ),
      );
      // The rider picked another vehicle while this was loading: its own
      // answer is on the way.
      if (askedFor != state.selectedVehicleType) return;

      state = state.copyWith(isLoading: false);

      if (response.success && response.data != null) {
        state = state.copyWith(
          rideSlots: response.data!.slots,
          rideScheduleState: RideScheduleState.showAvailableRides,
        );
      } else {
        state = state.copyWith(
          errorMessage: plainServerMessage(
            response.message,
            'We could not find rides right now. Please try again.',
          ),
          // On the options sheet, never leave another vehicle's prices up.
          rideSlots: keepSheet ? const [] : null,
          searchFailed: !keepSheet,
        );
      }
    } catch (e) {
      if (askedFor != state.selectedVehicleType) return;
      state = state.copyWith(
        errorMessage: plainErrorMessage(e),
        isLoading: false,
        rideSlots: keepSheet ? const [] : null,
        searchFailed: !keepSheet,
      );
    }
  }

  /// Leave a failed search and go back to the route summary.
  void cancelSlotSearch() {
    state = state.copyWith(
      rideScheduleState: state.rideType == RideType.delivery
          ? RideScheduleState.showDeliveryConfirmRoutes
          : RideScheduleState.showRideConfirmRoutes,
      searchFailed: false,
    );
  }

  /// The Getting started tips go away for good once any booking succeeds.
  void _onBookingSucceeded() {
    ref
        .read(userRepositoryProvider)
        .storeFlag(UserRepository.riderGettingStartedDoneKey);
    ref.read(bookingSucceededProvider.notifier).state++;
  }

  /// Book a ride with selected vehicle type.
  ///
  /// When the server says the rider already has a ride within the hour, the
  /// rider is asked through [confirmNearby]; a yes sends the same booking again
  /// with `allowNearby`, a no books nothing and leaves the sheet as it was
  /// (spec 0003, AC-3).
  Future<BookedRide?> bookRide({
    String? rideType,
    String? joinRideId,
    ConfirmNearbyBooking? confirmNearby,
  }) async {
    if (state.pickupLocation == null ||
        state.dropoffLocation == null ||
        state.scheduleTime == null) {
      state = state.copyWith(
        errorMessage: 'Please select pickup, destination, and date',
      );
      return null;
    }

    state = state.copyWith(isLoading: true, errorMessage: null);

    // Fixed now, so the repeat after the rider's yes is the same booking.
    final pickup = state.pickupLocation!;
    final dropoff = state.dropoffLocation!;
    final scheduleTime = state.scheduleTime!;
    final vehicleType = state.selectedVehicleType;
    final fareEstimates = state.fareEstimates;

    RideLocation at(LocationModel l) => RideLocation(
      name: l.name ?? '',
      address: l.address ?? '',
      coordinates: RideCoordinates(
        latitude: l.latitude,
        longitude: l.longitude,
      ),
    );
    BookRideRequest request({bool allowNearby = false}) => BookRideRequest(
      pickup: at(pickup),
      dropoff: at(dropoff),
      rideType: rideType,
      vehicleType: vehicleType,
      joinRideId: joinRideId,
      scheduledTime: scheduleTime,
      allowNearby: allowNearby,
    );

    try {
      var response = await _repository.bookRide(request());

      if (_asksAboutNearby(response) && confirmNearby != null) {
        state = state.copyWith(isLoading: false);
        if (!await confirmNearby(response.message!)) return null;
        state = state.copyWith(isLoading: true, errorMessage: null);
        response = await _repository.bookRide(request(allowNearby: true));
      }

      if (response.success && response.data != null) {
        final booked = response.data!.ride;
        // Book another car is for a car the rider booked, never a seat on
        // someone else's shared trip.
        _lastRideBooking = joinRideId != null
            ? null
            : LastRideBooking(
                rideId: booked.id,
                pickup: pickup,
                dropoff: dropoff,
                scheduleTime: scheduleTime,
                vehicleType: vehicleType,
                fareEstimates: fareEstimates,
              );
        state = RideState(); // back to first state
        _onBookingSucceeded();
        return booked;
      } else {
        state = state.copyWith(
          errorMessage: response.message ?? 'Failed to book ride',
          isLoading: false,
        );
        return null;
      }
    } catch (e) {
      state = state.copyWith(
        errorMessage: plainErrorMessage(e),
        isLoading: false,
      );
      return null;
    }
  }

  bool _asksAboutNearby(ApiResponse<dynamic> response) =>
      !response.success &&
      response.statusCode == 409 &&
      response.errorCode == nearbyBookingCode &&
      (response.message?.trim().isNotEmpty ?? false);

  /// **Book another car**: the ride options again for the trip just booked,
  /// same route, date, time and vehicle, with no option selected (AC-6).
  Future<void> bookAnotherCar() async {
    final last = _lastRideBooking;
    if (last == null) return;
    state = state.copyWith(
      rideType: RideType.ride,
      pickupLocation: last.pickup,
      dropoffLocation: last.dropoff,
      scheduleTime: last.scheduleTime,
      selectedVehicleType: last.vehicleType,
      fareEstimates: last.fareEstimates,
      clearSelectedSlot: true,
      errorMessage: null,
    );
    unawaited(calculateRoute());
    await getAvailableSlots();
  }

  /// Book a delivery with selected vehicle type
  Future<BookedDelivery?> bookDelivery({
    required String recipientName,
    required String recipientPhone,
    required String packageDescription,
    String? comment,
    ConfirmNearbyBooking? confirmNearby,
    // Multi stop only: each stop's contact and package, in the order of
    // [RideState.stopDrafts] (spec 0007, AC-7).
    List<DeliveryStopDraft> stops = const [],
  }) async {
    if (state.pickupLocation == null || state.dropoffLocation == null) {
      state = state.copyWith(
        errorMessage: 'Please select pickup and destination',
      );
      return null;
    }
    // The vehicle and size the sender picked on the delivery sheet (AC-18).
    final deliveryVehicle = state.deliveryVehicle;
    final deliverySize = state.deliverySize;
    if (deliveryVehicle == null) {
      state = state.copyWith(errorMessage: 'Pick a vehicle for your delivery.');
      return null;
    }

    state = state.copyWith(
      isLoading: true,
      recipientName: recipientName,
      recipientPhone: recipientPhone,
      packageDescription: packageDescription,
      comment: comment,
      errorMessage: null,
    );

    // Fixed now, so the repeat after the rider's yes is the same booking.
    final scheduledTime = DateTime.now().add(Duration(hours: 2));
    try {
      BookDeliveryRequest request({bool allowNearby = false}) =>
          BookDeliveryRequest(
            pickup: RideLocation(
              name: state.pickupLocation!.name ?? '',
              address: state.pickupLocation!.address ?? '',
              coordinates: RideCoordinates(
                latitude: state.pickupLocation!.latitude,
                longitude: state.pickupLocation!.longitude,
              ),
            ),
            dropoff: RideLocation(
              name: state.dropoffLocation!.name ?? '',
              address: state.dropoffLocation!.address ?? '',
              coordinates: RideCoordinates(
                latitude: state.dropoffLocation!.latitude,
                longitude: state.dropoffLocation!.longitude,
              ),
            ),
            recipient: DeliveryRecipient(
              name: recipientName,
              phone: recipientPhone,
              notes: comment,
            ),
            package: DeliveryPackage(
              description: packageDescription,
              size: deliverySize,
            ),
            vehicleType: deliveryVehicle,
            scheduledTime: scheduledTime,
            userNotes: comment,
            allowNearby: allowNearby,
            stops: stops,
            // The total the sender saw; the server holds the booking to it.
            expectedTotal: stops.isEmpty
                ? null
                : state.deliveryEstimate?.fare.totalFare,
          );

      var response = await _deliveryRepository.bookDelivery(request());

      // Same near booking question as a ride (spec 0003, AC-10).
      if (_asksAboutNearby(response) && confirmNearby != null) {
        state = state.copyWith(isLoading: false);
        if (!await confirmNearby(response.message!)) return null;
        state = state.copyWith(isLoading: true, errorMessage: null);
        response = await _deliveryRepository.bookDelivery(
          request(allowNearby: true),
        );
      }

      if (response.success && response.data != null) {
        state = RideState(); // back to first state
        _onBookingSucceeded();
        return response.data!.delivery;
      } else {
        state = state.copyWith(
          errorMessage: response.message ?? 'Failed to book delivery',
          errorCode: response.errorCode,
          isLoading: false,
        );
        // The price moved since the sheet showed it: show the new prices,
        // and the sender confirms by booking again (spec 0007, AC-7).
        if (response.errorCode == 'price_changed') {
          final message = state.errorMessage;
          await calculateDeliveryFare();
          state = state.copyWith(errorMessage: message);
        }
        return null;
      }
    } catch (e) {
      state = state.copyWith(
        errorMessage: plainErrorMessage(e),
        isLoading: false,
      );
      return null;
    }
  }

  /// Legacy request ride method for local testing
  Future<bool> requestRide({
    required String userId,
    required String userName,
    required String paymentMethod,
  }) async {
    if (state.pickupLocation == null || state.dropoffLocation == null) {
      state = state.copyWith(
        errorMessage: 'Please select pickup and destination',
      );
      return false;
    }

    state = state.copyWith(isLoading: true, errorMessage: null);

    try {
      final request = await _repository.createRideRequest(
        userId: userId,
        userName: userName,
        pickupLocation: state.pickupLocation!,
        destinationLocation: state.dropoffLocation!,
      );

      state = state.copyWith(currentRequest: request, isLoading: false);
      _onBookingSucceeded();
      return true;
    } catch (e) {
      state = state.copyWith(
        errorMessage: plainErrorMessage(e),
        isLoading: false,
      );
      return false;
    }
  }

  // ===========================================================================
  // PAYMENT
  // ===========================================================================

  /// Initialize payment for a ride
  Future<InitPaymentResponse?> initializePayment({
    required String rideId,
    required String paymentMethod,
  }) async {
    state = state.copyWith(isLoading: true, errorMessage: null);

    try {
      final request = InitPaymentRequest(
        rideId: rideId,
        paymentMethod: paymentMethod,
      );

      final response = await _repository.initializePayment(request);

      if (response.success && response.data != null) {
        state = state.copyWith(isLoading: false);
        return response.data;
      } else {
        state = state.copyWith(
          errorMessage: response.message ?? 'Failed to initialize payment',
          isLoading: false,
        );
        return null;
      }
    } catch (e) {
      state = state.copyWith(
        errorMessage: plainErrorMessage(e),
        isLoading: false,
      );
      return null;
    }
  }

  /// Pay with saved card
  Future<InitPaymentResponse?> payWithSavedCard({
    required String rideId,
    required String cardId,
  }) async {
    state = state.copyWith(isLoading: true, errorMessage: null);

    try {
      final request = PayWithSavedCardRequest(rideId: rideId, cardId: cardId);

      final response = await _repository.payWithSavedCard(request);

      if (response.success && response.data != null) {
        state = state.copyWith(isLoading: false);
        return response.data;
      } else {
        state = state.copyWith(
          errorMessage: response.message ?? 'Failed to process payment',
          isLoading: false,
        );
        return null;
      }
    } catch (e) {
      state = state.copyWith(
        errorMessage: plainErrorMessage(e),
        isLoading: false,
      );
      return null;
    }
  }

  /// Verify payment
  Future<bool> verifyPayment(String reference) async {
    state = state.copyWith(isLoading: true, errorMessage: null);

    try {
      final response = await _repository.verifyPayment(reference);

      if (response.success && response.data != null) {
        // Check if payment was successful based on status
        final isVerified = response.data!.status == 'success';
        state = state.copyWith(isLoading: false);
        return isVerified;
      } else {
        state = state.copyWith(
          errorMessage: response.message ?? 'Payment verification failed',
          isLoading: false,
        );
        return false;
      }
    } catch (e) {
      state = state.copyWith(
        errorMessage: plainErrorMessage(e),
        isLoading: false,
      );
      return false;
    }
  }

  // ===========================================================================
  // SAVED CARDS
  // ===========================================================================

  /// Fetch saved cards
  Future<bool> fetchSavedCards() async {
    state = state.copyWith(isLoading: true, errorMessage: null);

    try {
      final response = await _repository.getSavedCards();

      if (response.success && response.data != null) {
        state = state.copyWith(
          savedCards: response.data!.cards,
          isLoading: false,
        );
        return true;
      } else {
        state = state.copyWith(
          errorMessage: response.message ?? 'Failed to get saved cards',
          isLoading: false,
        );
        return false;
      }
    } catch (e) {
      state = state.copyWith(
        errorMessage: plainErrorMessage(e),
        isLoading: false,
      );
      return false;
    }
  }

  /// Delete a saved card
  Future<bool> deleteSavedCard(String cardId) async {
    state = state.copyWith(isLoading: true, errorMessage: null);

    try {
      final response = await _repository.deleteSavedCard(cardId);

      if (response.success) {
        // Remove card from state
        final updatedCards = state.savedCards
            .where((c) => c.id != cardId)
            .toList();
        state = state.copyWith(savedCards: updatedCards, isLoading: false);
        return true;
      } else {
        state = state.copyWith(
          errorMessage: response.message ?? 'Failed to delete card',
          isLoading: false,
        );
        return false;
      }
    } catch (e) {
      state = state.copyWith(
        errorMessage: plainErrorMessage(e),
        isLoading: false,
      );
      return false;
    }
  }

  /// Set default card
  Future<bool> setDefaultCard(String cardId) async {
    state = state.copyWith(isLoading: true, errorMessage: null);

    try {
      final response = await _repository.setDefaultCard(cardId);

      if (response.success) {
        // Update cards in state
        final updatedCards = state.savedCards.map((c) {
          return SavedCard(
            id: c.id,
            cardType: c.cardType,
            last4: c.last4,
            expMonth: c.expMonth,
            expYear: c.expYear,
            bank: c.bank,
            brand: c.brand,
            isDefault: c.id == cardId,
          );
        }).toList();
        state = state.copyWith(savedCards: updatedCards, isLoading: false);
        return true;
      } else {
        state = state.copyWith(
          errorMessage: response.message ?? 'Failed to set default card',
          isLoading: false,
        );
        return false;
      }
    } catch (e) {
      state = state.copyWith(
        errorMessage: plainErrorMessage(e),
        isLoading: false,
      );
      return false;
    }
  }

  // ===========================================================================
  // WALLET
  // ===========================================================================

  /// Fetch wallet balance
  Future<bool> fetchWalletBalance() async {
    state = state.copyWith(isLoading: true, errorMessage: null);

    try {
      final response = await _repository.getWalletBalance();

      if (response.success && response.data != null) {
        state = state.copyWith(walletBalance: response.data, isLoading: false);
        return true;
      } else {
        state = state.copyWith(
          errorMessage: response.message ?? 'Failed to get wallet balance',
          isLoading: false,
        );
        return false;
      }
    } catch (e) {
      state = state.copyWith(
        errorMessage: plainErrorMessage(e),
        isLoading: false,
      );
      return false;
    }
  }

  /// Top up wallet
  Future<WalletTopUpResponse?> topUpWallet(double amount) async {
    state = state.copyWith(isLoading: true, errorMessage: null);

    try {
      final request = WalletTopUpRequest(amount: amount);
      final response = await _repository.topUpWallet(request);

      if (response.success && response.data != null) {
        state = state.copyWith(isLoading: false);
        return response.data;
      } else {
        state = state.copyWith(
          errorMessage: response.message ?? 'Failed to top up wallet',
          isLoading: false,
        );
        return null;
      }
    } catch (e) {
      state = state.copyWith(
        errorMessage: plainErrorMessage(e),
        isLoading: false,
      );
      return null;
    }
  }

  // ===========================================================================
  // RIDE HISTORY
  // ===========================================================================

  /// Fetch ride history
  Future<bool> fetchRideHistory({
    int page = 1,
    int limit = 20,
    String? status,
  }) async {
    state = state.copyWith(isLoading: true, errorMessage: null);

    try {
      final response = await _repository.getRideHistory(
        page: page,
        limit: limit,
        status: status,
      );

      if (response.success && response.data != null) {
        final data = response.data!;
        state = state.copyWith(
          // Page 1 starts the list again; later pages add to it.
          rideHistory: mergeRidePage(
            page <= 1 ? const [] : state.rideHistory,
            data.rides,
          ),
          historyHasMore: data.pagination.hasMore,
          isLoading: false,
        );
        return true;
      } else {
        state = state.copyWith(
          errorMessage: plainServerMessage(
            response.message,
            'We could not load your rides. Please try again.',
          ),
          isLoading: false,
        );
        return false;
      }
    } catch (e) {
      state = state.copyWith(
        errorMessage: plainErrorMessage(e),
        isLoading: false,
      );
      return false;
    }
  }

  // ===========================================================================
  // ACTIVE RIDE
  // ===========================================================================

  /// Fetch active ride from API
  Future<bool> fetchActiveRide() async {
    state = state.copyWith(isLoading: true, errorMessage: null);

    try {
      final response = await _repository.getActiveRideFromApi();

      if (response.success && response.data != null) {
        state = state.copyWith(
          bookedRide: response.data!.ride,
          isLoading: false,
        );
        return true;
      } else {
        state = state.copyWith(
          errorMessage: response.message,
          isLoading: false,
        );
        return false;
      }
    } catch (e) {
      state = state.copyWith(
        errorMessage: plainErrorMessage(e),
        isLoading: false,
      );
      return false;
    }
  }

  /// Pick the rider's current ride back up when the app starts, quietly (no
  /// loading state, no error). Otherwise a rider who reopens the app while
  /// their driver is on the way would stop sharing their spot (spec 0004,
  /// AC-4). A ride booked in the meantime wins. Only a ride happening now
  /// comes back: `/rides/active` also lists upcoming rides, and a ride matched
  /// for tomorrow must not share the rider's spot today.
  Future<void> restoreActiveRide() async {
    if (state.bookedRide != null) return;
    try {
      final response = await _repository.getActiveRideFromApi();
      final ride = response.data?.ride;
      if (response.success &&
          ride != null &&
          _isHappeningNow(ride) &&
          state.bookedRide == null) {
        state = state.copyWith(bookedRide: ride);
      }
    } catch (_) {
      // No ride restored; the next live update will bring it in.
    }
  }

  /// Same rule as the server's current ride: on the way or under way, or
  /// matched and due within the hour.
  static bool _isHappeningNow(BookedRide ride) {
    switch (ride.status) {
      case 'driver_arriving':
      case 'in_progress':
        return true;
      case 'matched':
        final at = ride.scheduledTime;
        return at == null ||
            !at.isAfter(DateTime.now().add(const Duration(hours: 1)));
      default:
        return false;
    }
  }

  /// Move the driver marker to a live position from the socket.
  void updateDriverLocation(double latitude, double longitude) {
    state = state.copyWith(
      driverLocation: LocationModel(latitude: latitude, longitude: longitude),
    );
  }

  /// Reload the booked ride after a live update, without a loading state, so
  /// screens move on to its new status (matched, arrived, started, finished,
  /// cancelled). A failed reload keeps what is shown.
  Future<void> refreshBookedRide(String rideId) async {
    try {
      final response = await _repository.getRideById(rideId);
      if (response.success && response.data != null) {
        state = state.copyWith(bookedRide: response.data);
      }
    } catch (_) {
      // Keep the current ride; the next update or push will catch up.
    }
  }

  /// Get ride details by ID
  Future<BookedRide?> getRideById(String rideId) async {
    state = state.copyWith(isLoading: true, errorMessage: null);

    try {
      final response = await _repository.getRideById(rideId);

      if (response.success && response.data != null) {
        state = state.copyWith(isLoading: false);
        return response.data;
      } else {
        state = state.copyWith(
          errorMessage: response.message ?? 'Failed to get ride details',
          isLoading: false,
        );
        return null;
      }
    } catch (e) {
      state = state.copyWith(
        errorMessage: plainErrorMessage(e),
        isLoading: false,
      );
      return null;
    }
  }

  // ===========================================================================
  // CANCEL RIDE
  // ===========================================================================

  /// Cancel a ride via API
  Future<bool> cancelRide(String rideId, {String? reason}) async {
    state = state.copyWith(isLoading: true, errorMessage: null);

    try {
      final request = CancelRideRequest(reason: reason ?? 'User cancelled');
      final response = await _repository.cancelRide(rideId, request);

      if (response.success) {
        // Clear the current ride state
        state = RideState();
        return true;
      } else {
        state = state.copyWith(
          errorMessage: response.message ?? 'Failed to cancel ride',
          isLoading: false,
        );
        return false;
      }
    } catch (e) {
      state = state.copyWith(
        errorMessage: plainErrorMessage(e),
        isLoading: false,
      );
      return false;
    }
  }

  // ===========================================================================
  // RATE RIDE
  // ===========================================================================

  /// Rate a completed ride
  Future<bool> rateRide(
    String rideId, {
    required int rating,
    String? comment,
  }) async {
    state = state.copyWith(isLoading: true, errorMessage: null);

    try {
      final request = RateRideRequest(rating: rating, comment: comment);

      final response = await _repository.rateRide(rideId, request);

      if (response.success) {
        state = state.copyWith(isLoading: false);
        return true;
      } else {
        state = state.copyWith(
          errorMessage: response.message ?? 'Failed to rate ride',
          isLoading: false,
        );
        return false;
      }
    } catch (e) {
      state = state.copyWith(
        errorMessage: plainErrorMessage(e),
        isLoading: false,
      );
      return false;
    }
  }

  // ===========================================================================
  // UTILITY
  // ===========================================================================

  Future<void> completeRide(String rideId) async {
    state = state.copyWith(isLoading: true);

    try {
      await _repository.completeRide(rideId);
      state = RideState();
    } catch (e) {
      state = state.copyWith(
        errorMessage: plainErrorMessage(e),
        isLoading: false,
      );
    }
  }

  void clearRoute() {
    state = RideState();
  }

  void clearError() {
    state = state.copyWith(errorMessage: null);
  }
}
