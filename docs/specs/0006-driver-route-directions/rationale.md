# 0006. Driver route directions on the map: rationale

## Context

Drivers get a pickup address and the rider's live pin (spec 0004), but no road route. To find the way they copy the address into another app, or guess. The driver app already reads the GPS position many times a minute, and the rider side already calls the Google Routes API to draw a route before booking (`GoogleMapsService.getDirections`). The driver screens draw no route at all.

Three things press on this. Drivers drive with the phone mounted, so the screen must be glanceable and shouldn't need taps while moving. Google bills each Routes call, and a route fetched on every location update (roughly every 10 m) would multiply that cost a hundred times on a single trip. And most rides are booked hours ahead (every app booking is saved as scheduled), so fetching a route at accept time would waste calls on stale traffic.

Google's service terms add safety requirements for apps "used during real time driving" (section 20.4 of the Maps service terms, checked 20 Dec 2026). They don't expressly forbid drawing a route on a Google map, but spoken turn by turn guidance is the territory Google sells through its Navigation SDK. Shared trips and deliveries add stops: a shared trip has two or three pickups and drop offs, and a delivery has a package pickup and a drop off.

## Options considered

### Option 1: Hand off to Google Maps only

A button on the ride card opens Google Maps with directions to the stop. Nothing is drawn in drupapp.

**Pros**:
- Smallest build; Google Maps does traffic, rerouting and voice for free.
- No Routes calls from the driver side, so no cost.

**Cons**:
- The driver leaves drupapp to drive, then comes back to tap Arrived, Start and Complete, which is error prone on the road.
- Nothing in drupapp shows where they're going, how long is left, or that they're moving, which is what you asked for.

### Option 2: Route line and follow camera in the app, Google Maps for voice (chosen)

The driver Home map draws a traffic aware route from the existing Routes call, fetched only on a new leg or when the driver goes off route, and the camera follows heading up. A button hands spoken directions to Google Maps.

**Pros**:
- The driver sees the way, the time left and themselves moving, without leaving the app.
- Reuses the existing Routes call, key and packages; no server change.
- Cheap: a few calls per trip.

**Cons**:
- No in app voice; drivers who want it switch apps.
- Traffic aware calls bill at the Pro rate (about twice the basic rate).
- The time left is estimated between fetches.

### Option 3: Full turn by turn inside the app (Google Navigation SDK)

Spoken, lane level guidance inside drupapp through Google's Navigation SDK for Flutter.

**Pros**:
- The best driver experience, like a dedicated driver app.
- Google handles rerouting, ETA and voice.

**Cons**:
- The Flutter package is beta (0.13.0 as of Dec 2026), needs iOS 17 or later, and adds a large native dependency.
- Priced per destination on an Enterprise SKU; Mobility customers are sent to Google sales.
- The biggest build and the most new failure modes, for a team that hasn't measured driver demand for voice.

## Rationale

You want drivers to see the route and themselves moving, which rules out Option 1 on its own. Option 3 gives the most but costs the most: a beta native SDK, a new pricing contract, and an iOS 17 floor, before anyone knows drivers want voice inside drupapp rather than in Google Maps, which most of them already use. Option 2 meets the actual ask (route, heading up map, time left) with code the app already has, and the Google Maps button covers voice for free.

The fetch rule (a new leg, or over 50 m off the line, at most once every 30 seconds) is what keeps Option 2 cheap. Fetching on a timer, or on every location update, buys little: Google Maps handles live rerouting for drivers who need it. The 30 minute window reuses spec 0004's number (when a driver may tap Arrived and when the rider's spot starts sharing), so drivers learn one rule. Routing to the booked pickup rather than the rider's live spot keeps the line stable while the rider walks around, and keeps the rider's movements out of Google calls. The rider's pin still shows beside it.

Traffic aware routing is worth its price in Aba and Lagos traffic, where a route that ignores jams can be badly wrong. The engineer chose it knowing it bills at the Pro rate. Calling Google from the app rather than through drup-api keeps the key and the call where they already are. A proxy would let you cap usage per driver, but it adds a server hop and an endpoint to run for a cost that is still small.

## Off route rule for a driver away from the road (2026-12-21)

Verify on a Samsung S25 Ultra found a driver parked about 175 m from the road refetching the route on GPS wobble (06:12, 06:15, 06:25 UTC), up to once every 30 seconds. Google snaps the route's start to the nearest road, so a driver who is off the road is always "off the line", and any new fix 10 m or more from the last counts again. That costs a Routes call every 30 seconds for as long as a driver waits in a compound or car park.

- **Chosen: count the access leg.** For the off route check only, the line also includes a straight segment from where the driver was when the route was fetched to the route's first point. A parked driver, or one driving out to the road, stays on the line; driving off anywhere else still refetches after two fixes. Time and distance left stay on the route itself, since Google's figures don't include that stretch.
- **Runner up: ignore a parked driver.** Count a fix as off route only when it is also more than 50 m plus accuracy from where the route was fetched. Simpler, but a driver driving out to the road from far away would still refetch.
- **Rejected: require GPS speed.** Speed is missing or zero on some devices (the iOS simulator reports 0), so it can't gate the check.

## Riders see the driver's route (2027-01-01)

**Context.** Riders saw the driver's car move toward them (spec 0004) and the booked line from pickup to drop off, but not the roads the driver was taking to reach them, and the tracking screen's time was a straight line guess at 40 km/h. You asked for the rider's map to show the driver coming to the pickup, not only the trip to the drop off.

**Options considered.**
1. *Relay the driver's route through drup-api (chosen)*: the driver's app already fetches a traffic aware route for every leg (this spec), so it sends that line to the server, which passes it to the right rider. Pros: no extra Google calls, the rider and driver see the same line and the same time. Cons: needs a driver app new enough to send it, and the server now handles route data in memory.
2. *The rider app fetches its own route*: the rider app calls the Routes API from the car's live position. Pros: works whatever version the driver runs. Cons: roughly doubles the Routes bill (each rider screen would fetch too), and the two sides can disagree on the way and the time.

**Shared rides.** A shared ride's driver often heads to another passenger first. Sending that route would show one passenger where another is being picked up, so the server sends the line only to the passenger it leads to; the others see the car and a short note. Deciding this on the server, from the ride, means a modified rider app can't ask for someone else's stop.

**After pickup.** The relayed route to the drop off replaces the line drawn at booking, because it follows the road the driver is actually on, with live traffic, while the booked line goes stale the moment the driver takes a different road.
