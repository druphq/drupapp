# Verify: Live cars and riders on the maps · spec 0004 · updated 2026-12-20
_Steps derived from spec 0004 acceptance criteria. `/check verify` runs these; `/test` locks the durable ones._

Run against the local drup-api (restart it first so it has the new code) with two phones or simulators: one signed in as a rider, one as a driver.

## UI / manual
- [x] Driver goes online about 2 km from the rider. The rider home map shows a car there within 3 s. No name, plate or id appears anywhere on the rider's map → AC-1
- [ ] Put 16 or more online drivers within 5 km (seed them). The rider sees at most 15 cars, and none past 5 km → AC-1
- [ ] Driver moves. The rider's car glides to the new spot over about 1 s and turns toward the way it drove → AC-2
- [ ] Turn on Reduce motion on the rider phone. The car jumps instead of gliding → AC-2
- [x] Driver goes offline. The car leaves the rider map within 3 s → AC-2
- [ ] Driver accepts a ride now (not scheduled). The car leaves the rider map on the driver's next location update → AC-2
- [x] Driver taps Arrived (`driver_arriving`) or starts a trip. The car leaves within 3 s → AC-2
- [x] Kill the driver app with no offline step. The car leaves within 2 min 3 s → AC-2
- [x] Driver accepts a scheduled ride for 5 hours from now. Their car stays on rider maps → AC-2
- [ ] Rider books and a driver accepts. The tracking and ride status screens show the driver as the car (not the blue pin), moving and turning live → AC-3
- [x] Ride is `matched`. The driver's map shows a person icon at the rider's phone spot, and it follows the rider every 10 s → AC-4
- [ ] Rider puts the app in the background. After 60 s the driver's map switches to the pickup point with "Showing pickup point" → AC-4, AC-5
- [ ] Driver starts the trip. The rider's person icon disappears and no more `user:location:update` goes out (check the server log) → AC-4
- [ ] Rider with location off or denied. The driver's map shows the pickup point with the person icon and "Showing pickup point" → AC-5
- [ ] Shared trip with two passengers, both sharing. The driver sees two person icons, each labelled with that passenger's first name → AC-7
- [ ] Rider opens a screen over home, or puts the app away. The server log shows `nearby:unwatch` and the rider gets no more `nearby:car` events → AC-8
- [ ] Rider leaves home and comes straight back (under 5 s). The cars come back within about 5 s → AC-8

## Commands
- [x] `cd ../drup-api && NODE_OPTIONS='--experimental-vm-modules' NODE_ENV=test npx jest tests/regression/nearbyCars.test.js` → 19 pass (feed, privacy, staleness, status gate) → AC-1, AC-2, AC-6, AC-7, AC-8
- [x] `flutter test test/live_maps` → all pass (notifier, car glide, sharer, pins, payloads) → AC-1 to AC-5, AC-7, AC-8
- [x] `cd ../drup-api && npm run lint` → no more errors than before this change (89 at the time of the build)

## Value sources (vary the input, check the output)
- [ ] Starting list, which drivers: a driver with `isOnRide: true`, `status` not active, offline, a `currentLocation.updatedAt` over 2 min old, or an `in_progress` ride is left out of `nearby:cars`
- [ ] Starting list, rider position: pan the home map's centre pin far away. The cars still centre on the rider's phone GPS, not the pin
- [ ] Car position and heading: a `PATCH /drivers/location` with `heading: 90` turns the car east; with no heading, the car turns to the direction it moved, and GPS jitter under 3 m doesn't turn it
- [ ] Car id: the same driver keeps the same `carId` all day and gets a new one after midnight Lagos time (not UTC); the old car leaves maps at the change
- [x] Car removal, offline or trip: both the REST online toggle and the socket `driver:status:offline` remove the car
- [x] Car removal, stale: the server sweep emits `nearby:car:gone` for a driver silent over 2 min; the rider app also drops it on its own
- [x] Rider person icon, position: the icon follows `user:location`; with none for 60 s it falls back to `ride.pickup.coordinates`
- [ ] Rider person icon, label: `User.firstName` (not the full name) shows on a shared trip; a solo ride shows no label
- [ ] Rider sharing window: a ride that is `confirmed`, `in_progress`, `completed` or `cancelled` sends nothing; a rider in someone else's ride room gets dropped by the server

## Acceptance criteria coverage
- AC-1: UI steps 1, 2 · Commands 1, 2 · Value sources 1, 2
- AC-2: UI steps 3 to 9 · Commands 1, 2 · Value sources 3 to 6
- AC-3: UI step 10
- AC-4: UI steps 11 to 13 · Value source 9
- AC-5: UI steps 12, 14 · Value source 7
- AC-6: Commands 1 · Value source 9
- AC-7: UI step 15 · Value source 8
- AC-8: UI steps 16, 17 · Commands 1, 2
