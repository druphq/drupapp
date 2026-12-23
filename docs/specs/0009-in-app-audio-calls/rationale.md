# 0009. In app audio calls: rationale

The decision record behind [index.md](index.md). `/develop` builds from the index; this file explains why.

## Context

Drup moves riders between airports and the city. The moment that most often goes wrong is the pickup: a rider at a busy terminal door and a driver circling outside need to talk, quickly. Today the driver's ride detail can open the phone dialer to the rider's number, and riders have no call path to the driver at all. Every call uses a real phone number, so each side keeps the other's number after the ride, and a call depends on airtime.

You want calls inside the app, with no outside call company in the path and nothing billed per minute, hosted on your own VPS. The work spans three places: the Flutter app (`drupapp`, Riverpod, go_router, Socket.IO client, Firebase push, Android first, shipped by Shorebird), the backend (`drup-api`, Express 5, Socket.IO 4, MongoDB through Mongoose, one process with in memory socket state), and the VPS, where `drup-api` runs under pm2 or systemd behind nginx.

The forces: real time audio on mobile networks is hard (phones sit behind carrier NAT, so two phones usually can't reach each other directly); a call has to ring a phone whose app is closed, which on Android and iOS is only possible through Google's and Apple's push services; calls carry personal data under Nigeria's data protection law (NDPA); and the team is small, so anything new on the VPS must be something one person can run. The app is still in testing and everyone installs the latest build, so older app versions are not a concern.

Not deciding means riders keep having no way to call drivers, phone numbers keep spreading, and the pickup keeps depending on airtime and luck.

## Options considered

### Option 1: A hosted calling service (Agora, Twilio Voice, ZegoCloud and similar)

Add the provider's Flutter SDK; the provider runs signaling, relays and push integration.

**Pros**:
- Fastest to ship; ringing, reconnects and quality tuning come built in.
- No servers to run.

**Cons**:
- Billed per minute, and calls pass through an outside company, which is exactly what you ruled out.
- Ties the app to that provider's SDK, pricing and availability.

### Option 2: Peer to peer WebRTC, relayed through your own coturn, signaled over your existing Socket.IO (chosen)

The app uses `flutter_webrtc` (the open source WebRTC engine, with Opus audio, echo cancellation and encryption built in). drup-api sets calls up with REST endpoints and relays the WebRTC handshake over the Socket.IO connection the app already holds. coturn, the standard open source TURN server, runs on your VPS and relays every call's encrypted audio. `flutter_callkit_incoming`, woken by your existing Firebase push, shows the ring.

**Pros**:
- No per minute bill, no outside company in the call path; every moving part is open source and on your machines.
- Reuses what already runs: Socket.IO rooms and auth, the ride membership check, Firebase push, the config switch pattern.
- The VPS only forwards encrypted packets; it can't hear calls and does no audio processing, so CPU cost is tiny.

**Cons**:
- You now run coturn: certificates, firewall rules, updates, and an outage means calls don't connect.
- More app code than an SDK: the call state machine, reconnects, audio routing, and the native ringing setup are yours to build and test.
- One to one only; group calls or recording would need Option 3 later.

### Option 3: A self hosted media server (LiveKit or mediasoup) on the VPS

Every call joins a room on a media server (an SFU, a server that receives each person's audio and forwards it to the others) that you host.

**Pros**:
- Opens the door to group calls, recording and server side quality stats.
- Mature open source projects with Flutter clients.

**Cons**:
- A much heavier service to run (its own config, ports, TURN still needed, more CPU and memory) for a one to one call that gains nothing from it.
- Adds a second realtime system beside Socket.IO, and its own auth tokens to manage.

### Option 4: Write the audio engine by hand

Capture, encode, transport and play audio with your own code.

**Pros**:
- Total control, no dependency on WebRTC.

**Cons**:
- Years of work (codecs, echo cancellation, jitter buffers, NAT traversal, encryption), and the result would sound worse than WebRTC, which is itself free and open source. Not a realistic path.

## Rationale

Option 2 is the only one that meets your "own servers, no third party" line without taking on more than a small team can run. The hard parts of calling (codecs, echo cancellation, encryption, getting through carrier NAT) are solved by WebRTC and coturn, both free, open source and battle tested for over a decade; what is left is product logic you already own: who may call whom, when, and what happens on every outcome. Option 3 would make sense once you want group calls or recording, and you chose no recording, so it adds a heavy service for no gain today. Option 1 breaks the core constraint, and Option 4 isn't buildable.

**The sub decisions, and why:**
- **Relay only, not direct when possible.** Forcing every call through coturn hides each side's IP address from the other (riders and drivers are strangers) and makes behaviour identical on every network, which makes bugs reproducible. The cost is about double the relay bandwidth, roughly 180 MB of VPS traffic per hour of calling, which a VPS handles easily at your volume. Runner up: direct when possible.
- **REST to start and answer, socket for the handshake.** Start, accept, decline and end are state changes that need clear errors, idempotency and tests; REST gives that, and works while the socket is reconnecting (common right after a push wakes the app). The handshake messages are many, small and short lived, which is what the socket is for. Runner up: everything over Socket.IO.
- **Offer only after accept.** The callee may take most of the 30 seconds, or wake from a push on a different network; an offer made at ring time goes stale. Waiting costs about half a second after Accept. Runner up: offer while ringing.
- **Same VPS as drup-api.** One machine to manage, and audio relay is light. `TURN_URLS` is config, so moving coturn to its own server later changes no code. Runner up: a separate VPS.
- **Short lived TURN credentials.** coturn's shared secret scheme lets drup-api mint a credential per call that expires on its own, so nothing secret ships in the APK and a leaked credential stops working on its own (4 hours, longer than the 2 hour call cap so a late reconnect still works). Runner up: one fixed login, which anyone could pull out of the APK and use as a free relay.
- **coturn refuses private and loopback peers.** Because the relay shares the VPS with MongoDB and the API, an open relay could be abused to reach internal ports. The `denied-peer-ip` list closes that.
- **`flutter_callkit_incoming` for ringing.** One plugin gives the Android full screen call now and CallKit on iOS later, so the iOS slice is mostly setup. Runner up: building the full screen notification with `flutter_local_notifications` and native code, which would then need a separate CallKit build for iOS.

**Calls made while writing the spec** (small details settled here, each with its runner up):
- **`audio_calls_enabled` defaults to `true`.** Everyone is on the latest test build, so the switch is a kill switch for a misbehaving relay, not a staged launch. Runner up: default `false` like `multi_stop_deliveries_enabled`, which would need flipping before anyone can test.
- **A declined call sends no notice to the person who declined.** They chose not to answer, so a "missed call" notice would be noise; missed, cancelled and busy calls do notify. Runner up: notify on decline too.
- **Busy covers in app calls only.** Seeing a normal phone call on the callee's phone needs the phone state permission, a sensitive permission for little gain in v1. Runner up: request it and report busy for normal calls too (in Follow-up).
- **A 30 s in process ring timer plus a minute sweep.** The timer gives exact timing; the sweep makes a server restart harmless. Runner up: the sweep alone, which would let calls ring up to 90 seconds.
- **`durationSeconds` is stored.** Normally derived values are computed at read time, but a finished call never changes, so the stored value can't go stale and the admin list stays a plain read. Runner up: compute it in the admin query.
- **Call screen timer counts on the phone, duration on the server.** The on screen timer is display only and must start the moment audio flows; the stored duration uses server times so it can't be faked. Runner up: drive the timer from `answeredAt`, which would be off by clock skew.
- **Android 14 crash guard.** `flutter_callkit_incoming` with Firebase push crashes silently on Android 14 and up without the phone call foreground service type, so the manifest permissions in Slice 3 include it.
- **Fixes from the cross check (applied on your pick).** A second model read the draft and found decisions the build would otherwise have guessed. The ones that changed the design: a unique index on live calls so two simultaneous starts can't both ring; a `ready` signal so the offer isn't lost when the callee's app was asleep; a `person:<userId>` socket room so rider mode or driver mode doesn't matter; a data only call push sender (the existing sender always adds a visible notification); shared ride windows read from each passenger's own status; a 2 hour call cap with presence tracking for the sweep; UDP only relay plus NAT settings for coturn; and per caller missed badges.
- **No proximity sensor handling in v1.** It needs another plugin; left as a Follow-up rather than added silently.
