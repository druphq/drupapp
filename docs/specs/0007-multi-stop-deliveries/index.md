# 0007. Multi stop deliveries

**Date**: 2026-12-21
**Status**: In Progress

## Summary

A sender can book one delivery that collects from several places and brings everything to one address, or collects from one place and drops at several addresses. One driver does the whole run in the fastest order, which Google works out, for one price: the route plus a fee for each extra stop. Every drop gets its own recipient, code and proof. When a stop fails, the driver waits, skips it, and either returns the parcels at the end or refunds that stop, so no parcel is left in limbo. It works in the Drup app and the partner API, behind an admin switch that is off by default.

## Rationale

Reasoning and options: see [rationale.md](rationale.md).

## Requirements

**User stories**:
- As a sender, I want to send parcels to several addresses in one booking, so that I pay for one run instead of several deliveries.
- As a sender, I want one driver to collect from several shops and bring everything to me, so that I get it all at once.
- As a recipient, I want my own code and a text when the driver is heading to me, so that I'm ready and the right person gets my parcel.
- As a driver, I want to see every stop in order and work through them one at a time, so that I know my load and where to go next.
- As a partner platform, I want to send several drops in one API call, so that my merchants can dispatch a delivery round.
- As an admin, I want to switch the feature on and be alerted when a loaded trip stalls, so that I can launch safely and step in fast.

**Acceptance criteria** (the contract):

*Shape and switch*
- **AC-1**: When the config value `multi_stop_deliveries_enabled` is false (the default), the app shows no "Add pickup" or "Add drop" button, the app API refuses a request with `stops` (403, "Deliveries with several stops aren't available yet."), and the partner API refuses it with the problem `multi-stop-unavailable`. Single deliveries work exactly as today whatever the value. The app learns the value from `GET /api/v1/config/app` (`multiStopDeliveries`), read each time the delivery location screen opens; while that read is loading or if it fails, the buttons stay hidden, so a sender is never offered something the server will refuse. The read is fresh on every screen open (no cache kept beyond the screen), so an admin's change shows the next time the screen opens. If stops are already entered and a later estimate or booking gets the 403, the app keeps what was entered and shows the server's message. Turning the switch off only stops new multi stop estimates and bookings: trips already booked or running carry on as normal, with every stop endpoint, text and tracking page still working. The driver app never reads `/config/app` for this; offers follow `appFeatures` (AC-9).
- **AC-2**: A multi stop delivery has exactly one of two shapes: one pickup and 2 to 4 drops (`many_drops`), or 2 to 4 pickups and one drop (`many_pickups`). So it has 3 to 5 stops. Any other mix or count is refused (422) with a plain message saying what is allowed. A delivery with no `stops` is a single delivery (`deliveryShape: single`).

*Pricing and order*
- **AC-3**: The delivery estimate with `stops` returns, for each vehicle offered under spec 0002's rules, the stops in visit order, total distance and time, and a fare whose parts are: the route fare for the whole ordered route (the rule's base fare, per km and per minute on the full distance and time), the package surcharge for the largest package, and `stopFees` = `stopFeeEach` × (number of stops − 2), where `stopFeeEach` is the rule's `stopFee`. It also returns `returnFare`, shown to the sender as a possible extra (AC-15).
- **AC-4**: The visit order is the fastest by driving time, using Google's traffic unaware routing (`routingPreference: TRAFFIC_UNAWARE`), so an estimate and the booking made from it agree and a trip scheduled days ahead isn't ordered by today's traffic. For `many_drops` the pickup is the start; the server asks the Google Routes API once for each drop as the end, with the other drops as stops Google may reorder (`optimizeWaypointOrder`), and keeps the route with the shortest duration. For `many_pickups`, it mirrors this: the drop is the end, and each pickup is tried as the start. Ties go to the first candidate in the order the sender entered.
- **AC-5**: If any Routes call fails or takes longer than 3 seconds (no retry), the estimate or booking answers 503 with "We couldn't plan this route right now. Try again." The app shows that message with a Try again button (48px), and no price or Continue is shown. Nothing is priced or booked on a guessed order.
- **AC-6**: The vehicle rules from spec 0002 hold, judged by the largest package across all stops: a motorcycle is offered and accepted only when every package is small or medium.

*Booking*
- **AC-7**: Booking with `stops` works out the order and fare again (as AC-3 and AC-4) and creates one Ride with `deliveryShape`, the `deliveryStops` list in visit order, the top level `pickup` set to the first pickup and `dropoff` to the final drop, `recipient` copied from the final drop's contact, `package` copied from the largest package, `fare.stopFeeEach`, the booked `returnFare` and the planned return order (AC-15), and a separate 6 digit code for every drop. The request carries `expectedTotal` (the total the sender saw); if the new total differs, booking answers 409 "The price changed to ₦X. Check it and book again." with the new estimate, and the app shows it for the sender to confirm. Every stop needs a contact name and phone; every stop on the "many" side needs a package description and size; the single stop's package is optional.
- **AC-8**: The scheduling window (instant, or 1 hour to 7 days ahead), the booking lock, the 5 scheduled bookings limit from spec 0003, and payment (card through Paystack or wallet) work as for single deliveries. A sender with `wallet.owed` above 0 can't book any ride, shared ride seat or delivery (the check lives in `assertCanBook`, which every booking path calls): the API refuses with "You owe ₦X from a returned delivery. Top up your wallet to book again." and the app shows that message with a Top up button.

