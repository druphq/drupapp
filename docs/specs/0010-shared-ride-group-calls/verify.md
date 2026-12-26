# Verify: group calls for riders on a shared trip · drupapp spec 0010 · updated 2026-12-24
_Steps derived from drupapp spec 0010 acceptance criteria, slice 1 (one group call, end to end, both apps open). `/check verify` runs these; `/test` locks the durable ones. Slices 2 to 5 add their steps here as they land._

## Setup
- Local drup-api on the slice 1 code (`ab79c69` or later), `adb reverse tcp:3000 tcp:3000`, the app on `ab42f13` or later.
- Two riders on one matched `shared_2` trip: rider A (host) on the phone, rider B (joiner, paid, matched to the same driver) on the emulator. A driver account accepted the trip.

## UI / manual (Android, both apps open)
- [x] A opens the trip screen → a "Riding with" card shows B's first name and photo (or first letter) and a Call group button, at least 48 by 48 px → AC-4
- [x] B opens their trip screen → the card shows A, never a phone number or last name → AC-3, AC-4
- [ ] A rider alone on a shared trip, or on an individual ride → no "Riding with" card → AC-2, AC-4
- [ ] A taps Call group for the first time → the microphone explainer reads "Drup needs your microphone so you can talk to the other riders", then the system prompt → AC-5
- [x] After allowing, the group call screen shows within 100 ms with "Shared ride call" and B's tile reading "Calling…" → AC-5, AC-12
- [ ] B's phone rings with Drup's ring, showing A's first name and photo and the role line "Shared ride call" → AC-6 · **Failed 2026-12-26 (no role line); fixed, the heads up ring now reads "Dan · Shared ride call" on the emulator; the lock screen ring not rechecked**
- [x] B accepts → both tiles go "Connecting…" then "In the call"; A and B hear each other both ways through the relay; the timer counts from the first join → AC-8, AC-12
- [x] Mute, Speaker and Hang up show on both, Hang up the largest at the bottom centre; Mute silences that phone → AC-12
- [x] B hangs up → A sees "Call ended · mm:ss" for about 1.5 s and returns to the trip screen; B also returns → AC-13
- [x] A taps Call group and hangs up before B answers → B's ring stops within 2 s → AC-11, AC-13 (cancel)
- [x] A and B tap Call group at the same moment → both land in one call and hear each other → AC-17
- [x] While A's call rings, B taps Call group on their own card instead of the ring → B joins A's call (no second call) → AC-5, AC-8
- [ ] The driver's own trip screen still lists both riders with their phones → AC-3
- [ ] A one to one call between a rider and the driver still rings, connects and ends as before (spec 0009 regression) → AC-7 (both ways, slice 2), spec 0009

## Value sourcing (vary the input, check the output)
- [ ] Membership: B's seat dropped off 14 minutes ago → still in the group; 16 minutes → the card goes → AC-2
- [ ] Membership: B marked no show → B leaves the group at once (A's card goes, B's start answers 403) → AC-2
- [ ] Membership: B booked but unpaid → not in the group; B pays after the driver accepted → B gets a seat and the card appears for both → AC-2
- [ ] Host ride: B sends their own ride id and finds the host ride's group (same `group.id` as A's) → AC-2
- [ ] Card names and photos come from `User.firstName` / `profilePhoto` (change B's first name, reopen A's trip screen) → AC-4
- [ ] Card visibility: `audio_calls_enabled` off → no card; on → card (the `groupCalls` switch comes in slice 2) → AC-1
- [ ] Ring starter name and photo: A's `User.firstName` and `profilePhoto` → AC-6 · **Fixed with the ring step**
- [x] Tiles and states: the start, accept or join answer's `members` and `inCall`, then `call:group` events → AC-12
- [x] Timer: counts from the call's `answeredAt` → AC-8

