# 0011. Arrival checks on every Arrived tap, with an admin switch for testing

**Date**: 2026-12-25
**Status**: In Progress

> Number note: `drupapp spec 0011`. The older repo (`../drup logistic`) also has a spec 0011 (dark mode), so always cite this one with the `drupapp` prefix.

## Summary

A driver can tap Arrived only when they are really at the place: the pickup, the delivery stop, or a shared ride drop off. Today only multi stop delivery stops check this, so this spec adds the same check to every Arrived tap. An admin switch, "Arrival checks", lets you turn the check off for testing, and while it is off the "too early for a scheduled pickup" rule is skipped too. The switch starts on, and the driver app now shows the server's plain reason when Arrived is refused. The two call switches (audio calls and group calls) already start on, so nothing changes there.

## Context

Drivers mark arrival in four places, all on drup-api:

- `POST /rides/:rideId/arrived` (`driverArrived` in `src/services/ride.service.js`): a normal ride, a single delivery (also partner deliveries), moving the ride from `matched` to `driver_arriving`.
- `POST /rides/:rideId/passengers/:passengerId/arrived` (`arrivedAtPassengerPickup`): one rider's pickup on a shared ride.
- `POST /rides/:rideId/passengers/:passengerId/arriving-dropoff` (`arrivedAtPassengerDropoff`): one rider's drop off on a shared ride.
- `POST /deliveries/:rideId/stops/:stopId/arrive` (`arriveAtStop` in `src/services/deliveryStop.service.js`, spec 0007): a stop on a multi stop delivery.

Only the last one checks location. It needs `Driver.currentLocation` to be under 2 minutes old and within `delivery_arrive_radius_meters` (default 300 m) of the stop, and refuses with a 409 and code `not_at_stop` otherwise. The other three only check the ride's state, and two of them (plus Start ride) block a scheduled ride's arrival until 30 minutes before pickup (`assertNotTooEarly`). So a driver on a normal or shared ride can tap Arrived from anywhere, and riders get an "arrived" notice while the car is still far away.

Testing needs the opposite. On emulators and test phones the driver is almost never at the pickup, and a scheduled ride can't be tested before its time. Without a way to turn these rules off, every end to end test of a ride (for example the spec 0010 group call phone check) stalls at Arrived.

The driver app sends no distance logic of its own for these taps; it calls the server and, on any refusal, shows "Action failed. Please try again." (`_handleResult` and the shared ride action handler in `driver_ride_detail_screen.dart`). The reason the server gave never reaches the driver, which is already true for today's "too early" refusal.

Admin switches live in `SystemConfig` rows, seeded by `seedDefaults` (which only creates missing keys) and shown on the drup-admin Config page as a toggle for any boolean row, using the row's own label and description.

## Requirements

**User stories**:
- As a rider, I want "your driver has arrived" to mean the driver is really at my pickup, so I don't walk out too early.
- As an admin testing the app, I want to turn arrival checks off, so I can walk a ride end to end from an emulator or my desk at any time.
- As a driver, I want to see why Arrived didn't work, so I know to move closer or turn location on.

**Acceptance criteria**:
- **AC-1**: The audio call and group call switches (`audio_calls_enabled`, `group_calls_enabled`) start on: on a fresh database `GET /config/app` returns `audioCalls: true` and `groupCalls: true`, and a missing row reads as on. (Already true; this AC records it, no code change.)
- **AC-2**: A new boolean admin switch `arrival_checks_enabled` exists, default on, category `operations`, labelled "Arrival checks (turn off for testing only)", with the description "Drivers must be at the pickup, stop or drop off, and not early for a scheduled pickup, to tap Arrived. Off lets drivers tap Arrived from anywhere at any time. Turn off for testing only." It shows on the admin Config page as a toggle.
- **AC-3**: With the switch on, `POST /rides/:rideId/arrived` succeeds only when the driver's last location is under 2 minutes old and within the arrive radius of the ride's pickup. Otherwise it returns 409 with code `not_at_location` and the message "You need to be at the pickup to tap Arrived. Check your location is on." and the ride does not change. This covers normal rides, single deliveries and partner deliveries.
- **AC-4**: With the switch on, a shared ride pickup arrival applies the same rule against that rider's own pickup, with the same message and code.
- **AC-5**: With the switch on, a shared ride drop off arrival applies the same rule against that rider's own drop off, with the message "You need to be at the drop off to tap Arrived. Check your location is on." and the same code.
- **AC-6**: With the switch on, Arrive at a multi stop delivery stop behaves exactly as today (same radius, same 2 minute rule, same message and code `not_at_stop`).
- **AC-7**: With the switch off, all four arrivals succeed whatever the driver's distance, however old their location, and when they have no location at all. A multi stop Arrive then stores `arriveLocation` only when the driver has a location, and never fails for lack of one.
- **AC-8**: With the switch off, the "too early for a scheduled pickup" rule is skipped everywhere it applies today: ride Arrived, shared pickup Arrived, and Start ride. With the switch on, that rule is unchanged.
- **AC-9**: A missing switch row or a failed read counts as on (checks enforced). An admin change takes effect on the next tap on the server that saved it.
- **AC-10**: Every arrival uses the one radius setting `delivery_arrive_radius_meters` (key unchanged, default 300 m). Its label becomes "Arrive radius (m)" and its description "How close a driver must be to a pickup, stop or drop off to tap Arrived". Existing databases get the new label and description when the server starts; the value an admin set is never touched.
- **AC-11**: When the server refuses a ride Arrived, shared pickup Arrived or shared drop off Arrived, the driver app shows the server's words (passed through `plainServerMessage`), falling back to "Action failed. Please try again." when they read as code. The Arrived button itself is not greyed out or hidden by distance.