*Matching and the driver*
- **AC-9**: Offers for a multi stop delivery, both instant (`notifyNearbyDrivers`) and scheduled (the scheduled broadcast job), go only to drivers whose `appFeatures` include `multi_stop_v1`, and whose vehicle matches under spec 0002. `acceptRide` refuses anyone else (409, "Update the Drup app to take deliveries with several stops."). `appFeatures` is overwritten each time a driver goes online, so a downgraded app loses the feature. Old driver apps keep receiving single deliveries only.
- **AC-10**: The assigned driver sees every stop in visit order with its address, contact name and phone, notes and package, but never any code or tracking token. The driver's active job (`GET /rides/driver/active`), accepted jobs list (`getDriverScheduledRides`), the ride GET and every stop endpoint response carry `deliveryStops` with `deliveryCode` and `trackToken` removed. After each stop action the driver app replaces its active job's `deliveryStops` and status with the response (which includes any new return stops), and it refetches the active job when the app comes back to the front and on `delivery:stop_updated` for its ride, so an admin closing a stuck return stop reaches the driver. Only the current stop (the first stop in order that is neither done nor failed) can be acted on. The others are shown read only.
- **AC-11**: The driver works each stop with: Arrive, then Collect (pickup) or Deliver (drop or return, with the recipient's code, who received it, and optional photo and notes). A wrong code is refused with "That code doesn't match. Ask the recipient to check their text." The Ride moves to `driver_arriving` on the first Arrive, to `in_progress` on the first Collect, and to `completed` when every stop, including any return stops, is done (or failed, for pickups and drops). Collect has no wait and no code.
- **AC-12**: Arrive is accepted only when the driver's `currentLocation` was updated in the last 2 minutes and is within `delivery_arrive_radius_meters` (config, default 300) of the stop; otherwise it is refused (409, "You need to be at this stop to tap Arrive. Check your location is on."). The driver's position is recorded on the stop at Arrive and at Fail (`arriveLocation`, `failLocation`) so support can settle disputes. A stop of any kind can move past its wait only once `delivery_stop_wait_minutes` (config, default 10) have passed since `arrivedAt`: at Arrive the server stores `waitEndsAt` (= `arrivedAt` + the wait at that moment) on the stop, and every response carrying a stop also returns `waitSecondsLeft` (worked out on the server's clock, never below 0). The app counts down from `waitSecondsLeft`, not from its own clock. A later change to the config value doesn't move a stop that has already arrived. A pickup or drop can be failed after the wait; the server refuses an earlier fail (409, "The wait isn't over yet."). Fail needs a reason: no answer, wrong address, refused, closed, or other with a note. A return stop can't be failed: after the wait the driver app offers "Call support", which calls the `help` endpoint (refused before `waitEndsAt`, 409); the server records the request on that stop as `helpRequestedAt` (only the first tap sets it and alerts; a repeat answers the same with no second alert), sends one admin notification, emits `delivery:help_requested` {rideId, stopId} to the sender, and answers with `supportPhone` (config `support_phone`), which the app opens in the phone dialer. A help request never touches the Ride's `stalledAt` (AC-23), so the driver's location updates while waiting can't clear it. The Ride stays `in_progress` until an admin closes that return stop through the admin API with a note: the stop becomes `done` with `helpClosedAt`, `helpClosedBy` and `helpNote` recorded, and the Ride completes if no stop is left open.
- **AC-13**: Spec 0006 (driver route directions) is built first; this spec extends it. For a Ride with a non empty `deliveryStops`, 0006's `DriverRoutePlanner` returns the current stop (AC-10) instead of the Ride's top level pickup or dropoff: kind `package` for a pickup stop, `dropoff` for a drop or return stop, place name from the stop's address, and the stop's `_id` added to the leg key, so finishing or failing a stop starts a new leg and a new route fetch (0006 AC-5). The ride card wording ("to the package", "to drop off", "You're at…") and the "Open in Google Maps" button (0006 AC-4, AC-8) follow that stop. The stop rule replaces 0006's status rule (0006 AC-2) entirely for these Rides, because `in_progress` can still mean more pickups on a `many_pickups` trip. 0006's window (0006 AC-1) uses only the Ride's `scheduledTime`. A return stop gets its own kind `return`, so the card says "to return the parcels" and "You're at the return". On every multi stop Ride the card shows the stop's place name (as 0006 does for shared trips) and a "Stop 2 of 4" label, counting return stops in the total. With an empty `deliveryStops`, 0006's own rules apply unchanged.
- **AC-14**: Once any stop has left `pending` (arrived, done or failed), the driver app offers no cancel, and the server refuses a driver cancel (409, "Contact support to hand this delivery back."). Before that, a driver cancel puts the Ride back to matching as today. The old pickup-package and deliver endpoints refuse a multi stop Ride (409, "Update this delivery one stop at a time. Please update the Drup app.").

*Failures and money*
- **AC-15**: On a `many_drops` trip, when one or more drops fail, one return stop (kind `return`) is added after the last drop, at the pickup, with the pickup contact as receiver and its own code sent to that contact. On a `many_pickups` trip, when the drop fails, one return stop is added for each pickup that was collected, in the return order planned at booking (no Google call mid trip), each with its own code sent to that pickup's contact. In both cases the booked `returnFare` is charged once: for an app sender, taken from the wallet balance in one write, and any part the balance doesn't cover is added to `wallet.owed` (reference `RETURN-<rideNumber>`); for a partner, added to `partnerFare.adjustments.returnFare` (AC-24).
- **AC-16**: On a `many_pickups` trip, each failed pickup refunds `fare.stopFeeEach` to the sender's wallet (for card payers too; reference `STOPREFUND-<stopId>`), never more in total than `fare.stopFees`, recorded in `fare.refunds`; for a partner it is added to `partnerFare.adjustments.refunds`. If every pickup fails, the trip ends as in AC-17, and the last pickup gets no refund of its own (the cancel covers it).
- **AC-17**: On a `many_drops` trip, if the pickup fails (or on `many_pickups`, if every pickup fails), nothing is on board, so the Ride is cancelled: the sender's payment is refunded the way any cancel is today (`refundRidePayments`, to the original card or wallet), keeping the `cancellation_fee` config value plus any stop fees already refunded for failed pickups (`fare.refunds`, AC-16), so the sender never gets back more than they paid less the fee, and the driver is credited that fee (reference `CANCELFEE-<rideNumber>`). A refund that fails follows the existing failed refund path. A partner is charged only that fee.
- **AC-18**: The sender can cancel until the first Collect, with the same refund rules as single deliveries. After that, cancel is refused (409, "The driver has already collected parcels, so this delivery can't be cancelled. Contact support if something's wrong.").
- **AC-19**: The driver is credited once, when the Ride completes (reference `EARN-<rideNumber>`): `driver_commission_percentage` × (`fare.totalFare` − `fare.refunds` + `fare.returnCharged`). `fare.returnCharged` is the full `returnFare` whether the sender paid it or it went to `owed` (Drup carries that debt).
- **AC-20**: Every wallet credit (top up or refund) first clears `wallet.owed`, and only the rest goes to the balance. The existing wallet read returns `owed`, and the wallet screen shows it.

*Messages and tracking*
- **AC-21**: The first stop's contact gets "Your Drup driver is heading to you now." with their tracking link when a driver accepts an instant trip, or, for a scheduled trip with a driver assigned, when the every minute cron finds `scheduledTime` is 30 minutes away or less (the same window as spec 0006's `driverRouteWindow`), guarded by `nextTextSentAt` so it sends once. At the first Collect, every drop recipient gets a text with their code and their own tracking link (for `many_pickups`, the one recipient gets it then). When the driver finishes or fails a stop, the next stop's contact gets the "heading to you" text with their link (pickups and drops alike; a pickup contact's text says the driver is coming to collect). Return contacts get their code and link when the return stop is added. Every stop's text goes on its own, even when several stops share a phone number, because each carries its own code and link. Partner deliveries send these texts too, to the phones the partner gave, as single partner deliveries do today. A failed text is logged and never blocks a stop action.
- **AC-25**: Each tracking link (`<SERVER_URL>/track/<trackToken>`) opens a small plain HTML page served by drup-api, like the payment callback page it already serves. It shows only that stop's address and one status line, and never a code, a driver name, a plate or any other stop:
  - Ride not yet matched, or stop `pending` and not current: "Your delivery is booked" (pickup contact: "A driver will come to collect").
  - Stop `pending` and current: "Your driver is on the way" (pickup contact: "Your driver is coming to collect").
  - Stop `arrived`: "Your driver is here".
  - Stop `done`: "Delivered" (drop), "Collected" (pickup), "Returned to you" (return).
  - Stop `failed`: "We couldn't deliver this" (drop) or "We couldn't collect this" (pickup).
  - Return stop `pending`: "Your parcels are coming back to you" (with "on the way" wording once current).
  - Ride cancelled: "This delivery was cancelled". Ride completed: the stop's final line above. A stalled Ride shows nothing extra.
  Only while the Ride is `driver_arriving` or `in_progress`, this stop is current and still `pending`, and `Driver.currentLocation.updatedAt` is under 5 minutes old, the page also shows how far the driver is (straight line, to 0.1 km) and a "See the driver on Google Maps" link at the driver's last position; at any other time no driver position shows. The page refreshes itself every 15 seconds while the Ride is active and stops refreshing once it is completed or cancelled. It works without JavaScript, is English only, HTML escapes every value that came from a person (addresses, names, notes), and sends `Cache-Control: no-store`, `Referrer-Policy: no-referrer` and `X-Robots-Tag: noindex`. It is rate limited to 60 requests a minute per IP. A token is valid until 7 days after the Ride is completed or cancelled; an unknown, expired or erased token gets a plain "This tracking link isn't valid" page (404). Return stops get their token when they are added.
