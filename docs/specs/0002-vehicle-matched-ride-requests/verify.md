# Verify: vehicle matched ride requests · spec 0002 · updated 2026-12-20
_Steps derived from spec 0002 acceptance criteria. `/check verify` runs these; `/test` locks the durable ones._

Setup: a sedan rule and an SUV rule on the admin Pricing page (no Van or Luxury rule), one rider account, and three online drivers near the pickup: a sedan, an SUV and a motorcycle.

## UI / manual
- [x] Rider: pick a destination, choose a date and time → the ride options sheet shows chips **Sedan** and **SUV** only (no Van, Luxury or Motorcycle), with Sedan selected → AC-1
- [ ] Rider: tap **SUV** → a thin loading bar shows, the selected option clears, and Individual, Shared 2 and Shared 3 come back with higher prices than under Sedan → AC-2
- [ ] Rider: under SUV, pick Individual and book, then pay → the ride is stored with `vehicleType: suv` (check the admin ride detail or the database) → AC-3
- [x] SUV driver: the paid SUV ride shows in the popup card and in "ride requests waiting"; sedan and motorcycle drivers don't see it → AC-5
- [x] SUV driver gets the ride request push with the app closed; the sedan driver gets none → AC-6, AC-12
- [x] Sedan driver: force an Accept of the SUV ride (from an old list, or with the API) → "This ride needs a suv. Your vehicle is not registered as one." shows in the sheet → AC-7
- [x] Remove a driver's vehicle type in the database → driver Home shows "Add your vehicle type to get ride requests." and **Add vehicle type** opens Vehicle info; their list stays empty → AC-8
- [x] Rider books a delivery in the app on **Van** (add a delivery Van rule first) → only van drivers see and are offered it; the motorcycle and sedan drivers don't → AC-9
- [x] SUV driver with the app open: a new SUV ride slides in → the phone rings the ride request tone and vibrates once; tapping the card stops it → AC-10
- [ ] Same, with the phone on silent → it vibrates only; on vibrate mode → it vibrates → AC-10
- [x] Same, card left alone → the ring notification clears when the card's 30 seconds run out → AC-10
- [ ] App open when the `ride_new` push arrives → no second notification appears; a `ride_matched` or `driver_arrived` push still shows while open → AC-11
- [x] App in the background: a "Scheduled Ride Nearby" push uses the phone's normal sound, not the ride ring → AC-12
- [x] Two rides arrive in the same refresh → one ring, not two → AC-13
- [x] Book a Van Shared 2 trip (add a Van rule first); as a second rider under **Sedan**, the shared list doesn't show it; under **Van** it does → AC-4
- [x] Rider app from before this change (the current release APK): book a ride → it books as a sedan with no error → AC-14

## Commands
- [ ] `cd ~/Desktop/drup-api && NODE_OPTIONS='--experimental-vm-modules' NODE_ENV=test npx jest tests/regression/vehicleMatch.test.js --forceExit` → all pass → AC-1, AC-2, AC-4, AC-5, AC-6, AC-7, AC-8, AC-14
- [ ] `flutter test test/passenger/vehicle_choice_test.dart test/drivers/ride_ring_test.dart` → all pass → AC-1, AC-2, AC-3, AC-10, AC-11, AC-13
- [x] `POST /rides/available-slots` with `vehicleType: luxury` and no Luxury rule → 404 "No price for that vehicle on this route." → AC-2
- [x] `POST /rides` with `joinRideId` of a Van trip and `vehicleType: sedan` → 400 "That shared trip is for a different vehicle. Pick it again from the list." → AC-4

## Value sources
- [ ] Vehicle chips: turn the SUV rule off on the admin Pricing page → the SUV chip disappears on the next route; Sedan stays even with no Sedan rule (fallback price) → AC-1
- [ ] Default selection: open the options sheet for a new route after picking SUV last time → Sedan is selected → AC-1
- [ ] Ride option prices: change the SUV rule's price per km → the SUV option prices change, Sedan's don't → AC-2
- [ ] Shared trips to join: an old shared trip with no vehicle type shows under Sedan only → AC-4
- [ ] `Ride.vehicleType` on a join: join a Van trip from the Van chip → the new ride is stored as `van` → AC-3, AC-4
- [ ] Driver list: change a driver's vehicle type from SUV to Van in Vehicle info → within one refresh they see Van rides, not SUV rides → AC-5
- [ ] Home notice: `vehicle.type` missing → notice shows; set it → the notice goes and the normal online card returns → AC-8
- [x] New ride detection: the same ride staying in the list across refreshes doesn't ring again → AC-10
- [x] App in front: background the app before a ride arrives → no in-app ring; the push rings instead → AC-10, AC-12
- [x] Push suppression: `scheduled_ride_broadcast` while open still shows; `scheduled_ride_urgent` while open doesn't → AC-11

