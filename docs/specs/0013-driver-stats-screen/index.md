# 0013. Driver stats screen

**Date**: 2026-12-27
**Status**: Proposed

## Summary

Drivers get a My Stats screen in the driver menu that shows, for today, this week, this month or all time: what they earned (with a bar per day), how much is waiting to be paid to their bank, how many trips they did (rides and deliveries apart, with about how far and how long they drove), how often they accepted ride offers and cancelled trips, and their rating with the latest rider reviews. The numbers are worked out by drup-api from the trips themselves each time the screen opens, counted in Lagos time, so nothing new has to be kept in sync and nothing can drift. One small thing is recorded from now on to make the cancellation rate possible: which driver cancelled a ride, and when (missed offers are worked out from what is already saved). The screen ships behind a new admin switch that starts off.

## Rationale

Reasoning and options: see [rationale.md](rationale.md).

## Requirements

**User stories**:
- As a driver, I want to see what I earned today, this week, this month and in total, so that I know how my work is going without adding up trips myself.
- As a driver, I want to see my trips, acceptance and cancellation rates and my rating in one place, so that I can tell what to improve before it affects my account.
- As an operator, I want to switch the screen on only when the live API supports it, so that drivers never see a broken screen.

**Acceptance criteria**:

*Switch and entry*
- **AC-1**: A new admin switch `driver_stats_enabled` (boolean, default **off**, category `operations`, shown on the drup-admin Config page) controls the feature. The app reads it fresh as `driverStats` from `/config/app` each time the driver menu opens; while it loads, fails or is off, the My Stats item is hidden.
- **AC-2**: With the switch on, the driver menu shows **My Stats** directly under Ride History; tapping it opens the stats screen. It never appears in rider mode.
- **AC-3**: With the switch off, `GET /drivers/stats` answers 403 with "Driver stats aren't available right now." and the app shows that in plain words if a screen was already open.

*Periods*
- **AC-4**: The screen has four tabs, **Today**, **This week**, **This month**, **All time**, and opens on Today. Boundaries are in Africa/Lagos time, worked out by the server: Today from midnight; This week from Monday 00:00; This month from the 1st at 00:00; All time with no start. Every period ends now.