## Commands
- [ ] `cd ../drup-api && npm run test:regression` → all pass, including `groupCalls.test.js` → AC-2, AC-3, AC-5, AC-8, AC-13, AC-17, AC-23
- [x] `flutter test test/calls` → all pass, including `group_call_notifier_test.dart` → AC-5, AC-8, AC-13, AC-24
- [x] `flutter analyze lib test` → no errors

## Slice 2: the rules and the closed app ring (drupapp `5c5ab91`, `0f64cc1`; drup-api `2372207`)
_Setup as above, plus a third rider C (shared_3) on a second emulator for the busy and three way checks._

### UI / manual
- [ ] Admin turns off `group_calls_enabled` → the "Riding with" card goes the next time the trip screen opens; a start answers "Group calls aren't available right now."; a group call already live carries on → AC-1
- [ ] `audio_calls_enabled` off with group calls on → the card goes too → AC-1
- [ ] B's app swiped away: A taps Call group → B's phone rings (lock screen full screen too) with "Shared ride call"; A's tile for B moves from "Calling…" to "Ringing…" and the ringback plays → AC-6
- [ ] B accepts from the closed app → the app opens on the group call screen, asks for the microphone if needed, and joins; both hear each other → AC-6, AC-8
- [x] B's app in the background (not closed) accepts → same, the screen comes up and joins → AC-6, AC-8
- [x] B declines → A's tile reads "Declined"; the call keeps ringing C → AC-9
- [x] Nobody joins in 30 s → A sees "No one joined the call." with Call again; B and C's rings stop within 2 s; each gets "Missed group call from Ada" → AC-10, AC-11
- [ ] B joined, C didn't answer in 30 s → C's ring stops, C gets the notice, the call goes on → AC-10
- [x] A hangs up before anyone joins → B and C's rings stop within 2 s and they get the notice → AC-11
- [ ] B is on a one to one call with the driver: A's group call doesn't ring B; B gets the notice; after hanging up B sees "Group call · 2 in call" with Join on the card and joins → AC-7, AC-14
- [ ] Every other rider busy → A sees "The other riders are on another call. Try again in a moment." → AC-7
- [ ] B is being rung for the group call and tries to call the driver → "Finish your current call first."; the driver calling B finds B busy → AC-7
- [ ] The Call group button shows a red count of B's missed group calls; tapping Call group, Join or the notice clears it → AC-10
- [ ] Tapping the missed notice opens B's trip screen; its Join button (app open) joins the call while live, or shows "That call has ended." with Call again → AC-10 · **Failed 2026-12-26 for a rider whose account can also drive (the tap read "can drive" as "in driver mode"); fixed, rechecked on the emulator: Join on an ended call shows "That call has ended." with Call again, a plain tap opens the trip**
- [x] Tapping Call group while one's own phone is ringing for the call joins it and stops the ring → AC-8
- [ ] Three riders in one call all hear each other (each phone holds two connections) → AC-8
- [x] Six starts in ten minutes → the seventh says "You've called a lot in a short time. Please wait a few minutes." → spec 0009 rate limit

### Commands
- [x] `cd ../drup-api && npx jest tests/regression/groupCallRules` → all pass → AC-1, AC-6, AC-7, AC-9, AC-10, AC-11
- [x] `flutter test test/calls/group_call_notifier_test.dart` → all pass → AC-6, AC-8, AC-9, AC-10, AC-11

## Slice 3: the in call experience (drupapp `1806b67`)

