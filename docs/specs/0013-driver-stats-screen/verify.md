# Verify: driver stats screen (My Stats) · drupapp spec 0013 · updated 2026-12-27 (commands and phone verified 2026-12-27 on the Samsung S938B against the local drup-api, dark and light mode)
_Steps derived from drupapp spec 0013 acceptance criteria. `/check verify` runs these; `/test` locks the durable ones._

## UI / manual

Phone, signed in as a driver in driver mode, against the local drup-api:
- [x] Open the driver menu → **My Stats** sits directly under Ride History; tap it → the stats screen opens → AC-1, AC-2
- [x] Switch to rider mode and open the menu → no My Stats → AC-2
- [x] The screen opens on **Today**, with tabs Today, This week, This month, All time → AC-4
- [x] First open of a tab shows a skeleton; go back to a tab already seen → its numbers show at once while it reads again → AC-15
- [x] Earnings show whole Naira with thousands separators (₦12,500) and no tips line → AC-5 (₦5,002, ₦6,363)
- [x] This week shows 7 bars Monday to Sunday; This month a bar per day; All time 12 monthly bars ending this month; Today no chart → AC-6
- [x] Tap a bar → its date and amount show; tap again → it hides → AC-6 ("Tue 22 Dec ₦5,002")
- [x] Every tab shows "Waiting to be paid to your bank" with the same amount → AC-7 (₦6,363 on all four)
- [x] Trips show the count, "X rides · Y deliveries", "about N km driven" and the time on trips → AC-8, AC-9 (6 trips, 1 ride · 5 deliveries, about 6.1 km, 17 min)
- [x] Ride offers show "N% accepted" with accepted, declined and missed counts; a period with none says "No ride offers in this period" → AC-10 (week 83%: 5, 0, 1; Today says no offers)
- [x] Cancellations show "N% of trips cancelled" and "X cancelled by you · Y finished"; a period with neither says "No trips in this period" → AC-12 (Today 100%, 1 · 0; week 14%, 1 · 6)
- [x] Rating shows the all time average, stars and "from N ratings", the same on every tab, with up to 5 latest reviews (stars, date, comment) and no rider names; a driver with none sees "No ratings yet" → AC-13, AC-14 (4.5 from 2 with test reviews; "No ratings yet" by the widget test)
- [x] A period with no trips shows "No trips in this period yet" and "Go online to get ride requests", while rating and payout still show → AC-16 (Today)
- [x] With the API unreachable, a first open shows plain words and **Try again**; a refresh failure keeps the numbers and shows a plain banner → AC-15 (port forward removed: first open and refresh both checked, Try again recovers)
- [x] All of the above look right and read clearly in dark mode and in light mode → AC-18 (Today and This week checked in both; the phone was put back to dark)
- [x] With Remove animations turned on, the bars appear without growing → AC-18 (by the widget test "reduced motion stops the bars growing", not on the phone, to leave its settings alone)

## Commands

- [x] `npm test -- tests/regression/driverStats.test.js` (drup-api) → all pass → AC-1, AC-4 to AC-14, AC-17 (29 pass)
- [x] `npm test -- tests/partner/ride.test.js tests/partner/delivery.test.js tests/regression/multiStop.test.js tests/driver/driver.rides.test.js` (drup-api) → all pass; a driver cancel on a partner ride records one entry, and a cancel losing a race still answers 409 → AC-11 (with driverStats: 229 pass)
- [x] `flutter test test/driver_stats` (drupapp) → all pass → AC-3, AC-4 to AC-16, AC-18 (23 pass)
- [x] `GET /api/v1/drivers/stats?period=week` with a driver token → 200 with `earnings`, `pendingPayout`, `trips`, `acceptance`, `cancellation`, `rating`, `reviews` → AC-1, AC-17 (Dan, local API: ₦5,002, 6 trips, acceptance 83%)
- [x] The same with a driver not yet approved → 200; with a rider token → 403; with `period=year` → 422 → AC-17 (rider 403 and `year` 422 live; the not approved driver by the regression test)
- [x] `POST /api/v1/rides/<id>/driver-cancel` on a matched app ride → the ride's `driverCancellations` gains one entry with that driver, the time and the reason, and the driver's `stats.cancelledRides` goes up by 1 → AC-11 (live on a temporary ride: one entry with Dan, the time and the reason; `cancelledRides` 4 → 5)

## Value sourcing checks

- [x] Earnings total for a week equals the sum of `fare.driverEarnings` of that driver's rides with `status: completed` and `completedAt` in the week, counted in Lagos time → Value sourcing, "Earnings" (database sum ₦5,002, 6 trips, 6,143 m, matches the API)
- [x] A shared ride with a joiner adds both shares to earnings but one trip → Value sourcing, "Trips" (regression test)
- [x] Missed offers: an unanswered offer whose ride stayed open counts; one whose ride got matched within 30 seconds does not → Value sourcing, "Accepted / declined / missed" (regression test)
- [x] Cancels come only from `driverCancellations` for that driver in the period → Value sourcing, "Cancels" (live: 1 cancel today after the driver cancel, rider cancels not counted)
