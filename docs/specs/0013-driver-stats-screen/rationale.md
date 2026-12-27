# 0013. Driver stats screen: rationale

## Context

Drivers have no way to see how their work is going. The app shows a rating on the account screen and a Ride History list; everything else (what they earned this week, how many trips, whether they are cancelling too often) they would have to add up by hand. An unused `getEarnings` call already exists in the app, pointing at `GET /drivers/earnings`, but that endpoint returns counters that cannot be trusted.

What drup-api records today, checked in the code on 2026-12-27:
- **Reliable**: each ride's `fare.driverEarnings`, `completedAt`, `startedAt`, `rideType`, `estimatedDistance`, the rider's rating of the driver (`userRating`), and per offer `driversNotified` entries with `accepted` or `declined` answers; the driver's `rating` and `earnings.pendingPayout`; `stats.completedRides` (also the gate for the five free rides in spec 0005).
- **Unreliable**: `earnings.currentWeek` is added to on every credit and never reset, so it is a lifetime total; `stats.acceptanceRate` is never written and always reads 100; `stats.cancellationRate` is written but not in the schema, so it is dropped.
- **Missing**: when a driver cancels, the ride goes back to finding another driver and `ride.driver` is cleared, so no ride remembers which driver cancelled or when; offers that time out are never marked; real driven distance is never saved; hours online are not tracked; tips are never set.

Forces: drivers are all in Nigeria; the app ships as Shorebird releases, so a pure Dart change can go out as an over the air patch while a native plugin needs a new release; spec 0005 depends on `stats.completedRides` and must not move.

## Options considered

### Option 1: Work the stats out from the trips on each request

One endpoint aggregates the driver's rides and offers for the chosen period, with indexes on the fields it filters by.

**Pros**: always consistent with the trips; past trips count immediately; nothing to keep in sync; small surface.
**Cons**: a few aggregations per open; All time grows with a driver's history.

### Option 2: Fix and extend the running counters on Driver

Repair `earnings.currentWeek` with a weekly reset job, write acceptance and cancellation counters as events happen, and read them directly.

**Pros**: cheapest reads.
**Cons**: every counter must be updated on every path (the existing ones already drifted); periods like "this month" or "today" each need their own counter and reset; past data cannot be rebuilt into them without a backfill.

### Option 3: A daily summary per driver

A new collection with one row per driver per day, updated as trips end, read by summing rows.

**Pros**: fast at large scale; history stays cheap.
**Cons**: a second source of truth to keep in step with rides; needs a backfill and repair tooling; more to build than today's volume justifies.

## Rationale

Option 1 fits the forces: today's volume is small, the existing counters already show how stored totals drift, and computing at read time means past trips appear on day one without a backfill. Option 3 is the natural next step if reads ever measure slow, so it is a follow-up, not the starting point.

Smaller calls made during design, with the runner up:
- **Lagos time on the server** over the phone's timezone: one fixed answer for every driver; a wrong phone clock can't skew totals.
- **Missed offers worked out when read** over a timer writing `timeout`: the app's offer pop up closes after 30 seconds while the request stays open, so "unanswered for 30 seconds while still open" is derivable from `notifiedAt`, `matchedAt`, `cancelledAt` and `expiredAt` for past offers too, with no job to run.
- **Scheduled ride offers left out of acceptance** (runner up: count them): they arrive as broadcasts far ahead of time rather than a 30 second pop up, so treating silence as a miss would be unfair.
- **Driver cancels saved on the ride** over a new collection: it sits next to the similar `driversNotified` list and needs no new model; a lifetime only rate would not answer "this week".
- **A shared ride is one trip**, matching `stats.completedRides`; each passenger's ride carries its own `driverEarnings`, so earnings add them all without double counting.
- **Missing earnings count ₦0** over fare × commission: never show money that wasn't credited.
- **Opens on Today** (runner up: This week): the most common check during a shift.
- **Reviews anonymous**: riders' names are not needed for the feedback and the app already avoids exposing riders and drivers to each other.
- **`fl_chart`** (engineer's pick over a hand drawn chart): pure Dart, so still patchable over the air; more chart types later at the cost of a dependency.
- **No admin switch** (engineer's call, 2026-12-27, changed from a switch that started off): stats are part of the driver app and should always be there. The cost is that drivers on a server without the endpoint see a plain "not available yet" message (AC-3) until the API is deployed.
- **Route before `requireActiveDriver`**: the read is harmless, and pending drivers then see a friendly empty state instead of an error.
