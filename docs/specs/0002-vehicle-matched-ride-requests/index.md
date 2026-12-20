# 0002. Vehicle matched ride requests and ride alerts

**Date**: 2026-12-19 (updated 2026-12-20: delivery senders pick the vehicle)
**Status**: In Progress

## Summary

Riders will choose the vehicle they want (Sedan, SUV, Van or Luxury) when they book, for single and shared rides. A driver is then only shown, told about, and allowed to accept rides booked for their own registered vehicle type. Today riders can only book a sedan, and drivers are shown rides they can't take. Also, when the driver app is open, a new ride now rings and vibrates the phone like a push does, instead of sliding in silently.

Senders now pick the package size and the vehicle (Motorcycle, Sedan, SUV or Van) as soon as they set the delivery drop off. Motorcycle is always offered. The others appear only once an admin prices them, and large packages can't go on a motorcycle.

## Rationale

Reasoning, the current system and the options weighed: see [rationale.md](rationale.md).

## Requirements

**User stories**:
- As a rider, I want to pick the kind of car I'm booking, and see its price, so that the car that comes is the one I paid for.
- As a driver, I want to see only rides I can actually take, so that I don't waste time on requests that fail when I accept.
- As a driver with the app open, I want a new ride to ring and vibrate, so that I notice it without staring at the screen.
- As a sender, I want to choose the vehicle for my delivery when I set the drop off, so that a big package gets a car or van and I see the price for it.

