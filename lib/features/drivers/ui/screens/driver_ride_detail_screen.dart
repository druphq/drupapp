import 'package:drup/features/drivers/model/request_stops.dart';
import 'package:drup/features/calls/model/call.dart';
import 'package:drup/features/calls/repository/calls_repository.dart';
import 'package:drup/features/calls/ui/widgets/call_button.dart';
import 'package:drup/features/chat/provider/chat_list_notifier.dart';
import 'package:drup/features/chat/ui/widgets/chat_button.dart';
import 'dart:async';

import 'package:drup/utils/photo_url.dart';
import 'package:drup/utils/api_time.dart';
import 'package:drup/features/drivers/provider/driver_notifier.dart';
import 'package:drup/network/api_exceptions.dart';
import 'package:drup/resources/app_dimen.dart';
import 'package:drup/theme/app_colors.dart';
import 'package:drup/theme/app_style.dart';
import 'package:drup/utils/convert_util.dart';
import 'package:drup/utils/extension.dart';
import 'package:drup/utils/util_functions.dart';
import 'package:flutter/material.dart';
import 'package:drup/features/drivers/model/ride_kind.dart';
import 'package:drup/features/drivers/ui/widgets/delivery_stops_card.dart';
import 'package:drup/features/passenger/model/delivery_stop.dart';
import 'package:drup/features/drivers/model/ride_status_label.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gap/gap.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:drup/theme/map_style.dart';

/// Driver-side ride detail screen.
///
/// Receives a [Map<String, dynamic>] ride object and displays its full info
/// plus driver-specific lifecycle actions (arrived, start, complete, cancel,
/// and per-passenger actions for shared rides).
class DriverRideDetailScreen extends ConsumerStatefulWidget {
  const DriverRideDetailScreen({super.key, required this.ride});
  final Map<String, dynamic> ride;

  @override
  ConsumerState<DriverRideDetailScreen> createState() =>
      _DriverRideDetailScreenState();
}

