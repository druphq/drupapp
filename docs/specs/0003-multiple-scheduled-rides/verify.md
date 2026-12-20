# Verify: Several scheduled rides per rider · spec 0003 · updated 2026-12-20
_Steps derived from spec 0003 acceptance criteria. `/check verify` runs these; `/test` locks the durable ones._

## UI / manual
- [ ] Book a ride for 9:00, then another for 9:40 → the question "You already have a ride at 9:00 AM. Book another one?" appears with **Book another** and **Cancel** → AC-1, AC-2
- [ ] On that question, tap **Cancel** → nothing is booked, the ride options sheet is unchanged (same option selected, no error) → AC-3
- [ ] Repeat, tap **Book another** → the ride is booked and the booking details sheet opens → AC-3
- [x] Book a ride 3 hours away from your other bookings → it books with no question → AC-1
- [x] With one of your rides in progress (or a driver on the way), book a ride for tonight → it books with no error → AC-4
- [x] With 5 live bookings, try a sixth (also after tapping **Book another**) → "You can have at most 5 scheduled bookings at a time" → AC-5
- [ ] After booking an SUV ride, tap **Book another car** → ride options open with the same pickup, drop off, date, time and SUV selected, SUV still offered, no option selected; a message says the first ride is saved under Upcoming → AC-6
- [ ] From there, pick an option and tap Continue → the near booking question appears; **Book another** books the second car → AC-6
- [x] As one driver, accept both cars of the same rider at the same time → the second is refused: "You already have a ride around that time." → AC-7
- [x] Join a shared trip you are already on (as host or joiner) → "You're already on this shared trip." with no question first → AC-8
- [ ] Join a different shared trip within the hour of another booking → the near booking question appears first → AC-8
- [ ] On an app build from before this change, book within the hour of another ride → the question shows as an error and nothing is booked; a booking 3 hours away still works → AC-9
- [x] Book a delivery within the hour of a ride → the question appears; **Book another** books it → AC-10
- [x] Book a delivery while a ride is in progress → it books with no error → AC-10

## Value sourcing
- [ ] Book a near ride on one phone right after booking on another phone (same account) → the question still appears (the server sees every booking) → near booking source
- [ ] With the phone set to another timezone (for example London), book near a ride at 9:00 PM Lagos time → the question says "9:00 PM" (Lagos time), not the phone's time → `<time>` source
- [x] The question's time and ride number match the ride in the Upcoming tab → `data.nearby` source
- [ ] Change `max_scheduled_bookings` on the admin config page to 3, then try a fourth booking → refused with "at most 3" → cap source
- [ ] **Book another car** after a booking with a non default vehicle (Van or Luxury) → that vehicle is selected and still offered → Book another car source
- [x] A second seat attempt on the same shared trip, as a joiner, after tapping yes elsewhere → still refused → shared join source

## Commands
- [x] `cd ../drup-api && NODE_OPTIONS='--experimental-vm-modules' NODE_ENV=test npx jest tests/regression/multipleScheduledRides.test.js tests/regression/sharedRides.test.js tests/regression/driverAvailability.test.js --forceExit` → all pass → AC-1 to AC-10
- [x] `flutter test test/passenger/nearby_booking_test.dart` → all pass → AC-3, AC-6

## Acceptance-criteria coverage
- AC-1: UI steps 1, 4 · AC-2: step 1 · AC-3: steps 2, 3 · AC-4: step 5 · AC-5: step 6 · AC-6: steps 7, 8 · AC-7: step 9 · AC-8: steps 10, 11 · AC-9: step 12 · AC-10: steps 13, 14