*Earnings*
- **AC-5**: The earnings total for a period is the sum of `fare.driverEarnings` of every ride the driver completed (`status: completed`, `driver` = them, `completedAt` inside the period), rides and deliveries together, shared ride passengers included (each passenger's ride carries its own share). A completed trip with no `driverEarnings` adds ₦0. Amounts show as whole Naira with thousands separators (₦12,500). There is no tips line.
- **AC-6**: Under the total, This week shows 7 bars (Monday to Sunday, days still to come empty), This month a bar per day of the month, and All time a bar per calendar month for the last 12 months ending this month; Today shows no chart. Each completed trip's earnings fall in the bar of its Lagos `completedAt` day or month. Tapping a bar shows that bar's date and amount.
- **AC-7**: Every tab shows the driver's money waiting to be paid to their bank (`earnings.pendingPayout`), labelled "Waiting to be paid to your bank", not limited to the period.

*Trips*
- **AC-8**: The trips section shows trips completed in the period, split into rides and deliveries (`rideType: delivery`). A shared ride counts as **one** trip: rides that joined another ride (`joinedRideId` set) add their earnings (AC-5) but not a trip, distance or time.
- **AC-9**: The trips section shows about how far the driver drove (sum of `estimatedDistance` of the counted trips, shown in km with one decimal, labelled "about") and time on trips (sum of `completedAt` minus `startedAt` for counted trips that have both, shown as hours and minutes).

*Acceptance and cancellation*
- **AC-10**: The acceptance rate for a period counts the driver's offers (`driversNotified` entries for them with `notifiedAt` in the period, on rides with no `scheduledTime`): **accepted** (`response: accepted`), **declined** (`response: declined`), and **missed** (no response, at least 30 seconds old, and the ride did not get matched, cancelled or expire within 30 seconds of `notifiedAt`). Offers with no response whose ride closed within those 30 seconds, and offers under 30 seconds old, are left out. Rate = accepted ÷ (accepted + declined + missed), as a whole percent, with the three counts shown. No counted offers shows "No ride offers in this period".
- **AC-11**: From release, each time a driver cancels a ride (app or partner ride), the ride records `{ driver, at, reason }` in a new `driverCancellations` list. Nothing else about cancelling changes, and `stats.cancelledRides` keeps counting as today.
- **AC-12**: The cancellation rate for a period = the driver's cancels (`driverCancellations` entries for them with `at` in the period) ÷ (trips completed in the period by AC-8 + those cancels), as a whole percent, with the count shown. With neither, it shows "No trips in this period". Cancels by riders, the system or admins never count.

*Rating and reviews*
- **AC-13**: The rating section shows the driver's all time average (one decimal) and number of ratings from `rating.average` and `rating.count`, the same on every tab; with no ratings it says "No ratings yet".
- **AC-14**: Below it, the 5 newest reviews of the driver (rides with `userRating.rating` where `driver` = them, newest `userRating.ratedAt` first), each with stars, comment (if any) and date. Riders are never named or identified.

*States and access*
- **AC-15**: First open of a tab shows a skeleton; reopening a tab shows its last numbers while it refreshes quietly. A failed read shows a plain words message with **Try again** and keeps any numbers already shown. Server errors are translated through `ErrorInterceptor` / `plainServerMessage`.
- **AC-16**: A period with no completed trips hides the zeros behind "No trips in this period yet" and "Go online to get ride requests"; rating and payout still show.
- **AC-17**: Any signed in driver session can read its **own** stats, approved or not (the route sits before `requireActiveDriver`); the driver is always taken from the session, never from a parameter. Rider sessions get 403.
- **AC-18**: The chart's grow animation is skipped when `prefersLessMotion(context)` is true; tabs, bars and Try again have touch targets of at least 48 px; text is at least 16 px for body copy and meets WCAG AA contrast in light and dark mode.

## Decision

**Chosen option**: Option 1: Work the stats out from the trips on each request.

drup-api gets one read endpoint, `GET /drivers/stats?period=`, that aggregates the driver's rides and offers in Lagos time; the app gets a My Stats screen behind a new admin switch, drawn with `fl_chart`. The only new stored data is a `driverCancellations` list on rides.

**Implementation skills**: `flutter-build-responsive-layout` (`flutter/agent-plugins`, `.claude/skills/flutter-build-responsive-layout/`) · `flutter-add-widget-test` (`flutter/agent-plugins`, `.claude/skills/flutter-add-widget-test/`) · `flutter-implement-json-serialization` (`flutter/agent-plugins`, `.claude/skills/flutter-implement-json-serialization/`)

## Feature design

**Data model sketch** (no new collections):

| Entity | Fields used | Change |
|---|---|---|
| **Ride** (existing) | `driver` (FK Driver), `status`, `rideType`, `completedAt`, `startedAt`, `joinedRideId`, `estimatedDistance` (meters), `fare.driverEarnings` (Naira), `userRating { rating, comment, ratedAt }` (the rider's rating of the driver), `scheduledTime`, `matchedAt`, `cancelledAt`, `expiredAt` | **New** `driverCancellations: [{ driver: ObjectId ref Driver (required), at: Date (required), reason: String (optional) }]`, default empty, `_id: false` |
| **Ride.driversNotified[]** (existing, one per offer) | `driver`, `notifiedAt`, `response` (`accepted` / `declined` / unset) | Read only |
| **Driver** (existing) | `rating.average`, `rating.count`, `earnings.pendingPayout` | Read only. `stats.completedRides` stays untouched (spec 0005 gates on it) |
| **SystemConfig** (existing) | key `driver_stats_enabled` | **New** default entry: boolean, `false`, `operations`, label "Driver stats screen", description "Let drivers see their earnings, trips, rates and reviews in My Stats. Off hides the menu item." |

New Ride indexes:
- `{ driver: 1, status: 1, completedAt: -1 }` (earnings, trips, bars)
- `{ 'driversNotified.driver': 1, 'driversNotified.notifiedAt': -1 }` (acceptance)
- `{ 'driverCancellations.driver': 1, 'driverCancellations.at': -1 }`, sparse (cancellation)
- `{ driver: 1, 'userRating.ratedAt': -1 }`, partial on `userRating.rating` existing (reviews)

Relationships: Driver 1:N Ride (`Ride.driver`); Ride 1:N offers (`driversNotified`), each N:1 Driver; Ride 1:N driver cancellations, each N:1 Driver.

**State transitions**: none. The feature reads ride states; it changes none.

**API surface**:

| Endpoint | Method | Key inputs | Key outputs | Auth | Key errors |
|---|---|---|---|---|---|
| `/drivers/stats` | GET | `period`: `today` \| `week` \| `month` \| `all` (required) | `period`, `range { from, to }`, `earnings { total, bars: [{ start, label, amount }] }`, `pendingPayout`, `trips { total, rides, deliveries, distanceMeters, durationSeconds }`, `acceptance { accepted, declined, missed, rate }`, `cancellation { cancelled, rate }`, `rating { average, count }`, `reviews: [{ rating, comment, ratedAt }]` (max 5) | bearer, driver session (`authorize(DRIVER)`), before `requireActiveDriver` | 403 switch off ("Driver stats aren't available right now."), 403 not a driver session, 422 bad `period` |
| `/config/app` | GET (existing) | none | adds `driverStats: boolean` (fallback `false`) | existing | existing |
| `/rides/:id/cancel` by a driver (existing flow, `ride.service.js` driver cancel) | existing | existing | also pushes a `driverCancellations` entry, on both the app ride path and the partner ride path | existing | existing |

`rate` fields are `null` when their denominator is 0; `bars` is empty for `today`; amounts are numbers in Naira, distances in meters, durations in seconds (the app formats them).

**Value sourcing**:

| Action | Value produced / displayed | Source |
|---|---|---|
| Menu | My Stats visible | `driverStats` from `/config/app` ← `driver_stats_enabled` (default false); hidden while loading or on error (AGENTS.md switch rule) |
| Stats read | Which driver | the session (`getDriverId(req)`), never a parameter |
| Stats read | Period start | derived: now in Africa/Lagos (fixed offset UTC+1, no daylight saving) floored to day, Monday, or 1st; none for `all` |
| Stats read | Earnings total | sum of `Ride.fare.driverEarnings` (missing = 0) over completed rides, `driver` = me, `completedAt` in range |
| Stats read | Bars | same rides grouped by Lagos day (`week`, `month`) or Lagos month (`all`, last 12 months); empty bars filled by the server; `label` = short weekday, day number, or short month |
| Stats read | Pending payout | `Driver.earnings.pendingPayout` |
| Stats read | Trips, rides, deliveries | count of completed rides in range with no `joinedRideId`; deliveries = `rideType: delivery` |
| Stats read | Distance | sum of `estimatedDistance` (meters) of counted trips |
| Stats read | Time on trips | sum of `completedAt − startedAt` of counted trips having both |
| Stats read | Accepted / declined / missed | `Ride.driversNotified` for me in range, non scheduled rides; missed rule in AC-10 using `notifiedAt`, `matchedAt`, `cancelledAt`, `expiredAt` |
| Stats read | Cancels | `Ride.driverCancellations` for me with `at` in range |
| Driver cancel | Cancel entry | `driver` = the cancelling driver, `at` = now, `reason` = the cancel request's reason |
| Stats read | Rating average, count | `Driver.rating.average`, `Driver.rating.count` |
| Stats read | Reviews | `Ride.userRating` of my rides, newest 5 |
| Screen | ₦ format, km, h min | app side formatting from the raw numbers above |

**Key invariants**:
- A driver only ever sees their own numbers.
- Earnings never include money that was not credited to the trip (`driverEarnings` missing counts 0; never fare × commission).
- A shared ride is one trip; its passengers' earnings all count.
- The endpoint writes nothing. `driverCancellations` is written only by the driver cancel flow.
- `stats.completedRides`, `stats.cancelledRides` and the free ride limit (spec 0005) behave exactly as before.

**Security model**: Read only, own data, from the session's driver. Reviews return stars, comment and date only (no rider id, name or phone, per the no phone numbers rule). No money moves, so no audit log entry; switching `driver_stats_enabled` is already audited by the admin config flow. No new rate limit beyond the API's existing limiter.

**App structure** (`lib/features/driver_stats/`):
- `model/driver_stats.dart` (parsed response), `repository/driver_stats_repository.dart` (dio call), `provider/driver_stats_provider.dart` (`FutureProvider.autoDispose.family` by period, kept alive while the screen is open so tabs show their last numbers), `ui/driver_stats_screen.dart` plus small section widgets.
- Switch: `driverStats()` in `AppConfigRepository` and a `driverStatsEnabledProvider` (autoDispose, read when the drawer builds).
- Route: `AppRoutes.driverStatsRoute` in `app_router.dart`; menu item in `driver_app_drawer.dart`.
- Chart: `fl_chart` (pure Dart, so the feature can ship as a Shorebird patch on 1.0.3+4), colours from `context.colors`, durations from `app_dimen.dart`.

**Configuration required**: none (no new env vars). One new admin config key, `driver_stats_enabled`.

**Critical test scenarios**:
- Happy path: a driver with completed rides, a shared ride with a joiner, and a delivery this week gets the right total, one trip for the shared ride, a rides and deliveries split, 7 bars with each trip on its Lagos day, verifies **AC-4**, **AC-5**, **AC-6**, **AC-8**
- Lagos boundary: a trip completed at 23:30 UTC on a Sunday counts in Monday (Lagos) and in the new week, verifies **AC-4**, **AC-6**
- Missed offers: an unanswered offer whose ride was matched by someone else 10 seconds later is left out; one whose ride stayed open 2 minutes counts as missed; one 5 seconds old is left out, verifies **AC-10**
- Cancel record: a driver cancel on an app ride and on a partner ride each leave one entry with that driver after the ride is unassigned, and the period rate uses it, verifies **AC-11**, **AC-12**
- Failure case: missing `driverEarnings` adds ₦0; a read failure keeps old numbers and shows Try again, verifies **AC-5**, **AC-15**
- Auth/permission: switch off gives 403 with the plain message; a rider session gets 403; another driver's id cannot be passed, verifies **AC-3**, **AC-17**

## Build plan

Tracer bullet: the first slice is a thin thread through server, switch, menu and screen; later slices thicken one section at a time.

1. **Slice 1, the thread.** drup-api: `driver_stats_enabled` default entry and the `driverStats` field in `appConfig.controller.js`; `GET /drivers/stats` (period validation, Lagos ranges, switch guard, placed before `requireActiveDriver`) returning `period`, `range`, `earnings.total` and `trips.total`; the `{ driver, status, completedAt }` index; regression tests. App: `driverStats()` switch, My Stats drawer item, route, screen with the four tabs showing earnings total and trip count, with skeleton, error with Try again, and empty state; widget tests. Satisfies **AC-1**, **AC-2**, **AC-3**, **AC-4**, **AC-15**, **AC-16**, **AC-17**
2. **Slice 2, earnings detail.** Server bars (day, month, 12 months, filled gaps) and `pendingPayout`; app adds `fl_chart`, the bar chart with tap to see a bar, reduced motion, and the payout line. Satisfies **AC-5**, **AC-6**, **AC-7**, **AC-18**
3. **Slice 3, trips detail.** Shared rides counted once, rides and deliveries split, distance and time; app trips section. Satisfies **AC-8**, **AC-9**
4. **Slice 4, rating and reviews.** Rating from the driver, newest 5 reviews with the partial index; app section, riders anonymous. Satisfies **AC-13**, **AC-14**
5. **Slice 5, acceptance.** Offers aggregation with the missed rule and its index; app section with counts and "No ride offers in this period". Satisfies **AC-10**
6. **Slice 6, cancellation.** `driverCancellations` field and index on Ride; push an entry in both driver cancel paths; period rate in the endpoint; app section. Satisfies **AC-11**, **AC-12**
7. **Slice 7, check.** Write `verify.md`; check every AC on a phone against the local API with the switch on and off, in light and dark mode. Satisfies **AC-1** to **AC-18**

## Consequences

**Positive**:
- Numbers always match the trips; nothing to keep in sync, so nothing drifts (unlike `earnings.currentWeek`).
- Past trips show up straight away for earnings, trips, time, distance, rating and acceptance.
- Ships dark behind a switch, and as a Dart only Shorebird patch.

**Negative / tradeoffs**:
- Each open runs a few aggregations; fine at today's volume, but a busy driver's All time read grows with their history (see Follow-up).
- Cancellation rates start empty: cancels before release were never recorded per driver.
- Distance is the booked route estimate, not what was driven.
- Acceptance counts only instant requests; scheduled ride offers are left out.
- `fl_chart` is a new dependency to keep updated.

**Neutral**:
- `earnings.currentWeek` and `stats.acceptanceRate` stay wrong and unused by this screen.
- The live API needs this drup-api release before the switch is turned on.

## Follow-up

- [ ] If All time reads get slow (say over 500 ms for busy drivers), add a daily summary per driver; measure first.
- [ ] `earnings.currentWeek` is never reset and `stats.acceptanceRate` is never updated; remove or fix them so admin screens stop showing wrong values.
- [ ] Record real driven distance when a trip ends, if drivers ask for accurate kilometres.
- [ ] Hours online are not tracked; a future spec if wanted.
- [ ] `stats.cancellationRate` is written in the driver cancel flow but is not in the Driver schema, so it is silently dropped; tidy it when slice 6 touches that code.
- [ ] Record in `AGENTS.md` `## Agent skills` that no fl_chart Agent Skill was installed (Declined: unverified community skill `fl-chart`), so it isn't offered again (`/sync` owns that).