class _DriverRideDetailScreenState
    extends ConsumerState<DriverRideDetailScreen> {
  late Map<String, dynamic> _ride;
  bool _isActioning = false;
  List<Map<String, dynamic>> _passengers = [];
  bool _loadingPassengers = false;

  /// Whether the driver may call the rider in the app, read fresh from the
  /// server (spec 0009, AC-3). A shared ride's passengers carry their own.
  CallingWindow _calling = CallingWindow.closed;

  /// The wait at the current stop, counted down from the server's
  /// `waitSecondsLeft` (spec 0007, AC-12), never from this phone's clock.
  Timer? _waitTimer;
  int? _waitLeft;

  @override
  void initState() {
    super.initState();
    _ride = Map<String, dynamic>.from(widget.ride);
    _calling = CallingWindow.fromJson(_ride['calling']);
    _loadPassengersIfShared();
    _loadCalling();
    _syncWait();
  }

  @override
  void dispose() {
    _waitTimer?.cancel();
    super.dispose();
  }

  /// Start the countdown for the current stop once the driver is there.
  void _syncWait() {
    _waitTimer?.cancel();
    final stop = currentDeliveryStop(_stops);
    if (stop == null || stop.status != DeliveryStopStatus.arrived) {
      _waitLeft = null;
      return;
    }
    _waitLeft = stop.waitSecondsLeft ?? 0;
    if (_waitLeft! <= 0) return;
    _waitTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return t.cancel();
      setState(() => _waitLeft = (_waitLeft ?? 0) - 1);
      if ((_waitLeft ?? 0) <= 0) t.cancel();
    });
  }

  // ---------------------------------------------------------------------------
  // Data helpers
  // ---------------------------------------------------------------------------

  String get _status => (_ride['status'] ?? '').toString().toLowerCase();

  String get _rideId => (_ride['_id'] ?? _ride['id'] ?? '').toString();

  bool get _isDelivery =>
      isDeliveryRideType(_ride['rideType'] ?? _ride['ride_type']);

  /// The server names shared rides `shared_2` and `shared_3`.
  bool get _isShared =>
      isSharedRideType(_ride['rideType'] ?? _ride['ride_type']);

  Map<String, dynamic>? get _recipient => _ride['recipient'] is Map
      ? Map<String, dynamic>.from(_ride['recipient'] as Map)
      : null;

  String get _recipientName => (_recipient?['name'] ?? '').toString().trim();

  String get _recipientPhone => (_recipient?['phone'] ?? '').toString().trim();

  /// A multi stop delivery's stops, in order; empty otherwise (spec 0007).
  List<DeliveryStop> get _stops =>
      DeliveryStop.listFrom(_ride['deliveryStops']);

  bool get _isMultiStop => _stops.isNotEmpty;

  /// A multi stop delivery is worked stop by stop, never with the single
  /// delivery steps (spec 0007, AC-14).
  DeliveryStep get _deliveryStep => _isDelivery && !_isMultiStop
      ? deliveryStepFor(_status)
      : DeliveryStep.none;

  Map<String, dynamic> get _pickup => _ride['pickup'] is Map
      ? _ride['pickup'] as Map<String, dynamic>
      : <String, dynamic>{};

  Map<String, dynamic> get _dropoff => _ride['dropoff'] is Map
      ? _ride['dropoff'] as Map<String, dynamic>
      : <String, dynamic>{};

  Map<String, dynamic>? get _fare =>
      _ride['fare'] is Map ? _ride['fare'] as Map<String, dynamic> : null;

  double _num(dynamic v) => (v is num ? v.toDouble() : 0.0);

  DateTime get _createdAt =>
      parseApiTime(_ride['createdAt'] ?? _ride['created_at']) ?? DateTime.now();

  String get _vehicleType =>
      (_ride['vehicleType'] ?? _ride['vehicle_type'] ?? '').toString();

  String get _rideType =>
      (_ride['rideType'] ?? _ride['ride_type'] ?? '').toString();

  String get _rideNumber =>
      (_ride['rideNumber'] ?? _ride['ride_number'] ?? '').toString();

  Map<String, dynamic>? get _passengerInfo {
    if (_ride['passenger'] is Map) {
      return _ride['passenger'] as Map<String, dynamic>;
    }
    if (_ride['user'] is Map) {
      return _ride['user'] as Map<String, dynamic>;
    }
    return null;
  }

  // ---------------------------------------------------------------------------
  // Lifecycle action checks
  // ---------------------------------------------------------------------------

  /// For shared rides, arrival is per-passenger (not ride-level).
  bool get _canArrive =>
      !_isShared &&
      !_isMultiStop &&
      (!_isDelivery || _deliveryStep == DeliveryStep.arrive) &&
      (_status == 'matched' || _status == 'confirmed' || _status == 'accepted');

  /// For shared rides, start only when all passengers are picked up or no-show.
  bool get _canStart {
    // The server calls "driver is at the pickup" driver_arriving.
    if (_isDelivery) return false; // a delivery starts at "Picked up package"
    if (_status != 'driver_arriving') return false;
    if (_isShared) return _allPickedUp;
    return true;
  }

  /// For shared rides, complete only when all passengers are dropped off or no-show.
  bool get _canComplete {
    if (_isDelivery) return false; // a delivery finishes with the code
    if (_status != 'in_progress' && _status != 'picked_up') return false;
    if (_isShared) return _allDroppedOff;
    return true;
  }

  /// Once any stop has moved, the driver hands back only through support
  /// (spec 0007, AC-14).
  bool get _canCancel =>
      _status != 'completed' &&
      _status != 'cancelled' &&
      _status != 'expired' &&
      !_stops.any((s) => s.status != DeliveryStopStatus.pending);

  // ---------------------------------------------------------------------------
  // Shared ride aggregate checks
  // ---------------------------------------------------------------------------

  bool get _allPickedUp {
    if (_passengers.isEmpty) return false;
    return _passengers.every((p) {
      final s = (p['status'] ?? '').toString().toLowerCase();
      return s == 'picked_up' || s == 'no_show';
    });
  }

  bool get _allDroppedOff {
    if (_passengers.isEmpty) return false;
    return _passengers.every((p) {
      final s = (p['status'] ?? '').toString().toLowerCase();
      return s == 'dropped_off' || s == 'no_show';
    });
  }

  // ---------------------------------------------------------------------------
  // Fetch passengers for shared rides
  // ---------------------------------------------------------------------------

  /// The ride may have come from history without `calling`; read it fresh.
  Future<void> _loadCalling() async {
    if (_rideId.isEmpty) return;
    final calling = await ref.read(callsRepositoryProvider).callingFor(_rideId);
    if (mounted) setState(() => _calling = calling);
  }

  Future<void> _loadPassengersIfShared() async {
    if (!_isShared || _rideId.isEmpty) return;
    setState(() => _loadingPassengers = true);
    final notifier = ref.read(driverNotifierProvider.notifier);
    final result = await notifier.getPassengers(_rideId);
    if (mounted) {
      setState(() {
        _passengers = result;
        _loadingPassengers = false;
      });
    }
  }

  // ---------------------------------------------------------------------------
  // Build
  // ---------------------------------------------------------------------------

  /// Follow the active job while this screen is open, so a stop changed
  /// elsewhere (an admin closing a return stop, the same job on a second
  /// phone) shows here too, and a job that ended elsewhere closes the screen
  /// instead of offering stops that are gone (spec 0007, AC-10). Any ride,
  /// not only a multi stop job: a ride the rider cancelled used to stay open
  /// with buttons the server refuses.
  void _followActiveJob(
    Map<String, dynamic>? before,
    Map<String, dynamic>? now,
  ) {
    String? idOf(Map<String, dynamic>? r) =>
        (r?['_id'] ?? r?['id'])?.toString();
    if (!mounted) return;
    if (idOf(now) == _rideId) {
      if (_isMultiStop && now!['deliveryStops'] is List) {
        setState(() => _takeStopAnswer(now));
      }
      return;
    }
    // The driver's own last stop also clears the job: that answer shows
    // "All stops finished" here, so only a job ended elsewhere closes it.
    final finishedHere =
        _isActioning || {'completed', 'cancelled'}.contains(_ride['status']);
    if (now == null && idOf(before) == _rideId && !finishedHere) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Text('This job has ended.')));
      Navigator.of(context).maybePop();
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<Map<String, dynamic>?>(
      driverNotifierProvider.select((s) => s.activeRide),
      _followActiveJob,
    );
    return Scaffold(
      backgroundColor: context.colors.background,
      appBar: _buildAppBar(),
      bottomNavigationBar: _buildBottomActions(),
      body: ListView(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        children: [
          _buildHeaderCard(),
          const Gap(12),
          _buildMapPreview(),
          const Gap(12),
          if (_isMultiStop)
            DeliveryStopsCard(stops: _stops)
          else
            _buildRouteCard(),
          const Gap(12),
          _buildPassengerCard(),
          const Gap(12),
          if (_isDelivery && _recipient != null && !_isMultiStop) ...[
            _buildRecipientCard(),
            const Gap(12),
          ],
          if (_isShared) ...[_buildSharedPassengersCard(), const Gap(12)],
          if (_fare != null) ...[_buildFareCard(), const Gap(12)],
          _buildHelpCard(),
          const Gap(24),
        ],
      ),
    );
  }

  PreferredSizeWidget _buildAppBar() {
    return AppBar(
      backgroundColor: context.colors.surface,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: true,
      title: Text(
        'Ride Details',
        style: TextStyles.t1.copyWith(
          fontSize: FontSizes.s18,
          fontWeight: FontWeight.w700,
        ),
      ),
      leading: IconButton(
        icon: Icon(Icons.close, color: context.colors.textPrimary),
        onPressed: () => Navigator.of(context).pop(),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Header card
  // ---------------------------------------------------------------------------

  Widget _buildHeaderCard() {
    final dateStr = DateFormat('dd MMM yyyy  •  hh:mm a').format(_createdAt);

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: context.colors.surface,
        borderRadius: BorderRadius.circular(Corners.c20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              // Status chip
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: statusBg(context, _status),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  driverRideStatusLabel(_status),
                  style: TextStyles.t2.copyWith(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: statusColor(context, _status),
                  ),
                ),
              ),
              const Spacer(),
              Icon(
                _isDelivery ? Icons.local_shipping_outlined : Icons.drive_eta,
                size: 20,
                color: context.colors.textSecondary,
              ),
              const Gap(4),
              if (_vehicleType.isNotEmpty)
                Text(
                  _vehicleType.capitalizeFirstChar(),
                  style: TextStyles.t2.copyWith(
                    fontSize: 13,
                    color: context.colors.textSecondary,
                  ),
                ),
            ],
          ),
          const Gap(12),

          // Reference
          if (_rideNumber.isNotEmpty)
            GestureDetector(
              onTap: () {
                Clipboard.setData(ClipboardData(text: _rideNumber));
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Copied to clipboard')),
                );
              },
              child: Row(
                children: [
                  Text(
                    'Ref: $_rideNumber',
                    style: TextStyles.t2.copyWith(
                      fontSize: FontSizes.s14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const Gap(4),
                  Icon(
                    Icons.copy,
                    size: 14,
                    color: context.colors.textSecondary,
                  ),
                ],
              ),
            ),
          const Gap(4),
          Text(
            dateStr,
            style: TextStyles.t2.copyWith(
              fontSize: 13,
              color: context.colors.textSecondary,
            ),
          ),

          // Ride type badge
          const Gap(10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: context.colors.accent.withValues(alpha: 0.06),
              borderRadius: BorderRadius.circular(Corners.c8),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.directions_car,
                  size: 18,
                  color: context.colors.accent,
                ),
                const Gap(6),
                Text(
                  'Ride Type: ${_rideType.capitalizeFirstChar()}',
                  style: TextStyles.t2.copyWith(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: context.colors.accent,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Map preview
  // ---------------------------------------------------------------------------

  Widget _buildMapPreview() {
    final coords = _pickup['coordinates'] ?? _pickup['location'];
    double? lat;
    double? lng;
    if (coords is Map) {
      final c = coords as Map<String, dynamic>;
      lat = _num(c['latitude'] ?? c['lat']);
      lng = _num(c['longitude'] ?? c['lng'] ?? c['lon']);
    } else if (coords is List && coords.length >= 2) {
      lng = _num(coords[0]);
      lat = _num(coords[1]);
    }

    if (lat == null || lng == null || (lat == 0 && lng == 0)) {
      return const SizedBox.shrink();
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(Corners.c20),
      child: SizedBox(
        height: 150,
        child: Stack(
          children: [
            GoogleMap(
              style: ref.mapStyle(context),
              mapType: MapType.normal,
              initialCameraPosition: CameraPosition(
                target: LatLng(lat, lng),
                zoom: 13,
              ),
              myLocationButtonEnabled: false,
              zoomControlsEnabled: false,
              liteModeEnabled: true,
            ),
            // Distance / duration badge
            Positioned(
              left: 12,
              top: 8,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: context.colors.surface,
                  borderRadius: BorderRadius.circular(Corners.c20),
                  boxShadow: [
                    BoxShadow(
                      color: context.colors.shadow.withValues(alpha: 0.08),
                      blurRadius: 4,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.call_split,
                      size: 18,
                      color: context.colors.accent,
                    ),
                    const Gap(4),
                    Text(
                      '${formatDistance(_num(_ride['estimatedDistance'] ?? _ride['estimated_distance'] ?? 0))}, ${formatDuration((_ride['estimatedDuration'] ?? _ride['estimated_duration'] ?? 0) as int)}',
                      style: TextStyles.t2.copyWith(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Route card
  // ---------------------------------------------------------------------------

  Widget _buildRouteCard() {
    final pickupName = (_pickup['name'] ?? _pickup['address'] ?? 'Pickup')
        .toString();
    final dropoffName = (_dropoff['name'] ?? _dropoff['address'] ?? 'Dropoff')
        .toString();

    return _card(
      title: 'Route',
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Column(
              children: [
                Container(
                  height: 18,
                  width: 18,
                  decoration: const BoxDecoration(
                    color: AppColors.pickupMarker,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.circle,
                    color: context.colors.onAccent,
                    size: 8,
                  ),
                ),
                Expanded(
                  child: Container(width: 2, color: context.colors.divider),
                ),
                Icon(Icons.location_on, size: 22, color: context.colors.error),
              ],
            ),
            const Gap(12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Pickup',
                    style: TextStyles.t2.copyWith(
                      fontSize: 12,
                      color: context.colors.textSecondary,
                    ),
                  ),
                  const Gap(2),
                  Text(
                    pickupName,
                    style: TextStyles.t2.copyWith(fontSize: 14),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const Gap(16),
                  Text(
                    'Dropoff',
                    style: TextStyles.t2.copyWith(
                      fontSize: 12,
                      color: context.colors.textSecondary,
                    ),
                  ),
                  const Gap(2),
                  Text(
                    dropoffName,
                    style: TextStyles.t2.copyWith(fontSize: 14),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Passenger / rider card (shown to driver)
  // ---------------------------------------------------------------------------

  Widget _buildPassengerCard() {
    final p = _passengerInfo;
    if (p == null) {
      return Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: context.colors.surface,
          borderRadius: BorderRadius.circular(Corners.c20),
        ),
        child: Row(
          children: [
            Container(
              height: 40,
              width: 40,
              decoration: BoxDecoration(
                color: context.colors.surfaceMuted,
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.person_outline,
                size: 22,
                color: context.colors.textSecondary,
              ),
            ),
            const Gap(12),
            Expanded(
              child: Text(
                '$_riderLabel details will appear once assigned.',
                style: TextStyles.t2.copyWith(
                  fontSize: FontSizes.s14,
                  color: context.colors.textSecondary,
                ),
              ),
            ),
          ],
        ),
      );
    }

    final name =
        '${p['firstName'] ?? p['first_name'] ?? ''} ${p['lastName'] ?? p['last_name'] ?? ''}'
            .trim();
    final photo = photoUrlOf(p['profilePhoto'] ?? p['avatar']);
    final firstName = (p['firstName'] ?? p['first_name'] ?? '').toString();
    final riderId = (p['_id'] ?? p['id'] ?? '').toString();

    return _card(
      title: _riderLabel,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _passengerRow(name: name, photo: photo),
          // Call the rider in the app (spec 0009, AC-20); hidden unless the
          // switch is on and calling is open for this ride. A shared ride
          // with seats calls from the Passengers card instead, one per seat.
          // Chat sits beside it, on the same window, and stays to read an
          // earlier chat once it has closed (drupapp spec 0012, AC-29); the
          // rider card's ride is that rider's own ride. Each button hides
          // itself when it has nothing to offer, and the row only takes
          // space when one of them may show.
          if (_callFromRiderCard &&
              (_calling.isOpenAt(DateTime.now()) ||
                  ref.watch(rideChatsProvider(_rideId))?.isNotEmpty == true))
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (_calling.isOpenAt(DateTime.now()))
                    CallButton(
                      rideId: _rideId,
                      // A shared ride must name the passenger, even with no
                      // seats.
                      calleeId: _isShared ? riderId : null,
                      otherPerson: otherPersonFor(_riderLabel),
                      calling: _calling,
                      peer: CallPeer(
                        userId: riderId,
                        firstName: firstName.isEmpty ? null : firstName,
                        photoUrl: photo.isEmpty ? null : photo,
                        roleLabel: _riderLabel,
                      ),
                    ),
                  ChatButton(
                    rideId: _rideId,
                    calling: _calling,
                    otherPerson: otherPersonFor(_riderLabel),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  /// The person who booked, as the driver sees them: "Sender" on a delivery,
  /// "Passenger" otherwise (spec 0009, AC-27).
  String get _riderLabel => riderRoleLabel(_rideType);

  /// The rider card has the Call button unless the Passengers card shows one
  /// per seat (a shared ride whose seats loaded).
  bool get _callFromRiderCard =>
      !_isShared || (!_loadingPassengers && _passengers.isEmpty);

  /// The rider as the driver sees them: name and photo, never their number
  /// (riders and drivers keep in touch through in app calls and chat).
  Widget _passengerRow({required String name, required String photo}) {
    return Row(
      children: [
        CircleAvatar(
          radius: 24,
          backgroundColor: context.colors.surfaceMuted,
          backgroundImage: photo.isNotEmpty ? NetworkImage(photo) : null,
          child: photo.isEmpty
              ? Icon(Icons.person, color: context.colors.textSecondary)
              : null,
        ),
        const Gap(12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                name.isNotEmpty ? name : _riderLabel,
                style: TextStyles.t2.copyWith(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Shared ride passengers card
  // ---------------------------------------------------------------------------

  Widget _buildSharedPassengersCard() {
    return _card(
      title: 'Passengers',
      child: _loadingPassengers
          ? const Center(child: CircularProgressIndicator())
          : _passengers.isEmpty
          ? Text(
              'No passengers yet.',
              style: TextStyles.t2.copyWith(
                fontSize: 14,
                color: context.colors.textSecondary,
              ),
            )
          : Column(
              children: _passengers.map((p) {
                final pId = (p['_id'] ?? p['id'] ?? p['passengerId'] ?? '')
                    .toString();
                final pStatus = (p['status'] ?? '').toString().toLowerCase();
                // The server nests the rider under `user`.
                final u = p['user'] is Map ? p['user'] as Map : p;
                final name =
                    '${u['firstName'] ?? u['first_name'] ?? ''} ${u['lastName'] ?? u['last_name'] ?? ''}'
                        .trim();
                final pickup =
                    (p['pickup'] is Map
                        ? (p['pickup'] as Map)['address']
                        : '') ??
                    '';
                final dropoff =
                    (p['dropoff'] is Map
                        ? (p['dropoff'] as Map)['address']
                        : '') ??
                    '';
                // Each passenger has their own calling window (spec 0009,
                // AC-3), and the driver names who they call (AC-2).
                final calling = CallingWindow.fromJson(p['calling']);
                final userId = (u['_id'] ?? u['id'] ?? '').toString();
                final passengerRideId = (p['rideId'] ?? '').toString();
                final firstName = (u['firstName'] ?? '').toString();
                final photo = photoUrlOf(u['profilePhoto']);

                return Container(
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: context.colors.surfaceMuted,
                    borderRadius: BorderRadius.circular(Corners.c10),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            Icons.person,
                            size: 20,
                            color: context.colors.textSecondary,
                          ),
                          const Gap(8),
                          Expanded(
                            child: Text(
                              name.isNotEmpty ? name : 'Passenger',
                              style: TextStyles.t2.copyWith(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: statusBg(context, pStatus),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Text(
                              pStatus
                                  .replaceAll('_', ' ')
                                  .capitalizeFirstChar(),
                              style: TextStyles.t2.copyWith(
                                fontSize: 10,
                                fontWeight: FontWeight.w600,
                                color: statusColor(context, pStatus),
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (pickup.toString().isNotEmpty) ...[
                        const Gap(6),
                        _miniLocation(
                          Icons.circle,
                          AppColors.pickupMarker,
                          pickup.toString(),
                        ),
                      ],
                      if (dropoff.toString().isNotEmpty) ...[
                        const Gap(4),
                        _miniLocation(
                          Icons.location_on,
                          context.colors.error,
                          dropoff.toString(),
                        ),
                      ],
                      // Call and chat with this passenger; their chat is
                      // keyed by their own ride (drupapp spec 0012, AC-2,
                      // AC-29).
                      if (userId.isNotEmpty &&
                          (calling.isOpenAt(DateTime.now()) ||
                              (passengerRideId.isNotEmpty &&
                                  ref
                                          .watch(
                                            rideChatsProvider(passengerRideId),
                                          )
                                          ?.isNotEmpty ==
                                      true))) ...[
                        const Gap(10),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            if (calling.isOpenAt(DateTime.now()))
                              CallButton(
                                rideId: _rideId,
                                calleeId: userId,
                                otherPerson: 'your passenger',
                                calling: calling,
                                peer: CallPeer(
                                  userId: userId,
                                  firstName: firstName.isEmpty ? null : firstName,
                                  photoUrl: photo.isEmpty ? null : photo,
                                  roleLabel: 'Passenger',
                                ),
                              ),
                            ChatButton(
                              rideId: passengerRideId,
                              calling: calling,
                              otherPerson: 'your passenger',
                            ),
                          ],
                        ),
                      ],
                      const Gap(8),
                      _buildPassengerActions(pId, pStatus),
                    ],
                  ),
                );
              }).toList(),
            ),
    );
  }

  Widget _miniLocation(IconData icon, Color color, String text) {
    return Row(
      children: [
        Icon(icon, size: 12, color: color),
        const Gap(6),
        Expanded(
          child: Text(
            text,
            style: TextStyles.t2.copyWith(
              fontSize: 12,
              color: context.colors.textSecondary,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Per-passenger actions (shared rides)
  // ---------------------------------------------------------------------------

  Widget _buildPassengerActions(String passengerId, String pStatus) {
    final actions = <Widget>[];

    // The server starts every passenger at `waiting`.
    if (pStatus == 'waiting' ||
        pStatus == 'driver_arriving' ||
        pStatus == 'confirmed' ||
        pStatus == 'matched') {
      actions.add(
        _miniAction(
          'Arrived',
          Icons.pin_drop_outlined,
          () => _passengerAction('arrived', passengerId),
        ),
      );
    }
    if (pStatus == 'arrived') {
      actions.addAll([
        _miniAction(
          'Pick Up',
          Icons.person_add,
          () => _passengerAction('picked_up', passengerId),
        ),
        _miniAction(
          'No Show',
          Icons.person_off,
          () => _passengerAction('no_show', passengerId),
          color: context.colors.error,
        ),
      ]);
    }
    if (pStatus == 'picked_up' || pStatus == 'in_progress') {
      actions.add(
        _miniAction(
          'Arriving',
          Icons.near_me,
          () => _passengerAction('arriving_dropoff', passengerId),
        ),
      );
    }
    if (pStatus == 'arriving_dropoff') {
      actions.add(
        _miniAction(
          'Drop Off',
          Icons.exit_to_app,
          () => _passengerAction('dropped_off', passengerId),
        ),
      );
    }

    if (actions.isEmpty) return const SizedBox.shrink();

    return Wrap(spacing: 8, runSpacing: 6, children: actions);
  }

  Widget _miniAction(
    String label,
    IconData icon,
    VoidCallback onTap, {
    Color? color,
  }) {
    final c = color ?? context.colors.accent;
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: _isActioning ? null : onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 48),
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: c.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: c),
            const Gap(4),
            Text(
              label,
              style: TextStyles.t2.copyWith(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: c,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _passengerAction(String action, String passengerId) async {
    setState(() => _isActioning = true);
    final notifier = ref.read(driverNotifierProvider.notifier);
    bool success = false;

    switch (action) {
      case 'arrived':
        success = await notifier.arrivedAtPassengerPickup(_rideId, passengerId);
        break;
      case 'picked_up':
        success = await notifier.pickUpPassenger(_rideId, passengerId);
        break;
      case 'no_show':
        success = await notifier.markPassengerNoShow(_rideId, passengerId);
        break;
      case 'arriving_dropoff':
        success = await notifier.arrivedAtPassengerDropoff(
          _rideId,
          passengerId,
        );
        break;
      case 'dropped_off':
        success = await notifier.dropOffPassenger(_rideId, passengerId);
        break;
    }

    if (mounted) {
      setState(() => _isActioning = false);
      if (success) {
        // The first arrival moves the whole ride to "arrived at pickup".
        final active = ref.read(driverNotifierProvider).activeRide;
        if (active != null && active['status'] != null) {
          setState(() => _ride['status'] = active['status']);
        }
        _loadPassengersIfShared();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '${action.replaceAll('_', ' ').capitalizeFirstChar()} successful',
            ),
          ),
        );
      } else {
        // The server says why, for example the driver is not at this rider's
        // pickup or drop off yet (drupapp spec 0011, AC-11).
        final reason = plainServerMessage(
          ref.read(driverNotifierProvider).errorMessage,
          _actionFailed,
        );
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(reason)));
      }
    }
  }

  // ---------------------------------------------------------------------------
  // Fare card
  // ---------------------------------------------------------------------------

  Widget _buildFareCard() {
    final f = _fare!;
    return _card(
      title: 'Fare Breakdown',
      child: Column(
        children: [
          // Every part, stop fees and what the rate rule adds after them,
          // so the rows add up to the total.
          for (final row in requestFareRows(f))
            _fareRow(row.label, row.amount, isDiscount: row.amount < 0),
          const Divider(height: 20),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Total',
                style: TextStyles.t1.copyWith(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
              Text(
                '₦${formatThousand(_num(f['totalFare'] ?? f['total_fare']))}',
                style: TextStyles.t1.copyWith(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Help card
  // ---------------------------------------------------------------------------

  Widget _buildHelpCard() {
    return Container(
      decoration: BoxDecoration(
        color: context.colors.surface,
        borderRadius: BorderRadius.circular(Corners.c20),
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(Corners.c20),
        child: InkWell(
          borderRadius: BorderRadius.circular(Corners.c20),
          onTap: () {},
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Icon(
                  Icons.help_outline,
                  size: 22,
                  color: context.colors.textSecondary,
                ),
                const Gap(12),
                Text(
                  'Get help with ride',
                  style: TextStyles.t2.copyWith(
                    fontSize: FontSizes.s14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const Spacer(),
                Icon(
                  Icons.chevron_right,
                  size: 22,
                  color: context.colors.textSecondary,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Bottom actions – lifecycle buttons
  // ---------------------------------------------------------------------------

  Widget? _buildBottomActions() {
    if (_status == 'completed' ||
        _status == 'cancelled' ||
        _status == 'expired') {
      return null;
    }

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.only(left: 16, right: 16, bottom: 16, top: 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_stopAction case final action?)
              _actionButton(
                stopActionLabel(action, currentDeliveryStop(_stops)!),
                action == DeliveryStopAction.deliver
                    ? context.colors.success
                    : context.colors.accent,
                context.colors.onAccent,
                () => _handleStopAction(action),
              ),
            if (_waitAction() case final wait?) ...[const Gap(10), wait],
            if (_canArrive)
              _actionButton(
                'Arrived at Pickup',
                context.colors.accent,
                context.colors.onAccent,
                _handleArrived,
              ),
            if (_deliveryStep == DeliveryStep.pickUp)
              _actionButton(
                'Picked up package',
                context.colors.accent,
                context.colors.onAccent,
                _handlePickupPackage,
              ),
            if (_deliveryStep == DeliveryStep.deliver)
              _actionButton(
                'Deliver package',
                context.colors.success,
                context.colors.onAccent,
                _handleDeliverPackage,
              ),
            if (_canStart) ...[
              _actionButton(
                'Start Ride',
                context.colors.accent,
                context.colors.onAccent,
                _handleStartRide,
              ),
            ],
            if (_canComplete) ...[
              _actionButton(
                'Complete Ride',
                context.colors.success,
                context.colors.onAccent,
                _handleComplete,
              ),
            ],
            if (_canCancel) ...[
              const Gap(10),
              _actionButton(
                'Cancel Ride',
                context.colors.errorSoft,
                context.colors.error,
                _handleCancel,
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _actionButton(String text, Color bg, Color fg, VoidCallback onTap) {
    return SizedBox(
      width: double.infinity,
      height: 50,
      child: ElevatedButton(
        onPressed: _isActioning ? null : onTap,
        style: ElevatedButton.styleFrom(
          backgroundColor: bg,
          foregroundColor: fg,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(Corners.c10),
          ),
        ),
        child: _isActioning
            ? SizedBox.square(
                dimension: 22,
                child: CircularProgressIndicator(strokeWidth: 2.5, color: fg),
              )
            : Text(
                text,
                style: TextStyles.t2.copyWith(
                  fontSize: FontSizes.s16,
                  fontWeight: FontWeight.w600,
                  color: fg,
                ),
              ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Lifecycle actions
  // ---------------------------------------------------------------------------

  Future<void> _handleArrived() async {
    setState(() => _isActioning = true);
    final notifier = ref.read(driverNotifierProvider.notifier);
    final success = await notifier.arrivedAtPickup(_rideId);
    // The server says why Arrived was refused, for example the driver is not
    // at the pickup yet (drupapp spec 0011, AC-11).
    _handleResult(
      success,
      'driver_arriving',
      failure: plainServerMessage(
        ref.read(driverNotifierProvider).errorMessage,
        _actionFailed,
      ),
    );
  }

  Future<void> _handleStartRide() async {
    // Prompt for OTP if required
    final otp = await _showOtpDialog();
    if (otp == null) return;

    setState(() => _isActioning = true);
    final notifier = ref.read(driverNotifierProvider.notifier);
    final success = await notifier.startRide(_rideId, otp: otp);
    _handleResult(success, 'in_progress');
  }

  /// What the current stop needs next on a multi stop delivery, if anything.
  DeliveryStopAction? get _stopAction =>
      _isMultiStop ? nextStopAction(currentDeliveryStop(_stops)) : null;

  /// Arrive, collect or deliver at the current stop (spec 0007, AC-11). The
  /// answer's stops replace this screen's, so the next stop shows at once.
  Future<void> _handleStopAction(DeliveryStopAction action) async {
    final stop = currentDeliveryStop(_stops);
    if (stop == null) return;
    ({String code, String receivedBy})? proof;
    if (action == DeliveryStopAction.deliver) {
      // This stop's own contact receives it, not the trip's final drop.
      proof = await _showDeliveryDialog(
        recipientName: (stop.contactName ?? '').trim(),
      );
      if (proof == null) return;
    }
    setState(() => _isActioning = true);
    final notifier = ref.read(driverNotifierProvider.notifier);
    final ok = await notifier.workDeliveryStop(
      _rideId,
      stop.id,
      action.name,
      code: proof?.code,
      receivedBy: proof?.receivedBy,
    );
    if (!ok) {
      _failWith(ref.read(driverNotifierProvider).errorMessage);
      return;
    }
    final answer = notifier.lastStopAnswer ?? const {};
    if (!mounted) return;
    setState(() {
      _isActioning = false;
      _takeStopAnswer(answer);
    });
    final next = currentDeliveryStop(_stops);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(switch (action) {
          DeliveryStopAction.arrive => "You're at the stop.",
          _ when next == null =>
            'Every stop is done. Your earnings are in your wallet.',
          _ => 'Done. Head to stop ${_stops.indexOf(next) + 1}.',
        }),
      ),
    );
  }

  /// Take a stop action's answer: every stop and the Ride's status (AC-10).
  void _takeStopAnswer(Map<String, dynamic> answer) {
    if (answer['deliveryStops'] is List) {
      _ride['deliveryStops'] = answer['deliveryStops'];
    }
    if (answer['status'] != null) _ride['status'] = answer['status'];
    _syncWait();
  }

  /// The second button at the current stop once the driver is there: fail it
  /// (a pickup or drop) or call support (a return stop), each enabled only
  /// after the wait (spec 0007, AC-12).
  Widget? _waitAction() {
    if (!_isMultiStop) return null;
    final stop = currentDeliveryStop(_stops);
    if (stop == null || stop.status != DeliveryStopStatus.arrived) return null;
    final left = _waitLeft ?? 0;
    final returning = stop.kind == DeliveryStopKind.returning;
    final label = returning
        ? 'Nobody to take them? Call support'
        : stop.kind == DeliveryStopKind.pickup
        ? "Couldn't collect"
        : "Couldn't deliver";
    final waiting = left > 0;
    return Semantics(
      liveRegion: waiting && left % 60 == 0,
      child: SizedBox(
        width: double.infinity,
        height: 50,
        child: OutlinedButton(
          onPressed: waiting || _isActioning
              ? null
              : () => returning ? _handleHelp(stop) : _handleFail(stop),
          style: OutlinedButton.styleFrom(
            foregroundColor: context.colors.error,
            side: BorderSide(
              color: waiting ? context.colors.divider : context.colors.error,
            ),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(Corners.c10),
            ),
          ),
          child: Text(
            waiting ? '$label in ${waitClock(left)}' : label,
            style: TextStyles.t2.copyWith(
              fontSize: FontSizes.s16,
              fontWeight: FontWeight.w600,
              color: waiting
                  ? context.colors.textSecondary
                  : context.colors.error,
            ),
          ),
        ),
      ),
    );
  }

  /// Fail the current stop with a reason (AC-12). A failed drop brings a
  /// return stop; a failed pickup with nothing on board ends the delivery.
  Future<void> _handleFail(DeliveryStop stop) async {
    final picked = await showModalBottomSheet<({String reason, String note})>(
      context: context,
      isScrollControlled: true,
      backgroundColor: context.colors.surface,
      builder: (_) =>
          _FailStopSheet(isPickup: stop.kind == DeliveryStopKind.pickup),
    );
    if (picked == null || !mounted) return;
    setState(() => _isActioning = true);
    final notifier = ref.read(driverNotifierProvider.notifier);
    final ok = await notifier.workDeliveryStop(
      _rideId,
      stop.id,
      'fail',
      reason: picked.reason,
      note: picked.note,
    );
    if (!ok) {
      _failWith(ref.read(driverNotifierProvider).errorMessage);
      return;
    }
    final answer = notifier.lastStopAnswer ?? const {};
    if (!mounted) return;
    setState(() {
      _isActioning = false;
      _takeStopAnswer(answer);
    });
    final cancelled = _status == 'cancelled';
    final returning = _stops.any(
      (s) => s.kind == DeliveryStopKind.returning && s.isOpen,
    );
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          cancelled
              ? "Nothing was collected, so this delivery is cancelled. You're paid the cancellation fee."
              : returning && stop.kind == DeliveryStopKind.dropoff
              ? 'Marked as failed. Keep the parcel: a return stop is added at the end.'
              : 'Marked as failed.',
        ),
      ),
    );
    if (cancelled && mounted) Navigator.of(context).maybePop();
  }

  /// Nobody at the return stop: tell support and call them (AC-12).
  Future<void> _handleHelp(DeliveryStop stop) async {
    setState(() => _isActioning = true);
    final notifier = ref.read(driverNotifierProvider.notifier);
    final ok = await notifier.workDeliveryStop(_rideId, stop.id, 'help');
    if (!ok) {
      _failWith(ref.read(driverNotifierProvider).errorMessage);
      return;
    }
    final answer = notifier.lastStopAnswer ?? const {};
    if (!mounted) return;
    setState(() {
      _isActioning = false;
      _takeStopAnswer(answer);
    });
    final phone = answer['supportPhone'];
    if (phone is String && phone.isNotEmpty) {
      await launchUrl(Uri(scheme: 'tel', path: phone));
    } else if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            "Support has been told and will call you. Keep the parcels with you.",
          ),
        ),
      );
    }
  }

  Future<void> _handlePickupPackage() async {
    setState(() => _isActioning = true);
    final notifier = ref.read(driverNotifierProvider.notifier);
    final success = await notifier.pickupPackage(_rideId);
    if (!success) {
      _failWith(ref.read(driverNotifierProvider).errorMessage);
      return;
    }
    _handleResult(
      true,
      'in_progress',
      message: 'Package picked up. Head to the recipient.',
    );
  }

  Future<void> _handleDeliverPackage() async {
    final proof = await _showDeliveryDialog();
    if (proof == null) return;

    setState(() => _isActioning = true);
    final notifier = ref.read(driverNotifierProvider.notifier);
    final success = await notifier.deliverPackage(
      _rideId,
      code: proof.code,
      receivedBy: proof.receivedBy,
    );
    if (!success) {
      _failWith(ref.read(driverNotifierProvider).errorMessage);
      return;
    }
    _handleResult(
      true,
      'completed',
      message: 'Package delivered. Your earnings are in your wallet.',
    );
  }

  void _failWith(String? message) {
    if (!mounted) return;
    setState(() => _isActioning = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          (message ?? '').isNotEmpty
              ? message!
              : 'Action failed. Please try again.',
        ),
      ),
    );
  }

  Future<void> _handleComplete() async {
    setState(() => _isActioning = true);
    final notifier = ref.read(driverNotifierProvider.notifier);
    final success = await notifier.completeRide(_rideId);
    _handleResult(success, 'completed');
  }

  Future<void> _handleCancel() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Cancel Ride'),
        content: const Text(
          'Are you sure you want to cancel this ride? This action cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('No'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(
              'Yes, Cancel',
              style: TextStyle(color: context.colors.errorText),
            ),
          ),
        ],
      ),
    );
    if (confirm != true) return;

    setState(() => _isActioning = true);
    final notifier = ref.read(driverNotifierProvider.notifier);
    final success = await notifier.cancelRide(
      _rideId,
      reason: 'Driver cancelled',
    );
    if (mounted) {
      setState(() => _isActioning = false);
      if (success) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Ride cancelled.')));
        Navigator.of(context).pop();
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Failed to cancel. Try again.')),
        );
        _checkRideStillActive();
      }
    }
  }

  static const _actionFailed = 'Action failed. Please try again.';

  /// Shows the answer to a lifecycle action. [failure] is what the driver
  /// reads when the server refused it; without one they get [_actionFailed].
  void _handleResult(
    bool success,
    String newStatus, {
    String? message,
    String? failure,
  }) {
    if (!mounted) return;
    setState(() {
      _isActioning = false;
      if (success) _ride['status'] = newStatus;
    });
    if (success) {
      // Finishing the trip starts the 15 minute after trip window (AC-3).
      _loadCalling();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            message ??
                switch (newStatus) {
                  'driver_arriving' => 'You are marked as arrived at pickup.',
                  'in_progress' => 'The ride has started.',
                  'completed' => 'The ride is complete.',
                  _ => 'Done.',
                },
          ),
        ),
      );
    } else {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(failure ?? _actionFailed)));
      _checkRideStillActive();
    }
  }

  /// After the server refuses an action, ask it for the active ride again.
  /// A ride that already ended elsewhere then closes this screen (see
  /// [_followActiveJob]) instead of leaving buttons that can never work.
  void _checkRideStillActive() {
    unawaited(ref.read(driverNotifierProvider.notifier).fetchActiveRide());
  }

  // ---------------------------------------------------------------------------
  // OTP dialog for starting ride
  // ---------------------------------------------------------------------------

  Future<String?> _showOtpDialog() async {
    final controller = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Enter Ride OTP'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Ask the passenger for the 4-digit code to start the ride.',
              style: TextStyles.t2.copyWith(
                fontSize: 14,
                color: context.colors.textSecondary,
              ),
            ),
            const Gap(12),
            TextField(
              controller: controller,
              keyboardType: TextInputType.number,
              maxLength: 6,
              textAlign: TextAlign.center,
              decoration: InputDecoration(
                hintText: 'Enter OTP',
                counterText: '',
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(Corners.c10),
                ),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () {
              if (controller.text.trim().isNotEmpty) {
                Navigator.of(ctx).pop(controller.text.trim());
              }
            },
            child: const Text('Confirm'),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Delivery dialog: the recipient's code and who received the package
  // ---------------------------------------------------------------------------

  Future<({String code, String receivedBy})?> _showDeliveryDialog({
    String? recipientName,
  }) {
    return showDialog<({String code, String receivedBy})>(
      context: context,
      builder: (_) =>
          _DeliveryCodeDialog(recipientName: recipientName ?? _recipientName),
    );
  }

  // ---------------------------------------------------------------------------
  // Recipient card (deliveries)
  // ---------------------------------------------------------------------------

  Widget _buildRecipientCard() {
    final phone = _recipientPhone;
    return _card(
      title: 'Recipient',
      child: Row(
        children: [
          Icon(Icons.person_outline, color: context.colors.textSecondary),
          const Gap(10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _recipientName.isNotEmpty ? _recipientName : 'Recipient',
                  style: TextStyles.t2.copyWith(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (phone.isNotEmpty)
                  Text(
                    phone,
                    style: TextStyles.t2.copyWith(
                      fontSize: 13,
                      color: context.colors.textSecondary,
                    ),
                  ),
              ],
            ),
          ),
          if (phone.isNotEmpty)
            IconButton(
              tooltip: 'Call recipient',
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              icon: Icon(Icons.call, color: context.colors.accent),
              onPressed: () => launchUrl(Uri(scheme: 'tel', path: phone)),
            ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Reusable widgets
  // ---------------------------------------------------------------------------

  Widget _card({required String title, required Widget child}) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: context.colors.surface,
        borderRadius: BorderRadius.circular(Corners.c20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyles.t1.copyWith(
              fontSize: 15,
              fontWeight: FontWeight.w700,
            ),
          ),
          const Gap(12),
          child,
        ],
      ),
    );
  }

  Widget _fareRow(String label, double amount, {bool isDiscount = false}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: TextStyles.t2.copyWith(
              fontSize: 14,
              color: context.colors.textSecondary,
            ),
          ),
          Text(
            '${isDiscount ? "- " : ""}₦${formatThousand(amount.abs())}',
            style: TextStyles.t2.copyWith(
              fontSize: 14,
              color: isDiscount
                  ? context.colors.successText
                  : context.colors.textPrimary,
            ),
          ),
        ],
      ),
    );
  }
}

/// Asks for the recipient's 6-digit code and who received the package. Owns
/// its text controllers and disposes them only once the dialog is gone, so its
/// closing animation never draws a disposed field.
class _DeliveryCodeDialog extends StatefulWidget {
  const _DeliveryCodeDialog({required this.recipientName});

  final String recipientName;

  @override
  State<_DeliveryCodeDialog> createState() => _DeliveryCodeDialogState();
}

class _DeliveryCodeDialogState extends State<_DeliveryCodeDialog> {
  final _codeController = TextEditingController();
  late final _nameController = TextEditingController(
    text: widget.recipientName,
  );
  String? _codeError;
  String? _nameError;

  @override
  void dispose() {
    _codeController.dispose();
    _nameController.dispose();
    super.dispose();
  }

  void _confirm() {
    final code = _codeController.text.trim();
    final name = _nameController.text.trim();
    final badCode = code.length != 6;
    final badName = name.isEmpty;
    if (badCode || badName) {
      setState(() {
        _codeError = badCode ? 'Enter the 6-digit code.' : null;
        _nameError = badName ? "Enter the receiver's name." : null;
      });
      return;
    }
    Navigator.of(context).pop((code: code, receivedBy: name));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Deliver package'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Ask the recipient for the 6-digit code in their text message.',
              style: TextStyles.t2.copyWith(
                fontSize: 14,
                color: context.colors.textSecondary,
              ),
            ),
            const Gap(12),
            TextField(
              controller: _codeController,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              maxLength: 6,
              textAlign: TextAlign.center,
              onChanged: (_) {
                if (_codeError != null) setState(() => _codeError = null);
              },
              decoration: InputDecoration(
                hintText: '6-digit code',
                counterText: '',
                errorText: _codeError,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(Corners.c10),
                ),
              ),
            ),
            const Gap(12),
            TextField(
              controller: _nameController,
              textCapitalization: TextCapitalization.words,
              onChanged: (_) {
                if (_nameError != null) setState(() => _nameError = null);
              },
              decoration: InputDecoration(
                labelText: 'Who received it?',
                errorText: _nameError,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(Corners.c10),
                ),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        TextButton(
          style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
          onPressed: _confirm,
          child: const Text('Confirm'),
        ),
      ],
    );
  }
}

/// Why the stop failed (spec 0007, AC-12): one reason, and a note when it's
/// something else. A wrong pick is easy to fix before confirming.
class _FailStopSheet extends StatefulWidget {
  const _FailStopSheet({required this.isPickup});

  final bool isPickup;

  @override
  State<_FailStopSheet> createState() => _FailStopSheetState();
}

class _FailStopSheetState extends State<_FailStopSheet> {
  String? _reason;
  final _note = TextEditingController();
  String? _noteError;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  void _confirm() {
    final reason = _reason;
    if (reason == null) return;
    if (reason == 'other' && _note.text.trim().isEmpty) {
      setState(() => _noteError = 'Say what happened');
      return;
    }
    Navigator.of(context).pop((reason: reason, note: _note.text.trim()));
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.of(context).viewInsets.bottom;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, 20, 16, 16 + bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.isPickup
                  ? "Why couldn't you collect?"
                  : "Why couldn't you deliver?",
              style: TextStyles.t1.copyWith(
                fontSize: FontSizes.s18,
                fontWeight: FontWeight.w700,
              ),
            ),
            const Gap(8),
            RadioGroup<String>(
              groupValue: _reason,
              onChanged: (v) => setState(() {
                _reason = v;
                _noteError = null;
              }),
              child: Column(
                children: [
                  for (final entry in stopFailReasons.entries)
                    RadioListTile<String>(
                      value: entry.key,
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        entry.value,
                        style: TextStyles.t2.copyWith(fontSize: FontSizes.s16),
                      ),
                    ),
                ],
              ),
            ),
            if (_reason == 'other') ...[
              const Gap(4),
              TextField(
                controller: _note,
                autofocus: true,
                textCapitalization: TextCapitalization.sentences,
                onChanged: (_) {
                  if (_noteError != null) setState(() => _noteError = null);
                },
                decoration: InputDecoration(
                  hintText: 'What happened?',
                  errorText: _noteError,
                ),
              ),
            ],
            const Gap(16),
            SizedBox(
              width: double.infinity,
              height: 50,
              child: ElevatedButton(
                onPressed: _reason == null ? null : _confirm,
                style: ElevatedButton.styleFrom(
                  backgroundColor: context.colors.error,
                  foregroundColor: context.colors.onAccent,
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(Corners.c10),
                  ),
                ),
                child: Text(
                  'Mark as failed',
                  style: TextStyles.t2.copyWith(
                    fontSize: FontSizes.s16,
                    fontWeight: FontWeight.w600,
                    color: context.colors.onAccent,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