- **AC-22**: The sender's delivery screen shows every stop in order with its status (waiting, driver there, collected or delivered, failed with reason), the proof for each delivered stop, any return stops, and the final charges (fare, refunds, return fare). It updates live from the `delivery:stop_updated` socket event (which never carries codes; the sender's codes come from the delivery GET).
- **AC-23**: If a Ride has collected parcels and the driver's location (`currentLocation.updatedAt`) hasn't updated for `multi_stop_stall_minutes` (config, default 20), the every minute cron sets `stalledAt`, sends one admin notification for that stall, and emits `delivery:stalled`; the sender's screen shows "We're checking on your delivery." The same cron clears `stalledAt` and emits `delivery:resumed` when the location updates again, so a later stall alerts again. `stalledAt` means only that the driver went silent: a help request (AC-12) lives on its stop, and this cron neither sets nor clears it. The sender's notice shows while `stalledAt` is set or any stop has an open help request (`helpRequestedAt` set, `helpClosedAt` empty).

*Partner API*
- **AC-24**: Partner quotes and deliveries accept an optional `stops` list with the same shapes and limits; without it they behave exactly as today. Quotes store and return the stops, their order, fare parts and `returnFare`; a create naming a multi stop quote must send the same number of stops, each within 50 metres of the quoted one. The `serviceFee` part applies to the route fare as today. At completion `partnerFare` gains `adjustments` {returnFare, refunds} and `finalAmount` (all integer kobo), sent in the completed webhook and on GET. GET and every webhook payload include `stops` with each stop's status, times, fail reason and proof link. Each stop status change sends a `delivery.stop_updated` event. The OpenAPI document is regenerated.

