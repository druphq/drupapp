/// Socket event names used by the DRUP real-time system
class SocketEvents {
  SocketEvents._();

  // ── Connection ──────────────────────────────────────────────
  static const String connect = 'connect';
  static const String disconnect = 'disconnect';
  static const String connectError = 'connect_error';

  // ── Ride / Delivery matching ────────────────────────────────
  /// Driver receives – a new ride/delivery needs pickup
  static const String rideNew = 'ride:new';

  /// Passenger receives – a driver accepted the ride/delivery
  static const String rideMatched = 'ride:matched';

  /// Passenger receives – driver has arrived at pickup location
  static const String rideDriverArrived = 'ride:driver_arrived';

  /// Passenger receives – driver cancelled the ride/delivery
  static const String rideCancelled = 'ride:cancelled';

  /// Driver receives – one passenger on a shared trip cancelled (spec 0006,
  /// AC-3). Payload `{rideId, passengerRideId, reason}`.
  static const String ridePassengerCancelled = 'ride:passenger_cancelled';

  // ── Delivery-specific ───────────────────────────────────────
  /// Passenger receives – driver picked up the package
  static const String deliveryPackagePickedUp = 'delivery:package_picked_up';

  /// Passenger receives – package has been delivered
  static const String deliveryCompleted = 'delivery:completed';

  // ── Live maps (spec 0004) ───────────────────────────────────
  /// Rider sends – start (or move) watching nearby cars
  static const String nearbyWatch = 'nearby:watch';

  /// Rider sends – stop watching nearby cars
  static const String nearbyUnwatch = 'nearby:unwatch';

  /// Rider receives – the starting list of nearby cars
  static const String nearbyCars = 'nearby:cars';

  /// Rider receives – one nearby car moved
  static const String nearbyCar = 'nearby:car';

  /// Rider receives – a nearby car left
  static const String nearbyCarGone = 'nearby:car:gone';

  /// Rider sends – their live location to their driver, until pickup
  static const String userLocationUpdate = 'user:location:update';

  /// Driver receives – a rider's live location
  static const String userLocation = 'user:location';

  // ── In app calls (spec 0009) ────────────────────────────────
  /// Callee receives – someone is calling
  static const String callIncoming = 'call:incoming';

  /// Caller receives – the callee's phone shows the ring ("Ringing…")
  static const String callRinging = 'call:ringing';

  /// Caller receives – the callee answered
  static const String callAccepted = 'call:accepted';

  /// Caller receives – the callee declined
  static const String callDeclined = 'call:declined';

  /// Callee receives – the caller hung up while it rang
  static const String callCancelled = 'call:cancelled';

  /// Both receive – nobody answered in time
  static const String callMissed = 'call:missed';

  /// Both receive – the call ended, with `status`, `reason` and `durationSeconds`
  static const String callEnded = 'call:ended';

  /// Both send and receive – a WebRTC handshake message for the other phone
  static const String callSignal = 'call:signal';

  /// Receive – another rider's group call rings this phone (drupapp spec 0010)
  static const String callGroupIncoming = 'call:group_incoming';

  /// Receive – a group call changed: who is in it and each member's state
  /// (drupapp spec 0010)
  static const String callGroup = 'call:group';

  /// Every call event the app listens for.
  static const List<String> callEvents = [
    callGroupIncoming,
    callGroup,
    callIncoming,
    callRinging,
    callAccepted,
    callDeclined,
    callCancelled,
    callMissed,
    callEnded,
    callSignal,
  ];

  // ── In app chat (drupapp spec 0012) ─────────────────────────
  /// Receive – a new message in one of this person's chats
  /// `{chatId, message}`, the sender's own phones included (AC-10)
  static const String chatMessage = 'chat:message';

  /// Receive – a chat's members or sending window changed `{chatId}`; the
  /// phone reads the chat again (AC-31)
  static const String chatUpdated = 'chat:updated';

  /// Receive – another member's delivered or read position moved
  /// `{chatId, userId, deliveredUpTo, readUpTo}` (AC-20)
  static const String chatReceipt = 'chat:receipt';

  /// Send and receive – "typing…" or "recording audio…"; sent as
  /// `{chatId, state}`, received as `{chatId, userId, firstName, state}`
  /// (AC-21)
  static const String chatTyping = 'chat:typing';

  /// Receive – someone's reaction on a message changed
  /// `{chatId, messageId, reactions}` (AC-23)
  static const String chatReaction = 'chat:reaction';

  /// Every chat event the app listens for, in either mode.
  static const List<String> chatEvents = [
    chatMessage,
    chatUpdated,
    chatReceipt,
    chatTyping,
    chatReaction,
  ];
}