## Options considered

### Option 1: Server check on every arrival, one admin switch (chosen)

One helper on drup-api checks the driver's last known location against the place for every Arrived tap. One `SystemConfig` switch turns the location check and the too early rule off together. The app only displays the server's reason.

**Pros**:
- One source of truth: the switch works on the next tap, with no app release.
- Reuses what spec 0007 already proved (`currentLocation`, the 2 minute rule, the radius setting).
- The admin Config page shows the toggle with no admin code.

**Cons**:
- Live drivers on normal and shared rides get a new rule the day the server ships.
- Depends on the driver app sending location often enough; a stale location means a refusal.

### Option 2: Grey out Arrived in the app by distance

The app reads the switch and the radius and enables Arrived only when the phone is close.

**Pros**:
- Drivers see before tapping that they are too far.

**Cons**:
- Two places to keep in step, and the server still has to check, since a client check alone is easy to get around.
- Needs an app release for each rule change, and the switch only takes effect after the app reads it again.

### Option 3: Keep the check on multi stop stops only, add the switch there

**Pros**:
- Smallest change; no new rule for live ride drivers.

**Cons**:
- Normal and shared rides keep the "arrived from anywhere" gap, which is what makes a location rule worth having.
- Testing scheduled rides still stalls on the too early rule.

## Decision

**Chosen option**: Option 1: Server check on every arrival, one admin switch.

Every Arrived tap is checked on drup-api against the driver's last location under 2 minutes old and the one arrive radius, and the `arrival_checks_enabled` switch (default on) turns that check and the too early rule off together for testing.

## Rationale

The rule protects riders, so it has to live where a driver can't skip it: the server. Spec 0007 already runs exactly this check on delivery stops, with a radius admins can tune and a freshness rule that stops an old location from counting, so extending it to the three ride arrivals reuses proven parts instead of adding new ones. Folding the too early rule into the same switch matches how you test: one toggle makes a whole ride walkable from an emulator at any hour.

Keeping the decision on the server also makes the switch instant and reversible, which matters for the live rollout. If real drivers start getting refused because their location is stale, an admin can turn the checks off at once, with no app release, while the cause is fixed. Greying the button in the app (Option 2) would add a second copy of the rule for a modest gain, and the app fix in AC-11 already tells the driver why a tap failed.

One shared radius rather than a ride specific one keeps one number for admins; a separate ride radius can be added later as a new key without any migration, if pickups prove to need a different distance.

## Feature design

**Data model sketch**:
- `SystemConfig` gets one new row: `arrival_checks_enabled`, type `boolean`, value `true`, category `operations`, label and description as in AC-2.
- The existing row `delivery_arrive_radius_meters` keeps its key, type, value and constraints (50 to 2000); only its label and description change (AC-10).
- No change to `Ride`, `Driver` or the stop schema. `deliveryStops[].arriveLocation` already exists and is already optional.

**State transitions**: unchanged. Each check runs after the existing status checks and before any write, so a refused tap leaves the ride, the rider's seat and the stop as they were.

**API surface** (only behaviour changes; no new endpoints):
| Endpoint | Method | Key inputs | Key outputs | Auth | Key errors |
|---|---|---|---|---|---|
| /rides/:rideId/arrived | POST | path rideId | updated ride | driver bearer | 409 `not_at_location` (new); existing 400 too early (now skipped when off) |
| /rides/:rideId/passengers/:passengerId/arrived | POST | path ids | updated ride | driver bearer | 409 `not_at_location` (new); 400 too early (skipped when off) |
| /rides/:rideId/passengers/:passengerId/arriving-dropoff | POST | path ids | updated ride | driver bearer | 409 `not_at_location` (new) |
| /deliveries/:rideId/stops/:stopId/arrive | POST | path ids | stops | driver bearer | 409 `not_at_stop` (unchanged; skipped when off) |
| /rides/:rideId/start | POST | path rideId, otp | updated ride | driver bearer | 400 too early (skipped when off) |
| /admin config update (existing) | PUT | key, value | config | admin | unchanged |