**Acceptance criteria** (the contract):
- **AC-1**: When a rider picks a destination for a ride, a row of vehicle chips shows Sedan always, plus SUV, Van and Luxury only when an active admin pricing rule prices them on that route (the server's built in fallback rates do not count). Motorcycle is never shown for rides. Sedan is selected by default. Sedan keeps the fallback price when it has no rule, so booking never breaks for riders today.
- **AC-2**: Under the chips, Individual, Shared 2 and Shared 3 show prices for the selected vehicle. Choosing another chip loads that vehicle's options and prices again, shows a loading state while it does, and clears the selected option.
- **AC-3**: Booking sends the selected vehicle type, and the ride is stored with it (`Ride.vehicleType`). No screen or request in the rider app sends a fixed `sedan` any more.
- **AC-4**: A rider can only join a shared trip booked for the same vehicle type. The shared trips offered under a chip are only those of that type. If a join request names a different type than the trip, the server refuses it with: "That shared trip is for a different vehicle. Pick it again from the list."
- **AC-5**: A driver's nearby rides list (`GET /rides/nearby`), and so the popup cards and the "ride requests waiting" list, contains only rides whose vehicle type equals the driver's registered `vehicle.type`. A ride with no vehicle type counts as `sedan`.
- **AC-6**: Ride offers by socket and push (an immediate ride, a scheduled ride broadcast, an urgent scheduled ride) go only to drivers whose vehicle type matches the ride, as today.
- **AC-7**: Accept still refuses a vehicle mismatch with "This ride needs a <type>. Your vehicle is not registered as one." (a safety net for a list that is out of date, or a driver who just changed vehicle).
- **AC-8**: A driver with no vehicle type on record gets no rides in the list and no ride offers. Their Home shows "Add your vehicle type to get ride requests." with a button that opens Vehicle info.
- **AC-9**: A delivery, booked in the app or by a partner, goes only to drivers whose vehicle type matches the delivery's `vehicleType` (the same matching as rides, AC-5 to AC-7). *(Updated 2026-12-20: app deliveries are no longer motorcycle only; see AC-15 to AC-19.)*
- **AC-10**: While the driver app is in front, each new matching ride that appears as a popup card rings with the ride request tone and vibrates, once per ride. It follows the phone's mode: silent means vibrate only, vibrate means vibrate, normal means ring and vibrate. The ring stops when the driver taps the card, swipes it away, or the card's 30 seconds run out.
- **AC-11**: While the driver app is in front, a `ride_new` or `scheduled_ride_urgent` push does not show a second notification (the popup card is the alert). Other pushes still show while the app is open, as today.
- **AC-12**: With the app in the background or closed, `ride_new` and `scheduled_ride_urgent` pushes ring and vibrate on the ride request channel, as today. `scheduled_ride_broadcast` pushes use the normal channel, with the phone's normal sound and vibration.
- **AC-13**: Several new rides arriving in the same refresh ring once, not once each.
- **AC-14**: Rider apps from before this change (which always send `sedan` and no vehicle type for slots) keep booking sedan rides with no error.
- **AC-15**: When a sender sets both the pickup and the drop off for a delivery, the delivery confirm sheet shows a package size picker (Small, Medium, Large, Extra large; Small selected) and, below it, a row of vehicle chips with a price on each.
- **AC-16**: The vehicle chips are Motorcycle always, plus Sedan, SUV and Van only when an active admin pricing rule prices that vehicle for deliveries on that route (the server's built in fallback rates do not count). For a Large or Extra large package, Motorcycle is hidden. If the prices loaded but no chip is left, the sheet says "No vehicle can carry a package this size on this route yet." and Continue is disabled.
- **AC-17**: The first selected chip is Motorcycle. If Motorcycle is hidden, it is the cheapest chip shown (a tie goes to the first in the order Motorcycle, Sedan, SUV, Van). Changing the size reloads every price in one request and shows a loading state. The selection stays if that vehicle is still shown; otherwise it moves to the cheapest. A reply for a size the sender has since changed is ignored. The price, distance and time on the sheet are always the selected vehicle's, for the selected size.
- **AC-18**: Booking the delivery sends the selected `vehicleType` and `package.size`. No screen or request in the app sends a fixed `motorcycle` or `small` any more.
- **AC-19**: The server refuses an app delivery booking (`POST /deliveries`) on a motorcycle with a Large or Extra large package, with: "Large packages can't go on a motorcycle. Pick a car or van." Partner deliveries are not bound by this rule. Apps from before this change (which send `motorcycle` and no size) keep booking with no error.
- **AC-20**: If the prices can't load (no signal or a server error), the sheet says "Couldn't load prices. Try again." with a Try again button. It never shows the "No vehicle can carry…" message for a failed load. Continue stays disabled until the selected chip has a price.
- **AC-21**: A driver's delivery offer (the popup card and the request detail) shows the package size, for example "Package: Large". Car and van drivers get delivery offers for their type with no way to opt out (decided here).

## Decision

**Chosen option**: Option 2: Exact match end to end, with the rider choosing the vehicle

Every ride carries the vehicle type the rider chose. The server filters every driver facing path (nearby list, socket and push offers, scheduled broadcasts) by an exact match with the driver's registered type, and Accept keeps refusing a mismatch. The open driver app rings for new rides through the existing ride request notification channel.

## Feature design

**Data model sketch** (no schema change):
- `Ride.vehicleType`: existing, enum `sedan | suv | van | luxury | motorcycle`. Now set from the rider's choice. Missing on old rides, which every read treats as `sedan`.
- `Driver.vehicle.type`: existing, same enum. Missing means "no type on record" (AC-8).
- `PricingRule`: existing, one per service type, vehicle type and zone. It decides which vehicle chips a rider sees (AC-1). Managed on the admin Pricing page.
- Shared trips: a joiner's ride is matched with a host ride of the same `vehicleType` (AC-4).

**State transitions**: unchanged (booked, confirmed, matched, and so on). Only rides that are `confirmed` (paid) are offered, as today.

**API surface** (changes in bold):
| Endpoint | Method | Key inputs | Key outputs | Auth | Key errors |
|---|---|---|---|---|---|
| `/rides/estimate` | POST | pickup, dropoff, rideType | `estimates[]` with `vehicleType`, fare, **and `pricedByRule` (true when an admin pricing rule priced it, false for the built in fallback rates)** | rider | 400 |
| `/rides/available-slots` | POST | pickup, dropoff, scheduledTime, **`vehicleType` (optional, default `sedan`, one of sedan, suv, van, luxury)** | slots for Individual, Shared 2, Shared 3, **priced for `vehicleType`**, with shared trips of **that type only** | rider | 400 bad type, **404 "No price for that vehicle on this route." when an SUV, Van or Luxury has no pricing rule (no fallback for them; Sedan keeps the fallback)** |
| `/rides` | POST | ride fields, **`vehicleType` from the rider's choice** (already required unless joining) | ride | rider | 400; **400 AC-4 message when `joinRideId` names a trip of another type** |
| `/rides/nearby` | GET | latitude, longitude, radius | rides, **filtered to the calling driver's `vehicle.type`; empty when the driver has none** | driver | 400 |
| `/rides/:rideId/accept` | POST | rideId | ride | driver | 400 vehicle mismatch (unchanged, AC-7) |
| `/deliveries/estimate` | POST | pickup, dropoff, `packageSize` (small, medium, large, xl), `vehicleType` (**now optional, and also `suv`**) | with `vehicleType`: `estimate` as today, **plus `pricedByRule`**. **Without `vehicleType`: `estimates[]`, one per type in `motorcycle, sedan, suv, van` (motorcycle left out for large and xl), each with `vehicleType`, fare and `pricedByRule`. The route is looked up once for all types; a type that can't be priced (SUV with no rule) is left out** | rider | 400 bad input; **404 "No price for that vehicle on this route." for a single SUV request with no rule** |
| `/deliveries` | POST | delivery fields, `vehicleType` (**now also `suv`**) **from the sender's choice**, `package.size` **from the sender's choice** (default `small` for old apps) | delivery | rider | 400; **400 AC-19 message for motorcycle with large or xl** |
| socket `ride:new`, push `ride_new`, `scheduled_ride_broadcast`, `scheduled_ride_urgent` | server sent | | unchanged; already sent only to matching drivers | | |

**Value sourcing**:
| Action | Value produced / displayed | Source |
|---|---|---|
| Rider vehicle chips | which types are shown | `sedan` always; `suv`, `van`, `luxury` where `estimates[].pricedByRule` is true in `POST /rides/estimate` |
| Rider vehicle chips | default selection | `sedan` (AC-1) |
| Rider ride options | Individual, Shared 2, Shared 3 prices | `POST /rides/available-slots` with the selected `vehicleType`; the server prices each with `calculateFareEstimate({ rideType, vehicleType })` |
| Rider ride options | shared trips to join | the same call; the server matches shared trips by route, time **and** `vehicleType` (old rides with no type count as `sedan`) |
| Booking | `Ride.vehicleType` | the selected chip; when joining, the host trip's `vehicleType` |
| Driver nearby list | which rides | `Ride.vehicleType` (missing means `sedan`) equals `Driver.vehicle.type` of the calling driver (`getDriverId(req)`) |
| Driver Home notice | whether to show "Add your vehicle type…" | `Driver.vehicle.type` missing, from the driver profile the app already loads |
| In-app ring | "is this ride new" | the popup's set of ride ids already shown (`IncomingRidePopups`); a ride id not seen before is new |
| In-app ring | whether the app is in front | Flutter app lifecycle state (`resumed`) |
| In-app ring | sound, vibration, silent and vibrate modes | the existing `drup_ride_requests` channel (`ride_request` tone, ring vibration pattern); the phone applies its own mode |
| Push suppression | whether to skip showing a push | push `type` in `{ride_new, scheduled_ride_urgent}` and the app is in front |
| Delivery size picker | the sizes and default | the server's `/deliveries` size enum: Small `small`, Medium `medium`, Large `large`, Extra large `xl`; default `small` |
| Delivery vehicle chips | which types are shown | one `POST /deliveries/estimate` with no `vehicleType` and the selected size: `motorcycle` when present, plus `sedan`, `suv` and `van` entries with `pricedByRule: true` |
| Delivery vehicle chips | price on each chip, and the sheet's price, distance and time | that type's `estimates[]` entry (`fare.totalFare`, `estimatedDistance`, `estimatedDuration`) |
| Delivery vehicle chips | default and fallback selection | `motorcycle`; if hidden, the lowest `totalFare`, with ties broken by the order motorcycle, sedan, suv, van |
| Delivery sheet state | selected size, selected vehicle, the estimates | new `RideState` fields `deliverySize` (default `small`), `deliveryVehicle` and `deliveryEstimates`. They reset when the pickup or drop off changes. A reply whose size no longer matches `deliverySize` is dropped |
| Delivery booking | `Ride.vehicleType`, `package.size` | `bookDelivery` reads `deliveryVehicle` and `deliverySize` from `RideState` (the register screen passes neither) |
| Driver delivery offer | package size | `package.size` on the ride, already in the nearby list and in `ride:new` (spec 0004 follow up) |
| Server size rule | which sizes a motorcycle may take | `small` and `medium` (decided here) |

**Key invariants**:
- A driver is never shown, sent, or allowed to accept a ride whose vehicle type differs from their registered type.
- A ride with no `vehicleType` is a `sedan` everywhere (list, offers, Accept, shared matching).
- A shared trip's riders all booked the same vehicle type.
- A ride rings at most once on a phone: by the popup while the app is in front, by the push otherwise.
- An app delivery with a `large` or `xl` package is never booked on a motorcycle (the app hides the chip, and `POST /deliveries` refuses it). Partner deliveries are outside this rule.
- A delivery's chips, prices and booking always use the same vehicle and size.

**Security model**: unchanged. The nearby list reads the vehicle type of the signed in driver only (from the token), never from a request parameter, so a driver can't ask to see another type's rides. No new personal data.

**Configuration required**: none. Each vehicle type riders should see needs an active pricing rule on the admin Pricing page (see Follow-up).

**Critical test scenarios**:
- Happy path: a rider picks SUV, books Individual; an SUV driver nearby sees it, gets the push, and accepts it. Verifies **AC-1**, **AC-3**, **AC-5**, **AC-6**.
- Mismatch: the same SUV ride is not in a sedan driver's or a motorcycle driver's nearby list; Accept by them returns the mismatch message. Verifies **AC-5**, **AC-7**.
- Old data: a confirmed ride with no `vehicleType` shows to a sedan driver only. Verifies **AC-5**.
- No vehicle type: a driver with no `vehicle.type` gets an empty list and sees the Home notice. Verifies **AC-8**.
- Shared: a Van Shared 2 trip is not offered under the Sedan chip; a join request naming it with `sedan` is refused with the AC-4 message. Verifies **AC-4**.
- Prices change with the chip; a type without a pricing rule has no chip. Verifies **AC-1**, **AC-2**.
- Old rider app: `available-slots` with no `vehicleType` returns sedan slots; booking `sedan` works. Verifies **AC-14**.
- Partner delivery asking for a van goes only to van drivers. Verifies **AC-9**.
- Delivery chips: on a route where only motorcycle has a rule, only Motorcycle shows; after an admin adds a van rule, Van shows with its price. Verifies **AC-15**, **AC-16**.
- Delivery size: picking Large hides Motorcycle and selects the cheapest other chip; prices reload. A booking of motorcycle with `xl` is refused with the AC-19 message. Verifies **AC-16**, **AC-17**, **AC-19**.
- Delivery booking: a Van delivery with a Medium package is stored with `vehicleType: van` and size `medium`, and only van drivers get the offer. Verifies **AC-9**, **AC-18**.
- Old app delivery: a booking with `motorcycle` and no size still works, and a single type estimate still answers as before. Verifies **AC-19**.
- Prices fail: with the server down, the sheet shows "Couldn't load prices. Try again.", not the no vehicle message; Try again loads them. Verifies **AC-20**.
- Driver offer: a van driver's delivery card shows "Package: Large". Verifies **AC-21**.
- Driver app open: a new ride rings once; two at once ring once; tapping the card stops the ring; a `ride_new` push while open shows no notification. Verifies **AC-10**, **AC-11**, **AC-13**.
- App in background: `ride_new` rings on the ride channel; `scheduled_ride_broadcast` uses the default channel. Verifies **AC-12**.

## Build plan

Ordered as thin end to end slices (no build approach is recorded for this project, so this assumes Tracer Bullet). The server goes first, so old driver apps get the filtered list the moment it deploys.

1. `drup-api`: filter `getPendingRidesNearLocation` by the calling driver's `vehicle.type` (pass the driver from the controller; missing `Ride.vehicleType` matches `sedan`; driver with no type gets `[]`). Add tests for match, mismatch, old ride with no type, and driver with no type. Satisfies **AC-5**, **AC-8**, **AC-9**.
2. `drup-api`: add regression tests that `notifyNearbyDrivers` and the scheduled ride broadcast only reach matching drivers, and that Accept still refuses a mismatch. No behaviour change expected. Satisfies **AC-6**, **AC-7**, **AC-9**.
3. `drup-api`: `POST /rides/available-slots` takes an optional `vehicleType` (validator enum sedan, suv, van, luxury; default `sedan`); price all three options with it; match shared trips by it (missing type counts as sedan); for SUV, Van and Luxury use no fallback rates and return 404 with the plain message when there is no pricing rule. Estimates carry `pricedByRule`. Satisfies **AC-1**, **AC-2**, **AC-4**, **AC-14**.
4. `drup-api`: when booking with `joinRideId`, refuse a `vehicleType` that differs from the host trip's, with the AC-4 message; a join with no `vehicleType` takes the host's. Satisfies **AC-4**.
5. App (rider): build the vehicle chips from the fare estimates (Sedan always, others where `pricedByRule`; default Sedan), refetch slots with the selected `vehicleType` on change (loading state, clear selection), and send the selected type when booking. Remove the fixed `'vehicleType': 'sedan'` in `ride_api_models.dart`. Satisfies **AC-1**, **AC-2**, **AC-3**.
6. App (driver): on Home, when the driver profile has no `vehicle.type`, show "Add your vehicle type to get ride requests." with a button to Vehicle info. Satisfies **AC-8**.
7. App (driver): when `IncomingRidePopups` adds one or more new cards and the app is in front, post one local notification on the `drup_ride_requests` channel (title "New ride request", the first ride's pickup as body); cancel it when the card is tapped, swiped away, or expires. Satisfies **AC-10**, **AC-13**.
8. App: in the foreground push handler (`_showWhileOpen`), skip showing `ride_new` and `scheduled_ride_urgent`; leave the channel choice for background pushes as is (`scheduled_ride_broadcast` on the default channel). Satisfies **AC-11**, **AC-12**.

Delivery vehicle choice (added 2026-12-20), again server first:

9. `drup-api`: `/deliveries/estimate` and `/deliveries` accept `suv` (validators in `delivery.validator.js`); `vehicleType` becomes optional on the estimate. `calculateDeliveryFare` (the wrapper, so partner quotes keep their shape) adds `pricedByRule: true` on the pricing engine path and `false` on the fallback; SUV with no rule throws 404 "No price for that vehicle on this route." (and the fallback's error text lists SUV). With no `vehicleType`, the controller returns `estimates[]` for every type (motorcycle left out for large and xl), with the route looked up once. Tests for each case. Satisfies **AC-16**, **AC-17**.
10. `drup-api`: the app's `bookDelivery` (not the partner service) refuses `motorcycle` with `package.size` `large` or `xl`, with the AC-19 message. Add a regression test that a delivery's offers go only to matching drivers. Satisfies **AC-9**, **AC-19**.
11. App (rider): add `deliverySize`, `deliveryVehicle` and `deliveryEstimates` to `RideState` (reset on a route change). On the delivery confirm sheet, add the size picker and vehicle chips, loaded with one all types estimate for the selected size. Show chips by the AC-16 rules and select by the AC-17 rules. Drop replies for an old size, and show the loading and "Couldn't load prices" states. Remove the fixed `vehicleType: 'motorcycle'` and `packageSize: 'small'` in `ride_notifier.dart`. Satisfies **AC-15**, **AC-16**, **AC-17**, **AC-20**.
12. App (rider): `bookDelivery` reads `deliveryVehicle` and `deliverySize` and sends them as `vehicleType` and `package.size` (`DeliveryPackage.size`). Unit test the chip rules and the request. Satisfies **AC-18**.
13. App (driver): show the package size on the delivery popup card and request detail ("Package: Large"). Satisfies **AC-21**.

## Consequences

**Positive**:
- Drivers stop seeing rides they can't accept, which removes the "Accept does nothing" reports.
- SUV, van and luxury drivers can get work for the first time.
- Riders see a real choice and price per vehicle, using pricing rules that already exist.
- An open driver app is as loud as a closed one, with no new packages.

**Negative / tradeoffs**:
- Fewer drivers qualify for each ride, so a rider who picks a rare type (Luxury, Van) may wait longer or not be matched. There's no fallback to another type.
- Shared trips split by vehicle type, so fewer riders find a trip to join.
- The rider options screen gets a second choice (vehicle, then ride type), one more decision before booking.
- The in-app ring also puts a notification in the phone's shade for up to 30 seconds.
- Each chip change is another slots call; on a slow connection the prices take a moment to show.
- The delivery sheet makes one estimate call each time the route or size changes, and that call runs one route lookup on the server plus a price per vehicle.
- Car and van drivers will start getting delivery offers, and motorcycle riders lose deliveries that senders book on bigger vehicles.

**Neutral**:
- No data migration. Old rides with no type are read as sedan.
- Server first deploy order: the server can ship before the app, and old apps keep working (sedan only for riders).
- Which types riders see is controlled from the admin Pricing page, so turning a type on or off needs no release.

## Migration plan

**Strategy**: no data migration; ship the server, then the app.
**Phases**:
1. Deploy `drup-api` (build tasks 1 to 4). Old driver apps immediately get the filtered list; old rider apps keep booking sedans.
2. Release the app (tasks 5 to 8).
3. Delivery vehicle choice: deploy `drup-api` tasks 9 and 10 first (old apps keep sending `motorcycle` and `small`, which stays valid, and the single type estimate answers as before), then release the app with tasks 11 to 13.
**Rollback**: before the app release, revert the server commit (old apps are unaffected). After it, roll back in reverse: pull or patch the app release first (an old server would price every chip's shared and single options as sedan), then revert the server.
**Risks**: a vehicle type with drivers but no pricing rule is never offered to riders; a pricing rule for a type with no drivers lets riders book rides nobody can take.

## Follow-up

- [ ] Check on the admin Pricing page that SUV, Van and Luxury have the rules (and shared discounts) you want before the app release, and that no type is priced where you have no drivers.
- [ ] Decide later whether an unmatched SUV, Van or Luxury ride should be offered to another type after some minutes (left out on purpose).
- [ ] Your test motorcycle driver ("Tk 699") will see no rides once this ships; register a sedan test driver for ride tests.
- [ ] Add delivery pricing rules on the admin Pricing page for the vehicles you want senders to see (Sedan, SUV, Van). Until then, only Motorcycle shows.
- [ ] The other delivery validator (`ride.validator.js`, used by `/rides/delivery/estimate`) names the biggest size `extra_large`, while `/deliveries` and the fallback surcharge use `xl`. The app uses `/deliveries`, so it is unaffected. Align them when that route is next touched.
