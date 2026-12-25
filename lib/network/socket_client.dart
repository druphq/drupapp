import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:socket_io_client/socket_io_client.dart' as io;

import '../core/cache/cache_manager.dart';
import '../core/constants/constants.dart';
import '../features/calls/model/call.dart';
import '../features/chat/model/chat.dart';
import 'socket_events.dart';
import 'socket_models.dart';

/// Singleton Socket.IO client for real-time ride / delivery events.
///
/// Connects to the server's base URL (without the `/api/v1` suffix) and
/// authenticates with the stored JWT. The server has one namespace and sends
/// each person only their own events (it reads rider or driver from the token).
class SocketClient {
  static SocketClient? _instance;

  io.Socket? _socket;
  bool _isConnected = false;
  UserType? _userType;

  /// Messages held while the socket is down, sent once it connects; each is
  /// dropped after [_heldFor] (spec 0009: a phone woken by a call answers
  /// before its socket is up, and its `ready` must not be lost).
  final _held = <({String event, dynamic data, DateTime at})>[];
  static const _heldFor = Duration(seconds: 15);

  // ── Stream controllers (broadcast so multiple listeners are allowed) ──
  final _rideNewController = StreamController<RideNewEvent>.broadcast();
  final _rideMatchedController = StreamController<RideMatchedEvent>.broadcast();
  final _rideDriverArrivedController =
      StreamController<RideDriverArrivedEvent>.broadcast();
  final _rideCancelledController =
      StreamController<RideCancelledEvent>.broadcast();
  final _ridePassengerCancelledController =
      StreamController<String>.broadcast();
  final _deliveryPickedUpController =
      StreamController<DeliveryPackagePickedUpEvent>.broadcast();
  final _deliveryCompletedController =
      StreamController<DeliveryCompletedEvent>.broadcast();
  final _connectionController = StreamController<bool>.broadcast();
  final _rideUpdatedController = StreamController<String>.broadcast();
  final _driverLocationController =
      StreamController<
        ({double latitude, double longitude, double? heading})
      >.broadcast();
  final _nearbyCarsController = StreamController<List<NearbyCar>>.broadcast();
  final _nearbyCarController = StreamController<NearbyCar>.broadcast();
  final _nearbyCarGoneController = StreamController<String>.broadcast();
  final _riderLocationController = StreamController<RiderLocation>.broadcast();
  final _callEventController = StreamController<CallSocketEvent>.broadcast();
  final _chatEventController = StreamController<ChatSocketEvent>.broadcast();

  /// Where this rider is watching nearby cars from, or null when not watching.
  /// Sent again after any reconnect, because the server forgets rooms.
  ({double latitude, double longitude})? _nearbyWatch;

  /// Rides whose live room this phone asked to join; joined again after any
  /// reconnect, because the server forgets rooms when a socket drops.
  final _joinedRides = <String>{};

  // ── Public streams ─────────────────────────────────────────
  /// Every in app call event for this person, in either mode (spec 0009).
  Stream<CallSocketEvent> get onCallEvent => _callEventController.stream;

  /// Every in app chat event for this person, in either mode (drupapp spec
  /// 0012).
  Stream<ChatSocketEvent> get onChatEvent => _chatEventController.stream;

  /// Emits new ride/delivery requests – only relevant for **drivers**.
  Stream<RideNewEvent> get onRideNew => _rideNewController.stream;

  /// Emits when a driver accepts the ride/delivery – only relevant for **passengers**.
  Stream<RideMatchedEvent> get onRideMatched => _rideMatchedController.stream;

  /// Emits when driver arrives at pickup – only relevant for **passengers**.
  Stream<RideDriverArrivedEvent> get onRideDriverArrived =>
      _rideDriverArrivedController.stream;

  /// Emits when a ride/delivery is cancelled – only relevant for **drivers**.
  Stream<RideCancelledEvent> get onRideCancelled =>
      _rideCancelledController.stream;

  /// Emits the host ride id when one passenger on a shared trip cancels –
  /// only relevant for **drivers** (spec 0006, AC-3).
  Stream<String> get onRidePassengerCancelled =>
      _ridePassengerCancelledController.stream;

  /// Emits when driver picks up the package – only relevant for **passengers**.
  Stream<DeliveryPackagePickedUpEvent> get onDeliveryPackagePickedUp =>
      _deliveryPickedUpController.stream;

  /// Emits when package is delivered – only relevant for **passengers**.
  Stream<DeliveryCompletedEvent> get onDeliveryCompleted =>
      _deliveryCompletedController.stream;

  /// Emits a ride ID whenever the server says something changed on that ride
  /// (matched, driver arrived, started, completed, cancelled, expired, package
  /// picked up or delivered). Screens refetch the ride when they see their ID.
  Stream<String> get onRideUpdated => _rideUpdatedController.stream;