## Decision

**Chosen option**: Option 1: One Ride with an ordered stops list.

One Ride holds the whole run as a `deliveryStops` list, ordered by the Google Routes API, priced on the full route plus a fee per extra stop, and worked one stop at a time through new per stop endpoints. The decision rests on Google Routes waypoint optimisation (new on the server; only the app calls Routes today), the existing Ride lifecycle and wallet references, and an admin config switch.

## Feature design

**Data model sketch** (Mongo, drup-api):

`Ride` (existing; new fields only)
| Field | Type | Rules |
|---|---|---|
| `deliveryShape` | `single` \| `many_pickups` \| `many_drops` | required, default `single`, indexed with `status` |
| `deliveryStops` | [DeliveryStop] | empty for `single`; 3 to 5 at booking, plus return stops |
| `returnFare` | Number (naira) | set at booking for multi stop, else 0 |
| `plannedReturnOrder` | [ObjectId] | `many_pickups` only: pickup stop ids in return order, worked out at booking |
| `fare.stopFeeEach` | Number | the rule's `stopFee` at booking |
| `fare.stopFees` | Number | `stopFeeEach` × (stops − 2) |
| `fare.refunds` | Number | default 0; failed pickup refunds |
| `fare.returnCharged` | Number | default 0; return fare actually charged |
| `stalledAt` | Date \| null | AC-23: the driver went silent. Set and cleared only by the stall cron; a help request never sets it |
| `pickup`, `dropoff`, `recipient`, `package` | existing | mirrored from stops (AC-7), so old readers keep working |

`DeliveryStop` (subdocument of Ride; 1 Ride : N stops)
| Field | Type | Rules |
|---|---|---|
| `_id` | ObjectId | the id per stop endpoints take |
| `kind` | `pickup` \| `dropoff` \| `return` | required |
| `order` | Number | required, unique in the Ride, 1 based |
| `location` | coordinates [lng, lat] + address | required, same shape as `pickup` |
| `returnsStop` | ObjectId \| null | return stops only: the pickup stop it returns to |
| `contact` | { name (req), phone (req), notes } | |
| `package` | { description, size (small/medium/large/xl), fragile } | required on the "many" side |
| `status` | `pending` \| `arrived` \| `done` \| `failed` | default `pending` |
| `arrivedAt`, `doneAt`, `failedAt` | Date | |
| `waitEndsAt` | Date | set at Arrive for every stop kind: `arrivedAt` + `delivery_stop_wait_minutes` at that moment (AC-12) |
| `arriveLocation`, `failLocation` | coordinates [lng, lat] + `recordedAt` | the driver's `currentLocation` at Arrive and at Fail (AC-12) |
| `failReason` | `no_answer` \| `wrong_address` \| `refused` \| `closed` \| `other` | required when failed |
| `failNote` | String | required when reason is `other` |
| `deliveryCode` | String (6 digits) | drops and returns; stripped from driver responses by `hideDeliveryCode` |
| `nextTextSentAt` | Date | AC-21, so the "heading to you" text sends once (also guards the scheduled first text from the cron) |
| `trackToken` | String | random (at least 128 bits, URL safe), unique, partial index (only where set, since older Rides have none); set at booking and when a return stop is added; removed from every driver response; cleared by the partner erase; valid until 7 days after the Ride ends (AC-25) |
| `proof` | { receivedBy, photo, photoAsset, notes, mediaExpiresAt } | drops and returns |
| `helpRequestedAt` | Date \| null | return stops only: set once by the `help` endpoint (AC-12) |
| `helpClosedAt`, `helpClosedBy`, `helpNote` | Date, admin id, String | set when an admin closes a return stop that asked for help (AC-12) |

`PricingRule` (existing): `stopFee` Number, default 0, min 0.
`User.wallet` (existing): `owed` Number, default 0, min 0.
`Quote` (partner, existing): `stops`, `orderedStops`, `returnFare`, `plannedReturnOrder`.
`Ride.partnerFare` (existing): `adjustments` { returnFare, refunds } and `finalAmount`, integer kobo.
`Driver` (existing): `appFeatures` [String], set on going online.
`Config` (existing collection): `multi_stop_deliveries_enabled` (false), `delivery_stop_wait_minutes` (10), `multi_stop_stall_minutes` (20), `default_delivery_stop_fee` (0, used when no rule matches and fallback rates price the trip), `delivery_arrive_radius_meters` (300), `support_phone` (no default; the admin sets the support line).

**State transitions**:
- Ride (unchanged enum): `booked` → `confirmed` (paid) → `matched` → `driver_arriving` (first Arrive) → `in_progress` (first Collect) → `completed` (every stop done or failed). `cancelled` from `booked`, `confirmed`, `matched`, `driver_arriving` by the sender (AC-18), or automatically when nothing can be collected (AC-17).
- DeliveryStop: `pending` → `arrived` → `done`, or `arrived` → `failed` (after the wait). Only the current stop may move. Return stops are only ever added, never removed.