**Value sourcing**:
| Action | Value produced / displayed | Source |
|---|---|---|
| any arrival | whether checks apply | `SystemConfig` `arrival_checks_enabled`, read through `configService.getValue(key, true)` once per request |
| any arrival | driver's position and its age | `Driver.currentLocation.coordinates` `[lng, lat]` and `currentLocation.updatedAt`, written by `driverSchema.methods.updateLocation` |
| any arrival | "fresh" cut off | 2 minutes, the constant `FRESH_LOCATION_MS` moved from `deliveryStop.service.js` into the shared helper |
| any arrival | radius in metres | `SystemConfig` `delivery_arrive_radius_meters`, fallback 300 |
| ride Arrived | target point | `ride.pickup.coordinates.coordinates` `[lng, lat]` |
| shared pickup Arrived | target point | `passenger.pickup.coordinates.coordinates` of the seat in `ride.passengers` |
| shared drop off Arrived | target point | `passenger.dropoff.coordinates.coordinates` of that seat |
| multi stop Arrive | target point | `stop.location.coordinates.coordinates` (unchanged) |
| any arrival | distance | `calculateHaversineDistance` from `maps.service.js` (already used by spec 0007) |
| refusal | message and code | constants in the helper: pickup message, drop off message, code `not_at_location`; multi stop keeps `NOT_HERE_MESSAGE` and `not_at_stop` |
| multi stop Arrive, checks off | `arriveLocation` | driver's current coordinates when present, else omitted (same rule as the existing `driverPoint` helper) |
| too early rule | minutes before pickup | unchanged `EARLIEST_ARRIVAL_MINUTES` (30) and `ride.scheduledTime`; skipped when the switch is off |
| app refusal text | what the driver reads | the notifier's `errorMessage` (the server message from `ApiService`), passed through `plainServerMessage(…, 'Action failed. Please try again.')` |

**Key invariants**:
- With the switch on, no arrival writes anything unless the driver's location is fresh and within the radius of that arrival's own point.
- The switch fails closed to "on": a missing row, a read error or an unknown value enforces the checks.
- The too early rule and the location check share one switch; there is no state where one is off and the other on.
- Order inside each handler: ownership, status and seat checks first (existing), then too early (existing), then location (new), then the write.

**Security model**: unchanged. Only the ride's own driver can call these endpoints (existing `ride.driver` check). Only an admin can change the switch (existing admin config route). The refusal message reveals nothing about the rider's exact location beyond "you're not at the pickup".

**Configuration required**: no new environment variables. One new `SystemConfig` row, seeded on server start.

**Critical test scenarios** (drup-api regression tests unless stated):
- Happy path: switch on, driver location fresh and 100 m from the pickup, `POST /arrived` moves the ride to `driver_arriving`, verifies **AC-3**.
- Far away: switch on, driver 2 km away, 409 `not_at_location` with the pickup message, ride still `matched`, verifies **AC-3**.
- Stale: switch on, driver at the pickup but location 3 minutes old, 409, verifies **AC-3**.
- Shared: switch on, driver near rider A's pickup but tapping rider B's, 409; near B's, success; drop off the same against B's drop off with the drop off message, verifies **AC-4**, **AC-5**.
- Multi stop unchanged: existing spec 0007 Arrive tests still pass with the switch on, verifies **AC-6**.
- Switch off: driver with no location at all, all four arrivals succeed; the multi stop stop has no `arriveLocation`, verifies **AC-7**.
- Too early: scheduled ride 3 hours ahead, switch on, `/arrived` and `/start` refuse as today; switch off, both succeed, verifies **AC-8**.
- Fallback: delete the switch row, far away driver is refused, verifies **AC-9**.
- Admin change: set the switch off through `setValue`, the next tap succeeds without waiting for the cache, verifies **AC-9**.
- Label sync: a database seeded with the old radius label and value 500 gets the new label and description on `seedDefaults`, value stays 500, verifies **AC-10**.
- Call defaults: fresh database, `GET /config/app` returns `audioCalls: true`, `groupCalls: true`, verifies **AC-1**.
- App (widget or notifier test): a refused ride Arrived shows "You need to be at the pickup to tap Arrived. Check your location is on."; a refusal with a code like message shows the fallback, verifies **AC-11**.

## Build plan

Tracer Bullet (from `AGENTS.md`): the first slice runs one arrival end to end, server rule, switch and app message, then the rest thicken it.

