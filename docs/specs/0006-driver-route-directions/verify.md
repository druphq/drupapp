# Verify: driver route directions · spec 0006 · updated 2026-12-21

> Note 2027-01-01: AC-11 changed meaning. The AC-11 checks below verified the old rule (no route on the rider's map); the rider route (new AC-11 to AC-16) gets its own checks when tasks 12 to 15 are built.

_Steps derived from spec 0006 acceptance criteria. `/check verify` runs these; `/test` locks the durable ones._

Ticked steps were seen on the iOS simulator on 2026-12-21 (local API, seeded test trips in Uyo), by `/develop` and then `/check verify`. Everything else is still to check, and none of it has run on Android yet.

Notes from `/check verify` (2026-12-21):
- Shared trip: checked the nearer rider first, the place name, and moving on to the other rider after a cancel picked up on return to Home. The live `ride:passenger_cancelled` socket path and the `arrived` hold were not exercised.
- Screen reader: checked the spoken labels ("Open in Google Maps", "Recenter the map on you") in the accessibility tree, both 48 points. Not checked with TalkBack or VoiceOver actually running.
- Window: a ride 31 minutes 20 seconds ahead showed no route, then drew its route by itself after the window opened.
- Open in Google Maps on iOS without the Maps app: the browser opened Google's directions link (the iOS browser half of AC-8). The Maps app path and Android are still unchecked.
- Rider app (AC-11): blocked, the seeded rider trip did not load as the rider's active trip.

Notes from the Android run (Samsung S25 Ultra, Android 17, local API over `adb reverse`, 2026-12-21):
- Promotion (AC-1, on the iOS simulator): a job 61 minutes ahead was held as accepted; at 06:37:33 UTC it became the active job by itself and drew its route. The server's own active ride was a different, earlier trip at that moment, and the app kept the job it promoted.
- Shared trip (AC-3, Android): the nearer rider first, then a real `ride:passenger_cancelled` from the server (seat cancelled through the API) moved the route to the other rider with no touch; a rider set to `arrived` took the route back and held it. The drop off phase was not run on a device.
- Background (AC-5, AC-8, Android): 40 s in the Google Maps app made no Routes call; coming back made exactly one (VM service HTTP profile).
- Google Maps app (AC-8, Android): opened `MapsActivity` straight into navigation. Its first run "Welcome to Google Maps navigation" notice was left for the owner to accept. iOS with the Maps app installed: not checked.
- Remove animations (AC-7, Android): Recenter's camera changed about 11% of the map between a 0.2 s frame and a 2.5 s frame with animations on, and 0 pixels with all animation scales at 0.
- TalkBack (AC-7, AC-8, Android): "Open in Google Maps" and "Recenter the map on you" are read and both activate with focus and double tap (135 px, about 51 dp). VoiceOver not run.
- Dashed line (AC-9, Android): with mobile data off, the dashed straight line and "Route unavailable, retrying" showed and the failed call was logged. Retries came every 60 s, not 30 s, and recovery took about 5 minutes after data returned (failed host lookups were cached). Not ticked: the "returns on the next check" part did not hold.
- Location off (AC-10, Android): FAIL. With the phone's Location switched off for 35 s, the route and "9 min · 3.9 km to pickup" stayed; "Turn on location to see the route" never showed. The app only reacts to a missing permission or no position at all.
- Car icon (AC-6, Android): `car_top.png` shows in place of the dot. Turning with movement not checked: the phone could not be moved (fake GPS is overruled by the real GPS on this phone), and the simulator's run predates the asset.
- Off route on a parked phone (AC-5, Android): a driver about 175 m from the road kept refetching on GPS jitter (06:12:27, 06:15:57, 06:25:39), at most once per 30 s. That matches AC-5 as written but costs calls while parked.
- Exact AC-5 counts (iOS simulator, own `flutter run`, VM service HTTP profile, 06:56 to 06:58 UTC): 3 fixes on the line made no call; 1 fix about 100 m off made none; the 2nd off fix in a row made one (06:57:27); 2 more off fixes inside 30 s made none; after the 30 s limit one more (06:58:06). A single 60 km jump made no call until a second off fix followed it.
- Car icon on iOS (own run with the asset): the car replaces the dot. Stopped, two frames 8 s apart were identical (the map does not spin). Not confirmed: the map's rotation (compass) stayed the same on the east and south legs of a simulated drive, so either the simulator's route playback gives no GPS heading or the heading is not reaching the camera. Needs a real drive, or a look at `LocationModel.heading` while driving.
- Rider app (AC-11, Android, rider mode): no route line on the rider's map during a `driver_arriving` trip. Not confirmed: the gliding car, because the rider app showed no trip at all after a restart although `/rides/active` returned it (a spec 0004 restore question, worth `/debug`).

## UI / manual
- [x] Driver online with a matched delivery that has no pickup time → the route line to the package shows at once, and the card says "N min · X km to the package" → AC-1, AC-2, AC-4
- [ ] Accept a ride for tomorrow → no route and no Routes call (watch the network log) → AC-1
- [x] Accept a ride due in 35 minutes, leave the phone parked with no location updates → at 30 minutes before, the job becomes active by itself and its route draws within 30 seconds → AC-1
- [x] The trip moves to `in_progress` and the driver comes back to Home from the ride detail screen → a new route to the drop off, and the card says "to drop off" → AC-2, AC-5
- [ ] Shared trip with two riders waiting → the route goes to the nearer one first, stays on a rider while they are `arrived`, then the other, then the nearest drop off → AC-3
- [x] Shared trip: one rider cancels (`ride:passenger_cancelled`) → the route moves to the next stop without leaving Home → AC-3
- [x] Shared trip → the card adds the stop's place name ("· Ariaria Market") → AC-4
- [x] Driver within 50 m of the stop → the card says "You're at the drop off" (also check "You're at the pickup" and "You're at the package") → AC-4
- [x] Drive along the route → no new Routes calls while on the line; leave the line by more than 50 m for two fixes → one call; drift again within 30 seconds → no call until 30 seconds pass → AC-5
- [x] Tap Open in Google Maps, wait a minute, come back → no calls while away, then one call on return → AC-5, AC-8
- [x] While routing, the map is heading up, tilted and at street level, and the My location button is hidden → AC-6
- [x] Add `assets/icons/car_top.png` (1x, 2.0x, 3.0x), then drive → the car icon replaces the dot and turns with the driver; stopped at a light, the map doesn't spin → AC-6
- [x] Drag the map → following stops and a 48 by 48 Recenter button appears; tap it → following resumes → AC-7
- [x] Tap the map once, then let the driver move → still following (no Recenter) → AC-7
- [x] Turn on Reduce Motion (iOS) or Remove animations (Android) → the camera and car jump instead of gliding → AC-7
- [ ] Open in Google Maps on Android → the Maps app opens with driving directions to the stop; on iOS with Google Maps installed → the app opens; with it uninstalled → the browser opens the directions → AC-8
- [ ] Turn off data or block `routes.googleapis.com` → within 10 seconds a dashed straight line and "Route unavailable, retrying"; turn data back on → the route returns on the next check → AC-9
- [x] Turn location off for the app → no route or follow camera, the card says "Turn on location to see the route", and the Google Maps button still works → AC-10
- [ ] Rider app during a trip → no route line on the rider's map; the car still glides → AC-11
- [x] With TalkBack or VoiceOver on → "Open in Google Maps" and "Recenter the map on you" are read and can be activated → AC-7, AC-8

## Value sourcing
- [x] Window: a job at exactly 30 minutes ahead shows its route; one at 31 minutes doesn't → AC-1 (`driverRouteWindow`)
- [ ] Which job: with two accepted jobs inside the window and none active, the earlier `scheduledTime` becomes active, and the server's active ride (`GET /rides/driver/active`) is the same one → AC-1
- [ ] Promoted job details: promote a shared job restored after a relaunch → its passengers appear (the app refreshes it from the active job endpoint) → AC-1, AC-3
- [ ] Stop: in `matched` and `driver_arriving` the destination is the booked pickup, never the rider's live pin → AC-2
- [ ] Nearest passenger: kept for the whole leg even when another rider becomes nearer mid leg → AC-3
- [ ] Place name: a stop with no `name` shows its `address` → AC-4
- [ ] Time left: halfway along the line, the card shows about half the first answer's time and distance (rounded up, at least 1 min) → AC-4
- [x] Parked off the road: a route fetched about 175 m from the road, GPS wobbling 10 to 20 m for 3 minutes → no Routes call; driving away about 200 m in two fixes → one call → AC-5
- [ ] Off route slack: a fix with poor accuracy (say 40 m) only counts as off the line beyond 90 m → AC-5
- [ ] Bearing: below 2 m/s the bearing comes from the route's first segment, then holds; above it, from GPS heading → AC-6
- [ ] Traffic: the Routes request body has `routingPreference: TRAFFIC_AWARE` on the driver side only; the rider's route request has none → AC-5, AC-11

## Commands
- [x] `flutter test test/drivers/driver_route_planner_test.dart test/drivers/driver_route_tracker_test.dart test/drivers/driver_route_text_test.dart test/drivers/follow_camera_gate_test.dart` → all pass → AC-1 to AC-5, AC-7, AC-9, AC-10
- [x] `flutter test` → whole suite passes (331 on 2026-12-21) → AC-11
- [x] `flutter analyze lib test` → no errors → all

## Acceptance-criteria coverage
- AC-1: window, promotion and 30 s check steps, planner tests · AC-2: leg change step, planner tests · AC-3: shared trip steps, planner tests · AC-4: card text steps, text tests · AC-5: fetch steps, tracker tests · AC-6: camera and car steps · AC-7: Recenter, tap and Reduce Motion steps, gate tests · AC-8: Maps hand off steps · AC-9: dashed line step, tracker and text tests · AC-10: location off step, tracker and text tests · AC-11: rider app step, full suite

## Fixes after verify (2026-12-21)
- AC-10 fixed: the route notifier now watches the phone's Location setting (geolocator service status), and also checks it every 30 seconds and on coming back to the app. Phone, Location off: within 6 s the route and follow camera were gone and the card said "Turn on location to see the route", with Google Maps still there; back on, the route returned by itself. Tests in `test/drivers/driver_route_notifier_test.dart`.
- AC-9 retry pace fixed: a failed fetch schedules one retry for the moment the 30 second limit ends, so retries come every 30 s, not every 60 s. Test proves it fails without the fix.
- AC-8 label fixed: "Google Maps" fits on the phone (tighter padding, shrinks rather than cutting off at large font sizes). Seen in full on the S25 Ultra; widget tests at text scales 1.0, 1.3 and 1.6.
- AC-6 heading: the simulator's route playback reports speed 0, so the app correctly held its bearing; with a real speed the GPS heading turns the camera (unit tested in `followBearing`). The vehicle's nose now follows its real direction of travel (GPS heading when moving, else the direction between fixes): on the simulator's L drive the motorcycle pointed east, then south.
- Vehicle icons: new top views for motorcycle, sedan, SUV, van and luxury. The driver's map uses the driver's own vehicle, the rider's live driver car the booked vehicle, and nearby cars the new `vehicleType` field on `nearby:car` (drup-api). Seen: the sedan on the phone's driver map, the motorcycle on the simulator.
- Rider app: the home screen never shows a live trip; the gliding car is on the ride status screen, which opens from a ride push notification and was not reached in this run. The Ride Details map showed no route line.
- AC-5 access leg (build plan step 10): the off route check now measures against the stretch from where the route was fetched to its start, plus the route. iOS simulator, parked at the off road spot near ABSUTH where the phone kept refetching: 9 wobbling fixes over 3 minutes (12:22 to 12:25 UTC) made no Routes call; driving about 200 m away made exactly one (12:25:55). Unit tests (parked, driving out, driving away, time left) fail on the old rule and pass with the fix.
