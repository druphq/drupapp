# 0004. Live cars and riders on the maps

**Date**: 2026-12-20 (updated 2026-12-20: when a ride counts as happening now; updated 2026-12-22: the pickup point chip is tappable)
**Status**: In Progress

## Summary

Riders will see nearby free drivers as small cars on the home map, and their own driver as a car that moves and turns during the trip. Drivers will see the rider as a person icon at the rider's live phone location while heading to pickup, so they can find them. Everything moves live over the socket connection the app already has. No locations are saved; they only pass through the server.

## Requirements

**User stories**:
- As a rider, I want to see cars near me before I book, so I know a ride is likely.
- As a rider, I want to watch my driver's car move toward me, so I know when to be ready.
- As a driver, I want to see where my rider is standing right now, so I can pick them up without calling.

**Acceptance criteria**:
- **AC-1**: On the rider home map, online drivers who are not on a trip and are within 5 km of the rider show as top view car icons, at most 15, nearest first. No name, plate, or driver id is shown or sent to the rider app.
- **AC-2**: A nearby car moves on the rider home map within 3 seconds of that driver's location update, turned to the driver's heading. A driver who goes offline, starts a trip, or sends no update for 2 minutes disappears from every rider map within 3 seconds of that event (or of the 2 minute mark). So does a driver with an accepted ride due within 1 hour (status `matched`, pickup time no more than 1 hour away, the server's existing `CURRENT_RIDE_WINDOW_MS`): within 3 seconds of accepting it if it is already that close, or on their first location update once it comes within the hour. A ride accepted for later than that keeps the car showing.
- **AC-3**: The rider's own assigned driver shows as the same top view car (not the blue pin) on the tracking and ride status screens, moving and turning with each `driver:location` event.
- **AC-4**: From 30 minutes before the pickup time (ride `matched` with pickup no more than 30 minutes away, or `driver_arriving` at any time) until the trip starts, the rider app sends its location every 10 seconds while the app is open, and the driver's map shows the rider as a person icon at that spot. Sharing starts by itself when the 30 minute mark passes, and picks up again after the rider closes and reopens the app. It stops the moment the ride is `in_progress`, `completed`, or `cancelled`, or the app goes to the background. A ride matched for later than 30 minutes from now shares nothing.
- **AC-5**: If the rider has location off or denied, or no rider update has arrived for 60 seconds, the driver's map shows the booked pickup point with the person icon and the line "Showing pickup point" instead. Tapping that line moves the driver's map to the pickup point (spec 0006, AC-7 covers how this pauses the follow camera).
- **AC-6**: The server forwards a rider's live location only to the driver of that ride, and only while the ride is `driver_arriving`, or `matched` with pickup no more than 30 minutes away. Anything else is dropped. Rider live locations are never stored.
- **AC-7**: On a shared trip, the driver sees one person icon per passenger who is sharing location, each labelled with the passenger's first name.
- **AC-8**: When the rider leaves the home map or the app goes to the background, it stops listening for nearby cars, and the server stops sending them.

## Decision

**Chosen option**: Option 2: Area rooms on the existing socket server.

Each driver location update (the REST call the driver app already makes) is also broadcast to a socket room named after the area the driver is in. Rider apps on the home map join the rooms for their own area and the 8 areas around it, and get a starting list once. The rider's live location reuses the `user:location:update` socket event the server already relays, now sent by the app, limited to the right ride statuses, and sent to the ride's driver alone (their `driver:<driverId>` room) rather than the whole ride room, because on a shared trip the other passengers are in that room too.

## Feature design

**Data model sketch**:
- No new database collections or fields. Live positions live only in memory on the socket server.
- In memory (socket server): `nearbyCells: Map<cellKey, Set<socketId>>`, handled by Socket.IO rooms named `area:<geohash5>`.
- Each driver gets an anonymous car id for the rider apps: `carId = HMAC_SHA256(CAR_ID_SECRET, driverId + today's date)`, first 12 hex characters. It stays the same all day (so cars animate smoothly) and changes daily (so riders can't follow a driver across days).

**Area cells**: geohash at 5 characters (about 4.9 km by 4.9 km near Lagos). A rider joins their own cell plus its 8 neighbours, which always covers a 5 km radius. The server still filters to 5 km and 15 cars for the starting list; live updates from the 9 cells may briefly show a car slightly past 5 km, which the app hides by distance on its side.

**Events and endpoints**:

| Surface | Direction | Payload | Auth | Notes |
|---|---|---|---|---|
| `PATCH /api/v1/drivers/location` (exists) | driver app to server | `latitude, longitude, heading?, speed?` | driver bearer | Now also emits `nearby:car` to the driver's area room when the driver is online, `status: active`, `isOnRide: false`, and has no ride that is `driver_arriving` or `in_progress`, nor a `matched` ride due within 1 hour (`CURRENT_RIDE_WINDOW_MS`); emits `nearby:car:gone` when the driver leaves a cell, or when that check turns them busy |
| `nearby:watch` (new socket event) | rider app to server | `{ latitude, longitude }` | rider socket | Joins the 9 area rooms (leaving old ones), replies `nearby:cars` with up to 15 cars within 5 km. Sent on home open and when the rider moves more than 500 m |
| `nearby:unwatch` (new) | rider app to server | none | rider socket | Leaves all area rooms (AC-8) |
| `nearby:cars` (new) | server to one rider | `{ cars: [{ carId, latitude, longitude, heading }] }` | | Starting list, nearest first |
| `nearby:car` (new) | server to area room | `{ carId, latitude, longitude, heading, at }` | | One car moved |
| `nearby:car:gone` (new) | server to area room | `{ carId }` | | Driver went offline, accepted a ride due within 1 hour (or one came within the hour), arrived for a pickup (`driver_arriving`), started a trip, or left the cell |
| `driver:location` (exists) | server to ride room | as today | | App now draws it as the car |
| `user:location:update` (exists) | rider app to server | `{ rideId, latitude, longitude }` | rider socket, in ride room | Server now also checks the ride is `driver_arriving`, or `matched` with `scheduledTime` no more than 30 minutes away, else drops it (AC-6) |
| `user:location` (exists) | server to that ride's driver room (`driver:<ride.driver>`), not the ride room | `{ rideId, userId, firstName, location }` | | Adds `firstName` for shared trips (AC-7) and `rideId`, so the driver app can match the spot to its active trip (a joining passenger sends from their own ride, listed in the host ride's `sharedWith` / `passengers[].ride`). The driver app draws the person icon |

**Value sourcing**:

| Action | Value | Source |
|---|---|---|
| Starting nearby list | which drivers | `Driver` with `isOnline: true`, `isOnRide: false`, `status: active`, `currentLocation` within 5 km (existing `Driver.findNearbyAvailable`), plus `currentLocation.updatedAt` within 2 minutes, minus drivers with a `driver_arriving` or `in_progress` ride or a `matched` ride whose `scheduledTime` is within `CURRENT_RIDE_WINDOW_MS` |
| Starting nearby list | rider position | `nearby:watch` payload (rider phone GPS) |
| Car on map | position, heading | driver's `PATCH /drivers/location` body; heading missing means the app keeps the last heading, or works it out from the last two positions |
| Car on map | car id | `HMAC_SHA256(CAR_ID_SECRET, driverId + Lagos date)` |
| Car removal | offline or trip start | existing `driver:status:offline`, the REST online toggle, and the `driver_arriving` and ride start paths emit `nearby:car:gone` |
| Car removal | accepted ride due soon | `acceptRide` emits `nearby:car:gone` when the accepted ride's `scheduledTime` is within `CURRENT_RIDE_WINDOW_MS` (1 hour), whatever `ride.isScheduled` says (every app booking is scheduled, so `isScheduled` cannot tell now from later). A ride further out keeps the car; the driver's location update path checks the same rule, so the car leaves on the first update after the ride comes within the hour |
| Car removal | stale | rider app drops any car with no update for 2 minutes; the server sweep every 60 s emits `nearby:car:gone` for drivers whose last update is over 2 minutes old |
| Rider person icon | position | `user:location` event whose `rideId` is the driver's active ride or one of its joiner rides; fallback is `ride.pickup.coordinates` (AC-5) |
| Rider person icon | label | `User.firstName`, added by the server to `user:location` |
| Rider sharing window | when to send | from the rider app's booked ride: `status` `driver_arriving`, or `matched` with `scheduledTime` no more than 30 minutes away (the same 30 minutes as `EARLIEST_ARRIVAL_MINUTES`, when a driver may first tap Arrived), plus app foreground state. The sharer checks the time on every 10 second tick, so it starts by itself when the window opens |
| Rider sharing window | which ride, after a relaunch | `GET /rides/active` on rider session start, kept only if it is happening now (`driver_arriving`, `in_progress`, or `matched` within `CURRENT_RIDE_WINDOW_MS`); the 30 minute check above then decides whether to send |

**Key invariants**:
- A rider app never receives a driver id, name, plate, or phone for a nearby car.
- A rider live location goes only to the driver of its own ride (the `driver:<ride.driver>` room), never to the ride room or another passenger, and only from 30 minutes before pickup (or once `driver_arriving`) until the trip starts.
- A car shown to riders is a driver who could take a ride now: anyone the server counts as busy (the same 1 hour rule as its driver busy check) is not shown.
- No live position (driver nearby feed or rider) is written to the database by this feature. Driver location storage stays as it is today.
- Car and person icons are drawn above the pickup and drop off pins.

**Security model**:
- Nearby feed: any signed in rider socket may watch; positions are anonymous (daily rotating car id). Rate limit `nearby:watch` to 1 per 5 seconds per socket.
- Rider live location: only the ride's own rider may send it (existing `inRideRoom` check plus the new status check); only that ride's driver receives it, through their own `driver:<driverId>` room. Other passengers on a shared trip never receive it.
- Compliance: rider location is personal data under the Nigeria Data Protection Act. It is used only for pickup, shared from 30 minutes before the pickup time, never stored, and stops at pickup. The privacy policy should say riders' live location is shared with their driver from 30 minutes before pickup until pickup.

**Configuration required**:
- `CAR_ID_SECRET`: secret for the daily anonymous car ids (drup-api). Any random 32 byte value.

**App design notes** (UI):
- Car icon: a top view car, about 40 by 40 logical pixels, drawn with a soft shadow, rotated to `heading` (marker `rotation`, `flat: true`, anchor in the centre). Animate between positions over 1 second with ease out, or jump without animation when reduced motion is on.
- Person icon: a round avatar style pin in the accent colour with a white outline, same size class.
- Assets: you add `assets/icons/car_top.png` and `assets/icons/rider_pin.png` at 1x, 2x and 3x. Until they exist, the build uses the default markers so nothing breaks.
- Rider home: cars show under the "Where to?" sheet area; no list or count text.
- Driver map: when showing the fallback, a small chip "Showing pickup point" above the bottom sheet. It is a button: a minimum height of 48 enforced in the layout, a ripple and a slight shrink (to 97%, under 100 ms, none with Reduce Motion) on press, and a screen reader hint "Moves the map to the pickup point".

**Critical test scenarios**:
- Happy path: a driver goes online 2 km from a rider on the home map; the rider sees a car appear, move, and turn as the driver sends updates, verifies **AC-1**, **AC-2**.
- Failure case: the driver's app dies with no offline event; the car disappears after 2 minutes, verifies **AC-2**.
- Privacy: a rider app's socket never gets a payload with `driverId`, name, or plate for a nearby car, verifies **AC-1**.
- Rider sharing: a rider sends `user:location:update` for a ride that is `in_progress`, or for someone else's ride; nothing reaches the driver, verifies **AC-6**.
- Shared trip privacy: one passenger shares location; only the driver's room gets `user:location`, the other passenger's socket gets nothing, verifies **AC-6**.
- Fallback: a rider with location denied; the driver sees the pickup point and the "Showing pickup point" chip; tapping the chip moves the map to the pickup point, verifies **AC-5**.
- Shared trip: two passengers sharing; the driver sees two labelled person icons, verifies **AC-7**.
- Accepted soon: a driver accepts a ride due in 10 minutes; their car leaves rider maps within 3 seconds. A ride due in 5 hours keeps the car, verifies **AC-2**.
- Matched for later: a ride matched for 3 hours from now; the rider app sends nothing and the server drops a forced `user:location:update`. At 30 minutes before pickup sharing starts on its own, verifies **AC-4**, **AC-6**.
- Reopen: the rider closes and reopens the app while the driver is `driver_arriving`; sharing picks up again, verifies **AC-4**.

## Build plan

Tracer bullet order (no approach is recorded for this project, so this assumes thin end to end slices first):

1. [x] drup-api: add the geohash helper (`ngeohash`, a small proven package) and `CAR_ID_SECRET` config; emit `nearby:car` from `driverService.updateLocation` for free, active, online drivers, satisfies **AC-1**, **AC-2**
2. [x] drup-api: add `nearby:watch` / `nearby:unwatch` socket handlers, the starting `nearby:cars` list query, and the rate limit, satisfies **AC-1**, **AC-8**
3. [x] drup-api: emit `nearby:car:gone` on offline, `driver_arriving`, ride start, and cell change, plus the 60 second stale sweep, satisfies **AC-2**
4. [x] App: a `NearbyCarsNotifier` that watches on home open, unwatches on leave and background, keeps a `carId` map, drops stale cars, and filters to 5 km and 15; draw them on the home map, satisfies **AC-1**, **AC-2**, **AC-8**
5. [x] App: the rotating, animating car marker (shared helper in `MapHelper`, reduced motion aware) used on home, tracking, and ride status screens, satisfies **AC-2**, **AC-3**
6. [x] drup-api: gate `user:location:update` to `matched` / `driver_arriving` and add `firstName` to `user:location`, satisfies **AC-6**, **AC-7**
7. [x] App (rider): send `user:location:update` every 10 seconds while assigned and in the foreground; stop on trip start, end, cancel, or background, satisfies **AC-4**
8. [x] App (driver): listen for `user:location`, draw person icons per passenger, fall back to the pickup point with the chip after 60 seconds or when none arrive, satisfies **AC-4**, **AC-5**, **AC-7**
9. [x] Tests: server socket tests for the nearby feed, privacy, staleness, and status gate; app widget and notifier tests for the markers and fallback, satisfies **AC-1** to **AC-8**

Added 2026-12-20, after `/check verify` found that every app booking is scheduled and that a ride matched for later would share the rider's spot all day:

10. [ ] drup-api: one "busy now" check for the nearby feed: `driver_arriving` or `in_progress`, or `matched` with `scheduledTime` within `CURRENT_RIDE_WINDOW_MS`. Use it in `isFreeDriver`'s ride lookup, the starting `nearby:cars` query, and `acceptRide` (emit `nearby:car:gone` on accept when the ride is already within the hour, in place of the `!ride.isScheduled` branch), satisfies **AC-1**, **AC-2**
11. [ ] drup-api: tighten the `user:location:update` gate to `driver_arriving`, or `matched` with `scheduledTime` within 30 minutes (a shared `RIDER_SHARE_WINDOW_MS`, equal to `EARLIEST_ARRIVAL_MINUTES`), satisfies **AC-6**
12. [ ] App (rider): `RiderLocationSharer` takes the booked ride's `scheduledTime` and shares only for `driver_arriving`, or `matched` within 30 minutes, checking on each tick so sharing starts when the window opens, satisfies **AC-4**
13. [x] App (rider): restore the current ride on rider session start (`restoreActiveRide`, happening now only), so sharing survives a relaunch, satisfies **AC-4** (built during `/debug`, not yet committed)
14. [ ] Tests: server tests for accept within and outside the hour, the busy check on location updates, and the 30 minute share gate; app tests for the sharer's window and its start on time, satisfies **AC-2**, **AC-4**, **AC-6**

## Consequences

**Positive**:
- Riders see supply before they book, which builds trust; drivers find riders faster, which cuts wait time and calls.
- Reuses the socket server, the driver location call, and the rider location relay that already exist. No new infrastructure.

**Negative / tradeoffs**:
- More socket traffic: every driver update now fans out to riders in that area. Fine on one server; if drup-api ever runs on more than one server, Socket.IO needs a shared adapter (for example the Redis adapter) or riders will miss cars from the other servers.
- Rider phones use a little more battery and data while the home map is open and while waiting for pickup.
- Two new image assets must be made before it looks finished.

**Neutral**:
- Driver location storage and frequency are unchanged (the driver app already sends after every 10 m moved).
- The blue driver pin in `MapHelper.createDriverMarker` is replaced everywhere.

## Follow-up

- [ ] Add `car_top.png` and `rider_pin.png` (1x, 2x, 3x) to `assets/icons/`.
- [ ] Update the privacy policy to say the rider's live location is shared with their driver from 30 minutes before pickup until pickup.
- [ ] Refresh `verify.md` for steps 10 to 14: verify step 6 becomes "accept a ride due within the hour, the car leaves", and add a step for a ride matched hours ahead sharing nothing until 30 minutes before pickup.
- [ ] If drup-api is scaled to more than one server, add a shared Socket.IO adapter before or with that change.

## Rationale

Reasoning and options: see [rationale.md](rationale.md).
