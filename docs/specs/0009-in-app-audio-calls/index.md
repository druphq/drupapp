# 0009. In app audio calls between rider and driver

**Date**: 2026-12-22
**Status**: In Progress

## Summary

A rider and their matched driver can call each other inside the Drup app, from the moment the driver is matched until 15 minutes after the ride ends. There is no paid call service: the audio uses the free, open source WebRTC library (the same audio engine browsers use), your existing Socket.IO server sets the calls up, and your own TURN server (coturn, a relay that passes audio between phones) runs on your VPS. Every call's audio goes through that relay, so neither side ever learns the other's IP address, and nothing is recorded. Android ships first, with a real incoming call ring even when the app is closed; iOS follows as its own slice.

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
- **AC-2**: Only these pairs may call, in either direction: the ride's rider (`rideUserId(ride)`) and the ride's driver; on a shared ride (`shared_2`, `shared_3`), the driver and any passenger in the host ride's `passengers[]`. Passengers can never call each other. A delivery (`rideType: delivery`) and a partner ride with no app user can't be called on. Anyone else gets 403 "You can only call people on your ride." Each side sends the ride its own screen shows: a rider (host or joined passenger) sends their own ride id; a driver sends the ride on their ride detail (the host ride on a shared trip). When the caller is the driver, `calleeId` is required on a shared ride (422 "Choose which passenger to call.", thrown as an `ApiError` from `call.service.js`, not from the validator) and optional on an individual ride (it defaults to the rider). When the caller is a rider, the callee is always their own ride's `driver` and any `calleeId` sent is ignored. Every call is saved against the passenger's own ride (`passengers[].ride` for a driver calling on a host ride), so the window and the missed badge follow that passenger.
- **AC-3**: Calling is open while the passenger is on the trip, and for 15 minutes after they leave it. On an individual ride: while the ride's status is `matched`, `driver_arriving` or `in_progress`, and for 15 minutes after it became `completed` (`completedAt`) or `cancelled` (`cancelledAt`) having had a driver. On a shared ride, per passenger, from the host ride's `passengers[]` entry: while its `status` is not `dropped_off`, `no_show` or `cancelled`, and for 15 minutes after `droppedOffAt` or `noShowAt`. If the driver cancels and the ride goes back to the queue (`driver` cleared), calling closes at once for that driver. Outside the window the server answers 409 "Calling is closed for this ride." Ride responses carry a server computed `calling: { open, closesAt }` (`closesAt` empty while the trip is live, the closing time after it ends; per passenger on a host ride, as `passengers[].calling`), and the app shows the in app Call button only while `open` is true and `closesAt`, if set, is in the future. The window is checked only when a call starts; a call already ringing or active is never cut off by the ride ending (AC-19).
- **AC-4**: A caller may start at most 6 calls per ride in any 10 minute span, counted from `Call.ringingAt` where `caller` is them; `busy` records count, a double tap reuse or a glare join does not. The 7th answers 429 "You've called a lot in a short time. Please wait a few minutes." A double tap never makes two calls: if the caller already has a `ringing` call to the same callee on the same ride, the start returns that call (200, not 201).

*Starting and ringing*
- **AC-5**: The first time a person taps Call, the app shows the existing permission explainer sheet ("Drup needs your microphone so you can talk to your driver" or "...your passenger"), then the system microphone prompt; later taps skip the sheet when the permission is already granted. On an incoming call, Accept first opens the app (unlocking if needed), asks for the microphone the same way, and only after it is granted sends `accept`. If they refuse, no call starts (or the incoming call is declined as AC-10) and the screen says "Drup can't use your microphone. Turn it on in Settings to make calls." with an Open Settings button and a Call by phone button. If the ring ran out while they were deciding, the screen shows "You missed this call." with Call back.
- **AC-6**: Tapping Call sends `POST /api/v1/rides/:rideId/calls`. The caller sees the call screen at once (within 100 ms of the tap, before the server answers), filled from the ride already in app state: the callee's name, photo and role and the words "Calling…", which change to "Ringing…" only once the callee's phone shows the ring: that phone reports it with `POST /api/v1/calls/:callId/ringing` (from the app, or from the push handler when the app is closed), the server sets `reachedAt` once and emits `call:ringing` to the caller, and the caller's status check reads `reachedAt` as a fallback. A phone that is off or offline leaves the caller on "Calling…", silent, until "No answer." A bundled ringback (`res/raw/drup_ringback.wav`, the familiar double ring at 400 and 450 Hz) loops on the call's audio path while the screen says "Ringing…", and stops when the call is answered or ends. (Changed 2026-12-24 after the phone check: before, "Ringing…" showed as soon as the server created the call, and no ringback played.) The server creates a `Call` in `ringing`, emits `call:incoming` to the callee's `person:<userId>` socket room, and sends the callee an `incoming_call` data push (Feature design, Push).
- **AC-7**: On Android, an incoming call rings with Drup's own ring (`res/raw/drup_call_ring.wav`, an original 4 second looping kalimba groove, on the ring volume and following silent mode; changed from the system ringtone 2026-12-24 so people know the call is from Drup) and shows Accept and Decline through `flutter_callkit_incoming`, whether the app is open, in the background or fully closed. When the phone is locked or the screen is off, it shows full screen over the lock screen and turns the screen on; when the phone is unlocked and in use, Android shows it as a heads up call notification with the same buttons (this is Android's rule, not a fallback). It shows the caller's first name, profile photo (or the first letter of their first name when there is none) and role: "Your driver" when a driver calls a rider, "Passenger" when a rider calls a driver. The phone rings for the `ringSecondsLeft` the push carries. A push older than the ring time is dropped by Firebase itself (its TTL is `ringSecondsLeft`), so a late push never rings. From Slice 3 on, this is the only ring surface: when the app is open and both the socket event and the push arrive, the app shows one ring per `callId` and ignores the other.
- **AC-8**: The ring lasts 30 seconds, counted on the server from `ringingAt`. The ring length on the phone comes from the server's `ringSecondsLeft`, never the phone's clock.