**API surface** (app API, `/api/v1`):
| Endpoint | Method | Key inputs | Key outputs | Auth | Key errors |
|---|---|---|---|---|---|
| `/deliveries/estimate` | POST | `stops`: [{kind, location, packageSize}] (opt; omitted = single), `vehicleType` (opt) | `estimates[]`: vehicleType, pricedByRule, `orderedStops` (input indexes in visit order), distance, duration, fare {routeFare, packageSurcharge, stopFees, total}, `returnFare` | rider | 403 switch off, 422 shape, 503 maps |
| `/deliveries` | POST | `stops`: [{kind, location, contact, package}], `vehicleType`, `expectedTotal` (req with stops), `scheduledTime` (opt), `paymentMethod` | Ride with `deliveryStops` (codes visible to the sender) | rider | 403, 409 owed, lock or price changed, 422, 503 |
| `/deliveries/:id/stops/:stopId/arrive` | POST | none | stop (with `waitEndsAt`, `waitSecondsLeft`) | assigned driver | 409 not current stop or wrong state |
| `/deliveries/:id/stops/:stopId/collect` | POST | none | stop | assigned driver | 409 |
| `/deliveries/:id/stops/:stopId/deliver` | POST | `code` (req), `receivedBy` (req), `photo`, `notes` | stop, ride status | assigned driver | 400 wrong code, 409 |
| `/deliveries/:id/stops/:stopId/fail` | POST | `reason` (req), `note` (req when other) | all stops (including any new return stops), ride status | assigned driver | 409 not arrived, wait not over, or a return stop, 422 |
| `/deliveries/:id/stops/:stopId/help` | POST | none | stop (with `helpRequestedAt`), `supportPhone` | assigned driver (return stop after `waitEndsAt`) | 409 not a return stop, not arrived, or wait not over |
| `/admin/deliveries/:id/stops/:stopId/close` | POST | `note` (req) | stop, ride status | admin | 409 not a return stop with an open help request |
| `/config/app` | GET | none | `{ multiStopDeliveries: Boolean }`, built from an allow list of config keys (only `multi_stop_deliveries_enabled` today), never the whole config | signed in (rider or driver) | none |
| `<SERVER_URL>/track/:token` (outside `/api/v1`, like `/payments/callback`) | GET | none | plain HTML page: that stop's address and status; while it is the current stop of an active Ride, the driver's straight line distance and a Google Maps link to the driver's last position; `<meta http-equiv="refresh" content="15">`, `Cache-Control: no-store`, `noindex` | public, rate limited | 404 HTML page |
| `/deliveries/:id` (existing GET) | GET | | adds `deliveryShape`, `deliveryStops` (each with `waitSecondsLeft` once arrived), fare parts, `stalledAt` | sender or driver (driver: no codes, no tokens) | 404 |
| `/rides/driver/active`, the accepted jobs list (`getDriverScheduledRides`) (existing) | GET | | add `deliveryShape` and `deliveryStops` without codes or tokens, so spec 0006's planner can pick the stop | driver | |
| `/payments/wallet/topup` (existing; the credit in `creditWalletTopUp`) | POST | | `owed` cleared first | rider | |
| `/payments/wallet` (existing `getWalletBalance`) | GET | | adds `owed` | rider | |
| `/rides/:id/accept` (existing) | POST | | | driver | adds 409 when a multi stop Ride and no `multi_stop_v1` |
| `/drivers/status` (existing go online) | PATCH | adds `appFeatures`: [String] | | driver | |

Socket: `delivery:stop_updated` {rideId, stop without `deliveryCode`} to the sender and the `ride:<id>` room on every stop change; `delivery:stalled` and `delivery:resumed` {rideId} to the sender (AC-23); `delivery:help_requested` {rideId, stopId} to the sender (AC-12).

Partner API (`/api/partner/v1`, additive): `stops` (opt) on the quote and delivery create schemas; `stops` on the delivery serializer; event `delivery.stop_updated`; problems `multi-stop-unavailable`, `invalid-stops`, `route-unavailable`.

