# 0007. Multi stop deliveries: rationale

## Context

Today a delivery is one Ride with one pickup, one drop, one recipient and one package (drup-api `ride.model.js`). Senders who need several parcels moved book several deliveries, paying a base fare each time and tying up several drivers. Shops collecting from suppliers, or sending to several customers, are the users this hurts most.

Pieces already exist but don't fit. Rides accept a `stops` list (up to 3), but pricing ignores it (`maps.service.getDistanceMatrix` drops waypoints) and the driver app never shows it. Shared rides have a `passengers` list with per passenger status, the nearest existing pattern for several stops. The driver app already calls the Google Routes API for directions (spec 0006), one leg at a time; the server has no Routes client yet. drup-api uses no MongoDB transactions: money moves are single conditional writes with fixed references (`wallet.service.js`). The partner API is strictly single drop. The wallet can't go below zero (`balance` has a minimum of 0).

Forces: senders pay up front, so any cost that appears mid trip (a return leg) needs a way to be collected later. Parcels on board are the main risk: a failed stop must never leave a parcel with no next step. Old driver apps in the field don't understand stops. Google charges more for optimised routes. The team is small, so the design should reuse the Ride lifecycle, matching, sockets and payment rather than add a new system.

## Options considered

### Option 1: One Ride with an ordered stops list (chosen)

A `deliveryStops` list inside the Ride, in visit order, with per stop status, contact, package, code and proof. The Ride keeps one status, payment and driver.

**Pros**: reuses matching, payment, sockets, the booking lock and the partner status mapping; every stop change is one atomic write to one document, which then gates the idempotent money step; mirrors the shared ride `passengers` pattern the team knows.
**Cons**: the Ride document grows; per stop endpoints and a second driver flow are needed; queries across stops need array operators.

### Option 2: Separate DeliveryStop collection

Each stop is its own document linked to the Ride.

**Pros**: stops can be queried and indexed on their own; the Ride stays small.
**Cons**: every read needs a second lookup; stop and Ride updates need a transaction across collections to stay consistent; more code paths for the same behaviour.

### Option 3: Parent order with one Ride per leg

An Order groups several normal single delivery Rides.

**Pros**: reuses the single delivery code most; each leg could go to a different driver.
**Cons**: one driver doing several Rides breaks the one current ride per driver rule; separate prices remove the saving that makes multi stop worth booking; failures and returns span documents.

## Rationale

Option 1 fits the forces best: parcel custody needs atomic stop changes, which one document gives for free, and each money step hangs off that one winning write with a fixed reference, and the small team keeps a single lifecycle, matching path and payment flow. Option 3 was closest to existing code, but the engineer chose one driver per trip, and one Ride per leg can't express that without breaking the driver's one current ride rule.