## Acceptance-criteria coverage
- AC-1 chips and value source steps · AC-2 chip change, luxury 404 · AC-3 SUV booking, join stored type · AC-4 Van shared steps · AC-5 driver lists · AC-6 pushes · AC-7 forced Accept · AC-8 no type notice · AC-9 delivery · AC-10 ring steps · AC-11 open app pushes · AC-12 background pushes · AC-13 two rides · AC-14 old app

## Delivery vehicle choice (added 2026-12-20)
Setup: a delivery Van rule on the admin Pricing page (no delivery Sedan or SUV rule), plus a van driver and a motorcycle driver online near the pickup.

### UI / manual
- [x] Sender: set a pickup and a drop off for a delivery → the sheet shows **Package size** (Small selected) and, below it, chips **Motorcycle** and **Van**, each with a price; Motorcycle is selected and the price at the top is its price → AC-15, AC-16, AC-17
- [x] Tap **Van** → the price, distance and time at the top change to the Van ones → AC-17
- [x] Tap **Large** → a thin loading bar shows, Continue goes off, then Motorcycle is gone and Van is selected with a higher price → AC-16, AC-17
- [x] Back to **Small** after picking Van → Van stays selected (it is still shown) → AC-17
- [ ] Add a delivery SUV rule cheaper than Van, pick **Extra large** on a fresh route → SUV is selected (cheapest shown) → AC-17
- [x] Turn the delivery Van rule off, pick **Large** → the sheet says "No vehicle can carry a package this size on this route yet." and Continue is off → AC-16
- [x] Stop the API, open the sheet → "Couldn't load prices. Try again." with a **Try again** button, never the "No vehicle can carry…" text; start the API, tap Try again → the chips load → AC-20
- [x] Book on Van with a Medium package and pay → the delivery is stored with `vehicleType: van` and `package.size: medium` → AC-18
- [x] Van driver: the delivery popup card shows "Package: Medium"; the request detail shows the same → AC-21
- [ ] In light and dark: unselected chips are outlined with light text on the panel, the selected chip is filled → AC-15

### Commands
- [x] `cd ~/Desktop/drup-api && NODE_OPTIONS='--experimental-vm-modules' NODE_ENV=test npx jest tests/regression/vehicleMatch.test.js --forceExit` → all pass, including "the sender picks the delivery vehicle" → AC-9, AC-16, AC-17, AC-19
- [x] `flutter test test/passenger/delivery_choice_test.dart` → all pass → AC-16, AC-17, AC-18, AC-20, AC-21
- [x] `POST /deliveries` with `vehicleType: motorcycle` and `package.size: xl` → 400 "Large packages can't go on a motorcycle. Pick a car or van." → AC-19
- [x] `POST /deliveries` with `vehicleType: motorcycle` and no size (an old app) → 201, stored as `small` → AC-19
- [x] `POST /deliveries/estimate` with `vehicleType: motorcycle` (an old app) → the single `estimate` shape as before, plus `pricedByRule` → AC-19

### Value sources
- [ ] Size picker: the four sizes match the server's `small`, `medium`, `large`, `xl`; Small on every new route → AC-15
- [ ] Chips shown: a delivery Sedan priced only by the built in rates (`pricedByRule: false`) has no chip; adding a Sedan rule gives it one on the next route → AC-16
- [ ] Chip price and the sheet's price, distance and time: the selected entry's `fare.totalFare`, `estimatedDistance`, `estimatedDuration` (change the Van rule's price per km, the Van chip changes, Motorcycle doesn't) → AC-17
- [x] Default and fallback selection: Motorcycle first; when hidden, the lowest `totalFare`, a tie going to Motorcycle, Sedan, SUV, Van order → AC-17
- [ ] Sheet state: change the drop off after picking Van and Large → back to Small, Motorcycle → AC-17
- [ ] Old reply dropped: on a slow connection, tap Large then Medium quickly → the chips end on Medium prices → AC-17
- [ ] Booking: `vehicleType` and `package.size` come from the sheet, not the register screen → AC-18
- [ ] Driver offer: `package.size` from the nearby list and from `ride:new` both show on the card → AC-21
- [x] Server size rule: a motorcycle takes `small` and `medium` only → AC-19

### Acceptance-criteria coverage (delivery)
- AC-15 sheet steps · AC-16 chips, no vehicle message · AC-17 selection and size steps · AC-18 Van Medium booking · AC-19 server refusals, old app · AC-20 API down · AC-21 driver card
