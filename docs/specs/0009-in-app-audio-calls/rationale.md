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

## Delivery calls (added 2026-12-24)

Deliveries were left out of the first version only to keep the first build to rides. Nothing about a delivery is different for calling: the sender is the ride's `user` and the driver is its `driver`, the same two accounts a ride has. So the change is mostly removing two refusals and fixing the wording.

**Decided with you, each with its runner up:**
- **Update this spec, not a new one.** AC-2 itself changes, so one contract for calls is easier to build and check than two. A new spec would also have taken the number 0010, which already means ad slots in the older specs repo. Runner up: a new spec 0010 that extends this one.
- **Sender and driver only.** An in app call can only ring someone signed in to Drup. Recipients and stop contacts are only a name and phone number, and they already have a working path: the driver's phone Call link. Runner up: also ring a recipient whose phone matches a Drup account. That means matching strangers' numbers to accounts and tells a stranger the driver can reach their account, which is a privacy decision of its own. A browser call from the tracking page was the third option, but it is a much bigger build and puts calling on a public link. Both are in Follow-up.
- **Single and multi stop deliveries.** Multi stop runs are the longest, where a sender most needs the driver. Runner up: single only for now.
- **The same switch.** `audio_calls_enabled` is a kill switch for the relay, and the relay is shared, so one switch is the honest control. Runner up: a separate `delivery_calls_enabled`.
- **The same window as rides.** One rule to build and test. It already covers return stops and a delivery being checked, because the Ride stays `in_progress` through both. Runner up: 60 minutes after delivery, for "where did you leave it" calls.
- **A new driver card on the sender's delivery screen.** The screen showed no driver at all, so a lone Call button would leave the sender unable to check who is coming. Runner up: a Call button in the header only.
- **"Sender" on the driver's side.** It matches the word the booking flow uses. Runner up: "Customer".

**Calls made while writing the spec:**
- **No new `callerRole` value.** The sender is stored as `rider` (the ride's user), and the wording comes from the ride type. Adding a `sender` value would touch the model, the admin list and every role check, for no new behaviour. Runner up: a `sender` role.
- **`rideType` in the call pushes.** The app needs it to open the right screen from a missed call before it has fetched the ride. A push from an older server without it falls back to today's ride status screen. Runner up: fetch the ride first, then route, which adds a request and a delay on every tap.
- **The driver card stays after the window closes, without the Call button.** The delivery details screen is also the record in My Rides, so who delivered stays useful. Runner up: hide the card when calling closes.
- **Fixes from the Fable cross check (applied on your pick).** A second model read the delivery draft against the code and found places the build would have guessed. The ones that changed the design:
  - the server reads the ride type through `call.ride` on the paths that hold only the call;
  - the delivery details route also accepts `?rideId=` so a missed call tap can open it;
  - `ride:cancelled` is sent after a driver's requeue save, so a stale card can't linger;
  - a sender's Call back never rings a replacement driver;
  - "Sender" reaches the call screen, Call back and badge text;
  - `rideType` stays off the incoming push, where nothing reads it.

## No phone numbers between riders and drivers (changed 2026-12-25)

The first version kept each person's real number one tap away, behind a smaller "Call by phone instead" action, and as the fallback when an in app call failed. You decided to remove that: riders and drivers who swap numbers can arrange trips off Drup, and that loses customers. The in app call and chat (drupapp spec 0012) now cover every way a rider and driver need to reach each other, so the number no longer earns its place.

**Decided with you, each with its runner up:**
- **Remove Call by phone everywhere.** No action beside Call, and no Call by phone after a call that didn't go through (no answer, declined, busy, couldn't connect, dropped, microphone refused). Runner up: keep it only as the fallback when a call fails; dropped, because the fallback alone still hands over the number.
- **drup-api stops sending the numbers, not only the screens hiding them.** A number left in the app's data can still be read by anyone who looks. The rider and driver payloads (ride and delivery reads, active ride, ride requests, scheduled rides, a shared ride's passenger list, support tickets, `ride:matched`) leave out the rider's and the driver's `phone`. Runner up: hide on screen only; faster, but leaves the numbers in the data.
- **Recipients and stop contacts keep their numbers.** They have no app, so the driver needs the number the sender typed to hand a parcel over; the same goes for a partner delivery's sender. Runner up: hide them too and send the driver to support; dropped, because deliveries would stall at the door. The gap: a sender can type their own number as the recipient's.
- **Plain words point to chat.** "Calling in the app isn't available right now. You can send a message instead." replaces "Call by phone instead", and the app's fallback becomes "Something went wrong with the call. Try again."

Built in drupapp `9abed4e` and drup-api `511ea31`; `tests/regression/noPhoneNumbers.test.js` checks the payloads on both sides.

## Full screen ring (changed 2027-01-01)

**What changed.** People using the app said a call felt like "just a notification". Two things caused that. First, spec 0009 chose Android's default on purpose: full screen only on a locked phone, a heads up banner on an unlocked one, even with Drup open. Second, on Android 14 and later the full screen permission (`USE_FULL_SCREEN_INTENT`) is no longer granted automatically to most apps, and the app declared it but never checked or asked for it, so even locked phones could fall back to the banner.

**Options considered.**
1. *Fix the lock screen only*: check and ask for the Android 14 permission, keep the banner everywhere else. Smallest change, but with Drup open the call is still a small banner over the map, which is exactly the complaint.
2. *Lock screen plus Drup's own ring screen when Drup is open (chosen)*: the two places a ride app can honestly take over the screen. Over another app it stays the banner, like WhatsApp and other calling apps. No extra permission beyond the one Android 14 already expects.
3. *Full screen over any app*: needs the "Display over other apps" permission (`SYSTEM_ALERT_WINDOW`), a trip into Settings that many people refuse, that Google Play scrutinises, and that lets an app cover whatever the person is doing. Rejected for trust and review risk.

**When to ask.** The permission is asked when calls can first happen (a driver going online, a rider being matched), because the reason is obvious at that moment; asking at first launch, with no context, gets more refusals. It is asked at most twice, then only the Account row offers it, so nobody is nagged.

**Drup's own screen, not the plugin's.** The plugin's screen can't follow dark mode or Drup's type and spacing, and moving from it into the call screen would flash. A Flutter ring screen turns straight into the existing call screen. The cost is a second ring player and a handover between the two, which AC-33 pins down.

**Driver ring.** Drivers reported no ring at all. That is a bug against AC-7 (the server already routes a call to `Driver.deviceToken` and the `person:<userId>` room), so it goes to `/debug`, and AC-34 makes the driver cases part of the Slice 9 phone check.
