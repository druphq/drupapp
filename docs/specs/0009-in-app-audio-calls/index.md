# 0009. In app audio calls between rider and driver

**Date**: 2026-12-22
**Status**: Proposed

## Summary

A rider and their matched driver can call each other inside the Drup app, from the moment the driver is matched until 15 minutes after the ride ends. There is no paid call service: the audio uses the free, open source WebRTC library (the same audio engine browsers use), your existing Socket.IO server sets the calls up, and your own TURN server (coturn, a relay that passes audio between phones) runs on your VPS. Every call's audio goes through that relay, so neither side ever learns the other's IP address, and nothing is recorded. Android ships first, with a real full screen ring even when the app is closed; iOS follows as its own slice.

## Rationale

Reasoning and options: see [rationale.md](rationale.md).

## Requirements

**User stories**:
- As a rider, I want to call my driver from the app, so that I can say exactly where I'm waiting at a busy airport.
- As a driver, I want to call my passenger from the app, so that I can find them without stopping to dial a number.
- As a driver on a shared ride, I want to pick which passenger to call, so that I reach the right person.
- As a rider or driver, I want the phone to ring even when the app is closed, so that I don't miss the call that matters.
- As a rider or driver, I want to see that I missed a call and call back in one tap, so that a missed call doesn't become a missed pickup.
- As an admin, I want to see a ride's call history, so that I can settle complaints about who called whom.
- As the business, I want calls to run on my own servers with no per minute bill, so that calling costs stay flat.

**Acceptance criteria** (the contract):

*Switch, who and when*
- **AC-1**: The config value `audio_calls_enabled` (default `true`) turns the feature on or off. The app reads it as `audioCalls` from `GET /api/v1/config/app` each time a ride screen opens; while that read is loading, or if it fails, or if the value is false, no in app Call button shows and the screen behaves as today. With it off, `POST /api/v1/rides/:rideId/calls` answers 403 "Calling in the app isn't available right now. Call by phone instead." Calls already ringing or active when it is switched off carry on to their end.
- **AC-2**: Only these pairs may call, in either direction: the ride's rider (`rideUserId(ride)`) and the ride's driver; on a shared ride (`shared_2`, `shared_3`), the driver and any passenger in the host ride's `passengers[]`. Passengers can never call each other. A delivery (`rideType: delivery`) and a partner ride with no app user can't be called on. Anyone else gets 403 "You can only call people on your ride." Each side sends the ride its own screen shows: a rider (host or joined passenger) sends their own ride id; a driver sends the ride on their ride detail (the host ride on a shared trip). When the caller is the driver, `calleeId` is required on a shared ride (422 "Choose which passenger to call.") and optional on an individual ride (it defaults to the rider). When the caller is a rider, the callee is always the driver (their own ride's `driver`, or the host ride's driver through `joinedRideId` when their own ride has none) and any `calleeId` sent is ignored. Every call is saved against the passenger's own ride (`passengers[].ride` for a driver calling on a host ride), so the window and the missed badge follow that passenger.
- **AC-3**: Calling is open while the passenger's own ride status is `matched`, `driver_arriving` or `in_progress`, and for 15 minutes after that ride, having had a driver, became `completed` (from `completedAt`) or `cancelled` (from `cancelledAt`). So on a shared trip, a passenger dropped off early stops being callable 15 minutes after their own drop off, not the whole trip's. Outside that window the server answers 409 "Calling is closed for this ride." and the app hides the in app Call button. The window is checked only when a call starts; a call already ringing or active is never cut off by the ride ending (AC-19).
- **AC-4**: A caller may start at most 6 calls per ride in any 10 minute span (counted from `Call.ringingAt` where `caller` is them). The 7th answers 429 "You've called a lot in a short time. Please wait a few minutes." A double tap never makes two calls: if the caller already has a `ringing` call to the same callee on the same ride, the start returns that call (200, not 201) and does not count again.