Decisions settled with the engineer during design:
- **Shapes**: only one side has several stops (many pickups to one drop, or one pickup to many drops), 3 to 5 stops. A free mix needs pickup before drop ordering, which makes routing, pricing and failures much harder for little gain.
- **Order**: the fastest by driving time, from Google Routes `optimizeWaypointOrder`, traffic unaware so the estimate and booking agree (a new server client; the app already uses Routes for spec 0006). Google keeps the ends fixed, so each candidate end (or start) is tried, at most 4 calls. Runner up: pick the farthest stop as the end, one call, nearly as good.
- **Pricing**: the full route plus a `stopFee` per stop beyond the first two, set on each pricing rule so a van stop can cost more than a bike stop. Runner up: route distance only, which doesn't pay drivers for time at each stop.
- **Failures**: the driver waits (config, default 10 minutes), fails the stop with a reason and carries on. Failed drops come back on a return stop at the end, charged at a return fare fixed at booking (distance and time, no base fare) so the sender sees it in advance. Failed pickups refund that stop's fee. If nothing can be collected, the trip is cancelled with the normal cancellation fee to the driver.
- **Money owed**: the return is charged from the wallet afterwards; what the balance can't cover goes to a separate `wallet.owed`, which blocks booking until a top up clears it. Runner up: let the balance go negative, rejected because every reader of `balance` would have to handle negatives.
- **Old apps**: offers go only to drivers whose app reports `multi_stop_v1`. A feature flag beats a version number: no new package to read the build number (which would also be a native change that over the air patches can't deliver), and it can't be wrong after a hotfix release.
- **Partners**: an optional `stops` list in v1, additive, with the return added to the final fare. Runner up: new v2 endpoints, rejected as two contracts to maintain.
- **Rollout**: an admin config switch, off by default, so the API, app and admin pricing can ship ahead of launch.

Choices settled at write time (the engineer delegated these):
- **Stop updates**: new per stop endpoints (arrive, collect, deliver, fail), with the old single endpoints refusing multi stop Rides, so an outdated app can't act on the wrong stop.
- **Pickup contacts' texts**: the "heading to you" text goes to the next stop's contact for pickups as well as drops, so a shop knows when to have the parcel ready. Runner up: text recipients only.
- **Booking recomputes the order and fare** instead of trusting the estimate, the same as single deliveries today. Runner up: store the estimate and book from it, which saves Maps calls but adds an estimate store and expiry.
- **Stall check**: reuse the existing every minute cron and `Driver.currentLocation.updatedAt`, flag once, clear on the next update. Runner up: a dedicated job queue, unnecessary at this volume.

## Cross check

An independent read on another model (Fable) found 15 gaps and soundness problems in the first draft. The engineer chose to apply every recommended fix. The main ones: a return stop can't fail (it stalls to support instead), no MongoDB transactions (conditional claim plus fixed wallet references), a separate `chargeOrOwe` and owed clearing in every wallet credit, one `stopFeeEach` instead of a fee per stop, partner quote storage and `partnerFare.adjustments`, card refunds through `refundRidePayments`, traffic unaware routing with an `expectedTotal` price check, the return order planned at booking, the feature check in `acceptRide` and the scheduled broadcast, no driver cancel once a stop has moved, no codes on sockets, a tracking link per stop, and a cron that sets and clears stalls.

## App gaps settled on 2026-12-21

A first `/develop` run found four values the app needed with no named source. The engineer settled them:

- **How the app reads the switch (AC-1)**: a new signed in `GET /api/v1/config/app` returning only allow listed values, starting with `multiStopDeliveries`, read when the delivery location screen opens and failing closed. Runner up: the flag on the user profile response, rejected because it mixes a global setting into a per person read that the app only refreshes at sign in.
- **Directions to the current stop (AC-13)**: spec 0006 is built first, and this spec adds a stop rule to its `DriverRoutePlanner` with the stop id in the leg key. One route system, no throwaway code. Runner up: only an "Open in Google Maps" button per stop, so 0007 wouldn't wait, rejected as a weaker driver experience that would be reworked once 0006 landed.
- **The tracking page (AC-21)**: drup-api serves a plain HTML page at `<SERVER_URL>/track/<token>`, the same way it already serves the payment callback page, so no new web app or env var is needed. The driver's distance shows only while that stop is current, so the page never hints at where other stops are.
- **The Fail countdown (AC-12)**: the server stores `waitEndsAt` at Arrive and returns `waitSecondsLeft` on its own clock, so the app and server share one rule, a wrong phone clock can't skew it, and a config change can't move a stop already waiting.

## Cross check of the app gap edits (2026-12-21)

An independent read on another model (Sonnet) found 18 gaps in these edits; the engineer chose to apply every recommended fix. The main ones: the scheduled first text now comes from the every minute cron 30 minutes ahead, because becoming the active job is an app only event the server never sees; the driver's job endpoints carry `deliveryStops` without codes or tokens, and the app refreshes them after each action; return stops get their own card wording, wait timer and tracking token; Arrive needs the driver within 300 m of the stop with a fresh location, and positions are recorded at Arrive and Fail, so a driver can't fail a drop from elsewhere and trigger the return fare; the countdown runs from `waitSecondsLeft`, not the phone clock; "Call support" gets its number from a new `support_phone` config value; the tracking page (now AC-25) has a full status table, shows the driver only while its stop is next and the trip is underway, escapes input, sets privacy headers, is rate limited, and its tokens expire 7 days after the trip ends; switching the feature off never stops trips already running.

### Help requests live on the stop, not in `stalledAt` (settled 2026-12-21)

The first draft had "Call support" at a stuck return stop set the Ride's `stalledAt`, the same field the stall cron sets and clears from the driver's location. A driver waiting at that stop keeps sending locations, so the cron would have cleared the help stall within a minute and a later silence could never alert. The help request now lives on its stop (`helpRequestedAt`, then `helpClosedAt`, `helpClosedBy`, `helpNote` when an admin closes it), and `stalledAt` means only that the driver went silent. The sender's notice shows while either is open. This also gives support a record of which stop needed help and when. Runner up: one `stalledAt` with a `stallReason` of help or silent, which the cron would have to skip for help; rejected because every stall check would need to remember the reason, and it records nothing per stop.


### Refunds before a nothing collected cancel (settled 2026-12-22)

On a many pickups trip, each failed pickup refunds a stop fee (AC-16). If every pickup then fails, the trip is cancelled with the normal refund less the cancellation fee (AC-17). Read literally, the two stack: the sender would get the stop fees back twice, once per failed pickup and again inside the full cancel refund. The cancel refund now also keeps the stop fees already refunded (`fare.refunds`), and the last pickup gets no stop fee refund of its own, so the sender ends with exactly what they paid less the fee. The engineer chose this during the step 10 build. Runner up: keep only the fee and let the stop fee refunds sit on top, rejected because it pays back more than the sender paid less the fee, for no reason the sender would expect.
