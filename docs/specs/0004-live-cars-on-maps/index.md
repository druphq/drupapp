# 0004. Live cars and riders on the maps

**Date**: 2026-12-20
**Status**: Proposed

## Summary

Riders will see nearby free drivers as small cars on the home map, and their own driver as a car that moves and turns during the trip. Drivers will see the rider as a person icon at the rider's live phone location while heading to pickup, so they can find them. Everything moves live over the socket connection the app already has. No locations are saved; they only pass through the server.

## Requirements

**User stories**:
- As a rider, I want to see cars near me before I book, so I know a ride is likely.
- As a rider, I want to watch my driver's car move toward me, so I know when to be ready.
- As a driver, I want to see where my rider is standing right now, so I can pick them up without calling.

**Acceptance criteria**:
- **AC-1**: On the rider home map, online drivers who are not on a trip and are within 5 km of the rider show as top view car icons, at most 15, nearest first. No name, plate, or driver id is shown or sent to the rider app.
- **AC-2**: A nearby car moves on the rider home map within 3 seconds of that driver's location update, turned to the driver's heading. A driver who goes offline, starts a trip, or sends no update for 2 minutes disappears from every rider map within 3 seconds of that event (or of the 2 minute mark).
- **AC-3**: The rider's own assigned driver shows as the same top view car (not the blue pin) on the tracking and ride status screens, moving and turning with each `driver:location` event.
- **AC-4**: From the moment a driver is assigned (ride `matched` or `driver_arriving`) until the trip starts, the rider app sends its location every 10 seconds while the app is open, and the driver's map shows the rider as a person icon at that spot. It stops the moment the ride is `in_progress`, `completed`, or `cancelled`, or the app goes to the background.
- **AC-5**: If the rider has location off or denied, or no rider update has arrived for 60 seconds, the driver's map shows the booked pickup point with the person icon and the line "Showing pickup point" instead.
- **AC-6**: The server forwards a rider's live location only to the driver of that ride, and only while the ride is `matched` or `driver_arriving`. Anything else is dropped. Rider live locations are never stored.
- **AC-7**: On a shared trip, the driver sees one person icon per passenger who is sharing location, each labelled with the passenger's first name.
- **AC-8**: When the rider leaves the home map or the app goes to the background, it stops listening for nearby cars, and the server stops sending them.

## Decision

**Chosen option**: Option 2: Area rooms on the existing socket server.

Each driver location update (the REST call the driver app already makes) is also broadcast to a socket room named after the area the driver is in. Rider apps on the home map join the rooms for their own area and the 8 areas around it, and get a starting list once. The rider's live location reuses the `user:location:update` socket event the server already relays, now sent by the app and limited to the right ride statuses.

## Feature design