*Starting and ringing*
- **AC-5**: The first time a person taps Call or Accept, the app shows the existing permission explainer sheet ("Drup needs your microphone so you can talk to your driver" or "...your passenger"), then the system microphone prompt. If they refuse, no call starts (or the incoming call is declined as AC-9) and the screen says "Drup can't use your microphone. Turn it on in Settings to make calls." with an Open Settings button and a Call by phone button. Later taps skip the sheet when the permission is already granted.
- **AC-6**: Tapping Call sends `POST /api/v1/rides/:rideId/calls`. On success the caller sees the call screen at once (within 100 ms of the tap, before the server answers) with the callee's name, photo and role and the words "Calling…", which change to "Ringing…" when the server confirms. The server creates a `Call` in `ringing`, emits `call:incoming` to the callee's socket room, and sends the callee a high priority Firebase data push of type `incoming_call` with `callId`, `rideId`, caller name, photo URL, role label and `ringSecondsLeft`.
- **AC-7**: On Android, an incoming call shows a full screen incoming call (over the lock screen, screen turning on) with Accept and Decline, whether the app is open, in the background or fully closed, using `flutter_callkit_incoming`. It shows the caller's first name, profile photo (or initials when there is none) and role: "Your driver" when a driver calls a rider, "Passenger" when a rider calls a driver. If Android has not granted full screen notifications to the app, it shows a heads up call notification with the same Accept and Decline buttons instead. A push that arrives after the ring time has passed (its `ringSecondsLeft` minus the time it waited is 0 or less, or `GET /api/v1/calls/:callId` says it is no longer `ringing`) shows no ring.
- **AC-8**: The ring lasts 30 seconds, counted on the server from `ringingAt`. The incoming call screen's countdown uses `ringSecondsLeft` from the server, never the phone's clock.

*Answering, declining, missing*
- **AC-9**: Accept sends `POST /api/v1/calls/:callId/accept`; the server sets the call `active` with `answeredAt` and emits `call:accepted` to the caller. Only then does the caller create the WebRTC offer (the "here is how to reach me" message), and both phones exchange offer, answer and network candidates over the socket event `call:signal`. Both screens show "Connecting…" until audio flows, then a running timer (mm:ss). Audio only ever travels through the TURN relay (`iceTransportPolicy: relay`). If audio has not connected 15 seconds after Accept, both phones end the call as `failed` and show "We couldn't connect the call." with Call again and Call by phone buttons.
- **AC-10**: Decline sends `POST /api/v1/calls/:callId/decline`; the call becomes `declined` and the caller sees "They can't take your call right now." with Call again and Call by phone buttons. The person who declined sees nothing more.
- **AC-11**: If nobody answers in 30 seconds the call becomes `missed`; if the caller hangs up while it rings it becomes `cancelled`. Either way the ring stops on the callee's phone within 2 seconds (socket `call:missed` or `call:cancelled`, plus a data push for a phone whose app is closed), the caller sees "No answer." with Call again and Call by phone (missed only), and the callee gets a notification "Missed call from your driver" (or "...from your passenger") with a Call back button that starts a call back on the same ride (AC-2 to AC-4 still apply).
- **AC-12**: The ride screen shows a missed call badge with the count on its Call button for every `missed`, `cancelled` or `busy` call where this person was the callee and `missedSeenAt` is empty. Tapping Call, tapping Call back, or opening the missed call notification marks them seen (`missedSeenAt`), and the badge clears.

*Busy and both calling*
- **AC-13**: If the callee is already in a `ringing` or `active` in app call with someone else, the server saves a `busy` call, does not ring the callee, sends them a missed call notification, and answers 409 "They're on another call. Try again in a moment." If the caller is already in a `ringing` or `active` call, the server answers 409 "Finish your current call first."
- **AC-14**: If A calls B while B's call to A on the same ride is still `ringing`, the server does not create a second call: it accepts B's call (as if A tapped Accept), returns it to A with `joined: true`, and both land in the same call.