**Slice 1: one arrival, end to end**
1. Add the `arrival_checks_enabled` default row to `getDefaultConfigs` in `src/admin/services/systemConfig.service.js`, satisfies **AC-2**.
2. Add a shared helper (for example `src/services/arrivalCheck.service.js`): `arrivalChecksOn()` reads the switch with fallback `true`; `assertDriverAt(driverId, [lng, lat], { message, code })` loads `Driver.currentLocation`, applies the 2 minute rule and the radius, and throws `ApiError.conflict(message, { code })`. Move `FRESH_LOCATION_MS` there, satisfies **AC-3**, **AC-9**.
3. In `driverArrived`: read the switch once; when on, run `assertNotTooEarly` then `assertDriverAt` against `ride.pickup`; when off, skip both, satisfies **AC-3**, **AC-7**, **AC-8**.
4. In the driver app, show the server's words on a refused ride Arrived: `_handleResult` (and the notifier path it reads) uses `plainServerMessage(errorMessage, 'Action failed. Please try again.')` instead of the fixed text, satisfies **AC-11**.
5. Regression tests for this slice (happy, far, stale, switch off, fallback, admin change) and an app test for the message, satisfies **AC-3**, **AC-7**, **AC-9**, **AC-11**.

**Slice 2: shared rides and Start**
6. `arrivedAtPassengerPickup` and `arrivedAtPassengerDropoff` use the switch and `assertDriverAt` against the seat's pickup and drop off, with their messages, satisfies **AC-4**, **AC-5**, **AC-7**.
7. `startRide` skips `assertNotTooEarly` when the switch is off; shared pickup does the same, satisfies **AC-8**.
8. The shared ride action handler in `driver_ride_detail_screen.dart` shows the server's words the same way as step 4, satisfies **AC-11**.
9. Regression tests for shared pickup, shared drop off and the too early skip, satisfies **AC-4**, **AC-5**, **AC-8**.

**Slice 3: multi stop, radius label, call defaults**
10. `arriveAtStop` calls `assertDriverAt` with its existing message and code when the switch is on; when off it skips the check and stores `arriveLocation` only if the driver has a location, satisfies **AC-6**, **AC-7**.
11. Update the radius row's label and description, and make `seedDefaults` refresh `label` and `description` on existing rows from code (never `value`, `type`, `constraints` or `category`), satisfies **AC-10**.
12. Tests: multi stop with the switch off and no location, label sync keeps the value, call defaults on a fresh database, satisfies **AC-1**, **AC-6**, **AC-7**, **AC-10**.

## Consequences

**Positive**:
- "Your driver has arrived" now means the driver is at the pickup on every ride type.
- A whole ride, scheduled or not, can be tested from an emulator by flipping one admin toggle.
- Drivers finally see why Arrived failed, which also fixes the hidden "too early" message.

**Negative / tradeoffs**:
- Live drivers on normal and shared rides meet a new rule as soon as the server deploys. A driver whose app hasn't sent a location in the last 2 minutes is refused even when parked at the pickup. Watch refusals after release; the switch is the instant way back.
- The switch is one global toggle. Turning it off on the live server for a test turns it off for every real driver until someone turns it back on. The label says "for testing only", and nothing else guards it (your choice).
- `seedDefaults` now rewrites labels and descriptions on start. Any label an admin changed by hand in the database (there is no admin screen for that today) is overwritten.

**Neutral**:
- The config cache is per server process and lasts 5 minutes; a save clears it only on the server that handled the save. If drup-api ever runs more than one instance, other instances follow within 5 minutes.
- The spec 0010 phone check runs on emulators that are not at any pickup: turn the switch off on your local server first.
- The app fix (AC-11) is Dart only, so it ships as a Shorebird patch; the server rule works without it, drivers just see the old generic message until the patch lands.
- The stop wait before a driver can fail a multi stop stop (`delivery_stop_wait_minutes`) is not part of this switch.

## Migration plan

**Strategy**: feature flagged, by the new switch itself.
**Phases**:
1. Deploy drup-api. The switch seeds as on, so the checks apply at once to every arrival.
2. Ship the app message fix as a Shorebird patch (before or with the server deploy if you can, so drivers see the reason from day one).
**Rollback**: turn "Arrival checks" off on the admin Config page (instant, no deploy), or revert the server commit.
**Risks**: drivers with stale locations get refused; check how often the driver app sends location between accept and arrival before the live deploy.

## Follow-up

- [ ] Before the live deploy, confirm how often the driver app sends its location while heading to a pickup (screen on and screen off), so the 2 minute rule doesn't refuse real drivers.
- [ ] If pickups prove to need a different distance than delivery stops, add a separate ride radius key later (no migration needed).
