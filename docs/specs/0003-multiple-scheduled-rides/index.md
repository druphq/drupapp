# 0003. Several scheduled rides per rider

**Date**: 2026-12-19
**Status**: In Progress

## Summary

Riders can already hold up to 5 upcoming rides, but only if they're at least an hour apart and no ride is happening at the time. This change removes both limits. A rider can book rides close together, book several cars for the same time and place, and schedule a ride while they're on a trip. To catch mistakes, the server asks the app to confirm when a new booking is within an hour of another one, and the rider taps yes to book it anyway. The cap of 5 upcoming bookings (changeable on the admin config page) stays as the only hard limit.

Reasoning, the current system and the options weighed: see [rationale.md](rationale.md).

## Requirements

**User stories**:
- As a rider, I want to book a ride shortly after another one (out and back), so I don't have to wait an hour between bookings.
- As a rider with a group, I want to book a second car for the same time and place, so everyone travels together.
- As a rider on a trip, I want to schedule my next ride now, so I don't forget it.

**Acceptance criteria**:
- **AC-1**: A rider can book a ride at any time allowed today (at least 5 minutes ahead, at most 7 days), however close it is to their other bookings, as long as they have fewer than `max_scheduled_bookings` upcoming bookings.
- **AC-2**: When the new ride's pickup time is within one hour of another of the rider's upcoming bookings, the first booking request is answered with 409 and the message "You already have a ride at <time>. Book another one?", plus that ride's number and time. Nothing is booked.
- **AC-3**: The app then asks the rider that question with **Book another** and **Cancel**. **Book another** sends the same booking again with `allowNearby: true`, and it's booked. **Cancel** books nothing and leaves the options sheet as it was.
- **AC-4**: A rider can book a scheduled ride (or a delivery) while one of their rides is happening now (driver on the way, trip in progress, or a matched ride in the current window). The "ride currently in progress" refusal is gone.
- **AC-5**: The cap stays: with `max_scheduled_bookings` upcoming bookings already, a new booking is refused with "You can have at most <n> scheduled bookings at a time", with or without `allowNearby`. The ride happening now counts toward the cap, as today.
- **AC-6**: After booking a ride, the booking details sheet shows **Book another car**. It opens the ride options for the same pickup, drop off, date, time and vehicle type, with no option selected. Booking from there follows AC-2 and AC-3 (the first car is within the hour, so the rider confirms).
- **AC-7**: Two rides of the same rider at the same time are offered to drivers separately, and one driver can't accept both (the existing overlap rule for drivers).
- **AC-8**: A rider can't join a shared trip they are already on (as host or joiner). The refusal is "You're already on this shared trip." Joining a different shared trip follows AC-1 to AC-3.
- **AC-9**: Rider apps from before this change never send `allowNearby`. A booking within an hour of another gets the AC-2 409, which they show as an error, so they're no worse off than today. Bookings further apart work as today.
- **AC-10**: Deliveries follow the same rules: the cap, no "in progress" block, and the confirm when within an hour of another booking of the same person.

## Decision

**Chosen option**: Option 1: Remove the hourly rule and the in progress block, and confirm near bookings through the server.

Booking keeps the cap as the only hard limit. A booking within an hour of another booking of the same rider needs one explicit yes (`allowNearby: true`). Several cars are booked as separate rides, with a **Book another car** shortcut.

## Feature design

**Data model sketch**: no change. Each ride stays its own `Ride` document. `max_scheduled_bookings` (system config, default 5, 1 to 20) stays the cap.

**State transitions**: unchanged.

**API surface** (changes in bold):
| Endpoint | Method | Key inputs | Key outputs | Auth | Key errors |
|---|---|---|---|---|---|
| `/rides` | POST | ride fields, **`allowNearby` (boolean, optional, default false)** | ride | rider | 400 cap reached (AC-5); **409 `code: nearby_booking`, message "You already have a ride at <time>. Book another one?", `data.nearby: { rideNumber, scheduledTime }`** (AC-2); **400 "You're already on this shared trip."** (AC-8) |
| `/rides` with `joinRideId` | POST | as above | ride | rider | as above |
| delivery booking (existing route) | POST | delivery fields, **`allowNearby`** | delivery | rider | 400 cap; **409 `nearby_booking`** (AC-10) |

