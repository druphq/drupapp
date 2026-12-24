# 0010. Group audio calls for riders on a shared ride, and a call log

**Date**: 2026-12-24
**Status**: In Progress

## Summary

Riders who share one trip (a `shared_2` or `shared_3` ride, today the shared airport pickups) get a temporary group, and any of them can start a group audio call that rings the others at once, like a WhatsApp group call: people can join late, leave when they like, and the call ends when only one person is left. The group is not stored anywhere; it is worked out from the trip's seats, so it appears once a driver accepts and goes away 15 minutes after the riders leave the trip. Audio uses the same free WebRTC engine and your own coturn relay as the one to one calls in drupapp spec 0009, with each phone connected to each other phone (a "mesh", fine for up to 3 riders). Riders and drivers also get a Calls screen in the menu listing every in app call they made, got or missed in the last 90 days, with Call back while calling is still open. Group chat comes later and will reuse the same group.

## Rationale

Reasoning and options: see [rationale.md](rationale.md).

## Requirements

**User stories**:
- As a rider on a shared airport pickup, I want to call all the other riders at once, so that we can agree where to meet the car.
- As a rider who missed the ring, I want to join the call while it is still going, so that I don't miss the plan.
- As a rider, I want to see who I'm riding with (first name and photo) without them seeing my phone number, so that I can recognise them safely.
- As a rider or driver, I want a list of my recent calls, so that I can see who called and call back.
- As the business, I want group calls on the servers I already run, with no per minute bill, so that calling costs stay flat.

**Acceptance criteria** (the contract):

