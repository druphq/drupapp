# 0006. Driver route directions on the map

**Date**: 2026-12-20 (updated 2026-12-22: tapping the "Showing pickup point" chip also stops following)
**Status**: In Progress

## Summary

During a job, the driver's map will show the road route from where they are to the next stop: the rider's pickup, the package, or the drop off. The map follows the driver and turns with them, so their car always points up the screen, and the ride card shows the time and distance left. For spoken turn by turn directions, one tap opens Google Maps. The route comes from the Google Routes API call the app already makes, with live traffic, and is fetched only at the start of each leg or when the driver leaves the line. That keeps Google costs low.

## Rationale

Reasoning and options: see [rationale.md](rationale.md).

## Requirements

**User stories**:
- As a driver, I want to see the route to my next stop on the map, so that I don't have to guess the way or copy the address into another app.
- As a driver, I want the map to follow me and turn with me, so that the road ahead is always at the top of the screen.
- As a driver, I want to see how long and how far is left, so that I know when I'll arrive.
- As a driver, I want one tap to open spoken directions in Google Maps, so that I can keep my eyes on the road.

**Acceptance criteria** (the contract):
- **AC-1**: The route shows only for the driver's active job (`activeRide`, the job on the Home ride card), from 30 minutes before its pickup time (`scheduledTime`). A job with no `scheduledTime`, or one already `in_progress`, is in the window at once. When no job is active and the earliest accepted job (in `acceptedRides`) enters its window, the app makes it the active job on its own, the same as tapping it in the accepted rides sheet (`startAcceptedRide`). The app checks the window every 30 seconds while it holds an accepted job, so a parked driver still sees the route on time. The route stays until the job is completed or cancelled. Outside the window the ride card shows only the address, as today.
- **AC-2**: The route leads to the current stop. Before the trip starts (`matched`, `driver_arriving`) that is the booked pickup point (for a delivery, the package pickup), never the rider's live spot. Once the trip is `in_progress` it is the drop off. The rider's live pin from spec 0004 still shows beside the pickup.
- **AC-3**: A shared trip (an active job with a non empty `passengers` list) routes one stop at a time. A passenger whose status is `arrived` is the stop until they are picked up. Otherwise the stop is the nearest passenger waiting for pickup (status `waiting`). Once nobody is waiting or arrived, it is the nearest passenger waiting for drop off (`picked_up` or `arriving_dropoff`). Passengers who are `no_show`, `cancelled` or `dropped_off` are skipped. "Nearest" is the straight line distance from the driver when the leg starts, and it is not recomputed mid leg. An empty `passengers` list follows the single ride rules (AC-2). The app refetches the active job when the server sends `ride:passenger_cancelled` and when the driver comes back to Home from the ride detail screen, so the stop follows the live statuses.
- **AC-4**: The route is drawn as a line from the driver's position to the stop, with the stop marker at its end. The ride card shows the time and distance left: "12 min · 4.3 km to pickup" for a ride, "to the package" for a delivery before pickup, and "to drop off" after. On a shared trip the stop's place name follows, for example "6 min · 1.2 km to pickup · Ariaria Market". Within 50 m of the stop the card shows "You're at the pickup", "You're at the package" or "You're at the drop off" instead.
- **AC-5**: A leg is one stop: it changes when the ride, the stop kind (pickup or drop off), or the passenger changes. The route is fetched from the Google Routes API with live traffic: (a) always when a leg starts, even inside the 30 second limit, with any reply for an older leg thrown away; or (b) when two location fixes in a row are each further from the line than 50 m plus that fix's reported accuracy, at most once every 30 seconds. For this check only, the line includes its access leg: a straight segment from where the driver was when the route was fetched to the route's first point, because Google starts the route on the nearest road. A driver parked away from the road (a compound, a car park) or driving out to the road from there is on the line, so GPS wobble while waiting never refetches; driving off anywhere else still does. A location update alone, on the line, never triggers a fetch. Fetching happens only while the app is in front; when the driver comes back to the app, it fetches once.
- **AC-6**: While a route shows, the map follows the driver with the heading up: it turns so the driver's direction of travel points up, tilts 45 degrees, and zooms to street level (zoom 17). The driver's car icon replaces the blue dot and turns with them. The heading comes from GPS once the driver moves at 2 m/s or faster. Until then, it is the direction of the route's first segment, and when the driver stops it keeps the last heading, so the map doesn't spin. Following replaces Home's own move to the driver's location, the My location button is hidden while following, and the car sits above the ride card (the map keeps its bottom padding).
- **AC-7**: If the driver touches the map and drags or pinches it, following stops and a 48 by 48 "Recenter" button appears. Tapping it resumes following, and so does the start of a new leg (AC-5); nothing turns it back on by itself after a time. Tapping the "Showing pickup point" chip (spec 0004, AC-5) also stops following: the camera moves to the booked pickup point at zoom 17, keeping its tilt and heading, and Recenter appears. If following is already off, the tap still moves the camera and Recenter stays. If the map hasn't loaded yet, the tap does nothing. If the chip then disappears (the rider's live spot comes back, or the trip starts), the camera stays where it is and Recenter stays. Outside a route the tap is a one off camera move: the My location button brings the driver back when their location is known, and a route that starts afterwards takes the camera as usual. The app's own automatic camera moves never stop following. With Reduce Motion on, the camera and the car jump to each new position instead of gliding.
- **AC-8**: The ride card has an "Open in Google Maps" button whenever a stop is set. It opens Google Maps driving directions to the current stop. If the Maps app can't be opened, the same directions open in the browser. Motorcycle drivers get driving directions too.
- **AC-9**: If the route fetch fails (no signal, no reply within 10 seconds, a Google error, or no route found), a dashed straight line is drawn to the stop and the card says "Route unavailable, retrying". The next 30 second check or location update tries again, within the AC-5 limit. The Google Maps button still works.
- **AC-10**: If the driver's location is off or not allowed, no route or follow camera shows, and the card says "Turn on location to see the route". The Google Maps button still works.
- **AC-11**: The rider app is unchanged. Riders keep seeing the driver's car glide toward them (spec 0004), with no route line.