*Answering, declining, missing*
- **AC-9**: Accept sends `POST /api/v1/calls/:callId/accept`; the server sets the call `active` with `answeredAt` and emits `call:accepted` to the caller. The callee then connects its socket (if the app was asleep), builds its peer connection, and sends `call:signal` of kind `ready`. Only on `ready` does the caller create the WebRTC offer (the "here is how to reach me" message); both phones then exchange offer, answer and network candidates over `call:signal`, holding any candidate that arrives before the other side's offer or answer is set. While ringing, the caller also checks `GET /api/v1/calls/:callId` every 2 seconds in case it misses `call:accepted`. Both screens show "Connecting…" until the connection is up (ICE state `connected` or `completed`), then a running timer (mm:ss). Audio only ever travels through the TURN relay (`iceTransportPolicy: relay`). If the connection is not up 15 seconds after Accept, both phones end the call as `failed` and show "We couldn't connect the call." with Call again and Call by phone buttons.
- **AC-10**: Decline sends `POST /api/v1/calls/:callId/decline`; the call becomes `declined` and the caller sees "They can't take your call right now." with Call again and Call by phone buttons. The person who declined sees nothing more.
- **AC-11**: If nobody answers in 30 seconds the call becomes `missed`; if the caller hangs up while it rings it becomes `cancelled`. Either way the ring stops on the callee's phone within 2 seconds (socket `call:missed` or `call:cancelled`, plus a `call_cancelled` push for a phone whose app is closed), the caller sees "No answer." with Call again and Call by phone (missed only), and the callee gets a notification "Missed call from your driver" (or "...from your passenger") on the `drup_default` channel. Tapping Call back starts a call to the original caller on the same ride (`calleeId` = that person, with AC-2 to AC-4 still applying); if that person is no longer on the ride, it answers 409 "They're no longer on this ride." and the app shows that.
- **AC-12**: The ride screen shows a missed call badge with the count on each Call button for the `missed`, `cancelled` and `busy` calls from that person where this person was the callee and `missedSeenAt` is empty (on a driver's shared ride, one badge per passenger). Tapping that Call button, tapping Call back, or opening the missed call notification marks that caller's calls seen (`missedSeenAt`), and that badge clears. The app refreshes the badge when the screen opens and on `call:missed`, `call:cancelled` and the `missed_call` push.

*Busy and both calling*
- **AC-13**: If the callee is already in a `ringing` or `active` in app call with someone else, the server saves a `busy` call, does not ring the callee, sends them a missed call notification, and answers 409 "They're on another call. Try again in a moment." If the caller is already in a `ringing` or `active` call (other than the glare case in AC-14), the server answers 409 "Finish your current call first." Two starts at the same moment can never both ring the same person: the database refuses the second (Feature design, Key invariants) and the server reruns the glare and busy checks for it.
- **AC-14**: If A calls B while B's call to A on the same ride is still `ringing`, the server does not create a second call: it accepts B's call (as if A tapped Accept), returns it to A with `joined: true`, and both land in the same call. On A's phone, `joined: true` dismisses B's ring and moves A straight from calling to connecting as the answerer (A sends `ready`, B makes the offer).

*During the call*
- **AC-15**: The call screen shows the other person's name, photo and role, the timer, and these controls, each at least 48 by 48 px: Mute (toggles the microphone, icon and label change), Speaker (with no Bluetooth device connected, one tap turns the loudspeaker on or off, and the button is lit while it is on; changed 2026-12-24 after the phone check) or, with a Bluetooth device such as car audio or a headset connected, Audio output (lists Phone, Speaker and the connected device, and switches to the one picked; whether one is connected is read from the audio system, so it works before the Bluetooth permission is granted), and Hang up (red, the largest control, at the bottom centre). The first time Audio output opens on Android 12 or later, the app asks for the Bluetooth permission; if refused, the list shows Phone and Speaker only. Audio starts on the earpiece, or on a Bluetooth device when one is connected and the permission is granted. While the call plays on the earpiece, the screen goes dark when the phone is at the ear and lights up when it comes away, like a phone call (on Speaker or a Bluetooth device it stays lit; added 2026-12-24 after the phone check). Echo cancellation, noise suppression and automatic gain are on.
- **AC-16**: The screen shows "Weak connection" with a signal icon when, for two readings in a row (one every 2 seconds), packet loss over the last reading is above 5% or round trip time is above 400 ms. Loss is the change in `packetsLost` divided by the change in `packetsLost + packetsReceived` since the previous reading (both are running totals); round trip time is `currentRoundTripTime` (in seconds) on the selected candidate pair, and a reading without it counts as no reading. It hides after two good readings in a row.
- **AC-17**: If the connection drops mid call (network switch, tunnel, weak signal), both screens show "Reconnecting…" as soon as the ICE state turns `disconnected` or `failed`. Each phone forces its socket to reconnect (on a network change, or when ICE turns `disconnected`); the callee sends `call:signal` kind `restart` (empty payload) to ask, and only the caller makes a fresh offer with an ICE restart, sent once its own socket is connected. If the connection isn't back within 15 seconds, the call ends (`end` with `reason: dropped`, status `ended`, no `endedBy`) and both see "Call dropped." with Call again and Call by phone buttons. A socket disconnect on its own never ends a call; only the connection state, a hang up or the sweep does.
- **AC-18**: Hang up sends `POST /api/v1/calls/:callId/end`; the call becomes `ended` with `endedAt`, `endedBy` and `durationSeconds`, the other phone's call ends within 2 seconds (socket `call:ended`, carrying `status`, `reason` and `durationSeconds`, so it shows the right words), and both screens show "Call ended · mm:ss" for 1.5 seconds, then return to the ride screen. Ending a call that is already in a final state returns it unchanged (200), so a retry or a race never errors.
- **AC-19**: A call keeps going when the app goes to the background, the screen locks, or the ride ends during it. While a call is active, Android shows an ongoing call notification (a foreground service of type `phoneCall|microphone`, so Android doesn't cut the microphone; run by `flutter_callkit_incoming` if it provides one, else by a small native service in the app) with the other person's name, the timer and a Hang up action; tapping it returns to the call screen. The service starts only once the call screen is showing (never from the background push handler), and stops when the call ends or the app is swiped away. If the app is swiped away mid call, the next launch finds the server still showing that call `active` and posts `end` with `reason: dropped`. If a normal phone call takes the audio mid call, the app mutes the microphone and shows "On hold", and unmutes when the audio comes back.

*Fallback, records, admin*
- **AC-20**: The in app Call button is the main call action on the rider's ride screen (driver card) and the driver's ride detail (rider card, or one per passenger on a shared ride). After the trip, it also shows on the rider's `ride_details_screen.dart` and the driver's `driver_ride_detail_screen.dart` while `calling.closesAt` is in the future. The real phone number stays reachable behind a smaller "Call by phone instead" action next to it, which opens the phone dialer. The rider side uses the driver phone the rider's ride response already carries (`driver.phone`, populated in `ride.service.js`); the driver side uses the rider phone its ride detail already shows. No new phone number is exposed by this spec.
- **AC-21**: Every call attempt is saved as a `Call` record (the data model below); audio is never stored. Records are deleted automatically 90 days after `createdAt`.
- **AC-22**: The drup-admin ride detail page shows a read only "Calls" list for that ride (on a host ride, also the calls saved on its passengers' rides), newest first, 20 per page: who called whom (name and role), when it rang, the outcome in plain words (Answered, Missed, Declined, Busy, Cancelled, Couldn't connect) and the duration for answered calls. With no calls it shows "No calls on this ride." It needs the `rides.view` permission; without it the list isn't shown and the API answers 403.

*Relay server and errors*
- **AC-23**: coturn on the VPS accepts only credentials made by drup-api with the shared secret; a credential past its expiry, or a made up one, is refused. It relays UDP only (no TCP relay), and refuses to relay to loopback, private and link local addresses other than its own private address (so nobody can use it to reach MongoDB or other services on the VPS). It listens on 3478 (UDP and TCP) and 5349 (TLS over TCP), relays on UDP 49160 to 49659, and nothing else is opened for it.
- **AC-24**: TURN credentials are made per call by drup-api (username `<expiry unix time>:<callId>`, password = base64 of HMAC SHA1 of the username with `TURN_SECRET`), valid for `TURN_CREDENTIAL_TTL_SECONDS` (default 14400, 4 hours, longer than the 2 hour call cap so a late reconnect still works), and are only returned in the start and accept responses, to that call's two people. Nothing TURN related is stored in the app or its `.env`.
- **AC-25**: Every error a person sees in this feature is plain words from an `ApiError` or a friendly app fallback ("Something went wrong with the call. Try again, or call by phone."). Raw WebRTC, socket or server text never shows.

## Decision

**Chosen option**: Option 2: Peer to peer WebRTC audio, relayed through your own coturn, signaled over your existing Socket.IO.

Calls use `flutter_webrtc` in the app, REST endpoints plus Socket.IO events in drup-api to set them up, `flutter_callkit_incoming` woken by your existing Firebase push to ring, and a self hosted coturn on the same VPS as drup-api, with every call forced through the relay.

**Implementation skills**: `socket-io` (`claude-dev-suite/claude-dev-suite`, drup-api `.agents/skills/socket-io/`) · `firebase-expert` (`jeffallan/claude-skills`, drup-api `.agents/skills/firebase-expert/`) · `mongodb-schema-design` (`mongodb/agent-skills`, drup-api `.agents/skills/mongodb-schema-design/`) · `javascript-typescript-jest` (`github/awesome-copilot`, drup-api `.agents/skills/javascript-typescript-jest/`) · `flutter-apply-architecture-best-practices`, `flutter-add-widget-test`, `flutter-add-integration-test`, `dart-add-unit-test`, `dart-generate-test-mocks` (`flutter/agent-plugins`, `.claude/skills/<name>/`)

## Feature design

**Where the code lives**:
- drup-api: `src/models/call.model.js`, `src/services/call.service.js` (all rules and DB access), `src/services/turn.service.js` (credentials), `src/controllers/call.controller.js`, `src/routes/call.route.js`, `src/validators/call.validator.js`, `src/constants/calls.js` (ring 30 s, window 15 min, limit 6 per 10 min, connect 15 s, call cap 2 h), `CALL_STATUS` in `src/constants/status.js`, a call push sender in `src/services/push.service.js`, the `person:<userId>` room and signal relay in `src/services/socket.service.js`, the `calling` field on ride responses in `src/services/ride.service.js`, the sweep in `src/server.js`'s cron list, `src/admin/{routes,controllers,services}/call.admin.*.js`, `audio_calls_enabled` in `src/admin/services/systemConfig.service.js` and `audioCalls` in `src/controllers/appConfig.controller.js` (its `APP_CONFIG` entry with `fallback: true`, and the start check uses the same fallback).
- drupapp: `lib/features/calls/` with `model/call.dart`, `repository/calls_repository.dart` (dio), `provider/call_notifier.dart` (Riverpod, owns the state machine below), `service/webrtc_session.dart` (wraps `RTCPeerConnection`), `service/callkit_bridge.dart` (wraps `flutter_callkit_incoming` and its events), `ui/call_screen.dart`, `ui/widgets/call_button.dart`, a bundled ringback sound in `assets/`; the call push types in `lib/core/notifications/push_notifications.dart` plus a top level background handler registered in `lib/main.dart`; a `/call` route in `lib/router/`.
- drup-admin: a Calls section in `src/features/rides/pages/RideDetailPage.tsx`, its fetch in `src/features/rides/services/ridesApi.ts` (React Query).
- VPS: coturn installed from the OS package as a systemd service (runbook below).

**Data model sketch** (confirmed, plus the two fields the cross check added to enforce one live call per person):

`Call` (new collection)

| Field | Type | Required | Notes |
|---|---|---|---|
| `_id` | ObjectId | yes | the call id the apps use |
| `ride` | ObjectId → `Ride` | yes | the passenger's own ride (for a driver calling on a host ride, `passengers[].ride` of the callee); 1 ride : N calls |
| `caller` | ObjectId → `User` | yes | |
| `callee` | ObjectId → `User` | yes | for a driver, the `Driver` document's `user` |
| `participants` | [ObjectId → `User`] | yes | `[caller, callee]`, for the live call index |
| `live` | Boolean | no | `true` while `ringing` or `active`; removed on every final state |
| `callerRole` | `rider` \| `driver` | yes | |
| `status` | `CALL_STATUS` | yes | `ringing`, `active`, `ended`, `missed`, `declined`, `busy`, `cancelled`, `failed` |
| `ringingAt` | Date | yes | |
| `answeredAt` | Date | no | set on accept |
| `endedAt` | Date | no | set on every final state |
| `durationSeconds` | Number | no | `endedAt − answeredAt`, answered calls only (written once at the end, since a finished call never changes) |
| `endedBy` | ObjectId → `User` | no | empty for a timeout, drop or sweep |
| `missedSeenAt` | Date | no | clears the missed badge |
| `createdAt` | Date | yes | TTL index, `expireAfterSeconds: 7776000` (90 days) |

Indexes: a unique partial index on `{ participants: 1 }` where `live: true` (so one person can't be in two live calls); `{ ride: 1, createdAt: -1 }` (admin list, missed badge); `{ callee: 1, ride: 1, caller: 1, missedSeenAt: 1 }` (badge per caller); `{ caller: 1, ride: 1, ringingAt: -1 }` (rate limit); `{ status: 1, ringingAt: 1 }` (sweep); TTL on `createdAt`. No schema change to `Ride` or `User` in this spec (the iOS slice adds `User.voipPushToken`); `calling` on ride responses is computed, not stored.

**State transitions** (`Call.status`; final states never change, and every final state removes `live`):
- create → `ringing` (normal start, `live: true`) or `busy` (callee already in a call, final at once)
- `ringing` → `active`: callee accepts, or the glare join (AC-14)
- `ringing` → `declined`: callee declines, or `end` sent by the callee while ringing
- `ringing` → `cancelled`: `end` sent by the caller while ringing
- `ringing` → `missed`: 30 s pass (in process timer, backed up by the sweep)
- `active` → `ended`: `end` with `hangup` (sets `endedBy`) or `dropped` (no `endedBy`), or the sweep
- `active` → `failed`: `end` with `reason: failed` (connection never up within 15 s of accept)

Every transition is one conditional update (`findOneAndUpdate({ _id, status: <expected> }, …)`), so two racing requests can never both win; the loser reads the final state and answers as AC-18 says.

**Start call check order** (`call.service.js`, first match wins): 1) switch on (AC-1); 2) caller is on the ride, ride type allowed, callee resolved (AC-2); 3) caller already has a `ringing` call to this callee on this ride → return it (AC-4 reuse); 4) the callee has a `ringing` call to the caller on this ride → glare join (AC-14); 5) caller in any other live call → 409 (AC-13); 6) window open (AC-3); 7) rate limit (AC-4); 8) callee in a live call → save `busy`, notify, 409 (AC-13); 9) insert the `ringing` call. If the insert hits the live call index, rerun steps 4 and 8.

