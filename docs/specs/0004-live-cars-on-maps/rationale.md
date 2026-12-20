# 0004. Live cars and riders on the maps: rationale

## Context

Today a rider sees nothing on the home map before booking: no sign that any driver is around. Once a driver is assigned, the rider sees that driver only as a plain blue pin that never turns. A driver heading to a pickup sees only the booked pickup address as a green pin, even though the rider may be standing somewhere else nearby. Drivers end up calling riders to find them, and riders book without knowing whether anyone is close.

The pieces partly exist. The driver app sends its location to drup-api after every 10 metres moved (`PATCH /drivers/location`), and the server stores it with a geo index and forwards it to the rider of the driver's current ride over Socket.IO (`driver:location`). The socket server already has a relay for a rider's location (`user:location:update` to `user:location`), limited to members of the ride's room, but the app never sends it. drup-api runs as one server, and keeps connected drivers in memory.

Forces: this is Lagos traffic with many drivers moving at once, so the feed must not flood rider phones or the server. Driver positions shown to strangers must not reveal who the driver is. A rider's live location is personal data under the Nigeria Data Protection Act, so it should go only to the one driver who needs it, only until pickup, and never be stored. The engineer chose a live socket feed for every car, not polling.

## Options considered

### Option 1: Polling for nearby cars

The rider app asks a REST endpoint every 15 seconds for drivers within 5 km while the home map is open; the assigned driver keeps the existing socket feed.

**Pros**:
- Simplest server change: one query endpoint, no new socket rooms.
- Easy to cache and rate limit.

**Cons**:
- Cars jump every 15 seconds instead of moving; looks frozen in traffic.
- Every open home screen hits the database every 15 seconds, whether or not anything moved.
- The engineer asked for live movement.

### Option 2: Area rooms on the existing socket server (chosen)

Each driver update is broadcast to a room for the roughly 5 km area (geohash cell) the driver is in. Riders join their cell and the 8 around it, and get a starting list once from the database.

**Pros**:
- Live movement with one extra emit per driver update; the database is read only once per rider watch.
- Riders only get cars from their area, so traffic scales with local density, not the whole city.
- Built on Socket.IO rooms the team already uses for rides.

**Cons**:
- On more than one server, rooms need a shared adapter (Redis) to work.
- Cell edges mean a rider briefly gets cars just over 5 km, which the app filters out.

### Option 3: Per rider fan out

On every driver update, the server works out which watching riders are within 5 km and sends to each one.

**Pros**:
- Exact 5 km radius per rider.

**Cons**:
- Every driver update loops over every watching rider: cost grows with drivers times riders.
- More custom code to keep correct than rooms.

## Rationale

Option 2 gives the live feel the engineer chose without paying for it on every update. Area rooms turn "who should hear this car" into a room name the server already knows how to broadcast to, so the per update cost stays one emit no matter how many riders are watching. The 9 cell watch always covers the 5 km radius, and the small overshoot at cell edges is a cheap client side filter. Polling (Option 1) would look frozen in Lagos traffic and load the database for every open screen; per rider fan out (Option 3) gets slower as both drivers and riders grow.

Privacy shaped the payload. A daily rotating anonymous car id lets the app animate the same car smoothly within a day while making it impossible to follow one driver across days or link a car to a name. The rider's live location reuses the relay that already exists, but the server now also checks the ride status so a buggy or modified app can't keep sharing after pickup.

The one real risk is the move to more than one server: rooms are per process without a shared adapter. drup-api runs on one server today, so the spec records this as a follow up rather than adding Redis now for a problem that does not exist yet.