  /// The driver's live position on a ride this phone joined. Heading is in
  /// degrees from north, or null when the driver's phone didn't send one.
  Stream<({double latitude, double longitude, double? heading})>
  get onDriverLocation => _driverLocationController.stream;

  /// The starting list of nearby cars, after [watchNearby] (spec 0004).
  Stream<List<NearbyCar>> get onNearbyCars => _nearbyCarsController.stream;

  /// One nearby car moved.
  Stream<NearbyCar> get onNearbyCar => _nearbyCarController.stream;

  /// A nearby car left (its car id).
  Stream<String> get onNearbyCarGone => _nearbyCarGoneController.stream;

  /// A rider's live location, for the driver heading to pickup.
  Stream<RiderLocation> get onRiderLocation => _riderLocationController.stream;

  /// Emits `true` / `false` when the socket connects / disconnects.
  Stream<bool> get onConnectionChange => _connectionController.stream;

  bool get isConnected => _isConnected;
  UserType? get userType => _userType;

  // ── Singleton accessor ─────────────────────────────────────
  SocketClient._();

  static SocketClient get instance {
    _instance ??= SocketClient._();
    return _instance!;
  }

  // ── Derive the socket URL from the API base URL ────────────
  /// The .env `API_BASE_URL` usually looks like
  /// `https://apiv1.drupapp.com/api/v1`.
  /// Socket.IO should connect to the origin (`https://apiv1.drupapp.com`).
  static String get _baseSocketUrl {
    final apiBaseUrl = dotenv.env['API_BASE_URL'] ?? '';
    final uri = Uri.parse(apiBaseUrl);
    return '${uri.scheme}://${uri.host}${uri.hasPort ? ':${uri.port}' : ''}';
  }

  // ── Connect ────────────────────────────────────────────────
  /// Opens the socket connection for the given [userType].
  ///
  /// The server has a single (default) namespace; it tells riders and drivers
  /// apart by the token. The token is read from [CacheManager] at connect and
  /// again before every reconnect, so a refreshed token is picked up.
  Future<void> connect({required UserType userType}) async {
    // Avoid double-connecting to the same role.
    if (_isConnected && _userType == userType) {
      debugPrint('SocketClient: already connected as ${userType.name}');
      return;
    }

    // Disconnect any previous session first.
    await disconnect();

    _userType = userType;

    final token = await CacheManager.instance.getString('access_token');
    final url = _baseSocketUrl;

    debugPrint('SocketClient: connecting to $url');

    _socket = io.io(
      url,
      io.OptionBuilder()
          .setTransports(['websocket'])
          .disableAutoConnect()
          .setAuth({'token': token ?? ''})
          .setExtraHeaders({'Authorization': 'Bearer ${token ?? ''}'})
          .build(),
    );

    // Read the token on every (re)connect, so a refreshed one is used.
    _socket!.auth = (Function send) {
      CacheManager.instance
          .getString('access_token')
          .then((latest) => send({'token': latest ?? ''}));
    };

    _registerCoreListeners();
    _registerEventListeners();

    _socket!.connect();
  }

  // ── Disconnect ─────────────────────────────────────────────
  Future<void> disconnect() async {
    if (_socket != null) {
      _socket!.clearListeners();
      _socket!.disconnect();
      _socket!.dispose();
      _socket = null;
    }
    _isConnected = false;
    _userType = null;
    _joinedRides.clear();
    _nearbyWatch = null;
    _connectionController.add(false);
    debugPrint('SocketClient: disconnected');
  }

  // ── Emit an event ──────────────────────────────────────────
  /// Generic helper to emit any event over the socket.
  void emit(String event, [dynamic data]) {
    if (_socket == null || !_isConnected) {
      debugPrint('SocketClient: cannot emit "$event" – not connected');
      return;
    }
    _socket!.emit(event, data);
  }

  /// Drop the connection and connect again now, instead of waiting up to a
  /// minute for Socket.IO to notice a dead one (spec 0009, AC-17: a call
  /// reconnecting after a network change). Rooms are joined again on connect.
  void reconnectNow() {
    final socket = _socket;
    if (socket == null) return;
    socket.disconnect();
    socket.connect();
  }

  /// Like [emit], but a message sent while the socket is down waits for the
  /// next connect (up to 15 seconds) instead of being dropped. For call
  /// signals, whose order matters and which a woken phone sends early.
  void emitWhenConnected(String event, [dynamic data]) {
    if (_socket != null && _isConnected) {
      _socket!.emit(event, data);
      return;
    }
    _held.add((event: event, data: data, at: DateTime.now()));
  }