### UI / manual
- [ ] In a three way call, A taps Mute → B and C see "Muted" on A's tile; C joins late while A is muted → C sees A as Muted at once → AC-12
- [ ] B's Wi Fi drops for a few seconds mid call → A sees "Reconnecting…" on B's tile, then "In the call" again once it repairs → AC-15
- [ ] One connection never comes up (block one phone's relay port, or a poor network) → that tile reads "Can't connect" after 15 s while the others still hear each other → AC-15
- [ ] A phone loses every connection for 15 s → it leaves with "Call dropped." (or "We couldn't connect the call." if it never connected) and Call again; the call goes on for the others → AC-15
- [ ] A bad network on one connection → "Weak connection" on that rider's tile → AC-15
- [ ] With the screen locked or the app in the background, the call keeps going and Android shows the ongoing call notification "Shared ride call · N in call" with Hang up (N is the count when it was shown; it does not update) → AC-16 · **Failed 2026-12-26 (the starter goes live alone and Android can't update the count); changed: the starter's reads "Shared ride call · Call in progress", someone who answered the ring sees "Dan · Shared ride call"; the count shows only when others are already in. For /architect to ratify against AC-16**
- [ ] Swipe the app away mid call, open it again → the server no longer lists that rider in the call (the others see "Left") → AC-16
- [ ] Toggle airplane mode briefly mid call (on the emulator) → the socket comes back and the phone rejoins with a fresh connection instead of hanging up → AC-16

## Slice 4: the call log (drupapp `dde0f9a`; drup-api `9f1cf76`)

### UI / manual
- [x] Rider menu and driver menu show Calls right after Messages, with a red count of unseen missed calls for that mode → AC-18
- [x] Opening Calls clears the menu count and the Call button badges → AC-18
- [ ] All tab: newest first; each row shows the photo or first letter (a group icon for group calls), "Dan · Your driver" or "Shared ride call · Ada, Chi", the arrow, "Today 14:05" style time, and the outcome (Answered · 02:10 own time for group calls); missed rows are red → AC-19
- [ ] Missed tab shows only missed calls; empty tabs say "No calls yet. Your in app calls show here for 90 days." / "No missed calls."; with the API stopped, "We couldn't load your calls. Pull down to try again." with Try again → AC-19, AC-21
- [ ] Scroll past 20 rows → the next 20 load; pull to refresh works → AC-19
- [ ] Call back shows while the window is open and the switches allow it, and starts the call (a group row starts a group call); after the window closes it reads "Calling closed" → AC-20
- [ ] A live group call row reads "In progress" with Join for a rider not in it → AC-19
- [ ] A driver's log shows only their one to one calls, including "Ada · Sender" on a delivery → AC-19

### Commands
- [ ] `cd ../drup-api && npx jest tests/regression/callLog` → all pass → AC-18 to AC-20, AC-23
- [ ] `flutter test test/call_log` → all pass → AC-19, AC-21

## Slice 5: admin and hardening (drup-api `70291fb`; drup-admin `814f255`; drupapp `ed1e247`)

### UI / manual
- [ ] drup-admin ride detail page of a host ride lists its group calls: who started it, each other rider with their state (Joined, Missed, Declined, Busy), when it rang, the outcome (Answered, No one joined, Cancelled, Busy) and the duration → AC-22
- [ ] Every error seen during these checks is plain words; none offers Call by phone for a group call → AC-24

### Commands
- [ ] `cd ../drup-api && npm run test:regression` → all pass → AC-1 to AC-23
- [ ] `flutter test` and `flutter analyze lib test` → all pass, no errors → AC-24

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


## Phone check 2026-12-26 (phone: Dan, emulator: Ada)

- Ticked steps passed on the Samsung and the `drup_calls_api35` emulator against the local API. Audio flow is shown by both phones reaching ICE connected and the call audio mode; nobody listened by ear.
- Partly checked, left open: the 100 ms opening time was not measured (step 13 is ticked for the screen and words only); "Finish your current call first." shows when the rung rider calls the driver, but the driver calling them was not tried; the Calls screen lists rows, the Missed tab and Call back, but on a 360 dp wide screen the row title and time are cut off ("Shared ride c…", "Today …").
- Also seen: after the rate limit refusal the other rider's tile still reads "Calling…" under the message; the home menu button has no screen reader label.
- Not run: the microphone explainer, a lone rider, the driver's screens and the spec 0009 regression, the membership and switch steps, closed app rings, busy and three rider steps, the reconnect and swipe away steps (emulator shut down at your request), Calls paging, empty and error states.
- `groupCalls.test.js` still fails "still give the driver every seat with phones" (known since slice 3); `groupCallRules` passes; `flutter test test/calls` passes; analyze has no errors.