**Value sourcing**:
| Action | Value | Source |
|---|---|---|
| Estimate | visit order | Google Routes `computeRoutes` (new server client, `routingPreference: TRAFFIC_UNAWARE`, 3 s timeout, no retry) with `optimizeWaypointOrder: true`, one call per candidate end (`many_drops`) or start (`many_pickups`); shortest `duration` wins (AC-4) |
| Estimate | route distance and time | the chosen Routes response |
| Estimate | route fare | `PricingRule` found by `findRuleForRoute(delivery, vehicleType, route)` (pricing zone from the first stop), else `FALLBACK_DELIVERY_RATES` |
| Estimate | stopFeeEach, stopFees | `PricingRule.stopFee` (else `default_delivery_stop_fee`); stopFees = stopFeeEach × (stops − 2) |
| Estimate | package surcharge | `PricingRule.packageSurcharges[largest size]`; size order small < medium < large < xl |
| Estimate | returnFare, plannedReturnOrder | one more Routes call: `many_drops` final drop → pickup; `many_pickups` drop → all pickups, optimised, ending at the pickup farthest (straight line) from the drop, which also gives `plannedReturnOrder`; priced at the rule's per km and per minute rates, no base fare |
| Estimate | pricedByRule | as spec 0002 |
| Book | price check | new total vs `expectedTotal` from the request; any difference → 409 with the new estimate |
| Book | codes | 6 random digits per drop and return stop, the same generator as `deliveryCode` |
| Book | owed block | `User.wallet.owed > 0`, checked in `assertCanBook` (every booking path) |
| Book | tracking tokens | random token per stop, stored as `trackToken` |
| Offer, accept | eligible driver | `Driver.appFeatures` contains `multi_stop_v1` (overwritten on every go online) + spec 0002 vehicle match; checked in `notifyNearbyDrivers`, the scheduled broadcast query and `acceptRide` |
| Driver actions | current stop | lowest `order` with status `pending` or `arrived` |
| Arrive | allowed | `Driver.currentLocation` updated within 2 minutes and within `delivery_arrive_radius_meters` (config, default 300) of the stop (haversine) |
| Arrive, Fail | recorded position | `Driver.currentLocation` at that moment, stored as `arriveLocation` / `failLocation` |
| Arrive | waitEndsAt | `arrivedAt` + `delivery_stop_wait_minutes` (config) read at Arrive, stored on the stop |
| Any stop response | waitSecondsLeft | max(0, `waitEndsAt` − server now), in whole seconds |
| Fail, help | wait over | `stop.waitEndsAt` ≤ now (server clock) |
| Help | supportPhone | config `support_phone` (new, seeded with the support line the admin sets) |
| Help | open request | the stop's `helpRequestedAt` set and `helpClosedAt` empty; set by the first `help` call only (a conditional update on `helpRequestedAt: null`, so one alert) |
| Admin close | allowed | the stop is a return stop with an open help request |
| Sender notice | "We're checking on your delivery." | Ride `stalledAt` set, or any stop with an open help request |
| Driver app | Fail / Call support countdown | `waitSecondsLeft` from the latest response, counted down locally from when that response arrived; the button enables at zero |
| Driver app | stop list after an action | the stop endpoint response (all stops and ride status), plus a refetch of the active job on app resume and on `delivery:stop_updated` |
| Scheduled first text | when | every minute cron: Ride matched, multi stop, `scheduledTime` − 30 min ≤ now, first stop's `nextTextSentAt` empty |
| App | show Add pickup / Add drop | `GET /config/app` → `multiStopDeliveries`, read when the delivery location screen opens; hidden while loading and on any error |
| Driver app | route destination | spec 0006 `DriverRoutePlanner`: the current stop (lowest `order` with status `pending` or `arrived`) when `deliveryStops` is non empty; leg key = ride id + stop `_id` |
| Tracking page | stop shown | the stop whose `trackToken` matches; nothing about other stops |
| Tracking page | status line | the table in AC-25, from the stop's `kind` and `status`, whether it is current, and the Ride's status |
| Tracking page | driver distance and link | `Driver.currentLocation` vs the stop's location (haversine, `calculateHaversineDistance`), only while the Ride is `driver_arriving` or `in_progress`, this stop is current and `pending`, and `currentLocation.updatedAt` is under 5 minutes old; link `https://www.google.com/maps/search/?api=1&query=<lat>,<lng>` |
| Tracking page | token still valid | the Ride's `completedAt` or `cancelledAt` + 7 days > now, and the token not cleared |
| Return | return stops and order | `many_drops`: one stop at the pickup; `many_pickups`: the collected pickups in `plannedReturnOrder`. No Routes call mid trip |
| Return | charge | `ride.returnFare` via a new `chargeOrOwe` in `wallet.service.js`: one conditional write that takes min(balance, fare) and adds the rest to `owed`, reference `RETURN-<rideNumber>`; partner: `partnerFare.adjustments.returnFare` |
| Refund | failed pickup | `fare.stopFeeEach`, capped so `fare.refunds` ≤ `fare.stopFees`; reference `STOPREFUND-<stopId>` |
| Cancel (nothing collected) | refund, fee | `refundRidePayments` keeping `cancellation_fee` (config, default 200) + `fare.refunds` (stop fees already refunded, AC-16); driver credit reference `CANCELFEE-<rideNumber>` (the fee only) |
| Any wallet credit | owed clearing | inside the shared credit step (`applyEntry` / `creditWalletOnce`): pay `owed` down first |
| Payout | driver credit | `driver_commission_percentage` × (`fare.totalFare` − `fare.refunds` + `fare.returnCharged`), reference `EARN-<rideNumber>`; `returnCharged` = full `returnFare` when a return happened |
| Stall | driver silence | `Driver.currentLocation.updatedAt` vs `multi_stop_stall_minutes`; the existing every minute cron sets and clears `stalledAt`, and never reads or writes a stop's help fields |
| Partner | final amount | `partnerFare` route amount + `adjustments.returnFare` − `adjustments.refunds`, kobo via `money.js`, set at completion |
| SMS | tracking link | `<SERVER_URL>/track/<trackToken>` (`SERVER_URL` from `env.config.js`, already set in every environment) |

**Key invariants**:
- Exactly one side of a multi stop Ride has more than one stop (pickups or drops); 3 to 5 non return stops.
- Stops are acted on strictly in `order`; at most one stop is `arrived` at a time.
- A drop or return stop is `done` only with its matching code.
- At most one `returnFare` charge per Ride; return stops are added at most once per Ride; a return stop is never `failed`.
- `wallet.balance` and `wallet.owed` are never both above 0 after a top up.
- Codes and tracking tokens never appear in any driver facing response or socket payload.
- No MongoDB transactions (none exist in the code, and the local database is a standalone server). Each stop action first claims the change with one conditional update on the Ride (for example `status: arrived` → `done`); only the request that wins runs the money step, and every money write is idempotent by its fixed reference (`RETURN-`, `STOPREFUND-`, `CANCELFEE-`, `EARN-`), the pattern `wallet.service.js` and the payout already use. A retried request can't charge, refund or pay twice.