  void _sendHeld() {
    final cutoff = DateTime.now().subtract(_heldFor);
    final held = List.of(_held);
    _held.clear();
    for (final message in held) {
      if (message.at.isAfter(cutoff)) {
        _socket?.emit(message.event, message.data);
      }
    }
  }

  // ── Core connection listeners ──────────────────────────────
  void _registerCoreListeners() {
    _socket!.onConnect((_) {
      _isConnected = true;
      _rejoinRides();
      _rewatchNearby();
      _sendHeld();
      _connectionController.add(true);
      debugPrint('SocketClient: connected (${_userType?.name})');
    });

    _socket!.onDisconnect((_) {
      _isConnected = false;
      _connectionController.add(false);
      debugPrint('SocketClient: disconnected');
    });

    _socket!.onConnectError((error) {
      _isConnected = false;
      _connectionController.add(false);
      debugPrint('SocketClient: connection error → $error');
    });

    _socket!.onReconnect((_) {
      _isConnected = true;
      _rejoinRides();
      _rewatchNearby();
      _sendHeld();
      _connectionController.add(true);
      debugPrint('SocketClient: reconnected');
    });
  }

  /// Socket payloads arrive as untyped nested maps; the event parsers expect
  /// plain JSON maps all the way down.
  static Map<String, dynamic> _asJson(dynamic data) =>
      Map<String, dynamic>.from(jsonDecode(jsonEncode(data)) as Map);

  /// Ask to receive a ride's live updates (driver location, SOS). The server
  /// lets in only the ride's own rider and driver.
  void joinRide(String rideId) {
    if (!_joinedRides.add(rideId)) return;
    if (_isConnected) _socket?.emit('ride:join', rideId);
  }

  void leaveRide(String rideId) {
    if (!_joinedRides.remove(rideId)) return;
    if (_isConnected) _socket?.emit('ride:leave', rideId);
  }

  void _rejoinRides() {
    for (final rideId in _joinedRides) {
      _socket?.emit('ride:join', rideId);
    }
  }

  /// Start (or move) receiving nearby cars around this rider (spec 0004).
  void watchNearby(double latitude, double longitude) {
    _nearbyWatch = (latitude: latitude, longitude: longitude);
    if (_isConnected) {
      _socket?.emit(SocketEvents.nearbyWatch, {
        'latitude': latitude,
        'longitude': longitude,
      });
    }
  }

  /// Stop receiving nearby cars.
  void unwatchNearby() {
    if (_nearbyWatch == null) return;
    _nearbyWatch = null;
    if (_isConnected) _socket?.emit(SocketEvents.nearbyUnwatch);
  }

  void _rewatchNearby() {
    final at = _nearbyWatch;
    if (at == null) return;
    _socket?.emit(SocketEvents.nearbyWatch, {
      'latitude': at.latitude,
      'longitude': at.longitude,
    });
  }