**API surface** (app routes use `protect`; responses use the `{ success, message, data }` envelope):

| Endpoint | Method | Key inputs | Key outputs | Auth | Key errors |
|---|---|---|---|---|---|
| `/api/v1/config/app` | GET | none | adds `audioCalls: boolean` | existing | none new |
| existing ride reads (rider and driver) | GET | none | adds `calling {open, closesAt}`; on a host ride, `passengers[].calling` | existing | none new |
| `/api/v1/rides/:rideId/calls` | POST | `calleeId: string` (driver on a shared ride: req; Call back: the original caller; else opt) | `call {id, status, ringingAt, ringSecondsLeft}`, `peer {userId, firstName, photoUrl, roleLabel}`, `iceServers[]`, `joined: boolean`; 201 new, 200 existing or joined | rider or driver on the ride | 403 switch off / not on ride / delivery or partner ride · 409 window closed / busy / caller already in a call / callee no longer on the ride · 422 `calleeId` missing or not a passenger · 429 limit |
| `/api/v1/calls/:callId` | GET | none | `call`, `peer` | caller or callee | 404 not theirs |
| `/api/v1/calls/:callId/accept` | POST | none | `call`, `peer`, `iceServers[]` | callee only | 404 · 410 "This call has ended." when not `ringing` |
| `/api/v1/calls/:callId/decline` | POST | none | `call` | callee only | 404 · 410 |
| `/api/v1/calls/:callId/end` | POST | `reason: 'hangup' \| 'failed' \| 'dropped'` (opt, default `hangup`) | `call` (final) | caller or callee | 404; already final → 200 unchanged |
| `/api/v1/rides/:rideId/calls/missed` | GET | none | `byCaller[] {callerId, count}`, `calls[]` (newest first, max 20, each with `callerId`); on a host ride, across its passengers' rides | on the ride | 403 |
| `/api/v1/rides/:rideId/calls/missed/seen` | POST | `callerId: string` (req) | `count: 0` | on the ride | 403, 422 |
| `/api/v1/admin/rides/:rideId/calls` | GET | `page`, `limit` (≤ 50, default 20) | `items[]`, `page`, `total`; on a host ride, includes its passengers' rides | admin, `rides.view` | 403, 404 |

