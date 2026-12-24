# 0010. Rationale: group calls for shared ride riders, and a call log

## Context

Shared airport pickups put two or three strangers in one car. Today each of them can call the driver in the app (drupapp spec 0009), but they have no way to reach each other, and the usual moment that needs it is a busy airport kerb where three people are trying to find one car and each other. The product wants this to feel like a WhatsApp group call: one tap rings everyone, people who missed it can join while it runs, and anyone can leave. Group chat is planned for the same group later, so whatever defines "the group" must serve chat too.

Spec 0009 built one to one calls on WebRTC (the free audio engine browsers use), a self hosted coturn relay on the VPS, Socket.IO signaling and Firebase pushes, with every call relayed so nobody learns another person's IP address. Its data model and code assume exactly two people: `Call.caller` and `Call.callee`, a unique index that keeps a person to one live call, a signal relay that forwards to "the other party", and one `RTCPeerConnection` per call in the app. A shared ride holds at most three riders (`shared_3`: a host and two joiners), all under one host ride whose `passengers[]` seats already carry each rider's calling window.

Two gaps surfaced while designing this. First, a rider's ride read already returns co-riders' last names and phone numbers, though the app never shows them; a group feature that shows riders to each other makes that leak more visible. Second, nobody can see their call history: spec 0009 kept every call record (90 days) but only exposes missed calls per ride and an admin list per ride.

Not deciding means riders keep exchanging phone numbers in the car park, which is exactly the privacy and cost outcome spec 0009 set out to remove, and the planned group chat has no group to attach to.

## Options considered

### Option 1: Mesh over the existing relay, an extended `Call`, the group worked out from seats

Each phone opens one WebRTC connection to each other phone in the call, all relayed through the existing coturn. The group is not stored: its members are the host ride's seats with an open calling window, and its id is the host ride id. Group calls are `Call` records with `kind: group` and a `members` list; the existing unique index keeps one live call per person because `participants` only lists people actually in the call. A new `involved` field powers the call log.

**Pros**:
- No new server, collection or plugin; reuses every piece spec 0009 proved on real phones.
- One source of truth for membership (the seats), so the group can never disagree with the ride.
- One collection for all calls keeps the call log and the admin list to one query each.

**Cons**:
- Upload and relay traffic grow with group size (each phone sends N minus 1 streams); fine for 3, poor past 4.
- The app's call code must manage several connections per call, with per connection reconnects.

### Option 2: A self hosted media server (SFU, for example LiveKit or mediasoup) on the VPS

Each phone sends its audio once to a media server that forwards it to the others.

**Pros**:
- Each phone sends one stream however big the group gets.
- Mature servers bring room, join and leave handling out of the box.

**Cons**:
- A new always on server to install, secure, update and watch on the same small VPS, for groups that never exceed 3.
- A second media path beside spec 0009's, with its own SDK in the app and its own failure modes.

### Option 3: A hosted calling service

A paid provider runs group audio; the app embeds its SDK.

**Pros**:
- Least code; the provider handles group media, reconnects and scale.

**Cons**:
- Per minute billing and an outside company in the call path, the two things spec 0009 chose to avoid.
- A second calling stack beside the one already built.

### Option 4: Mesh, but a stored `RideGroup` and a separate `GroupCall` collection

Same media as Option 1, with a group record kept in sync with seats, and group calls in their own collection.

**Pros**:
- Group calls never touch the `Call` schema spec 0009 tested.
- A stored group is easy to query directly later.

**Cons**:
- The group must be updated on every cancel, no show, drop off and driver cancel, and will drift when one path forgets.
- The call log, missed counts and admin list must merge two collections.

## Rationale

The force that decides this is group size: a shared ride holds at most three riders, and you chose riders only (the driver stays on one to one calls). At three people a mesh costs each phone two connections and about 200 kbps each way through a relay you already run, which is well inside what spec 0009 measured. A media server earns its operational cost only when groups grow past about four, and nothing in this product grows them; buying or hosting one now is the "premature infrastructure" failure. So Option 1's media choice wins on Tuesday afternoon simplicity, and Option 2 is recorded as the path if the driver ever joins group calls or groups grow.

Working out the group from seats follows the same reasoning spec 0009 used for the calling window: `seatCalling` already encodes exactly the lifetime you picked (open while on the trip, 15 minutes after drop off, at once on cancel or no show, gone on a driver cancel). Storing a second copy (Option 4) would add a sync obligation on five separate code paths for no new capability; chat can key messages by the host ride id just as well. Extending `Call` rather than adding `GroupCall` keeps the busy rule working across kinds for free (the same unique index), and keeps the call log one indexed query on `involved`.

Two smaller calls follow from the same forces. Who makes each connection's offer mirrors spec 0009's tested "ready then offer" rule, now per pair: the newcomer says `ready`, each person already in the call offers to them, and the newcomer never offers to anyone who was in the call when it joined. Without that last rule two people joining at the same moment would both offer to each other (offer glare); with it, every pair has exactly one offerer. And the privacy fix (first name and photo only for rider viewers) belongs in this spec because this is the feature that puts riders in front of each other; leaving the phone numbers in ride reads would undercut the point of in app calling.

### Cross check (Fable, 2026-12-24)

A read only review on a second model found that the first draft derived membership from seats that are built only at driver accept (so late joiners had no seat and unpaid joiners did), missed busy for members still ringing, allowed offer glare between simultaneous joiners, would have confused old app builds with group rings, left two party assumptions in spec 0009's code unlisted, raced a leave against a join, swept people whose audio still flowed, and left 18 smaller decisions open. Every recommended fix was applied (seat fixes, the paid and matched membership check, new event and push names, the offer rule, the atomic leave, the gentler sweep, the starter's member entry, join by `callId`, mode filtered logs, no backfill).