**Value sourcing**:
| Action | Value produced / displayed | Source |
|---|---|---|
| Booking | whether a near booking exists | the rider's live bookings from `Ride.canUserBook` (already loaded), any with `scheduledTime` within 60 minutes of the new one |
| Booking | `<time>` in the 409 message and `data.nearby` | that ride's `scheduledTime` and `rideNumber`. The message formats the time in `Africa/Lagos` (the timezone the app and server already use for riders), for example "9:00 PM" |
| Booking | whether to book anyway | `allowNearby` in the request body (the rider's yes in AC-3) |
| Booking | cap | `max_scheduled_bookings` system config, default 5 |
| Confirm dialog | question text | the 409 `message`, shown as is |
| Book another car | route, date, time, vehicle | the rider app's state from the booking just made: `pickupLocation`, `dropoffLocation`, `scheduleTime`, `selectedVehicleType` (kept before the state resets) |
| Shared join | "already on this trip" | an active ride of this rider with `joinedRideId` equal to the trip, or the trip's own `user` |

**Key invariants**:
- A rider never has more than `max_scheduled_bookings` live bookings.
- No booking within an hour of another of the same rider's bookings is made without `allowNearby: true`.
- One rider holds at most one seat on a shared trip.
- One driver never holds two overlapping rides (existing `assertDriverFree`, unchanged).

**Security model**: unchanged. A rider books only for themselves (`userId` from the token). `allowNearby` only skips the near booking question, never the cap or any other rule.

**Configuration required**: none.

**Critical test scenarios**:
- Out and back: a ride at 9:00 then one at 9:40. The first request gets 409 `nearby_booking`, the repeat with `allowNearby` books it. Verifies **AC-1**, **AC-2**, **AC-3**.
- Two cars: the same route and time booked twice with `allowNearby` gives two rides. One driver accepting both is refused for the second. Verifies **AC-6**, **AC-7**.
- During a trip: with a ride `in_progress`, a ride for tonight books with no error. Verifies **AC-4**.
- Cap: with 5 live bookings, a sixth is refused even with `allowNearby`. Verifies **AC-5**.
- Far apart: a ride 3 hours from the others books first time, with no 409. Verifies **AC-1**.
- Shared: joining the same trip twice is refused; joining another trip within the hour asks first. Verifies **AC-8**.
- Old app: a request without `allowNearby` near another booking gets the 409 message. Verifies **AC-9**.
- Delivery near a ride asks first; a delivery during a trip books. Verifies **AC-10**.
- App: the dialog's Cancel books nothing; Book another books; Book another car prefills route, time and vehicle. Verifies **AC-3**, **AC-6**.

## Build plan

Ordered as thin end to end slices (no build approach is recorded for this project, so this assumes Tracer Bullet): server first, since old apps keep today's behaviour.

1. `drup-api`: in `Ride.canUserBook`, remove the "ride currently in progress" refusal. Keep the cap, counting every live ride. Update the tests that expect that refusal. Satisfies **AC-4**, **AC-5**.
2. `drup-api`: in `assertCanBook`, replace the one hour refusal with the 409 `nearby_booking` answer (message with the `Africa/Lagos` time, `data.nearby`), skipped when `allowNearby` is true. Add `allowNearby` to the booking validator. Thread it through `bookRide` and `joinSharedRide`. Satisfies **AC-1**, **AC-2**, **AC-9**.
3. `drup-api`: in `joinSharedRide`, refuse a rider already on the trip (host or an active joiner) with "You're already on this shared trip." Satisfies **AC-8**.
4. `drup-api`: apply the same near booking check and `allowNearby` to delivery booking. Satisfies **AC-10**.
5. `drup-api`: tests for the scenarios above, including a driver refused a second overlapping ride of the same rider. Satisfies **AC-5**, **AC-7**.
6. App: in `bookRide` (and delivery booking), read a 409 with `code: nearby_booking`, show the confirm dialog with the server's message (**Book another**, **Cancel**), and on yes send again with `allowNearby: true`. Satisfies **AC-3**, **AC-10**.
7. App: on the booking details sheet, add **Book another car**. It reopens the ride options with the route, date, time and vehicle of the ride just booked. Satisfies **AC-6**.

## Consequences

**Positive**:
- Out and back trips, group travel and planning ahead all work.
- A double tap still gets caught, and the rider decides.
- No schema change and no new matching logic.

**Negative / tradeoffs**:
- One extra dialog and round trip for every near booking, including every second car.
- A group pays car by car, with no single group receipt.
- Riders on old apps can't book near rides until they update.
- A rider on a trip can now hold their cap in upcoming rides plus the current one counts. Someone who books five rides at once hits the cap sooner than they expect.

**Neutral**:
- `max_scheduled_bookings` on the admin config page is now the main brake. Watch whether 5 is right.
- The message names a time in Lagos time, like the rest of the app.

## Migration plan

**Strategy**: no data migration; ship the server, then the app.
**Phases**:
1. Deploy `drup-api` (tasks 1 to 5). Old apps: far apart bookings and bookings during a trip now work, and near bookings show the 409 message as an error, as today.
2. Release the app (tasks 6 and 7).
**Rollback**: revert the server commit. The app's confirm dialog then never appears (the server refuses near bookings as before).
**Risks**: a rider app that treats any 409 as a fatal error elsewhere. Check how the app's error handling reads 409 before the app release.

## Follow-up

- [ ] Decide later whether a group should get one combined receipt or a group view in ride history.
- [ ] Watch how often riders hit the cap now that near bookings are allowed, and adjust `max_scheduled_bookings` on the admin config page if needed.