Socket events: on connect, every socket also joins `person:<userId>` (whatever mode its token is in), and every call event goes to that room, so a person in the other mode still gets their calls.
- Server to app: `call:incoming {call, peer}`, `call:accepted {callId}`, `call:declined {callId}`, `call:cancelled {callId}`, `call:missed {callId}`, `call:ended {callId, status, reason, durationSeconds}`, `call:signal {callId, kind, payload}`.
- App to server: `call:signal {callId, kind: 'ready' | 'offer' | 'answer' | 'candidate' | 'restart', payload}`. The server relays it to the other person only when the sender is that call's caller or callee and the call is `active`, else drops it and logs a warning. It checks against an in memory map of live calls (filled on accept, cleared on any final state), reading the database only on a miss, so signals don't cost a query each. Limited to 60 signals per 10 seconds per socket (enough for candidate bursts). Nothing is stored.

**Push** (a new call sender in `push.service.js`, sending straight to `User.deviceToken` for a rider or `Driver.deviceToken` for a driver, `android.priority: high`):
- `incoming_call`: data only (no `notification` block, so the app's background handler runs), `ttl` = `ringSecondsLeft`, payload `callId`, `rideId`, caller first name, photo URL, role label, `ringSecondsLeft`. Sent even when the person turned push notifications off.
- `call_cancelled`: data only, short `ttl` (30 s), stops the ring when the call is cancelled or missed. Sent even when push is off.
- `missed_call`: carries a `notification` block (so Android shows it even when the app is restricted by a battery manager) on channel `drup_default`, plus data `callId`, `rideId`, `callerId`; the Call back button appears when the app is able to build the notification itself. Respects `notificationPreferences.push`.

**App push handling**: a top level handler marked `@pragma('vm:entry-point')`, registered with `FirebaseMessaging.onBackgroundMessage` in `main.dart`, shows the ring for `incoming_call` and dismisses it for `call_cancelled`; the foreground branch in `push_notifications.dart` routes call types to `call_notifier.dart` (today it ignores pushes with no `notification`). The background isolate does no token refresh (the refresh lock is per isolate): Decline from the ring uses the stored token once, and on a 401 simply lets the call become `missed`. Accept hands off to the main isolate, which refreshes as usual, checks `GET /api/v1/calls/:callId` is still `ringing`, then follows AC-5.

**Value sourcing**:

| Action | Value produced / displayed | Source |
|---|---|---|
| Start call | callee (rider caller) | own ride's `driver` → `Driver.user` (`src/models/driver.model.js`) |
| Start call | callee (driver caller) | `calleeId` input, checked against `rideUserId(ride)` and the host ride's `passengers[].user`; defaults to `rideUserId(ride)` on an individual ride |
| Start call | ride saved on the call | rider caller: the URL ride; driver caller on a host ride: the callee's `passengers[].ride`; else the URL ride |
| Start call | caller's role | `req.user.role` from the token (driver mode vs rider mode, per drup-api's rules) |
| Start call / ride reads | window open, `calling.closesAt` | individual: `ride.status`, `completedAt` / `cancelledAt`, `driver` present; shared: `passengers[].status`, `droppedOffAt` / `noShowAt`; plus the 15 min constant |
| Start call | rate limit count | count of `Call` where `caller` = me, `ride` = this ride, `ringingAt` within 10 min (includes `busy`) |
| Start call | busy, one live call | `Call` with `live: true` whose `participants` include the person; enforced by the unique partial index |
| Caller screen (optimistic) | callee name, photo, role | the ride already in app state (`driver` on the rider's ride, the rider or passenger entry on the driver's) |
| Start / incoming / call screen (server) | peer first name, photo, role label | a rider: `User.firstName`, `User.profilePhoto.url`; a driver: `Driver.firstName`, `Driver.profilePhoto.url`; role label from the peer's role ("Your driver" when the peer is the driver, "Passenger" when the peer is a rider); initials = first letter of `firstName` |
| Start / accept | `iceServers` | `TURN_URLS` plus a credential made from `TURN_SECRET`, `TURN_CREDENTIAL_TTL_SECONDS` and the call id (AC-24) |
| Incoming push / response | `ringSecondsLeft` | server: 30 − (now − `ringingAt`), worked out when the push or response is sent |
| Incoming push | callee's device | `User.deviceToken` (rider) or `Driver.deviceToken` (driver) |
| Call screen timer | mm:ss | local clock from the moment the connection is up on that phone (display only) |
| End | `durationSeconds` | server: `endedAt − answeredAt` |
| `call:ended` | `status`, `reason`, `durationSeconds` | the final `Call` document and the `reason` sent to `end` |
| Quality indicator | loss, round trip time | `RTCPeerConnection.getStats()`: deltas of inbound RTP `packetsLost` and `packetsReceived`; selected candidate pair `currentRoundTripTime` (seconds) |
| Missed badge | count per caller | `Call` where `callee` = me, `ride` = this ride (or its passengers' rides), `status` in `missed`, `cancelled`, `busy`, `missedSeenAt` empty, grouped by `caller` |
| Call back | callee, ride | `missed_call` data `callerId` and `rideId` |
| Call by phone (rider) | driver phone | `driver.phone`, already populated on the rider's ride response (AC-20) |
| Call by phone (driver) | rider phone | the existing rider phone on the driver's ride detail |
| Admin list | names, roles, outcome, duration | riders: `User.firstName` and `lastName`; drivers: the `Driver` document's names; outcome words mapped from `status` in the admin app |
| Feature on | `audioCalls` | `audio_calls_enabled` system config, fallback `true` when the key is missing |

**Key invariants**:
- A person is in at most one `ringing` or `active` call at a time, enforced by the unique partial index on `participants` where `live` is true; the start checks give the friendly answers, the index makes races impossible.
- Only the two people on a call can read it, change it or signal on it.
- Final states never change; `end` on a final call is a no op that returns it.
- Audio is never recorded or stored anywhere; only `Call` metadata is.
- `iceTransportPolicy` is always `relay` in the app; no direct or STUN only paths are ever used.
- Only the caller ever creates an offer (first offer on `ready`, ICE restarts on `restart`).

**Security model**:
- Who: the two people on a call; admins with `rides.view` read the list only. No one else, including other passengers on a shared ride.
- Encryption: WebRTC always encrypts audio (DTLS SRTP, the built in key exchange and encrypted audio stream), so coturn relays only encrypted packets and the VPS can't listen to calls.
- Privacy: relay only means neither phone sees the other's IP address. Phone numbers stay behind "Call by phone instead". Call metadata is personal data under Nigeria's NDPA; it is kept 90 days and then deleted by the TTL index.
- Abuse: the 6 per 10 minutes limit (AC-4), the 15 minute window (AC-3), and the signal rate limit. TURN credentials expire, coturn relays UDP only and refuses private and loopback peers (AC-23).
- Secrets: `TURN_SECRET` lives only in drup-api's env and coturn's config file (readable by root and the coturn user only), never in the app or git.

**Configuration required**:
- `TURN_URLS`: comma separated TURN URLs sent to the apps, e.g. `turn:srv2274158.hstgr.cloud:3478?transport=udp,turn:srv2274158.hstgr.cloud:3478?transport=tcp,turns:srv2274158.hstgr.cloud:5349?transport=tcp`. Goes into the Joi schema in `src/config/env.config.js` and `.env.example`.
- `TURN_SECRET`: the shared secret, same value as coturn's `static-auth-secret` (at least 32 random bytes).
- `TURN_CREDENTIAL_TTL_SECONDS`: credential lifetime, default `14400`.
- System config `audio_calls_enabled` (boolean, default `true`), seeded like `multi_stop_deliveries_enabled`.
- TURN host name: the VPS's free Hostinger hostname, `srv2274158.hstgr.cloud` (public DNS points it at the VPS, `191.45.1.74`; on the VPS itself it resolves to `127.0.1.1` through `/etc/hosts`, which is normal). It already points at the VPS, so no DNS record is needed; it needs a Let's Encrypt certificate. It belongs to this one server: a rebuilt or replaced VPS gets a new hostname, so update `TURN_URLS`, coturn's `realm` and the certificate together (the app needs no change, since it gets the URLs from drup-api). Moving to your own name later (for example `turn.drupapp.com`, an `A` record in Hostinger's DNS) is the same three changes.