*Switch, group and privacy*
- **AC-1**: A new config value `group_calls_enabled` (default `true`) turns group calls on or off, and they also need `audio_calls_enabled` (drupapp spec 0009, AC-1). The app reads both as `groupCalls` and `audioCalls` from `GET /api/v1/config/app` each time the trip screen opens; while that read is loading, or if it fails, or if either is false, the "Riding with" card (AC-4) does not show. With either off, `POST /api/v1/rides/:rideId/group-calls` answers 403 "Group calls aren't available right now." A group call already live when it is switched off carries on to its end.
- **AC-2**: A shared ride's group is the riders who hold a seat on the host ride's `passengers[]` (the host's own seat included) where both hold: the seat's calling window is open as `seatCalling(host, seat)` in `src/utils/callWindow.js` works it out (a `dropped_off` seat stays 15 minutes after `droppedOffAt`; seats with no final status follow the ride, 15 minutes after `completedAt`, or after `cancelledAt` having had a driver), except that a `no_show` seat leaves the group at once (the driver's own window for a no show stays as spec 0009 has it); and the seat's own ride (`passengers[].ride`) is paid and matched to the host's driver (its `driver` equals the host's `driver` and its status is `matched`, `driver_arriving`, `in_progress`, or `completed`/`cancelled` inside the window). So an unpaid `booked` rider is never a member. The seats themselves are corrected so they match reality (Build plan task 1): a rider who joins or pays after the driver accepted gets a seat when their ride is matched to that driver; a joiner whose unpaid ride expires, and a host who cancels, get their seat marked `cancelled` (which leaves at once). These seat fixes also correct spec 0009's calling window for late joiners. A driver cancel that sends the ride back to the queue (`driver` cleared, `passengers` emptied) ends the group at once. The group's id is the host ride id. For a rider the group exists only while they are a member and the group has at least 2 members. The driver is never a member. Individual rides and deliveries have no group. Anyone who is not a member, or a member of a group with fewer than 2 members, gets 403 "You can only call riders on your shared ride." Each rider sends their own ride id (host or joiner); the server resolves the host ride (`joinedRideId`, or the ride itself when it has `passengers`).
- **AC-3**: Riders see only the first name and profile photo of the other riders. A ride read for a rider viewer (`GET /api/v1/rides/:rideId`, `GET /api/v1/rides/active`) no longer carries `passengers` at all (so no co-rider last name, phone, pickup or drop off); the `group` field (Feature design) carries what the rider may see. No rider side app code reads `passengers` today. Driver reads (`getSharedRidePassengers`, the driver's ride detail) and admin reads are unchanged.
- **AC-4**: The rider's trip screen (`ride_status_screen.dart`) shows a "Riding with" card while the ride read carries a `group` (AC-24 surface): each other member's first name and photo (the first letter of the first name when there is no photo), a Call group button (at least 48 by 48 px) with a missed badge (AC-10), and the live call banner (AC-14). The card is hidden when there is no `group` (alone, not shared, window closed) and under AC-1.

*Starting and ringing*
- **AC-5**: The first time a rider taps Call group, the existing permission explainer shows ("Drup needs your microphone so you can talk to the other riders"), then the system prompt; refused means no call, as in drupapp spec 0009 AC-5. Then the app sends `POST /api/v1/rides/:rideId/group-calls` and shows the group call screen at once (within 100 ms of the tap, before the server answers) with a tile per other member reading "Calling…". The server creates a `Call` with `kind: group`, `status: ringing`, `ride` = the host ride, `caller` = the rider, `participants: [caller]`, `involved` = every member, and a `members` entry for every member including the starter (the starter `joined` with `joinedAt`, each other member `ringing`, or `busy` under AC-7); emits `call:group_incoming` (a new event, so app builds from before this spec never mistake it for a one to one ring) to each rung member's `person:<userId>` room and sends each an `incoming_group_call` push. If the group already has a live group call, the same request without a `callId` joins it (200, `joined: true`, AC-8) instead of making a second call; if the create loses the race on the group index and the winning call has already ended, it retries the create once.
- **AC-6**: Each rung member's phone rings exactly as drupapp spec 0009 AC-7 describes (Drup's own ring, `flutter_callkit_incoming`, app open, in the background or closed, full screen when locked), showing the starter's first name and photo with the role line "Shared ride call". The ring lasts 30 seconds from `ringingAt`, read from the push's `ringSecondsLeft`; Firebase drops a push older than that (TTL). One ring per `callId`. The ringing phone reports itself with `POST /api/v1/calls/:callId/ringing`, which sets that member's `reachedAt`; the starter's tiles move from "Calling…" to "Ringing…" per member, and the ringback (`res/raw/drup_ringback.wav`) plays while any member is reached and nobody has joined.
- **AC-7**: A member already in a `ringing` or `active` call of either kind (in its `participants`, or a member still `ringing` in a live group call) is not rung: their member state is `busy` and they get the missed notice (AC-10). If every other member is busy, the call is saved as `busy` (final), nothing rings, and the starter gets 409 "The other riders are on another call. Try again in a moment." A starter already in a live call gets 409 "Finish your current call first." Busy works both ways with drupapp spec 0009: a rider in a group call, or being rung for one, is busy to a one to one call (spec 0009's busy check gains the same `ringing` member test), and the reverse.
- **AC-8**: Accepting the ring sends `POST /api/v1/calls/:callId/accept`; joining from the banner or a missed notice sends `POST /api/v1/rides/:rideId/group-calls` with that `callId`. Both ask for the microphone first (AC-5). Accepting a ring already delivered is allowed even if the rider left the group during the ring; joining from the banner or a notice rechecks membership (AC-2). If the named call has ended, the server answers 410 "That call has ended." and the app offers Call group. The join is one conditional update on `live: true`: it sets that member's state to `joined` with `joinedAt`, adds them to `participants` (the live call index refuses it, 409 "Finish your current call first.", if they are in another call), and for a rider who became a member after the call started, pushes a new `members` entry and adds them to `involved`; the first join by someone other than the starter moves the call to `active` with `answeredAt`. Joining by any path ends that rider's local ring (their own state in `call:group` is no longer `ringing`). The answer carries the TURN credentials (drupapp spec 0009, AC-24), the call, every member's first name, photo and state, and who is in the call now. The joiner sends `call:signal` kind `ready` to everyone in the call. The joiner never makes an offer to anyone listed in its join answer's `inCall`; those people each make a WebRTC offer to the joiner when they receive its `ready`. The joiner offers only to someone who sends it `ready` and was not in that list (a later joiner). So every pair of people in the call gets exactly one offerer and its own connection, relay only (`iceTransportPolicy: relay`), holding early network candidates per connection as spec 0009 does. People already in the call start a 15 second connect clock for the joiner on the `call:group` join event; the joiner resends `ready` to anyone who has not sent an offer after 5 seconds, and again after its socket reconnects. When a person leaves, everyone closes their connection to them; a rejoin starts clean with a new `ready`. Each tile reads "Connecting…" until that connection is up, then shows the person as in the call; the timer counts from the call's first join.
- **AC-9**: Declining the ring sends `POST /api/v1/calls/:callId/decline`; that member's state becomes `declined` and their ring stops. The others see "Declined" on that member's tile. A declined member can still join while the call is live (AC-14).
- **AC-10**: A rung member who neither joins nor declines within 30 seconds of `ringingAt` becomes `missed` (one 30 second timer per call turns every still `ringing` member to `missed` in one update, then the call to `missed` if nobody joined), and their ring stops within 2 seconds (socket, plus a `call_cancelled` push for a closed app). Every `missed` or `busy` member gets a notification "Missed group call from Ada" (the starter's first name) on `drup_default`, sent as a new push type `missed_group_call` (which builds from before this spec ignore) carrying the `callId` and the member's own ride id; tapping it opens the trip screen, and its Join action joins that `callId` while the call is live; once it has ended, the app shows "That call has ended." with Call group (AC-5 rules apply). The Call group button shows a badge with the count of this rider's unseen `missed` or `busy` group calls in this group (member `missedSeenAt` empty). Tapping Call group, Join, Call back, the notice, or opening the Calls screen (AC-18) marks them seen.
- **AC-11**: If nobody joins within 30 seconds the call becomes `missed` and the starter sees "No one joined the call." with Call again. If the starter hangs up before anyone joins, the call becomes `cancelled`, every ring stops within 2 seconds, and the rung members get the missed notice.

*During the call*
- **AC-12**: The group call screen shows "Shared ride call", a tile per other member (first name, photo or first letter, and a state: Calling…, Ringing…, Connecting…, in the call, Muted, Reconnecting…, Can't connect, Declined, Missed, Left), the timer, and the same controls as drupapp spec 0009 AC-15 (Mute, Speaker or Audio output, Hang up the largest at the bottom centre, each at least 48 by 48 px), the same proximity rule and audio processing. Muting sends `call:signal` kind `mute` (`{ muted }`) to everyone in the call, and their tiles show Muted; each phone also sends its current mute state to a person as soon as the connection to them comes up, so a late joiner sees who is already muted. The starter has a tile like everyone else. Nobody can mute or remove anyone else.
- **AC-13**: Hang up sends `POST /api/v1/calls/:callId/end`: that member's state becomes `left` with `leftAt` and their `leaveReason` (`hangup`, `dropped` or `failed`), and they leave `participants`; the others see "Left" on the tile within 2 seconds. The call stays `active` while at least 2 people are in it. The leave and the end are one atomic update (an update pipeline that removes the leaver and, when one or fewer remain, sets the final status and removes `live`), so a join can never land in a call that is ending. When only one is left, the call becomes `ended` with `endedAt` and `durationSeconds` (first join to end), or `failed` when no pair of people ever connected (every leave reason `failed`); the last person sees "Call ended · mm:ss" for 1.5 seconds and returns to the trip screen, and any member still ringing stops ringing and becomes `missed` (AC-10). The starter's own hang up while others are in the call is just a leave. Ending a call already final, or leaving twice, returns it unchanged (200).
- **AC-14**: While the group has a live call that this rider is not in, the "Riding with" card shows a banner "Group call · N in call" with a Join button (at least 48 by 48 px), N being how many are in the call now. It appears and updates within 2 seconds on the `call:group` socket event (Feature design, Socket) and on every ride read, and goes when the call ends. Join follows AC-8.
- **AC-15**: If one connection is not up 15 seconds after the `ready` that started it, that member's tile shows "Can't connect" and the offering side tries one ICE restart. If a connection drops mid call, that tile shows "Reconnecting…" and the pair reconnects as drupapp spec 0009 AC-17 describes for one connection (the answering side sends `restart`, the offering side makes a fresh offer with an ICE restart); after 15 seconds it shows "Can't connect". A member who has had no working connection to anyone in the call for 15 seconds leaves the call (`end` with reason `dropped`, or `failed` if they never connected) and sees "Call dropped." or "We couldn't connect the call." with Call again; the call goes on for the others while at least 2 remain. "Weak connection" (spec 0009 AC-16) shows when any one connection is weak, on that member's tile.
- **AC-16**: A group call keeps going in the background, with the screen locked, and when the ride or the rider's seat ends during it (cancel, no show, drop off): a live call is never cut off, but a rider who has left the group can't start or join a new one. While in a group call Android shows the ongoing call notification (the same foreground service as spec 0009 AC-19) reading "Shared ride call · N in call" with Hang up. If the app is swiped away mid call, the next launch finds the server still listing this rider in a live group call and posts `end` with reason `dropped`. The minute sweep removes people only under spec 0009's rule (every person in the call gone a minute) plus the 2 hour cap, never one person whose socket dropped while the audio still flows; a phone whose socket reconnects mid call reads `GET /api/v1/calls/:callId` and, if it is no longer in `inCall`, rejoins through the join endpoint (with a new `ready`) instead of hanging up.
- **AC-17**: One person is never in two live calls of any kind (the existing unique index on `participants` where `live: true`). One group never has two live group calls: two riders tapping Call group at the same moment end up in one call (a unique partial index on `ride` where `kind: group` and `live: true`; the loser's start reruns as a join).

*Call log*
- **AC-18**: The rider menu (`passenger_app_drawer.dart`) and the driver menu (`driver_app_drawer.dart`) get a Calls item right after Messages, with a red count of unseen missed calls: one to one calls where this person is the callee, the status is `missed`, `cancelled` or `busy` and `missedSeenAt` is empty, plus group calls where this person's member state is `missed` or `busy` and their member `missedSeenAt` is empty. Like the log (AC-19), the count covers only the signed in mode: in rider mode, calls where the person took part as a rider (`callerRole` and their caller or callee position) and group calls; in driver mode, calls where they took part as the driver. The count comes from `GET /api/v1/calls/missed-count` when the menu opens and on `call:missed`, `call:cancelled`, a `call:group` event that marks this person `missed` or `busy`, and the `missed_call` and `missed_group_call` pushes. Opening the Calls screen sends `POST /api/v1/calls/seen`, which marks all of them seen (so the Call button badges from spec 0009 AC-12 and AC-10 clear too).
- **AC-19**: The Calls screen has two tabs, All and Missed, newest first, loading 20 more at a time as you scroll (`GET /api/v1/calls?filter=all|missed&before=<call id>&limit=20`, newest first by `_id`), and pull to refresh. The Missed tab uses the badge's rule (AC-18) without the unseen test: one to one calls where this person was the callee and the status is `missed`, `cancelled` or `busy`, and group calls where their member state is `missed` or `busy`. Each row shows: the other person's photo or first letter (a group icon for a group call); a name line (one to one: first name and role label, using spec 0009's labels including "Sender"; group: "Shared ride call · " and the other members' first names); an arrow for made or received; the local date and time ("Today 14:05", "Yesterday 09:12", "24 Dec 18:40"); and the outcome for this person in plain words with the duration for answered calls (table in Feature design): for a group call, the duration is this person's own time in the call (the sum of their `joinedAt` to `leftAt` spans); a call still `ringing` or `active` reads "In progress", with Join on a group row the person is not in. Missed rows are red. Rows are kept 90 days (the call records' TTL) and can't be removed. A rider's log has their one to one calls and group calls; a driver's log has their one to one calls (for one account used in both modes, the signed in mode decides, as in AC-18).
- **AC-20**: A row shows Call back (at least 48 by 48 px) only while the server's window for that row is open and its `closesAt`, if set, is in the future (the server also closes it when the row's driver is no longer that ride's current driver, or the row's passenger no longer holds an open seat, since spec 0009 would refuse those calls), and the switches allow it (`audioCalls`; plus `groupCalls` for a group row). Call back starts a call through the existing flows: one to one from a rider with their own ride id and `calleeId` = the other person, from a driver with the ride their ride detail shows (the host ride on a shared trip) and `calleeId`; a group row through AC-5 with the rider's own ride id. Otherwise the row shows "Calling closed". The log never shows phone numbers.
- **AC-21**: While the first page loads the screen shows placeholder rows; an empty All tab says "No calls yet. Your in app calls show here for 90 days."; an empty Missed tab says "No missed calls."; a failed load says "We couldn't load your calls. Pull down to try again." with a Try again button.

*Admin, records and errors*
- **AC-22**: The drup-admin ride detail page's Calls list (drupapp spec 0009 AC-22) also shows the group calls of a host ride, one row each: who started it, who joined, who missed, declined or was busy (full names from `User` for each member), when it rang, the outcome (Answered, No one joined, Cancelled, Busy) and the duration for answered calls. Same `rides.view` permission.
- **AC-23**: Every group call is saved as a `Call` record; audio is never stored; records are deleted 90 days after `createdAt`. Every new call of either kind fills `involved`. Records from before this spec have no `involved`; the log and counts find them through `participants`, which for a one to one call always holds the caller and the callee (Migration plan), so no backfill is needed.
- **AC-24**: Every error a person sees here is plain words from an `ApiError`, or the app fallback "Something went wrong with the call. Try again." Riders have no phone numbers for each other, so group call errors offer Call again, never Call by phone. Raw WebRTC, socket or server text never shows.

## Decision

**Chosen option**: Option 1: Mesh group calls over your existing coturn relay, stored as an extended `Call`, with the group worked out from the trip's seats.

Group calls reuse spec 0009's whole stack (WebRTC through `flutter_webrtc`, Socket.IO signaling, Firebase pushes, `flutter_callkit_incoming`, coturn), with one connection per pair of riders, a `kind: group` `Call` with a `members` list, and no new server or collection; the call log is one indexed query on a new `involved` field.

**Implementation skills**: `socket-io` (`claude-dev-suite/claude-dev-suite`, drup-api `.agents/skills/socket-io/`) · `firebase-expert` (`jeffallan/claude-skills`, drup-api `.agents/skills/firebase-expert/`) · `mongodb-schema-design` (`mongodb/agent-skills`, drup-api `.agents/skills/mongodb-schema-design/`) · `javascript-typescript-jest` (`github/awesome-copilot`, drup-api `.agents/skills/javascript-typescript-jest/`) · `flutter-apply-architecture-best-practices`, `flutter-add-widget-test`, `dart-add-unit-test` (`flutter/agent-plugins`, `.claude/skills/<name>/`)

## Feature design

**Where the code lives**:
- drup-api: `src/models/call.model.js` (new fields and indexes), `src/services/call.service.js` (group start, join, leave, timers, missed, log queries) or a sibling `src/services/groupCall.service.js` if it grows past about 400 lines, `src/utils/callWindow.js` (a `groupFor(host, viewerId)` helper next to `seatCalling`), `src/controllers/call.controller.js` and `src/routes/call.route.js` (new routes), `src/validators/call.validator.js`, `src/constants/calls.js` (group constants), `src/services/push.service.js` (`incoming_group_call`, the group missed text), `src/services/socket.service.js` (`call:signal` with `to`, `call:group` emits), `src/controllers/ride.controller.js` and `src/services/ride.service.js` (the `group` field and the co-rider populate change), `src/admin/services/call.admin.service.js` (group rows, member names), `src/admin/services/systemConfig.service.js` and `src/controllers/appConfig.controller.js` (`group_calls_enabled` / `groupCalls`, `fallback: true`), the sweep in the existing minute cron. The seat fixes for AC-2 live in `src/services/ride.service.js` (add a seat when a late joiner's ride is matched to the host's driver, around the join and payment paths at 469 and the driver accept at 1788) and `src/models/ride.model.js` / `ride.service.js` (mark the seat `cancelled` on unpaid expiry, around 1008 and 3264, and on host cancel). Existing code that assumes two people per call must branch on `kind` (all in `src/services/call.service.js` unless noted): the sweep's `bothGone` and its ringing query (gains the per call group timer and the all gone rule), `finish` (notifies `callee`), `activeCallParticipants` and the `liveCalls` cache (invalidate on every join and leave), `getCall` / `isParticipant` / `otherPeer`, `listMissed` and the direct rate limit (add `kind: 'direct'` to the direct queries so group calls never use up a host's driver call budget), `inLiveCall` (add the `ringing` member test), and `handleCallSignal` in `src/services/socket.service.js`.
- drupapp: `lib/features/calls/` gains a group state in `provider/call_notifier.dart` (or a `group_call_notifier.dart` beside it), a `service/call_mesh.dart` that owns the one local microphone track, the audio routing and mute, and holds one peer connection per other person (the per peer objects hold only the connection, built from the connection parts of `WebRtcCallMedia`, so the microphone is never captured twice), `ui/group_call_screen.dart`, `ui/widgets/riding_with_card.dart`; a new `lib/features/call_log/{model,repository,provider,ui}` with `call_log_screen.dart`; the Calls items in both drawers and a `/calls` route; the group push types in `lib/core/notifications/push_notifications.dart` and `callkit_bridge.dart`.
- drup-admin: group rows in the ride detail Calls section (`RideDetailPage.tsx`, `ridesApi.ts`).

**Data model sketch** (confirmed): `Call`, extended (no new collection):

| Field | Type | Kinds | Notes |
|---|---|---|---|
| `kind` | `direct` \| `group` | both | new; default `direct`, and a missing value reads as `direct` |
| `ride` | → Ride | both | direct: unchanged (the passenger's own ride); group: the host ride (the group id) |
| `caller` | → User | both | group: the rider who started it |
| `callee` | → User | direct | required only when `kind: direct` |
| `participants` | [→ User] | both | who is in the call now; group: `[caller]` at start, `$addToSet` on join, `$pull` on leave; the existing unique partial index (`live: true`) uses it |
| `involved` | [→ User] | both | new; everyone rung or in the call, set at creation (direct: `[caller, callee]`), grows when a rider who became a member later joins, never shrinks |
| `members[]` | sub documents | group | new; `{ user → User, ride → Ride (the member's own ride), state, reachedAt, joinedAt, leftAt, timeInCallSeconds, leaveReason, missedSeenAt }`, `state` ∈ `ringing`, `joined`, `left`, `declined`, `missed`, `busy`; the starter has an entry too (`joined` at creation); `timeInCallSeconds` adds up each `joinedAt` to `leftAt` span for the log; `leaveReason` ∈ `hangup`, `dropped`, `failed` |
| `callerRole` | `rider` \| `driver` | both | group: always `rider` |
| `status` | `CALL_STATUS` | both | unchanged values; group meanings in State transitions |
| `ringingAt`, `reachedAt`, `answeredAt`, `endedAt`, `durationSeconds`, `endedBy`, `missedSeenAt`, `live`, `createdAt` | as spec 0009 | both | group: `ringingAt` is when every member was rung, `answeredAt` = first join by someone other than the starter, `durationSeconds` = first join to end, `endedBy` empty (a group call ends by people leaving), `missedSeenAt` unused (each member has their own) |

Indexes (new): `{ involved: 1, _id: -1 }` (call log, missed count); `{ participants: 1, _id: -1 }` (records from before this spec, which have no `involved`; drop it 90 days after release, Follow-up); unique partial `{ ride: 1 }` where `kind: 'group', live: true` (one live group call per group); `{ 'members.user': 1, 'members.state': 1 }` (group missed badge). Unchanged: the unique partial `{ participants: 1 }` where `live: true`, the TTL, and spec 0009's other indexes.

**State transitions**:
- Group call (`Call.status`; final states never change, every final state removes `live`):
  - create → `ringing` (at least one member rung) or `busy` (every member busy, final at once)
  - `ringing` → `active`: the first member joins
  - `ringing` → `missed`: 30 s pass with nobody joined (in process timer, backed by the sweep)
  - `ringing` → `cancelled`: the starter ends it before anyone joins
  - `active` → `ended`: `participants` drops to one person (a leave, a drop, or the sweep when everyone in it has been gone a minute), or the 2 hour cap
  - `active` → `failed`: as `ended`, but no pair of people ever connected (every leave reason `failed`)
- Member state (`members[].state`):
  - (none) → `joined`: a rider who became a member after the call started joins (a new entry)
  - `ringing` → `joined` (accept or join) · `declined` · `missed` (30 s, or the call ends first)
  - `busy` → `joined` (joins later from the banner or notice)
  - `declined` / `missed` → `joined` (joins while the call is live)
  - `joined` → `left` (hang up, drop, sweep); `left` → `joined` (rejoins while live)
- Direct calls: unchanged from spec 0009.

**API surface** (app routes use `protect`; `{ success, message, data }` envelope):

| Endpoint | Method | Key inputs | Key outputs | Auth | Key errors |
|---|---|---|---|---|---|
| `/api/v1/rides/:rideId/group-calls` | POST | `rideId` (the rider's own ride), `callId` (optional: join this call) | `call`, `members[]` (`userId`, `firstName`, `photoUrl`, `state`), `inCall[]`, `iceServers`, `joined` (true when it joined a live call); 201 new, 200 joined | rider, a group member | 403 switch off / not a member / group under 2, 409 caller busy / all busy, 410 the named call has ended, 429 rate limit |
| `/api/v1/calls/:callId/accept` | POST | (none) | as above for a group call; spec 0009 shape for direct | the member rung | 404, 409 in another call, 410 call over |
| `/api/v1/calls/:callId/decline` | POST | (none) | `call` | a rung member | 404, 410 |
| `/api/v1/calls/:callId/end` | POST | `reason` (`hangup` \| `dropped` \| `failed`) | `call` | a member in the call, or the starter | 404; final call or second leave → 200 unchanged |
| `/api/v1/calls/:callId/ringing` | POST | (none) | `call` | a rung member | 404 |
| `/api/v1/calls/:callId` | GET | (none) | `call`, `members[]`, `inCall[]` for group | a member or the starter | 404 |
| `/api/v1/rides/:rideId/calls/missed` | GET | (none) | adds `groupCount` (this rider's unseen missed or busy group calls in this group) | rider or driver on the ride | unchanged |
| `/api/v1/rides/:rideId/calls/missed/seen` | POST | `callerId`, or `group: true` | `count` | as above | 422 neither given |
| `/api/v1/calls` | GET | `filter` (`all` \| `missed`), `before` (a call id, optional), `limit` (1 to 50, default 20) | `calls[]` (log rows, below), `nextBefore` (the last row's id, null at the end) | any signed in person, filtered by the signed in mode (AC-18) | 422 bad filter or cursor |
| `/api/v1/calls/missed-count` | GET | (none) | `count` | any signed in person, by mode | none |
| `/api/v1/calls/seen` | POST | (none) | `count` marked | any signed in person, by mode | none |
| `/api/v1/rides/:rideId`, `/api/v1/rides/active` | GET | (unchanged) | adds `group` for a rider viewer (below); co-rider populate per AC-3 | unchanged | unchanged |
| `/api/v1/config/app` | GET | (none) | adds `groupCalls` | unchanged | unchanged |
| admin `GET /api/v1/admin/rides/:rideId/calls` | GET | unchanged | rows gain `kind` and, for group, `members[]` with names and states | `rides.view` | 403 |

`group` on a rider's ride read: `{ id (host ride id), members: [{ userId, firstName, photoUrl, isYou }], calling: { open, closesAt } (this rider's seat window), liveCall: { id, inCall: [userId], startedByFirstName } | null }`, or `null` when there is no group for this rider (AC-2). `groupFor` loads the host ride and the members' `User.firstName` and `profilePhoto` itself, for a host and a joiner alike (a joiner's own ride has no seats, and `/rides/active` populates none).

A call log row: `{ id, kind, direction (made \| received), outcome (below, or `in_progress`), at (ringingAt), durationSeconds (group: this person's `timeInCallSeconds`), rideId (the ride Call back sends), calleeId (one to one only), peer (one to one: spec 0009 peer shape), members (group: other members' `firstName`, `photoUrl`), calling: { open, closesAt } }`.

Outcome words (per viewer):

| Call | Made by this person | Received by this person |
|---|---|---|
| direct `ended` with `answeredAt` | Answered · mm:ss | Answered · mm:ss |
| direct `missed` | No answer | Missed (red) |
| direct `declined` | Declined | Declined |
| direct `busy` | Busy | Missed (red) |
| direct `cancelled` | Cancelled | Missed (red) |
| direct `failed` | Couldn't connect | Couldn't connect |
| any call still `ringing` or `active` | In progress | In progress (Join on a group row the person is not in) |
| group, this person joined (call `ended`) | Answered · mm:ss (their own time) | Answered · mm:ss (their own time) |
| group `failed` | Couldn't connect | Couldn't connect |
| group `missed` / `cancelled` / `busy`, started by this person | No one joined / Cancelled / Busy | (n/a) |
| group, member state `missed` or `busy` | (n/a) | Missed (red) |
| group, member state `declined` | (n/a) | Declined |

**Socket** (to `person:<userId>` rooms):
- `call:group_incoming` (new; builds from before this spec ignore it) to each rung member, payload `{ call, peer (the starter, `roleLabel: 'Shared ride call'`), members }`. One to one rings keep `call:incoming`.
- `call:group` to every member and the starter on every change (create, join, leave, decline, missed, end): `{ callId, groupId, status, inCall: [userId], members: [{ userId, state }] }`. Drives the banner (AC-14) and the tiles (AC-12).
- `call:signal` gains an optional `to` (userId). For a group call the server relays only when the sender and `to` are both in `participants`; with no `to` (kinds `ready`, `mute`) it relays to every other participant. Spec 0009's per socket rate limit applies.
- `call:cancelled` (ring stop) and `call:ended` reused as in spec 0009.

**Push** (spec 0009 sender, same tokens and TTL rules):
- `incoming_group_call`, data only: `callId`, `rideId` (the member's own ride), `groupId`, `callerId`, `callerName`, `callerPhotoUrl`, `roleLabel: 'Shared ride call'`, `ringSecondsLeft`, `kind: 'group'`; TTL `ringSecondsLeft`; sent even with push off.
- `call_cancelled`: reused to stop a group ring.
- `missed_group_call` (new type; builds from before this spec ignore it): data `callId`, `rideId` (the member's own ride), `groupId`, `callerId`; title "Missed group call from <starter first name>", body "Open Drup to join or call back."; respects push off. One to one missed calls keep `missed_call`.

**Value sourcing**:

| Action | Value produced / displayed | Source |
|---|---|---|
| Group membership | who is in the group | host ride `passengers[]` + `seatCalling(host, seat).open`, with `no_show` closed at once for the group, + the seat ride's `driver` = host `driver` and a matched, live or just ended status (AC-2) |
| Group membership | the host ride | the rider's ride `joinedRideId`, or the ride itself when it has `passengers` |
| Riding with card | members' names and photos | `User.firstName`, `User.profilePhoto.url`, loaded by `groupFor` from the members' user ids |
| Riding with card | whether to show | ride read `group` not null + `groupCalls` and `audioCalls` from `/config/app` |
| Banner | N in call, Join | `group.liveCall.inCall` on the ride read, then `call:group` events |
| Start | rate limit count | `Call` with `kind: group`, `caller` = me, `ride` = host, `ringingAt` in the last 10 min |
| Start | who is busy | `Call.exists({ live: true, $or: [{ participants: memberId }, { members: { $elemMatch: { user: memberId, state: 'ringing' } } }] })` |
| Ring | starter name, photo, role line | `User.firstName`, `User.profilePhoto.url`; role line is the constant "Shared ride call" |
| Ring | ring length | `CALLS.RING_SECONDS` − (now − `ringingAt`), as `ringSecondsLeft` |
| Group call screen | tiles and states | `members[]` and `inCall` from the start, accept or join answer, then `call:group` |
| Group call screen | timer | `answeredAt` (first join) |
| Group call screen | Muted on a tile | `call:signal` kind `mute` from that person |
| Missed notice | starter first name | `User.firstName` of `caller`, read when the member is marked missed |
| Call group badge | count | `GET /rides/:rideId/calls/missed` `groupCount`: members with `user` = me, `state` ∈ `missed`, `busy`, `missedSeenAt` empty, `ride` = host |
| Menu badge | count | `GET /calls/missed-count` (AC-18 rules) over `involved` = me |
| Call log | rows | `Call` where (`involved` = me, or no `involved` and `participants` = me), `_id` < `before`, filtered by the signed in mode, newest first by `_id`, 20 |
| Call log | group duration | this person's `members[].timeInCallSeconds` |
| Log, count, seen | which mode | the token's mode (`req.userRole`); rider mode: one to one calls where the person is the rider side (`callerRole: rider` and caller, or `callerRole: driver` and callee) plus group calls; driver mode: the reverse, no group calls |
| Call log | name and role label (one to one) | spec 0009 `peerView` (Driver or User names, "Your driver" / "Passenger" / "Sender" by ride type) |
| Call log | other members (group) | `members[].user` + `caller`, minus the viewer, `User.firstName`, `profilePhoto` |
| Call log | outcome words | the outcome table above, from `status`, `answeredAt`, `caller`, and the viewer's member `state` |
| Call log | local date and time | `ringingAt` (UTC) shown in the phone's own time zone |
| Call log | Call back shown | one to one: `callingForRide(call.ride)` (the passenger's own ride, so it gives the seat window for a driver too), closed when the row's driver user is not the ride's current driver's user; group: the viewer's seat window on the host ride and the group having at least 2 members; plus `audioCalls` / `groupCalls` |
| Call log | ride Call back sends | rider: `call.ride` for one to one, the viewer's `members[].ride` (or their own ride when they started it) for group; driver: the host ride (`joinedRideId` of `call.ride`, else `call.ride`) |
| Call log | `calleeId` for Call back | the other party of a direct call (`caller` or `callee`, whichever is not the viewer) |

**Key invariants**:
- A person is in at most one live call of any kind (`participants` unique partial index); a group has at most one live group call (`ride` unique partial index for `kind: group`).
- Every state change is one conditional update on the expected state (`findOneAndUpdate` with the current `status` and, for a member, `members.$.state`), so racing requests never both win; final call states never change.
- A group call's `participants` only ever contains members (or the starter) who joined and have not left.
- `involved` never shrinks (it only grows when a late member joins); the log never loses a call it showed.
- A leave and the end it may cause are one atomic update; a join succeeds only while `live: true`, so nobody joins a call that is ending.
- In every pair of people in a group call, exactly one makes the offer: the person who was already in the call when the other joined.
- Only `participants` of a call exchange signals with each other; TURN credentials go only to the starter and members in start, accept and join answers.
- Leaving the group never ends a live call (AC-16); it only blocks starting or joining.

**Security model**:
- Starting or joining: only a current group member (AC-2) of that host ride, resolved from the rider's own ride; drivers and other riders get 403.
- Accept, decline, ringing: only a member whose state allows it; end: only someone in the call, or the starter while it rings; everyone else 404 (as spec 0009, so call ids reveal nothing).
- Call log, missed count, seen: only the signed in person's own records (`involved` = their user id).
- Co-rider data: first name and photo only for rider viewers (AC-3); phone numbers never reach another rider through this feature.
- No new personal data is stored; records keep the 90 day TTL.

**Configuration required**:
- `group_calls_enabled` (admin config, default `true`) exposed as `groupCalls` in `/config/app` with `fallback: true`.
- No new env vars: TURN settings are spec 0009's.
- New constants in `src/constants/calls.js`: `GROUP_MAX_MEMBERS: 3`, `GROUP_ROLE_LABEL: 'Shared ride call'`; ring, rate limit, connect timeout and cap reuse spec 0009's values.

**Critical test scenarios** (each maps to an acceptance criterion):
- Happy path: on a matched `shared_3` trip, rider A taps Call group; B and C ring; B joins, then C joins late from the banner; all three hear each other; A leaves and B and C carry on; C leaves and B sees "Call ended". Verifies **AC-4**, **AC-5**, **AC-6**, **AC-8**, **AC-12**, **AC-13**, **AC-14**.
- Both start at once: A and B tap Call group together; one call exists and both are in it. Verifies **AC-17**.
- Busy: B is on a one to one call with the driver; A's group call doesn't ring B, B gets "Missed group call from Ada" and joins from the banner after hanging up with the driver. Verifies **AC-7**, **AC-10**, **AC-14**.
- Nobody joins: A rings, 30 s pass; A sees "No one joined the call."; B and C get missed notices and badges. Verifies **AC-10**, **AC-11**.
- Membership: C cancels their seat; C's card disappears and C's start is refused 403, while a call C was already in carries on. Rider B is dropped off: still in the group for 15 minutes, then not. Verifies **AC-2**, **AC-16**.
- Privacy: a rider's ride read shows co-riders' first names and photos, no phone or last name; the driver's view still shows phones. Verifies **AC-3**.
- One link fails: on a 3 way call, the B to C connection never connects; B and C show "Can't connect" for each other but both still hear A. Verifies **AC-15**.
- Closed app: C's app is swiped away; the push rings it; C joins. Verifies **AC-6**, **AC-8**.
- Call log: a rider sees a one to one call with their driver ("Dan · Your driver", Answered · 02:10) and a missed group call in red; the Missed tab shows only the missed one; Call back shows while the window is open and "Calling closed" after; opening the screen clears the menu badge. A driver sees only their one to one calls, including "Ada · Sender" on a delivery. Verifies **AC-18**, **AC-19**, **AC-20**, **AC-21**.
- Switch: `group_calls_enabled` off hides the card and the start answers 403; one to one calls still work. Verifies **AC-1**.
- Admin: a host ride's page lists a group call with its members and outcome. Verifies **AC-22**.

## Migration plan

**Strategy**: feature flagged, additive.
**Phases**:
1. Deploy drup-api with the new `Call` fields (all optional, `kind` defaulting to `direct`), the new indexes, the seat fixes, the `group` field, dropping `passengers` from rider reads, and the call log endpoints. Old app builds keep working: group rings and group missed notices use new event and push names they ignore, and one to one calls are unchanged.
2. No backfill: records from before this spec are found through `participants` (always `[caller, callee]` for a one to one call) with the temporary `{ participants: 1, _id: -1 }` index, until they expire 90 days after release.
3. Ship the app (a Shorebird patch is enough if no new plugin or manifest change is needed; spec 0009's plugins already cover this). Group calls stay behind `group_calls_enabled`.
**Rollback**: switch `group_calls_enabled` off (hides the card, refuses starts); the call log keeps working. Reverting the server leaves the extra fields unused and harmless.
**Risks**: dropping `passengers` from rider reads breaks any client that read them (no rider side drupapp code does; drup-admin reads its own endpoints); the seat fixes change spec 0009's calling window for late joiners (they gain a window they should always have had); the new unique group index fails to build if two live group calls somehow exist (impossible before this ships).

## Build plan

Tracer Bullet (drupapp records it in `AGENTS.md`): the first slice is one group call between two riders, end to end through every layer, then each slice thickens one strand. Android only, as in spec 0009.

*Slice 1: one group call, end to end (two riders on a `shared_2` trip, both apps open)*
1. drup-api: the seat fixes (a seat for a late joiner matched to the driver; seat `cancelled` on unpaid expiry and host cancel), the `Call` fields and indexes (`kind`, `members` with the starter's entry, `involved`, the group live index, the `participants` log index), `groupFor(host, viewerId)` in `callWindow.js` with the paid and matched check and `no_show` closed at once, the `group` field on rider ride reads and dropping `passengers` from them, with Jest tests (including spec 0009's window for a late joiner), satisfies **AC-2**, **AC-3**, **AC-17**, **AC-23**
2. drup-api: `POST /rides/:rideId/group-calls` (start, join by `callId`, the race retry), group `accept` and `end` (the atomic leave and end), `call:group_incoming`, `call:group` emits, `call:signal` with `to` relayed between participants only, and the `kind` branches in the existing two party code (`finish`, `activeCallParticipants` and its cache, `getCall`, `otherPeer`, `handleCallSignal`, `kind: 'direct'` on the direct missed list and rate limit), with Jest tests, satisfies **AC-5**, **AC-8**, **AC-13**, **AC-17**
3. drupapp: `call_mesh.dart` (one microphone track and audio routing, one connection per other person, the offer rule from AC-8 with the `ready` resend, candidate queue per connection, closing a connection when that person leaves), the group call screen with tiles and the timer, the "Riding with" card with Call group, the ring through the existing callkit bridge with the "Shared ride call" role line (socket path, app open), satisfies **AC-4**, **AC-5**, **AC-6**, **AC-8**, **AC-12**, **AC-13**
4. Check on your phone and the emulator as two riders on one shared trip: audio both ways through the relay, leave ends the call, satisfies **AC-8**, **AC-13**

*Slice 2: the rules and the closed app ring*
5. drup-api: membership checks and refusals (403 for non members and groups under 2, 410 for an ended call), busy both ways including members still ringing (and the same test in spec 0009's busy check), all busy, rate limit, decline, one 30 s timer per call that marks every still ringing member missed, cancel by the starter, `group_calls_enabled` and `groupCalls`, the `incoming_group_call` push, ring stop pushes, the `missed_group_call` push, `groupCount` and `group: true` on the missed endpoints, the sweep for group calls (stale ringing calls and members, the all gone rule, the 2 hour cap, `failed` when nobody ever connected), with Jest tests, satisfies **AC-1**, **AC-2**, **AC-6**, **AC-7**, **AC-9**, **AC-10**, **AC-11**, **AC-16**
6. drupapp: the closed app group ring and its reached report, decline, the missed notice with Join by `callId` and "That call has ended.", ending the local ring when the rider joins by another path, the Call group badge, the live call banner from `call:group`, "No one joined the call.", the switch on the card, three riders in the mesh, satisfies **AC-1**, **AC-6**, **AC-7**, **AC-9**, **AC-10**, **AC-11**, **AC-14**

*Slice 3: the in call experience*
7. drupapp: Mute with the `mute` signal, the resend when a connection comes up, and Muted tiles, rejoin after a socket reconnect finds the rider no longer in the call, per connection reconnect and "Can't connect", the 15 s give up for a member with no connections, Weak connection per tile, the ongoing notification with the count, leave on launch after a swipe away, satisfies **AC-12**, **AC-15**, **AC-16**

*Slice 4: the call log*
8. drup-api: `GET /calls` with the `_id` cursor, the mode filter, old records through `participants`, outcome (including In progress and Couldn't connect), each person's own group time and the window per row (closed for a changed driver), `GET /calls/missed-count`, `POST /calls/seen`, with Jest tests, satisfies **AC-18**, **AC-19**, **AC-20**, **AC-23**
9. drupapp: `lib/features/call_log/` with the Calls screen (tabs, paging, pull to refresh, empty, loading and error states, Call back), the Calls items and badges in both drawers, the `/calls` route, with widget tests, satisfies **AC-18**, **AC-19**, **AC-20**, **AC-21**

*Slice 5: admin and hardening*
10. drup-api and drup-admin: group rows in the ride Calls list, with members' full names (`namesFor` learns `members`), satisfies **AC-22**
11. Errors and tests: every new `ApiError` checked against AC wording and the app fallback; Jest for races on both live indexes, membership edges and the sweep; Flutter unit tests for the mesh and the group notifier with fakes; widget tests for the card, banner, tiles and the Calls screen, satisfies **AC-24** and **AC-1** to **AC-23**
12. Check on real phones: the Critical test scenarios above, recorded in `verify.md` (a third rider needs a third device or a second emulator), satisfies **AC-1** to **AC-24**

## Consequences

**Positive**:
- Riders on a shared airport pickup can coordinate in one call, with no phone numbers exchanged and nothing new to run or pay for.
- The group concept (host ride id, members from seats) is ready for group chat to reuse.
- Riders stop receiving each other's phone numbers, pickups and drop offs in ride reads, which closes an existing leak.
- Late joiners finally get a seat on the host ride, so spec 0009's calls to them work too.
- Everyone gets a call history, and admins see group calls beside one to one calls.

**Negative / tradeoffs**:
- Mesh means each phone sends its audio once per other rider: with 3 riders, about 200 kbps each way per phone through the relay, and coturn carries up to about 1.2 Mbps per 3 way call. Fine for 3, wrong for larger groups; going past 4 people needs a media server (Follow-up).
- Each phone holds 2 relay allocations in a 3 way call, so a 3 way call can use up to 18 relay ports (3 phones, 2 connections each, up to 3 TURN URLs). The 500 port range from spec 0009 then fits fewer simultaneous calls; watch it.
- The call notifier and media code grow a second shape (many connections), more state to test than spec 0009's single connection, and several spec 0009 code paths gain `kind` branches.
- The `group` field adds a read of the host ride and its members' names to every rider ride read on a shared trip.
- Shared rides are not limited to airport rides in the backend today; the group applies to every `shared_2` and `shared_3` ride.

**Neutral**:
- No new collection and no new plugin; a Shorebird patch can ship the app side.
- Records from before this spec are read through `participants` until they expire; a temporary index serves that.
- iOS group calls follow spec 0009's iOS slice.

## Follow-up

- [ ] Group chat for the same group (the reason the group is keyed by the host ride id); needs its own `/architect` pass (the current chat is keyed by each rider's own ride, with no group concept).
- [ ] A media server (SFU) if groups ever pass 4 people, or if the driver joins group calls.
- [ ] Decide whether shared rides should be limited to airport rides in the backend (today only the app's slot choice keeps them to airports).
- [ ] Code citing "spec 0010" in this repo already means ad slots in `../drup logistic` (AGENTS.md); cite this one as "drupapp spec 0010" everywhere.
- [ ] Drop the temporary `{ participants: 1, _id: -1 }` index 90 days after release, once every record has `involved`.
- [ ] drup-api `AGENTS.md`: once built, note `kind: group` calls, the `involved` field and `call:group`.
