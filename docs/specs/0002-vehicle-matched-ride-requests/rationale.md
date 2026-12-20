# 0002. Vehicle matched ride requests and ride alerts: rationale

## Context

Drup has two apps sharing one Flutter codebase (riders and drivers) and a Node and MongoDB API (`drup-api`). Drivers register one vehicle type: sedan, SUV, van, luxury or motorcycle. Every ride carries a `vehicleType` too, but the rider app always sends `sedan` (it's fixed in `ride_api_models.dart`), and app deliveries are always `motorcycle`.

The paths that reach a driver don't agree. Socket offers, pushes and scheduled ride broadcasts already go only to drivers of the ride's type (`Driver.findNearbyAvailable(..., ride.vehicleType)`), and Accept refuses a mismatch. But the nearby rides list (`GET /rides/nearby`), which feeds the popup cards and the "ride requests waiting" list, ignores vehicle type. On 2026-12-19 a motorcycle test driver saw a paid sedan ride in the list, tapped Accept, and got "This ride needs a sedan. Your vehicle is not registered as one." On the map sheet that message used to be hidden, so drivers saw nothing happen. As things stand, SUV, van and luxury drivers can never accept anything, because no rider can book their type.

Ride request pushes already ring: they use the `drup_ride_requests` channel with the `ride_request` tone and an insistent vibration. But when the driver app is open, a new ride shows only as a silent popup card. A driver with the phone on the dashboard can miss it. Non urgent scheduled ride offers use the phone's normal notification sound.

The pricing side is ready: there is one pricing rule per service type, vehicle type and zone, managed on the admin Pricing page, and `POST /rides/estimate` already returns an estimate for every type that has a rule. Shared ride slots (`POST /rides/available-slots`) are priced and matched as sedan only.

## Options considered

### Option 1: Any car takes car rides

Keep riders on one ride product. Sedan, SUV, van and luxury drivers all see and accept rider rides, and motorcycles get deliveries. The nearby list and Accept filter by vehicle category (car or motorcycle) instead of exact type.

**Pros**:
- No rider app change. Every driver type gets work at once.
- Best matching speed: all car drivers compete for every ride.

**Cons**:
- A rider pays one price and might get a sedan or a luxury car, so you can't charge more for bigger or better cars.
- The pricing rules per vehicle type go unused for rides.
- It isn't what you asked for: a driver would see rides that weren't booked for their car.

### Option 2: Exact match end to end, with the rider choosing the vehicle (chosen)

Riders pick Sedan, SUV, Van or Luxury (for single and shared rides). Every driver facing path filters by exact type, and Accept keeps its check.

**Pros**:
- What the rider pays for is what arrives. Each type can be priced on its own, using rules that already exist.
- One rule everywhere (list, offers, Accept, shared matching), so the paths can't disagree again.
- Most of the server already works this way. The changes are the nearby filter and the slots call.

**Cons**:
- More rider screen work, and a second choice before booking.
- Rare types may not find a driver, and shared trips split by type.

### Option 3: Exact match, riders stay sedan only

Filter by exact type now, and leave the rider app booking sedans.

**Pros**:
- The smallest change: one server filter.

**Cons**:
- SUV, van and luxury drivers never get a ride, so the drivers you approved have no work.
- It only hides the problem. The rider choice still has to be built later.

## Rationale

You chose exact matching with rider choice, and it fits the forces here. The server already treats vehicle type as exact for offers and Accept, and pricing is already per vehicle type. The broken piece is the one path (the nearby list) that ignores it, plus a rider app that can't express a choice. Fixing those two makes every path follow the same rule. Option 1 would mean loosening the rules that already work and giving up pricing by vehicle. Option 3 would leave most vehicle types with no work at all.

Shared rides get a vehicle type too (your call), so everyone on a shared trip gets the car they paid for. That costs some matching, since sedan and SUV riders no longer share. The type list comes from the pricing rules, so you can turn a vehicle type on or off from the admin panel without a release. That matters because a type with no drivers would otherwise strand riders.

For the in-app ring, posting one local notification on the existing ride request channel was chosen over adding audio and vibration packages. The channel already has the tone and vibration pattern, and the phone applies silent and vibrate modes to it with no extra code. The runner up (`audioplayers` plus a vibration package) avoids the shade entry, but it adds two dependencies and hand written silent mode logic. Muting the foreground `ride_new` push keeps it to one ring per ride. Non urgent scheduled offers keep the normal sound, so the loud ring keeps meaning "a ride needs you now".

## Update 2026-12-20: senders pick the delivery vehicle

Senders asked to pick the vehicle as they set the drop off, because a motorcycle can't carry every package. The server already priced and matched deliveries by vehicle type (partner deliveries used it), and only the app hard coded `motorcycle` and `small`. The update reuses the ride rule (a chip appears only when an admin prices it), so senders never book a car that no pricing or driver supply exists for. Motorcycle stays always on, as Sedan does for rides, so booking never breaks. The engineer chose all four types the server can price for deliveries (adding SUV, which the `/deliveries` endpoint didn't accept yet), and to ask the size first, beside the chips, so the prices are right the first time. Large and Extra large packages hide Motorcycle, and the server refuses that pairing too, so an old or modified app can't book it.
