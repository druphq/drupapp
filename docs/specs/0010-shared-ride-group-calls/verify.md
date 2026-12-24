# Verify: group calls for riders on a shared trip · drupapp spec 0010 · updated 2026-12-24
_Steps derived from drupapp spec 0010 acceptance criteria, slice 1 (one group call, end to end, both apps open). `/check verify` runs these; `/test` locks the durable ones. Slices 2 to 5 add their steps here as they land._

## Setup
- Local drup-api on the slice 1 code (`ab79c69` or later), `adb reverse tcp:3000 tcp:3000`, the app on `ab42f13` or later.
- Two riders on one matched `shared_2` trip: rider A (host) on the phone, rider B (joiner, paid, matched to the same driver) on the emulator. A driver account accepted the trip.

## UI / manual (Android, both apps open)
- [ ] A opens the trip screen → a "Riding with" card shows B's first name and photo (or first letter) and a Call group button, at least 48 by 48 px → AC-4
- [ ] B opens their trip screen → the card shows A, never a phone number or last name → AC-3, AC-4
- [ ] A rider alone on a shared trip, or on an individual ride → no "Riding with" card → AC-2, AC-4
- [ ] A taps Call group for the first time → the microphone explainer reads "Drup needs your microphone so you can talk to the other riders", then the system prompt → AC-5
- [ ] After allowing, the group call screen shows within 100 ms with "Shared ride call" and B's tile reading "Calling…" → AC-5, AC-12
- [ ] B's phone rings with Drup's ring, showing A's first name and photo and the role line "Shared ride call" → AC-6
- [ ] B accepts → both tiles go "Connecting…" then "In the call"; A and B hear each other both ways through the relay; the timer counts from the first join → AC-8, AC-12
- [ ] Mute, Speaker and Hang up show on both, Hang up the largest at the bottom centre; Mute silences that phone → AC-12
- [ ] B hangs up → A sees "Call ended · mm:ss" for about 1.5 s and returns to the trip screen; B also returns → AC-13
- [ ] A taps Call group and hangs up before B answers → B's ring stops within 2 s → AC-11, AC-13 (cancel)
- [ ] A and B tap Call group at the same moment → both land in one call and hear each other → AC-17
- [ ] While A's call rings, B taps Call group on their own card instead of the ring → B joins A's call (no second call) → AC-5, AC-8
- [ ] The driver's own trip screen still lists both riders with their phones → AC-3
- [ ] A one to one call between a rider and the driver still rings, connects and ends as before (spec 0009 regression) → AC-7 (both ways, slice 2), spec 0009

## Value sourcing (vary the input, check the output)
- [ ] Membership: B's seat dropped off 14 minutes ago → still in the group; 16 minutes → the card goes → AC-2
- [ ] Membership: B marked no show → B leaves the group at once (A's card goes, B's start answers 403) → AC-2
- [ ] Membership: B booked but unpaid → not in the group; B pays after the driver accepted → B gets a seat and the card appears for both → AC-2
- [ ] Host ride: B sends their own ride id and finds the host ride's group (same `group.id` as A's) → AC-2
- [ ] Card names and photos come from `User.firstName` / `profilePhoto` (change B's first name, reopen A's trip screen) → AC-4
- [ ] Card visibility: `audio_calls_enabled` off → no card; on → card (the `groupCalls` switch comes in slice 2) → AC-1
- [ ] Ring starter name and photo: A's `User.firstName` and `profilePhoto` → AC-6
- [ ] Tiles and states: the start, accept or join answer's `members` and `inCall`, then `call:group` events → AC-12
- [ ] Timer: counts from the call's `answeredAt` → AC-8

## Commands
- [ ] `cd ../drup-api && npm run test:regression` → all pass, including `groupCalls.test.js` → AC-2, AC-3, AC-5, AC-8, AC-13, AC-17, AC-23
- [ ] `flutter test test/calls` → all pass, including `group_call_notifier_test.dart` → AC-5, AC-8, AC-13, AC-24
- [ ] `flutter analyze lib test` → no errors

## Acceptance-criteria coverage (slice 1)
- AC-2: Jest group membership and seat fixes; value sourcing membership steps
- AC-3: Jest rider reads; card and driver view steps
- AC-4: card steps
- AC-5: start screen and explainer steps; Jest start; notifier test
- AC-6: ring step (socket path, app open; the closed app push is slice 2)
- AC-8: accept, join and same moment steps; Jest join and relay; notifier offer rule tests
- AC-12: screen and controls steps (Muted tiles are slice 3)
- AC-13: hang up and end steps; Jest atomic leave
- AC-17: same moment step; Jest race
- AC-23: Jest records (`involved` on both kinds)
- Not in slice 1: AC-1 (`groupCalls`), AC-7, AC-9 to AC-11 (timers, missed notices), AC-14 (banner), AC-15, AC-16, AC-18 to AC-22, AC-24 in full
