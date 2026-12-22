# Verify: multi stop deliveries · spec 0007 · updated 2026-12-22

_Steps derived from spec 0007's acceptance criteria. `/check verify` runs these; `/test` locks the durable ones._

_Build state: build plan steps 1 to 8 are built (`many_drops` end to end), step 11 (cancel rules, Phase 1), step 9 (Fail, return stops, help, admin close, owed, Phase 2), step 12 (texts and the tracking page, Phase 3), step 13 (the sender's stop screen, Phase 4), step 10 (`many_pickups` in the app, failed pickup refunds, per pickup returns), step 14 (the stall check in the every minute cron, `checkStalledDeliveries` in drup-api) and step 15 (the partner API with stops, `delivery.stop_updated`, `partnerFare.adjustments` and `finalAmount`). Every build plan step is built. The partner contract in `../drup logistic` spec 0003 is updated._

## UI / manual

Switch and shape
- [x] With `multi_stop_deliveries_enabled` on, open Delivery → "Add drop" shows under the drop field → AC-1 (seen on the iOS simulator, 2026-12-21)
- [x] With the switch off, and with `GET /config/app` failing (API down), open Delivery → no "Add drop" → AC-1 (/check verify 2026-12-22, Android phone: the app pointed at a dead port and restarted, `/config/app` failed, Delivery showed no Add pickup or Add drop)
- [x] Add two drops → "Drop off 2" and "Drop off 3" fields, each with a 48px remove button, and a Continue button; the screen no longer closes by itself → AC-2, AC-1 (seen)
- [x] Add a drop, then remove it → Continue still shows and books a single delivery → AC-2 (/check verify 2026-12-22, Android phone: removing the drop put the form back to a single delivery; booked as `single` with no stops)
- [x] Enter three drops, Continue, go back, then pick a single drop → it is priced and booked as a single delivery with no hidden drops → AC-2 (/check verify 2026-12-22, Android phone: the price sheet has no way back to the route form, only the close X that clears the route; after it, one drop priced as a single delivery with no stop rows)

Price sheet
- [x] Sedan with a ₦300 rule `stopFee` and 4 stops → "2 extra stops · ₦600 included" and "If a parcel comes back to you: ₦3,188 more"; the total includes the ₦600 → AC-3 (seen)
- [x] Motorcycle with no rule → "No stop fee" (`default_delivery_stop_fee` is 0) → AC-3 (seen)
- [x] The size chips read "Largest package" with several drops → AC-6 (seen)
- [x] Pick "Large" → Motorcycle disappears → AC-6 (/check verify 2026-12-22: the server drops motorcycle when the largest drop is large; on the simulator, Large removes Motorcycle)
- [x] Block the Routes API (or point the server key at a bad one) → the sheet says "We couldn't plan this route right now. Try again." with a 48px Try again, and Continue stays off → AC-5 (/check verify 2026-12-22: Google's daily Routes quota was used up, and the simulator showed exactly this)

Booking
- [x] Fill the form: the pickup card is prefilled with your name and phone, each drop has name, phone and package → booking succeeds; the stored Ride has `many_drops`, the stops in Google's order, a 6 digit code on each drop, a token on every stop, and top level fields mirrored → AC-7 (seen: DRP-MXXBC7YR-GKCL)
- [x] Change a pricing rule between the sheet and Continue → snackbar "The price changed to ₦X. Check it and book again." and the sheet shows the new price → AC-7 (/check verify 2026-12-22, Android phone: stop fee ₦300 → ₦500, "The price changed to ₦2,250", the sheet showed ₦2,250 and "₦500 included")
- [x] Set `wallet.owed` to 1500 on your user and book anything → "You owe ₦1,500 from a returned delivery. Top up your wallet to book again." → AC-8 (/check verify 2026-12-22, API)
- [x] Book again after the address fix → each stop's address starts with the place name ("Ikeja City Mall, Ojodu, Nigeria") → AC-10 (/check verify 2026-12-22, Android phone: "Oluaka Institute of Technology, Obinze, Nigeria", "Mater Dei Clinic, Obinze, Nigeria")

Matching
- [x] A driver app restored as online sends `appFeatures: ["multi_stop_v1"]` → AC-9 (seen in the database)
- [x] Pay for a multi stop delivery → only drivers with `multi_stop_v1` get the offer; an older app (Dan's phone build from before this change) gets none and its accept is refused with "Update the Drup app to take deliveries with several stops." → AC-9 (/check verify 2026-12-22, Android phone: the old build stored `appFeatures: []`; the multi stop trip notified no driver while a single trip at the same spot notified Dan; Dan's nearby list held only the single trip; accept refused with that message)

Working the stops (driver)
- [x] Ride Details shows "Stop 1 of 4" and every stop in order with contact, parcel and a call button, and no code anywhere → AC-10 (seen)
- [x] "I've arrived" at the pickup → status "Arrived at pickup", Cancel disappears → AC-11, AC-12, AC-14 (seen)
- [x] "I've arrived" about 10 km from the stop → "You need to be at this stop to tap Arrive. Check your location is on." → AC-12 (seen)
- [x] "Collected the parcels" → status In progress, "Done. Head to stop 2." → AC-11 (seen)
- [x] Deliver with a wrong code → "That code doesn't match. Ask the recipient to check their text." → AC-11 (seen)
- [x] Deliver every drop with its code → "All stops finished", the Ride is completed, `EARN-<rideNumber>` credited once (₦2,477 = 80% of ₦3,096) → AC-11, AC-19 (seen)
- [x] After Collect, the home card reads "Stop 2 of 4 · 33 min · 22.6 km to drop off · Ikeja City Mall, Ojodu" and the route line leads there → AC-13 (seen)
- [x] After the last stop, the home screen leaves the job (no stale card) → AC-11 (/check verify 2026-12-22, Android phone: "Completed · All stops finished", then the home screen shows no job. A trip completed by someone else, such as an admin close, still leaves a stale card: see the AC-10 step below)
- [x] Two phones on the same job tap Deliver at once → one succeeds, the driver is paid once → AC-19 (/check verify 2026-12-22, Android phone Confirm and an API Deliver sent together: one 200, one 409, one `EARN-` credit)

Not built yet (steps 9 to 15)
- [x] After Arrive, "Couldn't deliver in 0:57" counts down from `waitSecondsLeft` and stays disabled; at zero it opens the reasons sheet → AC-12 (seen with a 1 minute wait, 2026-12-21)
- [x] Fail before the wait → "The wait isn't over yet."; Other without a note → 422 → AC-12 (tests)
- [x] Fail drop 1 with "No answer" → "Failed: No answer", "Stop 3 of 5", one return stop to the pickup added at the end with its own code and token → AC-12, AC-15 (seen)
- [x] The return fare (₦850) is charged once; with a ₦0 balance all of it goes to owed, wallet entry "Return of parcels from delivery … (₦850 still owed)" → AC-15 (seen in the database; tests for a second failed drop)
- [x] The wallet card says "You owe ₦850. Your next top up pays it first." → AC-20 (seen)
- [x] A top up pays owed first (`OWED-<ref>` entry), the rest reaches the balance → AC-20 (tests)
- [x] Book anything while owing → "You owe ₦850 …" with a Top up button that opens Payments → AC-8 (/check verify 2026-12-22: Top up opened Payments with "You owe ₦850. Your next top up pays it first.")
- [x] A return stop can't be failed; Call support is refused before the wait, then records `helpRequestedAt` once, opens one urgent ticket, answers `supportPhone`; the request stays open while the driver keeps sending locations; an admin closes it with a note and the Ride completes → AC-12 (tests)
- [x] Call support on a device opens the dialer with `support_phone` (set it first; it has no default) → AC-12 (/check verify 2026-12-22, Android phone: the Samsung dialer opened with the test number; the sender's screen showed "We're checking on your delivery." live)
- [x] A failed pickup with nothing on board cancels the Ride → AC-17 (test)
- [x] Return delivered with its code → Ride completed, driver paid 80% of (fare + return fare) once → AC-19 (test)
- [x] Many pickups: one pickup fails, `stopFeeEach` is refunded once to the wallet (`STOPREFUND-<stopId>`), paying owed first; a retried Fail gets 409 and refunds nothing → AC-16, AC-20 (tests, step 10)

Many pickups (step 10)
- [x] With the switch on, open Delivery → "Add pickup" under the pickup field and "Add drop" under the drop field → AC-1, AC-2 (seen on the iOS simulator, 2026-12-22)
- [x] Tap Add pickup → "Pickup 2" field with a green dot and a 48px remove button; "Add drop" disappears. Remove it → both buttons come back → AC-2 (/check verify 2026-12-22)
- [x] Add pickups up to four in all → Add pickup disappears → AC-2 (/check verify 2026-12-22)
- [x] Continue with an empty extra pickup → "Pick every pickup place from the suggestions." → AC-2 (/check verify 2026-12-22)
- [x] The price sheet shows the extra stop and "If parcels go back to the pickups: ₦X more" → AC-3 (seen: Ikeja City Mall and Lekki Phase 1 to Yaba, motorcycle ₦2,440, "1 extra stop · No stop fee", return ₦1,769)
- [x] The form shows "Pickup 1", "Pickup 2", each with name, phone and "What to collect here", and one "Drop" card prefilled with your name and phone and no package field → AC-7 (seen)
- [x] Booking from that form succeeds; the stored Ride is `many_pickups`, the drop last, `plannedReturnOrder` set → AC-7, AC-4 (/check verify 2026-12-22, Android phone, real Google: DRP-MXYLYJ7V-1Z6A, 2 pickups then the drop, return order and ₦886 return fare stored) (the server accepts the app's body, drop with no package, in a test; on the simulator the local account still owed ₦850, so the booking was refused)
- [x] As the driver, fail one pickup after the wait → the sender's wallet gains the stop fee, the delivery screen shows "Refunded for failed pickups" → AC-16, AC-22 (/check verify 2026-12-22, Android phone: within 2 s, "Couldn't collect: nobody answered", "Refunded for failed pickups − ₦300", "Total charged ₦1,900"; wallet `STOPREFUND` ₦300)
- [x] Collect two pickups, fail the drop → one return stop per collected pickup, in the planned order, each with its own code and token, the return fare charged once → AC-15 (tests)
- [x] On a device: the sender's list reads "Going back to the pickup" for each return stop; the driver's list shows them as Return rows → AC-15, AC-22 (/check verify 2026-12-22, Android phone: the driver saw "Stop 4, return"; the sender saw "Return · Driver on the way", the wording for a return stop that is next)
- [x] Deliver each return with its code → Ride completed, driver paid 80% of (fare − refunds + return fare) → AC-19 (test)
- [x] Every pickup fails → the Ride is cancelled; the cancel refund holds back the fee and the stop fees already refunded, so the sender gets back exactly the fare less the ₦200 fee → AC-16, AC-17 (test; the hold back is recorded in AC-16 and AC-17, 2026-12-22)
- [x] Pickup fails on many drops → the Ride is cancelled with the cancellation fee kept → AC-17 (/check verify 2026-12-22 on the local API: DRP-MXY9RZI7-J655 cancelled, ₦1,439 of ₦1,639 refunded to the wallet, `CANCELFEE-` credited once)
- [x] The server refuses a driver cancel once a stop has moved ("Contact support to hand this delivery back.") and allows it while every stop is pending; a cancel and an Arrive sent together never leave a half state → AC-14 (tests, Phase 1)
- [x] The sender can cancel while the driver waits at the pickup, and is refused after the first Collect with the AC-18 message → AC-18 (tests, Phase 1)
- [ ] In the app, a refused cancel shows the server's reason, not "Failed to cancel delivery" → AC-18 (the sender's Cancel shows only before payment, so this needs an API cancel to see; on the phone a paid and collected trip hid Cancel live, so the refusal can't be reached in normal use; the code shows the server's message)
- [x] At the first Collect every drop gets its own code and its own link, and no other stop's; the next stop gets "Your Drup driver is heading to you now." once; a scheduled trip's first stop is texted at 30 minutes, not 31, and only once; a return contact gets its code when the return stop is added; a failing text never blocks a stop → AC-21 (tests)
- [x] An instant trip's first stop is texted when a driver accepts → AC-21 (/check verify 2026-12-22: an instant API booking, the text logged at accept with `SMS_LOG_ONLY`)
- [ ] With a real SMS provider (not `SMS_LOG_ONLY`), a drop's phone receives its code and a link that opens → AC-21
- [x] The tracking page shows only its stop with `Cache-Control: no-store`, `Referrer-Policy: no-referrer`, `X-Robots-Tag: noindex`, refreshes every 15 s while active, walks "Your driver is coming to collect" → "Your driver is here" → "Collected", shows the driver's distance and a Maps link only while its stop is next, escapes HTML, says "This delivery was cancelled", and 404s 8 days after completion → AC-25 (tests)
- [x] On the local API, a delivered drop's page reads "Delivered" with its address, at phone size → AC-25 (seen)
- [x] The sender's Delivery Details lists every stop in order: "Collected", "Delivered to Ada", "Couldn't deliver: nobody answered", the return stop; open stops show their code (tap to copy); a cancelled delivery shows its open stops as "Cancelled" with no codes → AC-22 (seen)
- [x] The fare card adds "Stop fees", "Refunded for failed pickups" and "Return of parcels", and "Total charged" adds them up (₦3,096 + ₦850 = ₦3,946) → AC-22 (seen)
- [x] "We're checking on your delivery." shows while the trip is stalled or a return stop's help request is open, and goes when it's closed → AC-22, AC-23 (tests)
- [x] With the sender's screen open, a driver's Arrive or Deliver updates it within a second, from `delivery:stop_updated` → AC-22 (/check verify 2026-12-22, Android phone: a screen recording shows the stop change within about half a second of the server's answer)
- [x] An admin closing a return stop updates the driver's job list from `delivery:stop_updated` → AC-10 (failed on an Android phone on 2026-12-22, fixed the same day: the driver now joins its job's room, the details screen follows the job, and a job the server no longer has is cleared. Rechecked on the phone with stop changes sent from a second client, the API: the open details screen showed the Arrive within 2 s, and a completion made elsewhere closed it and cleared the home card. The admin close itself sends the same `delivery:stop_updated` event and was not rerun.)
- [x] A loaded trip whose driver goes silent 20 minutes alerts admins once and shows "We're checking on your delivery." → AC-23 (tests: `the stall check (AC-23)` in `tests/regression/multiStop.test.js`; /check verify 2026-12-22, live: a driver silent from 10:47:24 stalled the trip at 11:08:00 with one urgent ticket, and the next location cleared it)
- [x] Partner quotes and deliveries with `stops` → AC-24 (tests: `tests/partner/multiStop.test.js` in drup-api; not yet run against a live partner)

## Commands
- [x] `npm run test:regression` (drup-api) → all pass, including `tests/regression/multiStop.test.js` (31 tests) → AC-1 to AC-12, AC-14, AC-19
- [x] `npm run test:partner` (drup-api) → all pass, including `tests/partner/multiStop.test.js` (17 tests) → AC-24
- [x] `flutter test` → all pass, including `test/drivers/multi_stop_test.dart` and `test/passenger/multi_stop_booking_test.dart` → AC-3, AC-5, AC-7, AC-10, AC-11, AC-13

## Value sourcing
- [x] Visit order: the fake Routes puts Yaba → Ikeja → VI → Lekki first, not the order entered; on the simulator Google put Lekki last → AC-4
- [x] Route distance and time come from the chosen Routes answer (59.8 km, 1h 24m for 4 stops) → AC-3
- [x] stopFees = rule `stopFee` × (stops − 2), and `default_delivery_stop_fee` when no rule → AC-3
- [x] Package surcharge from the largest package (medium → 200) → AC-6
- [x] returnFare from one more Routes call at per km and per minute, no base fare → AC-15
- [x] `expectedTotal` differs → 409 `price_changed` with the new estimate, nothing booked → AC-7
- [x] Codes are 6 digits from `crypto.randomInt`; tokens 128 bits from `crypto.randomBytes` → AC-7, AC-25
- [x] Owed block reads `User.wallet.owed` in `assertCanBook` → AC-8
- [x] Eligible driver: `appFeatures` contains `multi_stop_v1`, checked in the instant offer, the nearby list and accept → AC-9
- [x] Scheduled broadcast skips drivers without `multi_stop_v1` → AC-9 (test `broadcasts a scheduled job only to drivers with the feature`; fails with the filter removed)
- [x] Current stop = lowest `order` still pending or arrived, on the server and in the app → AC-10
- [x] Arrive needs a location under 2 minutes old within `delivery_arrive_radius_meters` → AC-12
- [x] `waitEndsAt` is fixed at Arrive; changing `delivery_stop_wait_minutes` later doesn't move it → AC-12
- [x] `waitSecondsLeft` comes from the server's clock (590+ right after Arrive) → AC-12
- [x] Driver payout = commission × (total − refunds + returnCharged), credited once → AC-19
- [x] Driver route destination = the current stop, its id in the leg key → AC-13

## Acceptance-criteria coverage
- AC-1: switch steps, config read · AC-2: shape tests, add/remove drop · AC-3: price sheet, value sourcing · AC-4: order · AC-5: 503 tests (server and app), device step open · AC-6: motorcycle tests · AC-7: booking steps, price change · AC-8: owed test, device step open · AC-9: matching tests, scheduled broadcast open · AC-10: stop list, no codes · AC-11: working the stops · AC-12: Arrive checks done, Fail not built · AC-13: home card step · AC-14: old endpoints refused (test), driver cancel rule not built · AC-15 to AC-18, AC-20 to AC-25: not built · AC-19: payout steps