**VPS runbook (coturn)** (you run these on the server; Ubuntu or Debian assumed):
- Install `coturn` from the OS package and enable it (`TURNSERVER_ENABLED=1` in `/etc/default/coturn` on Debian family systems).
- `/etc/turnserver.conf`, the settings that matter: `listening-port=3478`, `tls-listening-port=5349`, `min-port=49160`, `max-port=49659`, `fingerprint`, `use-auth-secret`, `static-auth-secret=<TURN_SECRET>`, `realm=srv2274158.hstgr.cloud`, `cert=` and `pkey=` pointing at the Let's Encrypt files, `no-cli`, `no-tlsv1`, `no-tlsv1_1`, `no-tcp-relay`, `no-multicast-peers`, `stale-nonce=600`, `user-quota=16` (one credential is shared by both phones of a call, each phone may hold up to 3 allocations, one per TURN URL, plus new ones after a reconnect), `total-quota=500`, `denied-peer-ip` lines for `0.0.0.0-0.255.255.255`, `10.0.0.0-10.255.255.255`, `100.64.0.0-100.127.255.255`, `127.0.0.0-127.255.255.255`, `169.254.0.0-169.254.255.255`, `172.16.0.0-172.31.255.255`, `192.168.0.0-192.168.255.255`, `::1`, `fc00::-fdff:ffff:ffff:ffff:ffff:ffff:ffff:ffff`, `fe80::-febf:ffff:ffff:ffff:ffff:ffff:ffff:ffff`; `log-file=syslog`, `simple-log`.
- Relay to relay: in relay only, both phones' peer address is the VPS itself. If the VPS sits behind 1:1 NAT (a private address with a public one in front, common on cloud providers), set `external-ip=<public IP>/<private IP>` and `allowed-peer-ip=<private IP>` so the denied private range doesn't block the two relays talking. With a public address on the interface, set neither.
- Firewall (ufw or the provider's): allow 3478/udp, 3478/tcp, 5349/tcp, 49160:49659/udp. Nothing else new.
- Certificate: get one for `srv2274158.hstgr.cloud` with certbot (nginx already holds port 80, so use the nginx plugin or webroot), and add a deploy hook that copies the files where coturn can read them and restarts coturn, so renewals don't silently break TLS. If Let's Encrypt refuses because of a rate limit (the free hostname's domain may be shared with other Hostinger customers), calls still work on 3478 without TLS; only the 5349 fallback for strict networks is missing, and moving to your own name fixes it.
- Check: two clients on different networks (for example two phones on mobile data with the Slice 1 build) actually exchange audio through the relay, and coturn's log shows both allocations. A candidates only test (such as the Trickle ICE page) is a useful first step but doesn't prove relay to relay works.

**Server timing**:
- Ring timeout: on create, `call.service.js` sets a 30 s in process timer that moves the call to `missed` if still `ringing`.
- Presence: `socket.service.js` keeps a `lastSeenAt` per user, set on connect and disconnect; on process start every user counts as last seen at that moment.
- Sweep (every minute, in `server.js`'s cron list): any `ringing` call older than 35 s becomes `missed`; any `active` call where neither person has had a live socket for 60 s (by `lastSeenAt`) becomes `ended`; any `active` call older than 2 hours becomes `ended`. Missed and cancelled transitions send the socket event, the `call_cancelled` push and the `missed_call` push.

**App call state machine** (`call_notifier.dart`, keyed by `callId`): `idle` → `outgoing` (calling, ringing) or `incoming` → `connecting` → `inCall` ⇄ `reconnecting` → `ended(outcome)` → `idle`. Also `outgoing` → `connecting` as the answerer on `joined: true` (AC-14). Events for a `callId` the notifier doesn't know yet (a `call:cancelled` that beats the start response) are held until the start or accept response lands, then applied. The connect timer (15 s after accept) and the reconnect timer (15 s) live here. Socket and push events drive it; REST calls are fired from it.

**Sounds**: caller ringback is a bundled tone looped on the earpiece while "Ringing…"; the incoming ring is the system ringtone through `flutter_callkit_incoming`; the missed notice uses `drup_default`.

**Critical test scenarios**:
- Happy path: a rider calls the driver of an `in_progress` ride on two Android phones on mobile data, the driver accepts from a closed app's ring on a locked phone, both hear each other through the relay, the rider hangs up, both see "Call ended", the record is `ended` with a duration. Verifies **AC-6**, **AC-7**, **AC-9**, **AC-18**.
- Failure: the callee does nothing for 30 s → `missed`, caller sees "No answer", callee gets the missed notification and badge; a server restart during ringing still ends as `missed` via the sweep. Verifies **AC-11**, **AC-12**.
- Race: both tap Call at the same moment → one `active` call, `joined: true` for the second, and A's phone drops the ring and connects as answerer; two different callers start calls to the same person at the same moment → one rings, the other gets busy; `end` posted by both at once → one `ended`, both 200. Verifies **AC-13**, **AC-14**, **AC-18**.
- Busy: A calls B while B is on a call with C → 409 busy, a `busy` record, B gets a missed notice, C's call is untouched. Verifies **AC-13**.
- Window and permission: a passenger tries to call another passenger → 403; a call 16 minutes after `completedAt` → 409; a shared passenger dropped off 16 minutes ago while the trip continues → 409; a driver who cancelled → 409; a delivery ride → 403; the 7th call in 10 minutes → 429. Verifies **AC-2**, **AC-3**, **AC-4**.
- Drop: turn the caller's mobile data off for 5 s mid call → "Reconnecting…" then audio returns; off for 20 s → "Call dropped" and an `ended` record. Verifies **AC-17**.
- Asleep callee: the callee's app is fully closed; the offer is only sent after its `ready`, and audio connects. Verifies **AC-9**.
- Relay: coturn refuses an expired credential, a relay to `127.0.0.1`, and a TCP relay request. Verifies **AC-23**, **AC-24**.
- Admin: an admin without `rides.view` gets 403 on the calls list; a host ride's page shows its passengers' calls. Verifies **AC-22**.

## Build plan

Tracer Bullet (borrowed from drup-api's `AGENTS.md`, since drupapp records none): the first slice is one thin call working end to end through every layer, including the real VPS relay, then each slice thickens one strand. Android only; iOS is a later slice (Follow-up).

*Slice 1: one call, end to end (rider calls driver, both apps open)*

Prerequisite (yours, done 2026-12-22): the VPS is up and `dig +short srv2274158.hstgr.cloud` (run from outside the VPS) prints its IP.

1. VPS: coturn install and config, firewall, certificate with renewal hook, a candidates test (runbook above), satisfies **AC-23** · **done 2026-12-22**
2. drup-api: `CALL_STATUS`, `src/constants/calls.js`, the `Call` model with its indexes (including the live call index) and TTL, the env vars in the Joi schema and `.env.example`, satisfies **AC-13**, **AC-21**, **AC-24** · **done 2026-12-22**
3. drup-api: `turn.service.js` credentials; the `person:<userId>` room; `POST /rides/:rideId/calls` (individual ride, rider caller only for now), `accept`, `end`; `call:incoming`, `call:accepted`, `call:ended` emits and the `call:signal` relay with its participant check and live call map, satisfies **AC-6**, **AC-9**, **AC-18**, **AC-24** · **done 2026-12-22**
4. drupapp: add `flutter_webrtc`; Android manifest `RECORD_AUDIO`, `MODIFY_AUDIO_SETTINGS`, `BLUETOOTH_CONNECT`; the microphone explainer and prompt, satisfies **AC-5** · **done 2026-12-22**
5. drupapp: `lib/features/calls/` repository, notifier (keyed by `callId`), `webrtc_session.dart` (relay only, audio constraints, `ready` then offer, candidate queue), a plain call screen (calling, ringback, connecting, timer, hang up), the Call button on the rider's ride screen, and a temporary in app incoming sheet on `call:incoming` (removed in Slice 3), satisfies **AC-6**, **AC-9**, **AC-18** · **done 2026-12-22**
6. Check on two real Android phones on mobile data that audio flows through the relay (coturn logs show both allocations), satisfies **AC-9**, **AC-23**

*Slice 2: the rules*
7. drup-api: driver as caller, shared ride `calleeId`, delivery and partner refusals, the window (including shared passengers and driver cancel), the start check order, the rate limit and double tap reuse, `decline`, `end` while ringing, the 30 s timer to `missed`, busy and the index retry, the glare join, the `audio_calls_enabled` switch and `audioCalls` in `/config/app`, the `calling` field on ride reads, with Jest regression tests for each, satisfies **AC-1**, **AC-2**, **AC-3**, **AC-4**, **AC-10**, **AC-11**, **AC-13**, **AC-14** · **done 2026-12-23**
8. drupapp: Call buttons on the driver's ride detail (one per passenger on a shared ride) and on the two post trip screens, shown from `audioCalls` and `calling`; the outcome screens (no answer, declined, busy, couldn't connect, no longer on this ride) with Call again and Call by phone; the glare path in the notifier, satisfies **AC-1**, **AC-2**, **AC-3**, **AC-10**, **AC-11**, **AC-13**, **AC-14**, **AC-20** · **done 2026-12-23**

*Slice 3: ringing when the app is closed*
9. drup-api: the call push sender (`incoming_call`, `call_cancelled`, `missed_call`, with the TTL and preference rules above), carrying `ringSecondsLeft`, satisfies **AC-6**, **AC-8**, **AC-11** · **done 2026-12-23**
10. drupapp: add the original `flutter_callkit_incoming` (not the `_maintained` fork unless a bug in the original blocks the build); manifest `USE_FULL_SCREEN_INTENT`, `FOREGROUND_SERVICE`, `FOREGROUND_SERVICE_PHONE_CALL`, `FOREGROUND_SERVICE_MICROPHONE`, `MANAGE_OWN_CALLS` (Android requires it, or being the default dialer, for the phone call service type), `WAKE_LOCK`, `POST_NOTIFICATIONS` (Android 14 crashes silently without the phone call foreground service type), checked against the plugin's README for the version you add; the background handler in `main.dart` and the foreground branch, with the isolate token rule; Accept opening the app, prompting, checking the call, then accepting; one ring per `callId` and removing the Slice 1 sheet; the ongoing call notification. First check whether the plugin's ongoing call notification runs as a foreground service with the `phoneCall|microphone` types; if it does not, add a small Kotlin foreground service inside `android/app` (no extra plugin) that starts once the call screen shows and stops on end or `onTaskRemoved`; on launch, post `end` with `dropped` for a call the server still shows `active` that this phone isn't in, satisfies **AC-5**, **AC-7**, **AC-8**, **AC-19** · **done 2026-12-23**

*Slice 4: the in call experience*
11. drupapp: Mute, the Audio output picker with Bluetooth and its permission, the quality indicator from `getStats()` deltas, the reconnect (socket reconnect on network change, `restart` from the callee, ICE restart offer from the caller, 15 s give up), the 15 s connect timeout to `failed`, "On hold" when a normal call takes the audio, the ended summary using `call:ended`'s fields, satisfies **AC-9**, **AC-15**, **AC-16**, **AC-17**, **AC-18**, **AC-19** · **done 2026-12-23**

*Slice 5: missed calls and fallback*
12. drup-api: the missed list (per caller, across a host ride's passengers' rides) and the seen endpoint taking `callerId`, satisfies **AC-12** · **done 2026-12-23**
13. drupapp: the missed badges per caller and their refresh triggers, the missed notification with Call back (sending `calleeId`), "Call by phone instead" on both sides, satisfies **AC-11**, **AC-12**, **AC-20** · **built 2026-12-23, phone check pending**

*Slice 6: safety net and admin*
14. drup-api: `lastSeenAt` presence and the minute sweep in `server.js` (stale `ringing` to `missed`, orphaned `active` to `ended`, the 2 hour cap), satisfies **AC-11**, **AC-17**, **AC-19**, **AC-21** · **done 2026-12-23**
15. drup-api: `GET /api/v1/admin/rides/:rideId/calls` with `requirePermission(PERMISSIONS.RIDES_VIEW)`, paginated, including a host ride's passengers' rides, driver names from `Driver`; drup-admin: the Calls section on the ride detail page with its empty state, satisfies **AC-22** · **done 2026-12-23** (admin page built and type checked, not yet opened in a browser)

*Slice 7: hardening*
16. Errors: every new `ApiError` message checked against AC wording; the app maps unknown errors to the friendly fallback, satisfies **AC-25** · **done 2026-12-24**
17. Tests: Jest regression suite for `call.service.js` and the routes (rules, check order, races on the live call index, sweep); Flutter unit tests for `call_notifier.dart` with fake repository, socket and WebRTC session (including held early events and the glare path); widget tests for the call screen states; the manual two phone check list from Critical test scenarios, satisfies **AC-1** to **AC-25** · **tests written 2026-12-24** (Jest and Flutter green; the two phone list is in `verify.md`, not yet run)

## Consequences

**Positive**:
- No per minute bill and no outside company in the call path; the only running cost is VPS bandwidth. Each phone sends and receives about 100 kbps through the relay, so the VPS carries about 0.4 Mbps per call in and out, roughly 180 MB per hour of calling.
- Riders' and drivers' IP addresses stay private, and phone numbers move behind a secondary action.
- The relay and the signaling reuse what you already run (Socket.IO, the ride membership check, Firebase push, the config switch pattern).

**Negative / tradeoffs**:
- New native plugins (`flutter_webrtc`, `flutter_callkit_incoming`) and manifest changes need a full new build; a Shorebird patch can't ship them. Fine while everyone installs the latest test build, but plan a new Shorebird release after this lands.
- Relay only roughly doubles relay traffic compared with letting phones connect directly when they can. Each phone can hold up to 3 relay ports during a call (one per TURN URL), so a call may use up to 6. The 500 port range (49160 to 49659) is sized for about 80 calls at once at that worst case; widen it (and the firewall rule) when you grow.
- The TURN server shares the VPS with drup-api and MongoDB. Heavy call traffic competes with the API for bandwidth, and a VPS outage takes calls down too.
- coturn is now yours to run: OS updates, certificate renewals, and watching it. If it is down, calls fail to connect and people fall back to Call by phone.
- Busy detection covers only in app calls. The server can't see a normal phone (GSM) call on the callee's phone, so an in app call rings over it and becomes `missed` if ignored. Detecting that needs the phone state permission, which is left out.
- Call state (timers, live call map, presence) lives in one drup-api process, like the rest of `socket.service.js`. Running two API instances later needs a shared adapter for Socket.IO and moving the ring timer to the sweep only.
- Phones with aggressive battery managers may not run the background handler, so they may miss the ring; the missed call notice still shows because it carries a notification block.
- Full screen ringing is granted by default to sideloaded test builds on Android 14; once you publish on the Play Store, Google restricts it to calling apps and you will need to declare the use or accept the heads up ring.
- Socket.IO's default liveness check can take up to about 85 seconds to notice a dead socket, which is why the app forces a socket reconnect itself during a drop; measure this in the Drop test.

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
- [ ] Verify at build time: that flutter_webrtc exposes audio focus loss for "On hold" (AC-19), whether TURN refreshes still work after a credential expires, and the microphone foreground service start rules on Android 14 and 15.
- [ ] drupapp has no `AGENTS.md`; run `/audit` here so the stack, the Tracer Bullet approach, and the newly installed `flutter/agent-plugins` skills are recorded (the skills are project wide, so they belong in root `AGENTS.md` `## Agent skills`).
- [ ] Optional: connect the official Dart and Flutter MCP server (docs.flutter.dev/ai/mcp-server) for the analyzer, tests and live app inspection.
- [ ] drup-api `AGENTS.md`: once built, note the calls feature, the TURN env vars, the `person:<userId>` room, and that coturn runs beside the API on the VPS.
