# 0003. Several scheduled rides per rider: rationale

## Context

Booking rules live in `drup-api`. `Ride.canUserBook` (`src/models/ride.model.js`) refuses any booking while a ride of the rider's is happening now (driver on the way, trip in progress, or a matched ride inside the current window): "You have a ride currently in progress". It also refuses once the rider has `max_scheduled_bookings` upcoming bookings (default 5, set on the admin config page, 1 to 20). On top of that, `assertCanBook` (`src/services/ride.service.js`, used for new rides and for joining shared trips) refuses any ride within one hour of another of the rider's bookings: "You already have a ride scheduled around this time (DRP-…)". Deliveries use `canUserBook` only, so the hourly rule doesn't apply to them.

These rules block three real cases: a short trip out and back (out at 9:00, back at 9:40), a group that needs two cars at the same time, and a rider who wants to plan tonight's ride while sitting in this afternoon's. Each ride is already its own booking with its own payment and its own driver, and `assertDriverFree` stops one driver from taking two overlapping rides, so two cars at the same time naturally get two drivers. The rider app has no block of its own. Home keeps the booking flow open, upcoming rides are listed under ride history's Upcoming tab, and an active trip is followed on its own screen (`RideStatusScreen`) by ride id.

What stays worth guarding is the honest mistake: tapping Book twice, or booking the same trip from two screens. That should still be caught, but it's the rider's call, not a refusal. Rider apps from before this change can't ask the rider anything new, so they must keep working, with at worst today's behaviour.

## Options considered

### Option 1: Remove the hourly rule and the in progress block, confirm near bookings through the server (chosen)

The server stops refusing near bookings. It answers the first request with a 409 the app turns into a question, and accepts the repeat that carries `allowNearby: true`. The in progress block goes. The cap stays.

**Pros**:
- Covers all three needs with one rule set, and keeps a guard against double taps.
- The server decides, so the check sees rides booked on another phone, and old apps degrade to today's behaviour.
- No data model change: each ride stays its own booking, payment and driver.

**Cons**:
- An extra round trip, and a dialog, for every near booking.
- Old apps can't book near rides until riders update.

### Option 2: Remove the rules with no confirm

Only the cap remains.

**Pros**:
- Smallest change, no new app dialog.

**Cons**:
- A double tap or a repeat from another screen books and charges twice, and the rider has to cancel, maybe with a fee.

### Option 3: Group bookings (several cars in one booking)

One booking asks for N cars, priced and paid together, each matched to its own driver.

**Pros**:
- One payment and one screen for a group.

**Cons**:
- New grouped ride model, partial matching (two of three cars found), partial refunds and cancels. Weeks of work for a need that separate bookings already meet.

## Rationale

Every need here is about removing a refusal, and the system already has the hard parts. Each ride is independent, payments are per ride, and drivers can't double book. So the right move is to loosen the rider rules, not to add a grouped booking model (Option 3) that would bring partial matching and partial refunds for little gain. Option 2 would trade a rare annoyance (confirming a near booking) for a costly mistake (a double charge), which is the wrong way round for paid rides.

The server is the source of the near booking check because it's the only place that sees every booking of the rider, including ones made on another phone. It also lets rider apps from before this change fall back safely to today's behaviour (AC-9). The cap stays because removing the gap rule removes the only other brake on someone booking many rides at once. The cap already exists, is configurable, and counts every live booking.