**Security model**:
- Sender (the booking user): reads the whole Ride, including codes and proof; may cancel until the first Collect.
- Assigned driver only: may call the per stop endpoints; reads stops without codes. Any other driver gets 404.
- Recipients and pickup contacts: no account access; they receive texts with their own code and a tracking link scoped to their stop only (never other stops' details).
- Partners: only their own deliveries, through the existing credential, scope and ownership checks.
- Contact names and phones are personal data: they follow the existing delivery retention and the partner erase endpoint (the erase also clears every stop's contact and proof).
- Every money write (return charge, owed, refunds, payout) writes a wallet transaction line, as today.

**Configuration required**:
- The server's Google maps key must have the Routes API enabled (checked on 2026-12-21: a `computeRoutes` call with `optimizeWaypointOrder` and `TRAFFIC_UNAWARE` succeeds and returns `optimizedIntermediateWaypointIndex`). `SERVER_URL` must be the public address in production, since recipients open tracking links from it. New admin config values are listed in the data model. No new env var.

**Critical test scenarios**:
- Happy path: one pickup, three drops, all delivered with codes; fare = route + 2 stop fees; driver paid once; verifies **AC-3**, **AC-7**, **AC-11**, **AC-19**.
- Order: four drops where the entered order is slow; the booked order is the fastest of the four end candidates; verifies **AC-4**.
- Failure: drop 2 fails after the wait; a return stop is added, the return fare is taken from a wallet with too little, and the rest lands in `owed`; the next booking is refused until a top up; verifies **AC-12**, **AC-15**, **AC-8**, **AC-20**.
- Failure: three pickups, one fails; `stopFeeEach` is refunded once even if the request is retried; verifies **AC-16**.
- Failure: three pickups all fail; the first two refund a stop fee each, the third cancels the Ride, and the cancel refund keeps the fee plus those two stop fees, so the sender gets back exactly the fare less the fee; verifies **AC-16**, **AC-17**.
- Failure: a return stop's contact isn't there; Fail is refused, Call support records `helpRequestedAt` and alerts once (a second tap doesn't alert again), the driver keeps sending locations for 30 minutes and the request stays open, an admin closes the stop and the Ride completes; verifies **AC-12**.
- Price: booking with an old `expectedTotal` gets 409 with the new price; verifies **AC-7**.
- Failure: Routes times out; estimate answers 503 and nothing is booked; verifies **AC-5**.
- Concurrency: the same deliver request sent twice; one stop done, one payout; verifies the invariants and **AC-19**.
- Auth: another driver calls a stop endpoint and gets 404; the driver's GET has no codes; verifies **AC-10**.
- Old app: an old driver app gets no instant or scheduled multi stop offer, its accept is refused, and the old deliver endpoint refuses a multi stop Ride; verifies **AC-9**, **AC-14**.
- Privacy: a drop's tracking link shows no other stop, and no driver position for a trip that is only `matched`; verifies **AC-25**.
- Switch off: estimate with stops answers 403, `GET /config/app` returns `multiStopDeliveries: false`, and the app shows no Add stop (also when that read fails); verifies **AC-1**.
- Wait: Fail one second before `waitEndsAt` gets 409, `waitSecondsLeft` counts down on the server clock, and changing `delivery_stop_wait_minutes` after Arrive doesn't move it; verifies **AC-12**.
- Arrive: a driver 2 km away, or with a location older than 2 minutes, is refused, and a driver at the stop has `arriveLocation` recorded; verifies **AC-12**.
- Scheduled text: a matched trip scheduled 31 minutes ahead gets no text; at 30 minutes the cron sends one, and only one; verifies **AC-21**.
- Tracking page: each status line in AC-25 shows for its state; the driver distance shows only while the stop is current and `pending`; HTML in an address is escaped; a token 8 days after completion gets the 404 page; verifies **AC-25**.
- Driver data: the driver's active job has `deliveryStops` with no `deliveryCode` and no `trackToken`; verifies **AC-10**.
- Directions: finishing stop 1 makes the driver route fetch a new leg to stop 2; verifies **AC-13**.

## Build plan

Ordered as tracer bullets (the drup-api `AGENTS.md` build approach): first one thin `many_drops` run end to end, then thicken.

Before the app steps (8 onward): spec 0006 (driver route directions) is built and working in the driver app. The server steps (1 to 7) don't need it.

0. Enable the Routes API on the server's Google key and confirm with one `computeRoutes` call (done 2026-12-21: works, `optimizedIntermediateWaypointIndex` carries the order); satisfies **AC-4**.
1. Migration: add the Ride, DeliveryStop, PricingRule, wallet, Driver fields and the config values from the data model, with defaults so every existing Ride reads as `single`; satisfies **AC-2**, **AC-7**.
2. A server Routes client in `maps.service.js`: `optimiseStops(shape, stops)` making the candidate calls in parallel (traffic unaware, 3 s timeout, no retry), plus the return route, and a typed failure; satisfies **AC-4**, **AC-5**, **AC-15**.
3. Pricing: `calculateMultiStopFares` (route fare, stop fees, largest package surcharge, return fare) beside `calculateDeliveryFares`; the estimate validator and controller take `stops` behind the switch; `GET /config/app` with its allow list; satisfies **AC-1**, **AC-2**, **AC-3**, **AC-5**, **AC-6**.
4. Booking: `bookDelivery` with `stops` (order and fare again, `expectedTotal` check, stop fees, codes, tracking tokens, planned return order, mirrored top level fields); the owed check in `assertCanBook`; satisfies **AC-7**, **AC-8**.
5. Matching: the driver app sends `appFeatures` on every go online; `notifyNearbyDrivers`, the scheduled broadcast query and `acceptRide` check it; satisfies **AC-9**.
6. Per stop endpoints (arrive with the location check, `arriveLocation`, `waitEndsAt` and `waitSecondsLeft`; collect; deliver), `deliveryStops` on the driver's active job and accepted jobs without codes or tokens, with the claim by conditional update, the current stop rule, Ride status moves, the old endpoints' refusal, code hiding, and `delivery:stop_updated` without codes; satisfies **AC-10**, **AC-11**, **AC-14**, **AC-22**.
7. Payout on completion with the refunds and return parts; satisfies **AC-19**.
8. Tracer bullet in the app: read `GET /config/app` and show Add drop only when it says yes, Add drop on the delivery location screen, a contact and package step per stop, the price sheet with stop fees and the possible return fare, booking, the driver's stop list working one stop at a time, and directions to the current stop through 0006's `DriverRoutePlanner` (stop rule, stop id in the leg key, unit tested); satisfies **AC-1**, **AC-3**, **AC-7**, **AC-10**, **AC-11**, **AC-13**.
9. Fail with the countdown from `waitSecondsLeft`, reasons and `failLocation`; return stops with their own tokens, the return stop's Call support (`help` recording `helpRequestedAt` on the stop, one admin alert, `supportPhone`, `delivery:help_requested`) and the admin close endpoint (`helpClosedAt`, `helpClosedBy`, `helpNote`); `chargeOrOwe`, owed clearing in every wallet credit, `owed` on the wallet read, and the owed block in the app; satisfies **AC-12**, **AC-15**, **AC-8**, **AC-20**.
10. `many_pickups`: Add pickup in the app, the mirrored order, failed pickup refunds (capped), per pickup returns in the planned order; satisfies **AC-2**, **AC-4**, **AC-15**, **AC-16**.
11. Nothing collected cancellation through `refundRidePayments` with the driver's fee credit, and the sender and driver cancel rules (driver blocked once any stop leaves pending); satisfies **AC-14**, **AC-17**, **AC-18**.
12. Texts and tracking: first contact on accept or, for scheduled trips, from the every minute cron 30 minutes ahead, codes at first Collect, "heading to you" per stop, return codes, the per stop `<SERVER_URL>/track/:token` HTML page (rate limited, refresh every 15 s, driver distance only while the stop is current, plain 404 page); status lines, escaping, headers, 7 day token expiry; failures logged only; satisfies **AC-21**, **AC-25**.
13. Sender tracking screen per stop, live; satisfies **AC-22**.
14. Stall check in the every minute cron (set and clear `stalledAt` for driver silence only, never touching a stop's help fields), one admin notification per stall, `delivery:stalled` and `delivery:resumed`, sender notice; satisfies **AC-23**.
15. Partner API: schemas, contract, Quote stops and the 50 metre per stop match, create, serializer `stops`, `delivery.stop_updated`, problems, `partnerFare.adjustments` and `finalAmount`, erase clearing stops; regenerate OpenAPI; satisfies **AC-24**.

## Consequences

**Positive**:
- Senders pay one route plus small stop fees instead of several full deliveries; drivers earn more per trip.
- Single deliveries, old apps and existing partners are untouched: `stops` is optional everywhere, and the switch keeps the feature dark until you're ready.
- Every drop has its own code and proof, so disputes can be settled per parcel.

**Negative / tradeoffs**:
- Up to 4 Google Routes calls per estimate and per booking, plus one for the return fare, billed at Google's higher Advanced rate for optimised routes. That's several times the Maps cost of a single delivery estimate.
- A driver is tied up for the whole run (no second job), and a stalled loaded trip needs a person; there is no automatic rematch.
- `wallet.owed` adds a debt concept that every money screen and the booking check must respect.
- The driver app gains a second delivery flow (per stop) beside the single one; both must be kept working.
- The fixed booked return fare can differ from the real return distance (the sender always sees the figure in advance).

**Neutral**:
- The driver app must ship a store release that sends `multi_stop_v1` before any driver can receive these trips; until then the switch must stay off.
- The app part waits for spec 0006 to ship, because directions to each stop reuse its route planner rather than a second route system.
- `GET /config/app` is a new, general place for the app to read server switches; later flags join its allow list.
- The partner contract changes are additive but must be documented in the partner API spec and changelog.

## Follow-up

- [x] Update the partner API spec (spec 0003 in `../drup logistic/docs/specs/`) for `stops`, `delivery.stop_updated` and the new problems (done 2026-12-22, the contract's **Several stops** section; that repo's CHANGELOG records only its own platform, which sends no stops yet, so it has no line).
- [ ] Admin panel: edit `stopFee` on delivery pricing rules, the new config values, and a list of stalled trips (the admin app is outside these repos).
- [ ] Check the Google Maps billing budget for the extra Routes calls before switching the feature on.
- [ ] Ship the driver app release that sends `multi_stop_v1` before setting `multi_stop_deliveries_enabled` to true.
- [ ] Build spec 0006 (driver route directions) before build plan step 8, and commit its spec folder, which is still untracked.
- [ ] When 0006 is built, add a line to its spec pointing at 0007 AC-13 for the stop rule in `DriverRoutePlanner`.