## Decision

**Chosen option**: Option 2: Route line and follow camera in the app, spoken directions handed to Google Maps

The driver's Home map draws a traffic aware route from the Routes API call the app already makes, fetched on leg changes and when the driver goes off route. The camera follows with the heading up, and an "Open in Google Maps" button hands spoken turn by turn directions to the Google Maps app.

## Feature design

**Data model sketch**: no schema change, on the server or in the app's storage.
- `LocationModel` (app, existing) gains three optional fields filled from Geolocator's `Position`: `heading` (degrees), `speed` (m/s) and `accuracy` (m). Today `LocationService.startLocationTracking` keeps only latitude and longitude, so these are dropped.
- `DriverRoute` (app only, in memory): `legKey` (ride id + stop kind + passenger id or none), `stop` (lat, lng, kind `pickup | package | dropoff`, `placeName`), `points` (the decoded line), `fetchedFrom` (the driver's position the line was fetched from, AC-5), `distanceMeters` and `durationSeconds` (from the last fetch), `fetchedAt`, `lineLengthAtFetch` (metres), `offRouteCount` (fixes in a row off the line), `failed` (bool), `following` (bool), `bearing` (degrees).
- Data that already exists: `DriverState.activeRide` and `acceptedRides` (ride maps with `status`, `scheduledTime`, `rideType`, `pickup`, `dropoff` and, for a shared host, `passengers[]` with each passenger's `status`, `pickup` and `dropoff`). Coordinates are read the way the Home card reads them today; GeoJSON `[lng, lat]` arrays must be flipped.

**State transitions** (the driver route, per leg):
- `hidden` (no active job, outside the window, or location off) → `fetching` (a leg starts, or the window opens)
- `fetching` → `shown` (route returned) or `failed` (error or 10 second timeout; dashed line)
- `shown` → `fetching` (two off route fixes in a row, at most once every 30 s; or a new leg, at any time)
- `failed` → `fetching` (the next 30 second check or location update, at most once every 30 s)
- any → `paused` (app in the background: no fetches) → `fetching` (app back in front, once)
- any → `hidden` (job completed or cancelled, or location turned off)

**API surface**: no drup-api change. The app gains one socket listener and makes one external call:
| Endpoint | Method | Key inputs | Key outputs | Auth | Key errors |
|---|---|---|---|---|---|
| socket `ride:passenger_cancelled` (server already sends it to the driver) | server sent | rideId | the app refetches the active job | driver socket | none |
| Google `routes.googleapis.com/directions/v2:computeRoutes` (existing `GoogleMapsService.getDirections`) | POST | origin (driver position), destination (stop), `travelMode: DRIVE`, **`routingPreference: TRAFFIC_AWARE`** (new optional argument; the rider side keeps its current call), **10 second timeout** | `distanceMeters`, `duration`, `polyline.encodedPolyline` (same field mask). The method also returns the raw metres and seconds next to today's `distance` (km) and `duration` (min) keys | the app's existing Google Maps key | non 200, timeout or no routes: `null`, which the app treats as AC-9 |
| Google Maps hand off | launch URL | Android `google.navigation:q=<lat>,<lng>&mode=d`; iOS `comgooglemaps://?daddr=<lat>,<lng>&directionsmode=driving`; fallback `https://www.google.com/maps/dir/?api=1&destination=<lat>,<lng>&travelmode=driving` | opens Maps | none | `launchUrl` returns false or throws: open the browser link. No `canLaunchUrl` probe, so no Android `<queries>` or iOS `LSApplicationQueriesSchemes` change is needed |

**Value sourcing**:
| Action | Value produced / displayed | Source |
|---|---|---|
| Show the route (AC-1) | the window | app constant `driverRouteWindow = 30 min` (mirrors the server's `EARLIEST_ARRIVAL_MINUTES` from spec 0004, which the app can't import). Open when `scheduledTime` is null, or `now >= scheduledTime - 30 min`, or status is `in_progress` |
| Show the route (AC-1) | which job | `DriverState.activeRide`; if null, the accepted ride with the earliest `scheduledTime` whose window is open, made active with `startAcceptedRide` |
| Window check (AC-1, AC-9) | when to check again | a 30 second timer, running while the driver holds an active or accepted job |
| Current stop (AC-2) | stop and kind | `pickup.coordinates` while status is `matched` or `driver_arriving` (kind `package` when `rideType` is `delivery`, else `pickup`); `dropoff.coordinates` when `in_progress` |
| Shared stop (AC-3) | next stop | `activeRide.passengers[]`, using the statuses in AC-3. Nearest = straight line distance from the driver position when the leg starts, kept in `DriverRoute.legKey` until the leg changes |
| Shared stop (AC-3) | live passenger statuses | refetch of the active job on `ride:passenger_cancelled` and on return to Home (the driver taps Picked up or Dropped off on the ride detail screen) |
| Stop place name (AC-4) | "· Ariaria Market" | the stop's `pickup.name` or `dropoff.name` (falls back to `address`). Passenger names aren't used; `passengers[].user` isn't populated in the active job |
| Route line (AC-4) | points | decoded `polyline.encodedPolyline` from the last fetch (`decodePolyline`, existing) |
| Time and distance left (AC-4) | "12 min · 4.3 km" | the last fetch's metres and seconds × (line length still ahead ÷ `lineLengthAtFetch`). Line ahead = the driver projected onto the nearest segment, then the sum of the remaining segment lengths. Distance rounds to 0.1 km; time rounds up to whole minutes, with a minimum of 1 |
| Arrived text (AC-4) | "You're at the pickup" | straight line distance from the driver to the stop under 50 m |
| Off route (AC-5) | off or on | the driver's distance to the nearest segment of the checked line > 50 m + `LocationModel.accuracy` (0 when missing), on two fixes in a row (`offRouteCount`). Checked line = `DriverRoute.fetchedFrom` followed by `points` (the access leg plus the route) |
| Access leg (AC-5) | start of the checked line | `DriverRoute.fetchedFrom`: the driver's position passed to the Routes call that drew the current line. Not used for time and distance left, which stay on `points` |
| Fetch limit (AC-5) | last fetch | `DriverRoute.fetchedAt`; a leg start ignores it |
| Pause (AC-5) | app in front | Flutter app lifecycle (`resumed`) |
| Follow camera (AC-6) | bearing | `LocationModel.heading` when `speed >= 2` m/s; before that, the direction of the route's first segment; when stopped, the last bearing |
| Follow camera (AC-6) | tilt, zoom | constants: tilt 45, zoom 17 |
| Car icon (AC-6) | icon and rotation | `MapHelper.carIcon()` (spec 0004), rotated to the bearing; position glides with `car_motion` unless `prefersLessMotion` |
| Recenter (AC-7) | follow on or off | off when a camera move starts after the driver touched the map (a `Listener` `onPointerDown` on the map, because `onCameraMoveStarted` gives no reason), or when the driver taps the "Showing pickup point" chip while a route shows (`FollowCameraGate.pause(routing:)`); on when Recenter is tapped or a new leg starts (`_onRouteChanged`) |
| Pickup chip tap (AC-7) | where the camera goes | the booked pickup, `ride.pickup.coordinates`, read from `RiderPinsView.pins.first` (while the chip shows, `RiderPins.viewFor` returns exactly that one pin; on a shared trip this is the host ride's pickup, not the route's current stop). Zoom 17; tilt and bearing kept from the current camera (`CameraPosition` built from the last camera position). `moveCamera` when `prefersLessMotion(context)`, else `animateCamera`. No map controller yet: the tap does nothing |
| Reduce Motion (AC-7) | glide or jump | `prefersLessMotion(context)`: `moveCamera` instead of `animateCamera` |
| Google Maps button (AC-8) | destination | the current stop's lat and lng |
| Location state (AC-10) | on or off | the driver Home's existing `_locationAllowed` and the location stream |

**Key invariants**:
- Off route fetches are no more than one every 30 seconds per driver. Only a new leg may fetch inside that limit, and a location update on the line (or on its access leg) never fetches.
- No fetch happens while the app is in the background.
- The route always leads to exactly one stop: the one the job's status and passenger statuses say is next. A reply for an older leg is never drawn.
- The route never shows before the 30 minute window, so nothing about a ride hours ahead is fetched.
- Spoken guidance never runs inside drupapp; it is always the Google Maps app.

**Security model**: no new data leaves the device except what the Routes call already sends Google (two coordinates). The rider's live location is never used as a route destination, so a rider's movements are not sent to Google by this feature. The Google key stays the app's existing restricted key. No personal data is stored.

**Configuration required**: no new variables. The app's existing Google Maps key must have the Routes API enabled (it already does, the rider side uses it). Billing note: traffic aware routing bills at the Routes "Pro" rate (about $10 per 1,000 calls after 5,000 free a month, as checked on 20 Dec 2026).

**Critical test scenarios**:
- Happy path: a ride due in 20 minutes is accepted and made active; the route to the pickup appears with "N min · X km to pickup"; when the trip starts, a new leg fetches at once and the route switches to the drop off. Verifies **AC-1**, **AC-2**, **AC-4**, **AC-5**.
- Far ahead ride: a ride accepted for tomorrow shows no route and makes no Routes call. With the driver parked (no location updates), the 30 second check makes it active and draws the route at 30 minutes before. Verifies **AC-1**.
- No pickup time: a delivery with no `scheduledTime` shows its route to the package at once. Verifies **AC-1**, **AC-4**.
- Off route: one fix 60 m off the line causes no fetch; two in a row cause one; another drift 10 s later waits for the 30 s limit; fixes on the line cause none.
- Parked off the road: a route fetched from 175 m off the road, then fixes wobbling 10 to 20 m around that spot for 10 minutes, cause no fetch; driving straight out to the road causes none; driving 150 m the other way causes one. Verifies **AC-5**.
- Background: after tapping Open in Google Maps, no fetches happen; coming back fetches once. Verifies **AC-5**, **AC-8**.
- Shared trip: the route goes to the nearer waiting rider first, stays on them while `arrived`, then the other, then the nearest drop off. A `ride:passenger_cancelled` moves it to the next stop. Verifies **AC-3**.
- Camera: driving turns the map heading up; stopped at a light, the map doesn't spin; the app's own camera moves keep following; a driver pan shows Recenter; tapping "Showing pickup point" moves the map to the pickup and shows Recenter (and jumps with Reduce Motion); a new leg resumes following; Recenter resumes; Reduce Motion jumps instead of gliding. Verifies **AC-6**, **AC-7**.
- Failure: a Routes call that doesn't answer in 10 s shows the dashed line and "Route unavailable, retrying", then retries on the next check. Verifies **AC-9**.
- Hand off: Open in Google Maps launches the Maps app at the stop; with Maps uninstalled, the browser opens. Verifies **AC-8**.
- Rider app: the rider's trip screen has no route line. Verifies **AC-11**.

## Build plan

Ordered as thin end to end slices (Tracer Bullet, the approach in `drup-api/AGENTS.md`; the app repo records none). Slices 1 to 4 prove the route on a real ride before anything is polished.

1. App: carry `heading`, `speed` and `accuracy` from Geolocator's `Position` through `LocationService.startLocationTracking` into `LocationModel` (optional fields). Give `GoogleMapsService.getDirections` an optional `routingPreference`, a 10 second timeout, and raw metres and seconds in its result (the rider side's keys stay). Satisfies **AC-5**, **AC-6**, **AC-9**.
2. App: a pure `DriverRoutePlanner` (in `lib/features/drivers/`). Given the job, its passengers, the driver position and the time, it returns the stop, its kind, its place name and the leg key, or none, following the window, single and shared rules. Unit test single rides, deliveries (with and without `scheduledTime`), shared trips (every passenger status) and far ahead rides. Satisfies **AC-1**, **AC-2**, **AC-3**.
3. App: the active job rules: a 30 second timer while the driver holds a job, auto making the earliest accepted job active when its window opens and none is active, listening for `ride:passenger_cancelled` (add it to `socket_events.dart`), and refetching the active job then and on return to Home. Satisfies **AC-1**, **AC-3**.
4. App: a driver route notifier. It fetches with `TRAFFIC_AWARE` when a leg starts (ignoring the limit, dropping replies for an older leg), draws the route line and stop marker on the driver Home map, and pauses in the background with one fetch on resume. Satisfies **AC-2**, **AC-4**, **AC-5**.
5. App: the off route check (two fixes in a row beyond 50 m plus accuracy), the 30 second limit, and the failure state (dashed straight line, "Route unavailable, retrying", retry on the next check or update). Unit test the distance to line maths and the limit with a fake clock. Satisfies **AC-5**, **AC-9**.
6. App: the ride card. Time and distance left (projection onto the line), the ride, delivery and shared wording, the "You're at…" text within 50 m, and "Turn on location to see the route". Satisfies **AC-4**, **AC-10**.
7. App: the follow camera:
   - heading up, tilt 45, zoom 17
   - first segment bearing, held below 2 m/s
   - the rotating car icon in place of the blue dot
   - it replaces Home's own move to the driver's location while following, hides the My location button, and keeps the bottom padding
   - Recenter after a driver touch (a `Listener` on the map)
   - `prefersLessMotion` to jump instead of glide

   Satisfies **AC-6**, **AC-7**.
8. App: the "Open in Google Maps" button: `launchUrl` with the Android navigation intent or iOS `comgooglemaps://`, and the browser link when that fails. Satisfies **AC-8**.
9. App: widget tests for the card states, Recenter and the touch rule, plus a check that the rider trip screen is unchanged. Satisfies **AC-4**, **AC-7**, **AC-11**.
10. App: the access leg (added 2026-12-21 after verify). Keep `fetchedFrom` with each fetched line and run the off route check against `fetchedFrom` plus `points`; time and distance left stay on `points`. Unit test the parked, driving out and driving away cases. Satisfies **AC-5**.
11. App: the pickup chip tap (added 2026-12-22). Make the "Showing pickup point" chip tappable; a tap moves the camera to the booked pickup at zoom 17 (tilt and bearing kept, a jump with Reduce Motion, nothing before the map loads) and, while a route shows, pauses following (`FollowCameraGate.pause(routing:)`) so Recenter appears. Unit test `pause` with and without a route in the gate tests. Satisfies **AC-7**.

## Consequences

**Positive**:
- Drivers get the way to every stop without leaving the app, and spoken directions with one tap.
- No server change, no new package (`url_launcher` and `geolocator` are already in the app), and no new Google product.
- Routes stay cheap: a typical trip makes a few calls (each leg plus the odd reroute), not one per location update, and none while the driver is in Google Maps.

**Negative / tradeoffs**:
- No spoken turn by turn inside the app. Drivers who want it switch to Google Maps, and they come back to drupapp to tap Arrived and Start.
- Traffic aware routing costs twice the basic rate. On a busy month past the free 5,000 calls it is about $10 per 1,000.
- The time left is an estimate between fetches (it scales the last answer), so it won't react to a new jam until the next fetch.
- The follow camera uses the GPS heading, which is noisy at low speed. Below 2 m/s it holds still, so a car turning slowly in a car park may lag.
- The Google key is in the app, as it already is for the rider side, so usage can only be capped in the Google Cloud console, not per driver.

**Neutral**:
- Google's service terms add safety requirements for apps used during real time driving. A route line with no spoken guidance is not expressly forbidden, but have someone read section 20.4 of the Maps service terms before launch (see Follow-up).
- The driver Home map gains a "following" mode; outside a job it behaves as today.
- An accepted job now becomes the active job on its own when its 30 minute window opens (if no other is active), where today the driver taps it in the accepted rides sheet. The server's own active ride lookup uses a 1 hour window; the two don't conflict, since the app only promotes inside 30 minutes.

## Follow-up

- [ ] Have someone read the Google Maps Platform service terms section 20.4 (real time driving and the safety requirements) for your Nigeria billing account before launch.
- [ ] Watch the Routes usage in the Google Cloud console for the first month, and set a budget alert.
- [ ] Spec 0004 Follow-up still stands: the privacy policy wording about live location.
- [ ] Motorcycle drivers get car driving routes for now. Consider Google's two wheeler routing for them later, if it covers Nigeria.
- [ ] Later, if drivers ask for it: spoken guidance inside the app through Google's Navigation SDK (still beta for Flutter, priced per destination).