*During the call*
- **AC-15**: The call screen shows the other person's name, photo and role, the timer, and these controls, each at least 48 by 48 px: Mute (toggles the microphone, icon and label change), Speaker, Audio output (lists Phone, Speaker and any connected Bluetooth device, such as car audio, and switches to the one picked), and Hang up (red, the largest control, at the bottom centre). Audio starts on the earpiece, or on a Bluetooth device when one is connected. Echo cancellation, noise suppression and automatic gain are on.
- **AC-16**: The screen shows "Weak connection" with a signal icon when, for two readings in a row (one every 2 seconds), packet loss is above 5% or round trip time is above 400 ms, read from WebRTC's own statistics. It hides after two good readings in a row.
- **AC-17**: If the connection drops mid call (network switch, tunnel, weak signal), both screens show "Reconnecting…" and the phones try again quietly (the caller restarts the connection with a fresh offer over the socket). If audio isn't back within 15 seconds, the call ends (status `ended`, no `endedBy`) and both see "Call dropped." with Call again and Call by phone buttons.
- **AC-18**: Hang up sends `POST /api/v1/calls/:callId/end`; the call becomes `ended` with `endedAt`, `endedBy` and `durationSeconds`, the other phone's call ends within 2 seconds (socket `call:ended`), and both screens show "Call ended · mm:ss" for 1.5 seconds, then return to the ride screen. Ending a call that is already in a final state returns it unchanged (200), so a retry or a race never errors.
- **AC-19**: A call keeps going when the app goes to the background, the screen locks, or the ride ends during it. While a call is active, Android shows an ongoing call notification (a foreground service of type `phoneCall|microphone`, so Android doesn't cut the microphone; run by `flutter_callkit_incoming` if it provides one, else by a small native service in the app) with the caller's name, the timer and a Hang up action; tapping it returns to the call screen.

*Fallback, records, admin*
- **AC-20**: The in app Call button is the main call action on the rider's ride screen (driver card) and the driver's ride detail (rider card, or one per passenger on a shared ride). The real phone number stays reachable behind a smaller "Call by phone instead" action next to it, which opens the phone dialer. The rider side uses the driver phone the rider's ride response already carries (`driver.phone`, populated in `ride.service.js`); the driver side uses the rider phone its ride detail already shows. No new phone number is exposed by this spec.
- **AC-21**: Every call attempt is saved as a `Call` record (the data model below); audio is never stored. Records are deleted automatically 90 days after `createdAt`.
- **AC-22**: The drup-admin ride detail page shows a read only "Calls" list for that ride (newest first, 20 per page): who called whom (name and role), when it rang, the outcome in plain words (Answered, Missed, Declined, Busy, Cancelled, Couldn't connect) and the duration for answered calls. It needs the `rides.view` permission; without it the list isn't shown and the API answers 403.

*Relay server and errors*
- **AC-23**: coturn on the VPS accepts only credentials made by drup-api with the shared secret; a credential past its expiry, or a made up one, is refused. It refuses to relay to loopback, private and link local addresses (so nobody can use it to reach MongoDB or other services on the VPS). It listens on 3478 (UDP and TCP) and 5349 (TLS), relays on UDP 49160 to 49659, and nothing else is opened for it.
- **AC-24**: TURN credentials are made per call by drup-api (username `<expiry unix time>:<callId>`, password = base64 of HMAC SHA1 of the username with `TURN_SECRET`), valid for `TURN_CREDENTIAL_TTL_SECONDS` (default 3600), and are only returned in the start and accept responses, to that call's two people. Nothing TURN related is stored in the app or its `.env`.
- **AC-25**: Every error a person sees in this feature is plain words from an `ApiError` or a friendly app fallback ("Something went wrong with the call. Try again, or call by phone."). Raw WebRTC, socket or server text never shows.

## Decision

**Chosen option**: Option 2: Peer to peer WebRTC audio, relayed through your own coturn, signaled over your existing Socket.IO.

Calls use `flutter_webrtc` in the app, REST endpoints plus Socket.IO events in drup-api to set them up, `flutter_callkit_incoming` woken by your existing Firebase push to ring, and a self hosted coturn on the same VPS as drup-api, with every call forced through the relay.

**Implementation skills**: `socket-io` (`claude-dev-suite/claude-dev-suite`, drup-api `.agents/skills/socket-io/`) · `firebase-expert` (`jeffallan/claude-skills`, drup-api `.agents/skills/firebase-expert/`) · `mongodb-schema-design` (`mongodb/agent-skills`, drup-api `.agents/skills/mongodb-schema-design/`) · `javascript-typescript-jest` (`github/awesome-copilot`, drup-api `.agents/skills/javascript-typescript-jest/`) · `flutter-apply-architecture-best-practices`, `flutter-add-widget-test`, `flutter-add-integration-test`, `dart-add-unit-test`, `dart-generate-test-mocks` (`flutter/agent-plugins`, `.claude/skills/<name>/`)

## Feature design

**Where the code lives**:
- drup-api: `src/models/call.model.js`, `src/services/call.service.js` (all rules and DB access), `src/services/turn.service.js` (credentials), `src/controllers/call.controller.js`, `src/routes/call.route.js`, `src/validators/call.validator.js`, `src/constants/calls.js` (ring 30 s, window 15 min, limit 6 per 10 min, connect 15 s), `CALL_STATUS` in `src/constants/status.js`, the socket relay in `src/services/socket.service.js`, the sweep in `src/server.js`'s cron list, `src/admin/{routes,controllers,services}/call.admin.*.js`, `audio_calls_enabled` in `src/admin/services/systemConfig.service.js` and `audioCalls` in `src/controllers/appConfig.controller.js`.
- drupapp: `lib/features/calls/` with `model/call.dart`, `repository/calls_repository.dart` (dio), `provider/call_notifier.dart` (Riverpod, owns the state machine below), `service/webrtc_session.dart` (wraps `RTCPeerConnection`), `service/callkit_bridge.dart` (wraps `flutter_callkit_incoming` and its events), `ui/call_screen.dart`, `ui/widgets/call_button.dart`; the `incoming_call`, `call_cancelled` and `missed_call` push types in `lib/core/notifications/push_notifications.dart`; a `/call` route in `lib/router/`.
- drup-admin: a Calls section in `src/features/rides/pages/RideDetailPage.tsx`, its fetch in `src/features/rides/services/ridesApi.ts` (React Query).
- VPS: coturn installed from the OS package as a systemd service (runbook below).

**Data model sketch** (confirmed):

`Call` (new collection)

| Field | Type | Required | Notes |
|---|---|---|---|
| `_id` | ObjectId | yes | the call id the apps use |
| `ride` | ObjectId → `Ride` | yes | the passenger's own ride (for a driver calling on a host ride, `passengers[].ride` of the callee); 1 ride : N calls |
| `caller` | ObjectId → `User` | yes | |
| `callee` | ObjectId → `User` | yes | for a driver, the `Driver` document's `user` |
| `callerRole` | `rider` \| `driver` | yes | |
| `status` | `CALL_STATUS` | yes | `ringing`, `active`, `ended`, `missed`, `declined`, `busy`, `cancelled`, `failed` |
| `ringingAt` | Date | yes | |
| `answeredAt` | Date | no | set on accept |
| `endedAt` | Date | no | set on every final state |
| `durationSeconds` | Number | no | `endedAt − answeredAt`, answered calls only (written once at the end, since a finished call never changes) |
| `endedBy` | ObjectId → `User` | no | empty for a timeout, drop or sweep |
| `missedSeenAt` | Date | no | clears the missed badge |
| `createdAt` | Date | yes | TTL index, `expireAfterSeconds: 7776000` (90 days) |

Indexes: `{ ride: 1, createdAt: -1 }` (admin list, missed badge), `{ caller: 1, status: 1 }` and `{ callee: 1, status: 1 }` (busy checks), `{ caller: 1, ride: 1, ringingAt: -1 }` (rate limit), `{ status: 1, ringingAt: 1 }` (sweep), TTL on `createdAt`. No change to `Ride` or `User` in this spec (the iOS slice adds `User.voipPushToken`).

**State transitions** (`Call.status`; final states never change):
- create → `ringing` (normal start) or `busy` (callee already in a call, final at once)
- `ringing` → `active`: callee accepts, or the glare join (AC-14)
- `ringing` → `declined`: callee declines
- `ringing` → `cancelled`: caller ends before an answer
- `ringing` → `missed`: 30 s pass (in process timer, backed up by the sweep)
- `active` → `ended`: either side hangs up, a drop the reconnect can't recover (AC-17), or the sweep
- `active` → `failed`: `end` with `reason: failed` (audio never connected within 15 s of accept)

Every transition is one conditional update (`findOneAndUpdate({ _id, status: <expected> }, …)`), so two racing requests can never both win; the loser reads the final state and answers as AC-18 says.

**API surface** (app routes use `protect`; responses use the `{ success, message, data }` envelope):

| Endpoint | Method | Key inputs | Key outputs | Auth | Key errors |
|---|---|---|---|---|---|
| `/api/v1/config/app` | GET | none | adds `audioCalls: boolean` | existing | none new |
| `/api/v1/rides/:rideId/calls` | POST | `calleeId: string` (driver on a shared ride: req; else opt) | `call {id, status, ringingAt, ringSecondsLeft}`, `peer {userId, firstName, photoUrl, roleLabel}`, `iceServers[]`, `joined: boolean`; 201 new, 200 existing or joined | rider or driver on the ride | 403 switch off / not on ride / delivery or partner ride · 409 window closed / busy / caller already in a call · 422 `calleeId` missing or not a passenger · 429 limit |
| `/api/v1/calls/:callId` | GET | none | `call`, `peer` | caller or callee | 404 not theirs |
| `/api/v1/calls/:callId/accept` | POST | none | `call`, `peer`, `iceServers[]` | callee only | 404 · 410 "This call has ended." when not `ringing` |
| `/api/v1/calls/:callId/decline` | POST | none | `call` | callee only | 404 · 410 |
| `/api/v1/calls/:callId/end` | POST | `reason: 'hangup' \| 'failed' \| 'dropped'` (opt, default `hangup`) | `call` (final) | caller or callee | 404; already final → 200 unchanged |
| `/api/v1/rides/:rideId/calls/missed` | GET | none | `count`, `calls[]` (newest first, max 20) | on the ride | 403 |
| `/api/v1/rides/:rideId/calls/missed/seen` | POST | none | `count: 0` | on the ride | 403 |
| `/api/v1/admin/rides/:rideId/calls` | GET | `page`, `limit` (≤ 50, default 20) | `items[]`, `page`, `total` | admin, `rides.view` | 403, 404 |

Socket events (existing connection and auth; driver sockets are reached with `notifyDriver(driverProfileId, …)`, riders with `notifyUser(userId, …)`):
- Server to app: `call:incoming {call, peer}`, `call:accepted {callId}`, `call:declined {callId}`, `call:cancelled {callId}`, `call:missed {callId}`, `call:ended {callId}`, `call:signal {callId, kind, payload}`.
- App to server: `call:signal {callId, kind: 'offer' | 'answer' | 'candidate' | 'restart', payload}`. The server relays it to the other person only when the sender is that call's caller or callee and the call is `active`, else drops it and logs a warning. Limited to 60 signals per 10 seconds per socket (enough for candidate bursts). Nothing is stored.

Push data messages (FCM, `priority: high`, data only so the app's background handler runs): `incoming_call`, `call_cancelled` (stops the ring when the call is cancelled, missed or answered elsewhere), `missed_call` (the notification with Call back).

**Value sourcing**:

| Action | Value produced / displayed | Source |
|---|---|---|
| Start call | callee (rider caller) | own ride's `driver` (else the host ride's, via `joinedRideId`) → `Driver.user` (`src/models/driver.model.js`) |
| Start call | ride saved on the call | rider caller: the URL ride; driver caller on a host ride: the callee's `passengers[].ride`; else the URL ride |
| Start call | callee (driver caller) | `calleeId` input, checked against `rideUserId(ride)` and `ride.passengers[].user`; defaults to `rideUserId(ride)` on an individual ride |
| Start call | caller's role | `req.user.role` from the token (driver mode vs rider mode, per drup-api's rules) |
| Start call | window open | `ride.status`, `ride.completedAt` / `ride.cancelledAt`, `ride.driver` present, window constant 15 min |
| Start call | rate limit count | count of `Call` where `caller` = me, `ride` = this ride, `ringingAt` within 10 min |
| Start call | busy | any `Call` with `status` in `ringing`, `active` where caller or callee is the callee (or me) |
| Start / incoming / call screen | peer first name, photo, role label | a rider: `User.firstName`, `User.profilePhoto`; a driver: `Driver.firstName`, `Driver.profilePhoto` (the fields the ride screens already populate); role label derived from `callerRole` ("Your driver" / "Passenger") |
| Start / accept | `iceServers` | `TURN_URLS` plus a credential made from `TURN_SECRET`, `TURN_CREDENTIAL_TTL_SECONDS` and the call id (AC-24) |
| Incoming push / screen | `ringSecondsLeft` | server: 30 − (now − `ringingAt`), worked out when the push or response is sent |
| Incoming push | callee's device | `User.deviceToken` for a rider, `Driver.deviceToken` for a driver, through the existing `push.service.js` user and driver senders |
| Call screen timer | mm:ss | local clock from the moment audio connects on that phone (display only) |
| End | `durationSeconds` | server: `endedAt − answeredAt` |
| Quality indicator | loss, round trip time | `RTCPeerConnection.getStats()` (inbound RTP `packetsLost` / `packetsReceived`, candidate pair `currentRoundTripTime`) |
| Missed badge | count | `Call` where `callee` = me, `ride` = this ride, `status` in `missed`, `cancelled`, `busy`, `missedSeenAt` empty |
| Call by phone (rider) | driver phone | `driver.phone`, already populated on the rider's ride response (AC-20) |
| Call by phone (driver) | rider phone | the existing rider phone on the driver's ride detail |
| Admin list | names, roles, outcome, duration | `Call` fields populated with `caller` / `callee` `firstName` and `lastName`; outcome words mapped from `status` in the admin app |
| Feature on | `audioCalls` | `audio_calls_enabled` system config (default `true`) |

**Key invariants**:
- A person is in at most one `ringing` or `active` call at a time. Checked in `call.service.js` before every create; the conditional updates above keep it true under races.
- Only the two people on a call can read it, change it or signal on it.
- Final states never change; `end` on a final call is a no op that returns it.
- Audio is never recorded or stored anywhere; only `Call` metadata is.
- `iceTransportPolicy` is always `relay` in the app; no STUN only or host candidates are ever used.

**Security model**:
- Who: the two people on a call; admins with `rides.view` read the list only. No one else, including other passengers on a shared ride.
- Encryption: WebRTC always encrypts audio (DTLS SRTP, the built in key exchange and encrypted audio stream), so coturn relays only encrypted packets and the VPS can't listen to calls.
- Privacy: relay only means neither phone sees the other's IP address. Phone numbers stay behind "Call by phone instead". Call metadata is personal data under Nigeria's NDPA; it is kept 90 days and then deleted by the TTL index.
- Abuse: the 6 per 10 minutes limit (AC-4), the 15 minute window (AC-3), and the signal rate limit. TURN credentials expire, and coturn refuses private and loopback peers (AC-23).
- Secrets: `TURN_SECRET` lives only in drup-api's env and coturn's config file (readable by root and the coturn user only), never in the app or git.

**Configuration required**:
- `TURN_URLS`: comma separated TURN URLs sent to the apps, e.g. `turn:turn.<yourdomain>:3478?transport=udp,turn:turn.<yourdomain>:3478?transport=tcp,turns:turn.<yourdomain>:5349?transport=tcp`. Goes into the Joi schema in `src/config/env.config.js` and `.env.example`.
- `TURN_SECRET`: the shared secret, same value as coturn's `static-auth-secret` (at least 32 random bytes).
- `TURN_CREDENTIAL_TTL_SECONDS`: credential lifetime, default `3600`.
- System config `audio_calls_enabled` (boolean, default `true`), seeded like `multi_stop_deliveries_enabled`.
- DNS: an `A` record `turn.<yourdomain>` pointing at the VPS, and a Let's Encrypt certificate for it.

**VPS runbook (coturn)** (you run these on the server; Ubuntu or Debian assumed):
- Install `coturn` from the OS package and enable it (`TURNSERVER_ENABLED=1` in `/etc/default/coturn` on Debian family systems).
- `/etc/turnserver.conf`, the settings that matter: `listening-port=3478`, `tls-listening-port=5349`, `min-port=49160`, `max-port=49659`, `fingerprint`, `use-auth-secret`, `static-auth-secret=<TURN_SECRET>`, `realm=turn.<yourdomain>`, `cert=` and `pkey=` pointing at the Let's Encrypt files, `no-cli`, `no-tlsv1`, `no-tlsv1_1`, `no-multicast-peers`, `stale-nonce=600`, `user-quota=16` (one credential is shared by both phones of a call, each phone may hold up to 3 allocations, one per TURN URL, plus new ones after a reconnect), `total-quota=500`, `denied-peer-ip` lines for `0.0.0.0-0.255.255.255`, `10.0.0.0-10.255.255.255`, `100.64.0.0-100.127.255.255`, `127.0.0.0-127.255.255.255`, `169.254.0.0-169.254.255.255`, `172.16.0.0-172.31.255.255`, `192.168.0.0-192.168.255.255`, `::1`, `fc00::-fdff:ffff:ffff:ffff:ffff:ffff:ffff:ffff`, `fe80::-febf:ffff:ffff:ffff:ffff:ffff:ffff:ffff`; `external-ip=<public IP>` only if the VPS sits behind NAT; `log-file=syslog`, `simple-log`.
- Firewall (ufw or the provider's): allow 3478/udp, 3478/tcp, 5349/tcp, 5349/udp, 49160:49659/udp. Nothing else new.
- Certificate: get one for `turn.<yourdomain>` with certbot (nginx already holds port 80, so use the nginx plugin or webroot), and add a deploy hook that copies the files where coturn can read them and restarts coturn, so renewals don't silently break TLS.
- Check: run a TURN test (for example the WebRTC "Trickle ICE" test page with a credential drup-api made) and see `relay` candidates come back.

**Server timing**:
- Ring timeout: on create, `call.service.js` sets a 30 s in process timer that moves the call to `missed` if still `ringing`. A sweep in `server.js`'s cron list (every minute) also moves any `ringing` call older than 35 s to `missed`, and any `active` call where neither person has had a live socket for 60 s to `ended`, so a restart never leaves calls stuck. Missed and cancelled transitions send the socket event, the `call_cancelled` push and the `missed_call` push.

**App call state machine** (`call_notifier.dart`): `idle` → `outgoing` (calling, ringing) or `incoming` → `connecting` → `inCall` ⇄ `reconnecting` → `ended(outcome)` → `idle`. The connect timer (15 s after accept) and the reconnect timer (15 s) live here. Socket and push events drive it; REST calls are fired from it.

**Critical test scenarios**:
- Happy path: a rider calls the driver of an `in_progress` ride on two Android phones on mobile data, the driver accepts from a closed app's full screen ring, both hear each other through the relay, the rider hangs up, both see "Call ended", the record is `ended` with a duration. Verifies **AC-6**, **AC-7**, **AC-9**, **AC-18**.
- Failure: the callee does nothing for 30 s → `missed`, caller sees "No answer", callee gets the missed notification and badge; a server restart during ringing still ends as `missed` via the sweep. Verifies **AC-11**, **AC-12**.
- Race: both tap Call at the same moment → one `active` call, `joined: true` for the second; `end` posted by both at once → one `ended`, both 200. Verifies **AC-14**, **AC-18**.
- Busy: A calls B while B is on a call with C → 409 busy, a `busy` record, B gets a missed notice, C's call is untouched. Verifies **AC-13**.
- Window and permission: a passenger tries to call another passenger → 403; a call 16 minutes after `completedAt` → 409; a delivery ride → 403; the 7th call in 10 minutes → 429. Verifies **AC-2**, **AC-3**, **AC-4**.
- Drop: turn the caller's mobile data off for 5 s mid call → "Reconnecting…" then audio returns; off for 20 s → "Call dropped" and an `ended` record. Verifies **AC-17**.
- Relay: coturn refuses an expired credential and a relay to `127.0.0.1:27017`. Verifies **AC-23**, **AC-24**.
- Admin: an admin without `rides.view` gets 403 on the calls list. Verifies **AC-22**.

## Build plan

Tracer Bullet (borrowed from drup-api's `AGENTS.md`, since drupapp records none): the first slice is one thin call working end to end through every layer, including the real VPS relay, then each slice thickens one strand. Android only; iOS is a later slice (Follow-up).

*Slice 1: one call, end to end (rider calls driver, both apps open)*

Prerequisite (yours): the VPS is up; pick the TURN domain and point `turn.<yourdomain>` at the VPS before step 1.

1. VPS: DNS for `turn.<yourdomain>`, coturn install and config, firewall, certificate with renewal hook, a manual relay test (runbook above), satisfies **AC-23**
2. drup-api: `CALL_STATUS`, `src/constants/calls.js`, the `Call` model with its indexes and TTL, the env vars in the Joi schema and `.env.example`, satisfies **AC-21**, **AC-24**
3. drup-api: `turn.service.js` credentials; `POST /rides/:rideId/calls` (individual ride, rider caller only for now), `accept`, `end`; `call:incoming`, `call:accepted`, `call:ended` emits and the `call:signal` relay with its participant check, satisfies **AC-6**, **AC-9**, **AC-18**, **AC-24**
4. drupapp: add `flutter_webrtc`; Android manifest `RECORD_AUDIO`, `MODIFY_AUDIO_SETTINGS`, `BLUETOOTH_CONNECT`; the microphone explainer and prompt, satisfies **AC-5**
5. drupapp: `lib/features/calls/` repository, notifier, `webrtc_session.dart` (relay only, audio constraints), a plain call screen (calling, connecting, timer, hang up), the Call button on the rider's ride screen, an in app incoming call sheet when the socket delivers `call:incoming`, satisfies **AC-6**, **AC-9**, **AC-18**
6. Check on two real Android phones on mobile data that audio flows through the relay (coturn logs show the allocation), satisfies **AC-9**, **AC-23**

*Slice 2: the rules*
7. drup-api: driver as caller, shared ride `calleeId`, delivery and partner refusals, the window, the rate limit and double tap reuse, `decline`, caller cancel, the 30 s timer to `missed`, busy, the glare join, the `audio_calls_enabled` switch and `audioCalls` in `/config/app`, with Jest regression tests for each, satisfies **AC-1**, **AC-2**, **AC-3**, **AC-4**, **AC-10**, **AC-11**, **AC-13**, **AC-14**
8. drupapp: Call buttons on the driver's ride detail (one per passenger on a shared ride), the switch and window hiding them, the outcome screens (no answer, declined, busy, couldn't connect) with Call again and Call by phone, satisfies **AC-1**, **AC-2**, **AC-3**, **AC-10**, **AC-11**, **AC-13**

*Slice 3: ringing when the app is closed*
9. drup-api: `incoming_call`, `call_cancelled`, `missed_call` data pushes through the existing push service, carrying `ringSecondsLeft`, satisfies **AC-6**, **AC-8**, **AC-11**
10. drupapp: add `flutter_callkit_incoming`; manifest `USE_FULL_SCREEN_INTENT`, `FOREGROUND_SERVICE`, `FOREGROUND_SERVICE_PHONE_CALL`, `FOREGROUND_SERVICE_MICROPHONE`, `MANAGE_OWN_CALLS` (Android requires it, or being the default dialer, for the phone call service type), `WAKE_LOCK`, `POST_NOTIFICATIONS` (Android 14 crashes silently without the phone call foreground service type); check this list against the plugin's README for the version you add; the background handler shows the ring, skips stale pushes, and on Accept starts the app, loads the token, calls `accept`, and opens the call screen; the full screen permission check with the heads up fallback; the ongoing call notification during a call. Use the original `flutter_callkit_incoming` (not the `_maintained` fork unless a bug in the original blocks the build). First check whether its ongoing call notification runs as a foreground service with the `phoneCall|microphone` types; if it does not, add a small Kotlin foreground service inside `android/app` (no extra plugin) that starts on connect and stops on end, satisfies **AC-7**, **AC-8**, **AC-19**

*Slice 4: the in call experience*
11. drupapp: Mute, Speaker, Audio output picker with Bluetooth, the quality indicator from `getStats()`, the reconnect with ICE restart over `call:signal` and the 15 s give up, the 15 s connect timeout to `failed`, the ended summary, satisfies **AC-9**, **AC-15**, **AC-16**, **AC-17**, **AC-18**

*Slice 5: missed calls and fallback*
12. drup-api: the missed list and seen endpoints (on a host ride, counting calls saved against any of its `passengers[].ride`), satisfies **AC-12**
13. drupapp: the missed badge, the missed notification with Call back, "Call by phone instead" on both sides, satisfies **AC-11**, **AC-12**, **AC-20**

*Slice 6: safety net and admin*
14. drup-api: the minute sweep in `server.js` (stale `ringing` to `missed`, orphaned `active` to `ended`), satisfies **AC-11**, **AC-19**, **AC-21**
15. drup-api: `GET /api/v1/admin/rides/:rideId/calls` with `requirePermission(PERMISSIONS.RIDES_VIEW)`, paginated; drup-admin: the Calls section on the ride detail page, satisfies **AC-22**

*Slice 7: hardening*
16. Errors: every new `ApiError` message checked against AC wording; the app maps unknown errors to the friendly fallback, satisfies **AC-25**
17. Tests: Jest regression suite for `call.service.js` and the routes (rules, races, sweep); Flutter unit tests for `call_notifier.dart` with fake repository, socket and WebRTC session; widget tests for the call screen states; the manual two phone check list from Critical test scenarios, satisfies **AC-1** to **AC-25**

## Consequences

**Positive**:
- No per minute bill and no outside company in the call path; the only running cost is VPS bandwidth (about 100 kbps each way per call through the relay, so roughly 45 MB per hour of calls).
- Riders' and drivers' IP addresses stay private, and phone numbers move behind a secondary action.
- The relay and the signaling reuse what you already run (Socket.IO rooms, the ride membership check, Firebase push, the config switch pattern).

**Negative / tradeoffs**:
- New native plugins (`flutter_webrtc`, `flutter_callkit_incoming`) and manifest changes need a full new build; a Shorebird patch can't ship them. Fine while everyone installs the latest test build, but plan a new Shorebird release after this lands.
- Relay only roughly doubles relay traffic compared with letting phones connect directly when they can. Each phone can hold up to 3 relay ports during a call (one per TURN URL), so a call may use up to 6. The 500 port range (49160 to 49659) is sized for about 80 calls at once at that worst case; widen it (and the firewall rule) when you grow.
- The TURN server shares the VPS with drup-api and MongoDB. Heavy call traffic competes with the API for bandwidth, and a VPS outage takes calls down too.
- coturn is now yours to run: OS updates, certificate renewals, and watching it. If it is down, calls fail to connect and people fall back to Call by phone.
- Busy detection covers only in app calls. The server can't see a normal phone (GSM) call on the callee's phone, so an in app call rings over it and becomes `missed` if ignored. Detecting that needs the phone state permission, which is left out.
- Call state (timers, socket presence) lives in one drup-api process, like the rest of `socket.service.js`. Running two API instances later needs a shared adapter for Socket.IO and moving the ring timer to the sweep only.
- Android 14 may not grant full screen notifications to an app outside the Play Store's calling category; those phones get the heads up ring instead (AC-7).

**Neutral**:
- A new collection (`calls`) with a TTL index; no migration of existing data.
- The default for `audio_calls_enabled` is `true`, so the feature is on once deployed; switch it off in the admin config if the relay misbehaves.
- No proximity sensor handling (screen off near the ear) in this version; see Follow-up.

## Follow-up

- [ ] iOS slice: Apple VoIP push certificate, `User.voipPushToken`, CallKit through `flutter_callkit_incoming`, `UIBackgroundModes` `voip` and `audio`, `NSMicrophoneUsageDescription`, tested on a real iPhone. Needs its own `/architect` pass or an update to this spec.
- [ ] Open chat from the call screen once the app's ride chat screen exists (the backend chat is already built).
- [ ] Proximity sensor: turn the screen off when the phone is held to the ear during an earpiece call.
- [ ] Consider detecting normal phone calls (phone state permission) so the caller hears "busy" instead of "No answer".
- [ ] Add a basic alert when coturn stops answering (for example an uptime check on 3478) once the API's own monitoring exists.
- [ ] drupapp has no `AGENTS.md`; run `/audit` here so the stack, the Tracer Bullet approach, and the newly installed `flutter/agent-plugins` skills are recorded (the skills are project wide, so they belong in root `AGENTS.md` `## Agent skills`).
- [ ] Optional: connect the official Dart and Flutter MCP server (docs.flutter.dev/ai/mcp-server) for the analyzer, tests and live app inspection.
- [ ] drup-api `AGENTS.md`: once built, note the calls feature, the TURN env vars, and that coturn runs beside the API on the VPS.