  // ── Business event listeners ───────────────────────────────
  void _registerEventListeners() {
    // In app calls (spec 0009): delivered to this person's room in either mode.
    for (final event in SocketEvents.callEvents) {
      _socket!.on(event, (data) {
        if (data is Map) {
          _callEventController.add(
            CallSocketEvent(event, Map<String, dynamic>.from(data)),
          );
        }
      });
    }

    // In app chat (drupapp spec 0012): delivered to this person's room in
    // either mode.
    for (final event in SocketEvents.chatEvents) {
      _socket!.on(event, (data) {
        if (data is Map) {
          _chatEventController.add(ChatSocketEvent(event, _asJson(data)));
        }
      });
    }

    _socket!.on('driver:location', (data) {
      final location = data is Map ? data['location'] : null;
      final lat = location is Map ? location['latitude'] : null;
      final lng = location is Map ? location['longitude'] : null;
      final heading = location is Map ? location['heading'] : null;
      if (lat is num && lng is num) {
        _driverLocationController.add((
          latitude: lat.toDouble(),
          longitude: lng.toDouble(),
          heading: heading is num ? heading.toDouble() : null,
        ));
      }
    });

    // Live maps (spec 0004)
    _socket!.on(SocketEvents.nearbyCars, (data) {
      final list = data is Map ? data['cars'] : null;
      if (list is! List) return;
      _nearbyCarsController.add([
        for (final item in list) ?NearbyCar.tryParse(item),
      ]);
    });
    _socket!.on(SocketEvents.nearbyCar, (data) {
      final car = NearbyCar.tryParse(data);
      if (car != null) _nearbyCarController.add(car);
    });
    _socket!.on(SocketEvents.nearbyCarGone, (data) {
      final id = data is Map ? data['carId'] : null;
      if (id is String) _nearbyCarGoneController.add(id);
    });
    _socket!.on(SocketEvents.userLocation, (data) {
      final location = RiderLocation.tryParse(data);
      if (location != null) _riderLocationController.add(location);
    });

    for (final event in const [
      'ride:matched',
      'ride:driver_arrived',
      'ride:started',
      'ride:completed',
      'ride:cancelled',
      'ride:expired',
      'delivery:package_picked_up',
      'delivery:completed',
      // Multi stop deliveries (spec 0007, AC-12, AC-22, AC-23): a screen
      // showing this delivery reads it again for the change.
      'delivery:stop_updated',
      'delivery:help_requested',
      'delivery:stalled',
      'delivery:resumed',
    ]) {
      _socket!.on(event, (data) {
        final rideId = data is Map
            ? (data['rideId'] ?? data['deliveryId'])?.toString()
            : null;
        if (rideId != null) _rideUpdatedController.add(rideId);
      });
    }

    // Driver-side: incoming ride / delivery requests
    _socket!.on(SocketEvents.rideNew, (data) {
      try {
        final event = RideNewEvent.fromJson(_asJson(data));
        debugPrint(
          'SocketClient: ride:new → ${event.rideNumber} (${event.rideType})',
        );
        _rideNewController.add(event);
      } catch (e, s) {
        debugPrint('SocketClient: error parsing ride:new → $e\n$s');
      }
    });

    // Passenger-side: ride matched with a driver
    _socket!.on(SocketEvents.rideMatched, (data) {
      try {
        final event = RideMatchedEvent.fromJson(_asJson(data));
        debugPrint(
          'SocketClient: ride:matched → ${event.rideNumber ?? event.rideId} '
          '(driver: ${event.driver.fullName})',
        );
        _rideMatchedController.add(event);
      } catch (e, s) {
        debugPrint('SocketClient: error parsing ride:matched → $e\n$s');
      }
    });

    // Passenger-side: driver arrived at pickup
    _socket!.on(SocketEvents.rideDriverArrived, (data) {
      try {
        final event = RideDriverArrivedEvent.fromJson(_asJson(data));
        debugPrint('SocketClient: ride:driver_arrived → ${event.rideNumber}');
        _rideDriverArrivedController.add(event);
      } catch (e, s) {
        debugPrint('SocketClient: error parsing ride:driver_arrived → $e\n$s');
      }
    });

    // Driver-side: user cancelled the ride/delivery
    _socket!.on(SocketEvents.rideCancelled, (data) {
      try {
        final event = RideCancelledEvent.fromJson(_asJson(data));
        debugPrint('SocketClient: ride:cancelled → ${event.rideNumber}');
        _rideCancelledController.add(event);
      } catch (e, s) {
        debugPrint('SocketClient: error parsing ride:cancelled → $e\n$s');
      }
    });

    // Driver-side: one passenger on a shared trip cancelled
    _socket!.on(SocketEvents.ridePassengerCancelled, (data) {
      try {
        final rideId = _asJson(data)['rideId']?.toString();
        if (rideId != null && rideId.isNotEmpty) {
          _ridePassengerCancelledController.add(rideId);
        }
      } catch (e, s) {
        debugPrint(
          'SocketClient: error parsing ride:passenger_cancelled → $e\n$s',
        );
      }
    });

    // Passenger-side: driver picked up the package
    _socket!.on(SocketEvents.deliveryPackagePickedUp, (data) {
      try {
        final event = DeliveryPackagePickedUpEvent.fromJson(_asJson(data));
        debugPrint(
          'SocketClient: delivery:package_picked_up → ${event.rideNumber}',
        );
        _deliveryPickedUpController.add(event);
      } catch (e, s) {
        debugPrint(
          'SocketClient: error parsing delivery:package_picked_up → $e\n$s',
        );
      }
    });

    // Passenger-side: package delivered
    _socket!.on(SocketEvents.deliveryCompleted, (data) {
      try {
        final event = DeliveryCompletedEvent.fromJson(_asJson(data));
        debugPrint('SocketClient: delivery:completed → ${event.rideNumber}');
        _deliveryCompletedController.add(event);
      } catch (e, s) {
        debugPrint('SocketClient: error parsing delivery:completed → $e\n$s');
      }
    });
  }

  // ── Cleanup ────────────────────────────────────────────────
  /// Call when the app is terminating to release resources.
  void dispose() {
    disconnect();
    _rideNewController.close();
    _rideMatchedController.close();
    _rideDriverArrivedController.close();
    _rideCancelledController.close();
    _ridePassengerCancelledController.close();
    _deliveryPickedUpController.close();
    _deliveryCompletedController.close();
    _rideUpdatedController.close();
    _driverLocationController.close();
    _connectionController.close();
    _callEventController.close();
    _chatEventController.close();
    _instance = null;
  }
}