**Data model sketch**:
- No new database collections or fields. Live positions live only in memory on the socket server.
- In memory (socket server): `nearbyCells: Map<cellKey, Set<socketId>>`, handled by Socket.IO rooms named `area:<geohash5>`.
- Each driver gets an anonymous car id for the rider apps: `carId = HMAC_SHA256(CAR_ID_SECRET, driverId + today's date)`, first 12 hex characters. It stays the same all day (so cars animate smoothly) and changes daily (so riders can't follow a driver across days).

**Area cells**: geohash at 5 characters (about 4.9 km by 4.9 km near Lagos). A rider joins their own cell plus its 8 neighbours, which always covers a 5 km radius. The server still filters to 5 km and 15 cars for the starting list; live updates from the 9 cells may briefly show a car slightly past 5 km, which the app hides by distance on its side.

**Events and endpoints**:

| Surface | Direction | Payload | Auth | Notes |
|---|---|---|---|---|
| `PATCH /api/v1/drivers/location` (exists) | driver app to server | `latitude, longitude, heading?, speed?` | driver bearer | Now also emits `nearby:car` to the driver's area room when the driver is online, `status: active`, `isOnRide: false`, and has no ride that is `driver_arriving` or `in_progress`; emits `nearby:car:gone` when the driver leaves a cell |
| `nearby:watch` (new socket event) | rider app to server | `{ latitude, longitude }` | rider socket | Joins the 9 area rooms (leaving old ones), replies `nearby:cars` with up to 15 cars within 5 km. Sent on home open and when the rider moves more than 500 m |
| `nearby:unwatch` (new) | rider app to server | none | rider socket | Leaves all area rooms (AC-8) |
| `nearby:cars` (new) | server to one rider | `{ cars: [{ carId, latitude, longitude, heading }] }` | | Starting list, nearest first |
| `nearby:car` (new) | server to area room | `{ carId, latitude, longitude, heading, at }` | | One car moved |
| `nearby:car:gone` (new) | server to area room | `{ carId }` | | Driver went offline, set off for a pickup (`driver_arriving`), started a trip, or left the cell |
| `driver:location` (exists) | server to ride room | as today | | App now draws it as the car |
| `user:location:update` (exists) | rider app to server | `{ rideId, latitude, longitude }` | rider socket, in ride room | Server now also checks the ride status is `matched` or `driver_arriving`, else drops it (AC-6) |
| `user:location` (exists) | server to ride room | `{ userId, firstName, location }` | | Adds `firstName` for shared trips (AC-7). The driver app draws the person icon |

**Value sourcing**:

| Action | Value | Source |
|---|---|---|
| Starting nearby list | which drivers | `Driver` with `isOnline: true`, `isOnRide: false`, `status: active`, `currentLocation` within 5 km (existing `Driver.findNearbyAvailable`), plus `currentLocation.updatedAt` within 2 minutes |
| Starting nearby list | rider position | `nearby:watch` payload (rider phone GPS) |
| Car on map | position, heading | driver's `PATCH /drivers/location` body; heading missing means the app keeps the last heading, or works it out from the last two positions |
| Car on map | car id | `HMAC_SHA256(CAR_ID_SECRET, driverId + Lagos date)` |
| Car removal | offline or trip start | existing `driver:status:offline`, the REST online toggle, and the `driver_arriving` and ride start paths emit `nearby:car:gone`; accepting a scheduled ride for later does not, since the driver is still free now |
| Car removal | stale | rider app drops any car with no update for 2 minutes; the server sweep every 60 s emits `nearby:car:gone` for drivers whose last update is over 2 minutes old |
| Rider person icon | position | `user:location` event; fallback is `ride.pickup.coordinates` (AC-5) |
| Rider person icon | label | `User.firstName`, added by the server to `user:location` |
| Rider sharing window | when to send | ride `status` from the rider app's ride state (`matched`, `driver_arriving`) plus app foreground state |

**Key invariants**:
- A rider app never receives a driver id, name, plate, or phone for a nearby car.
- A rider live location goes only to its own ride's room, and only while the ride is `matched` or `driver_arriving`.
- No live position (driver nearby feed or rider) is written to the database by this feature. Driver location storage stays as it is today.
- Car and person icons are drawn above the pickup and drop off pins.

**Security model**:
- Nearby feed: any signed in rider socket may watch; positions are anonymous (daily rotating car id). Rate limit `nearby:watch` to 1 per 5 seconds per socket.
- Rider live location: only the ride's own rider may send it (existing `inRideRoom` check plus the new status check); only members of that ride's room receive it.
- Compliance: rider location is personal data under the Nigeria Data Protection Act. It is used only for pickup, never stored, and stops at pickup. The privacy policy should say riders' live location is shared with their driver until pickup.

**Configuration required**:
- `CAR_ID_SECRET`: secret for the daily anonymous car ids (drup-api). Any random 32 byte value.

**App design notes** (UI):
- Car icon: a top view car, about 40 by 40 logical pixels, drawn with a soft shadow, rotated to `heading` (marker `rotation`, `flat: true`, anchor in the centre). Animate between positions over 1 second with ease out, or jump without animation when reduced motion is on.
- Person icon: a round avatar style pin in the accent colour with a white outline, same size class.
- Assets: you add `assets/icons/car_top.png` and `assets/icons/rider_pin.png` at 1x, 2x and 3x. Until they exist, the build uses the default markers so nothing breaks.
- Rider home: cars show under the "Where to?" sheet area; no list or count text.
- Driver map: when showing the fallback, a small chip "Showing pickup point" above the bottom sheet.

**Critical test scenarios**:
- Happy path: a driver goes online 2 km from a rider on the home map; the rider sees a car appear, move, and turn as the driver sends updates, verifies **AC-1**, **AC-2**.
- Failure case: the driver's app dies with no offline event; the car disappears after 2 minutes, verifies **AC-2**.
- Privacy: a rider app's socket never gets a payload with `driverId`, name, or plate for a nearby car, verifies **AC-1**.
- Rider sharing: a rider sends `user:location:update` for a ride that is `in_progress`, or for someone else's ride; nothing reaches the driver, verifies **AC-6**.
- Fallback: a rider with location denied; the driver sees the pickup point and the "Showing pickup point" chip, verifies **AC-5**.
- Shared trip: two passengers sharing; the driver sees two labelled person icons, verifies **AC-7**.

## Build plan

Tracer bullet order (no approach is recorded for this project, so this assumes thin end to end slices first):

1. drup-api: add the geohash helper (`ngeohash`, a small proven package) and `CAR_ID_SECRET` config; emit `nearby:car` from `driverService.updateLocation` for free, active, online drivers, satisfies **AC-1**, **AC-2**
2. drup-api: add `nearby:watch` / `nearby:unwatch` socket handlers, the starting `nearby:cars` list query, and the rate limit, satisfies **AC-1**, **AC-8**
3. drup-api: emit `nearby:car:gone` on offline, `driver_arriving`, ride start, and cell change, plus the 60 second stale sweep, satisfies **AC-2**
4. App: a `NearbyCarsNotifier` that watches on home open, unwatches on leave and background, keeps a `carId` map, drops stale cars, and filters to 5 km and 15; draw them on the home map, satisfies **AC-1**, **AC-2**, **AC-8**
5. App: the rotating, animating car marker (shared helper in `MapHelper`, reduced motion aware) used on home, tracking, and ride status screens, satisfies **AC-2**, **AC-3**
6. drup-api: gate `user:location:update` to `matched` / `driver_arriving` and add `firstName` to `user:location`, satisfies **AC-6**, **AC-7**
7. App (rider): send `user:location:update` every 10 seconds while assigned and in the foreground; stop on trip start, end, cancel, or background, satisfies **AC-4**
8. App (driver): listen for `user:location`, draw person icons per passenger, fall back to the pickup point with the chip after 60 seconds or when none arrive, satisfies **AC-4**, **AC-5**, **AC-7**
9. Tests: server socket tests for the nearby feed, privacy, staleness, and status gate; app widget and notifier tests for the markers and fallback, satisfies **AC-1** to **AC-8**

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
- [ ] Update the privacy policy to say the rider's live location is shared with their driver until pickup.
- [ ] If drup-api is scaled to more than one server, add a shared Socket.IO adapter before or with that change.

## Rationale

Reasoning and options: see [rationale.md](rationale.md).
