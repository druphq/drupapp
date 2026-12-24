# Verify: in app audio calls · spec 0009 · updated 2026-12-23
_Steps derived from spec 0009 acceptance criteria. `/check verify` runs these; `/test` locks the durable ones. This covers Slice 1 (one call end to end, both apps open); later slices add their steps here._

## Setup
- Both Android phones run the latest debug build (a full install: the WebRTC plugin and manifest changes can't ship as a Shorebird patch).
- Both phones on **mobile data**, not the same Wi Fi, so the call has to cross the internet through the relay.
- drup-api has `TURN_URLS` and `TURN_SECRET` set (local `.env`, or the server's env once deployed). For a local API, each phone plugged in by USB with `adb reverse tcp:3000 tcp:3000`.
- On the VPS, watch the relay while you test: `sudo journalctl -u coturn -f`.

## UI / manual
- [ ] Rider on a matched ride taps **Call** on the driver card the first time → the microphone explainer, then Android's prompt → AC-5
- [ ] After allowing → the call screen opens at once with the driver's first name, photo and "Your driver", reading "Calling…" then "Ringing…" → AC-6
- [ ] The driver's app (open, any screen) opens the call screen with the rider's first name (or initial), "Passenger", and Accept and Decline → AC-6, AC-7 (in app ring only in Slice 1)
- [ ] Driver taps **Accept** → both show "Connecting…", then a running mm:ss timer, and **both people hear each other** → AC-9
- [ ] While talking, coturn's log shows allocations for the call (relay ports between 49160 and 49659); neither phone connects directly → AC-9, AC-23
- [ ] Rider taps **Hang up** → both screens show "Call ended · mm:ss" for about 1.5 seconds, then return to where they were → AC-18
- [ ] Driver taps **Decline** on a new call → the rider sees "They can't take your call right now." with a Close button; the driver's screen just closes → AC-10
- [ ] Nobody answers for 30 seconds → the rider sees "No answer."; the driver's ring screen closes → AC-8, AC-11
- [ ] Rider hangs up while it rings → the driver's ring screen closes within 2 seconds → AC-11
- [ ] Refuse the microphone at Android's prompt → no call starts, and a message offers Open Settings → AC-5
- [ ] Tap Call twice quickly → one call only (one ring on the driver's phone) → AC-4

## Value sourcing
- [ ] The incoming screen's name and photo come from the server (the rider's `User`, the driver's `Driver` document), not from the caller's phone: change the driver's first name in the database, call again, see the new name → Value sourcing (peer)
- [ ] The relay login works with a credential issued by drup-api and fails with a made up one (Trickle ICE page, or a call after changing `TURN_SECRET` on one side only) → AC-23, AC-24
- [ ] A call from someone not on the ride is refused: `POST /api/v1/rides/<rideId>/calls` with another rider's token → 403 "You can only call people on your ride." → AC-2

## Commands
- [ ] drup-api: `NODE_OPTIONS='--experimental-vm-modules' NODE_ENV=test npx jest tests/regression/calls.test.js --forceExit` → 16 pass → AC-2, AC-3, AC-4, AC-6, AC-9, AC-10, AC-11, AC-13, AC-18, AC-24
- [ ] drup-api: `npm run lint` shows no new errors in the call files; `npm run test:regression` and `npm run test:partner` pass
- [ ] drupapp: `flutter test test/calls` → 14 pass → AC-6, AC-9, AC-10, AC-11, AC-18, AC-25
- [ ] drupapp: `flutter test` → all pass (including the fixed colour guard) and `flutter build apk --debug` succeeds

## Acceptance-criteria coverage (Slice 1)
- AC-2, AC-4, AC-13, AC-24: server tests plus the manual refusal and double tap steps
- AC-5, AC-6, AC-7 (in app ring), AC-8, AC-9, AC-10, AC-11, AC-18: manual steps plus app and server tests
- AC-23: coturn log check
- Not yet covered (later slices): AC-1, AC-3 after trip window, AC-7 ring when closed, AC-12, AC-14 join, AC-15 to AC-17, AC-19 to AC-22, AC-25 full sweep

---

# Verify: in app audio calls, Slice 2 (the rules) · spec 0009 · updated 2026-12-23
_Steps for Slice 2: the switch, the driver calling, shared rides, the after trip window, busy, both calling at once, and the outcome screens. Same setup as Slice 1 (two phones, latest debug build or a hot reload, local or deployed drup-api)._

## UI / manual
- [ ] In drup-admin, turn **In app audio calls** off, then reopen the rider's ride screen → no Call button; turn it back on and reopen → the button is back → AC-1
- [ ] The driver opens a matched individual ride's detail → a **Call** button under the passenger card; tapping it rings the rider ("Your driver" on the rider's phone) → AC-2, AC-20
- [ ] On a shared ride, the driver's Passengers card shows one **Call** button per passenger; calling one rings only that passenger → AC-2
- [ ] Finish a ride. The rider's ride details screen shows **Call** under the driver card; reopen it after 15 minutes → the button is gone → AC-3, AC-20
- [ ] On a shared ride, drop off one passenger → their Call button stays for 15 minutes; the others still show theirs → AC-3
- [ ] The rider and the driver tap **Call** at the same moment → one call, no ring left on either phone, both reach "Connecting…" and hear each other → AC-14
- [ ] Call someone who is already on a call → "They're on another call. Try again in a moment." with **Call again**, **Call by phone** and **Close** → AC-13
- [ ] The other person declines → "They can't take your call right now." with **Call again** and **Call by phone**; Call by phone opens the dialer with their number → AC-10, AC-20
- [ ] Nobody answers → "No answer." with **Call again**; Call again rings the same person (on a shared ride, the same passenger) → AC-11
- [ ] Tap Call seven times inside 10 minutes (hang up each time) → the seventh says "You've called a lot in a short time. Please wait a few minutes." → AC-4

## Value sourcing
- [ ] `calling.closesAt` is `completedAt` plus 15 minutes: set the ride's `completedAt` in MongoDB to 16 minutes ago, reopen the screen → no Call button, and a start answers 409 "Calling is closed for this ride." → AC-3
- [ ] A driver's call to a joined passenger is saved on that passenger's own ride: check the new `calls` document's `ride` is the joiner's ride, not the host's → AC-2
- [ ] A driver who cancels and sends the ride back to the queue can no longer call (the ride keeps `cancelledAt`, but `driver` is cleared) → AC-3
- [ ] The rate limit counts `busy` records: after a busy refusal, only five more starts are allowed in the 10 minutes → AC-4

## Commands
- [ ] drup-api: `NODE_OPTIONS='--experimental-vm-modules' NODE_ENV=test npx jest tests/regression/callRules.test.js tests/regression/calls.test.js --forceExit` → 38 pass → AC-1, AC-2, AC-3, AC-4, AC-10, AC-11, AC-13, AC-14
- [ ] drupapp: `flutter test test/calls` → 24 pass → AC-1, AC-3, AC-10, AC-11, AC-13, AC-14
- [ ] drupapp: `flutter test` → all pass

## Acceptance-criteria coverage (Slice 2)
- AC-1: switch steps, server tests, Call button widget tests
- AC-2: driver and shared ride steps, server tests (422, 403, saved ride)
- AC-3: after trip and drop off steps, value sourcing, server tests, `calling` on ride reads
- AC-4: rate limit step and server test
- AC-10, AC-11, AC-13: outcome screen steps, notifier tests
- AC-14: both calling step, server race test, notifier join test
- AC-20: Call buttons on the driver ride detail and both post trip screens (the smaller "Call by phone instead" action next to the button is Slice 5)

---

# Verify: in app audio calls, Slice 3 (ringing when the app is closed) · spec 0009 · updated 2026-12-23
_Steps for Slice 3: the call pushes, the phone's own ring through `flutter_callkit_incoming` 3.1.6, Accept and Decline from the ring, and the ongoing call notification. These need a **full new install** on both phones (a new native plugin and manifest changes can't ship as a Shorebird patch), and the API with Firebase configured._

## UI / manual
- [ ] Callee's app fully closed (swiped away), phone locked and screen off. Call them → the screen turns on and a full screen call shows the caller's first name, photo and role ("Your driver" or "Passenger"), with the phone's ringtone → AC-6, AC-7
- [ ] Callee's phone unlocked and in use in another app → a heads up call notification with Accept and Decline → AC-7
- [ ] Callee's app open → one ring only (the phone's call ring), no second sheet or screen → AC-7
- [ ] Tap **Accept** on the closed app's ring → Drup opens (unlocking if needed); the first time, the microphone explainer and Android's prompt; then "Connecting…" and both hear each other → AC-5, AC-9
- [ ] Accept, then refuse the microphone → the call is declined and the screen offers Open Settings → AC-5
- [ ] Accept just after the ring ran out → "You missed this call." with **Call back**; Call back rings the original caller → AC-5, AC-11
- [ ] Tap **Decline** on a closed app's ring → the caller sees "They can't take your call right now." (not "No answer") → AC-10
- [ ] Let it ring 30 seconds → the ring stops; the callee gets "Missed call from your driver" (or "...from your passenger") → AC-8, AC-11
- [ ] The caller hangs up while it rings on a closed app → the ring stops within 2 seconds and the missed call notice shows → AC-11
- [ ] During a call, pull down the notifications → an ongoing call notification with the other person's name and **Hang up**; Hang up ends the call on both phones; tapping the notification returns to the call screen → AC-19
- [ ] Lock the phone or go to the home screen mid call → the call keeps going, both still hear each other → AC-19
- [ ] Swipe Drup away mid call → the ongoing notification goes away; open Drup again → the other phone's call ends ("Call dropped." or "Call ended") → AC-19
- [ ] Call someone already on a call → they get a missed call notice, and their current call carries on → AC-13

## Value sourcing
- [ ] The ring's name, photo and role come from the server (the push), not the caller's phone: change the caller's first name in MongoDB, call again, see the new name on the ring → AC-7
- [ ] The ring length comes from the server's `ringSecondsLeft`: set the callee phone's clock 5 minutes wrong, call → it still rings about 30 seconds → AC-8
- [ ] A driver is rung on their driver token, a rider on their rider token: switch the callee's mode before the call and check the ring still arrives → AC-6
- [ ] A rider who turned push notifications off still gets the ring but no missed call notice → AC-6, AC-11

## Commands
- [ ] drup-api: `NODE_OPTIONS='--experimental-vm-modules' NODE_ENV=test npx jest tests/regression/callPush.test.js --forceExit` → 10 pass → AC-6, AC-7, AC-8, AC-11, AC-13
- [ ] drupapp: `flutter test test/calls` → 41 pass → AC-5, AC-7, AC-8, AC-10, AC-11, AC-14, AC-19
- [ ] drupapp: `flutter build apk --debug` succeeds

## Acceptance-criteria coverage (Slice 3)
- AC-5, AC-7, AC-8, AC-10, AC-11, AC-19: phone steps above (closed app, lock screen and the foreground service can only be checked on a real phone), plus notifier and push tests
- AC-6, AC-13: push tests and the busy step

---

# Verify: in app audio calls, Slice 4 (the in call experience) · spec 0009 · updated 2026-12-23
_Steps for Slice 4: Mute, Audio output, the weak connection warning, reconnecting, and On hold. A full new install is needed (MainActivity changed). One step needs a second SIM or another phone to ring the callee with a normal call._

## UI / manual
- [ ] During a call, the screen shows **Mute** and **Audio** above a bigger red **Hang up** at the bottom centre; each is easy to hit with a thumb → AC-15
- [ ] Tap **Mute** → the icon and label change to Unmute and the other person hears nothing; tap again → they hear you → AC-15
- [ ] With no Bluetooth device, tap **Audio** → the first time on Android 12 or later, a Bluetooth explainer then Android's prompt; the list shows Phone and Speaker; pick Speaker → the call plays on the loudspeaker → AC-15
- [ ] Refuse the Bluetooth permission → the list shows Phone and Speaker only, and it doesn't ask again → AC-15
- [ ] Connect car audio or a Bluetooth headset, then start a call → it starts on the Bluetooth device; the Audio list shows it by name; switch to Phone and back → AC-15
- [ ] On a bad network (for example a lift or a weak signal spot), "Weak connection" with a signal icon appears after a few seconds and goes away once it improves → AC-16
- [ ] Turn the caller's mobile data off for 5 seconds mid call → both screens show "Reconnecting…", then the timer carries on and audio comes back → AC-17
- [ ] Turn it off for 20 seconds → both see "Call dropped." with Call again (and Call by phone on the caller's side); the record is `ended` with no `endedBy` → AC-17
- [ ] Switch the callee from Wi Fi to mobile data mid call → a short "Reconnecting…" at most, then audio carries on → AC-17
- [ ] Mid call, ring the phone with a normal phone call and answer it → the Drup screen shows "On hold" and the other person hears nothing; hang up the normal call → Drup's audio comes back where it was (earpiece, speaker or Bluetooth) → AC-19
- [ ] Mute, then get a normal phone call and finish it → Drup is still muted → AC-19

## Value sourcing
- [ ] The warning comes from the connection's own numbers (`getStats()`): with a throttled network (for example a network conditioner at 10% loss), it appears after two readings, about 4 seconds → AC-16
- [ ] The 15 seconds to give up are counted on each phone from the first drop, not reset by later drops → AC-17

## Commands
- [ ] drupapp: `flutter test test/calls` → 55 pass → AC-15, AC-16, AC-17, AC-19
- [ ] drupapp: `flutter build apk --debug` succeeds

## Acceptance-criteria coverage (Slice 4)
- AC-15, AC-16, AC-17, AC-19 (On hold): phone steps above, plus the quality tracker and notifier tests. Audio routing, Bluetooth and On hold can only be checked on a real phone.
- AC-9 (15 second connect timeout) and AC-18 (ended summary) were built in Slice 1 and still pass their tests.

---

# Verify: in app audio calls, Slice 5 (missed calls and fallback) · spec 0009 · updated 2026-12-23
_Steps for Slice 5: the missed call badges, Call back from the missed call notice, and "Call by phone instead". Dart only, so a Shorebird patch onto the current release is enough (no new install). Needs the API with Firebase configured for the notice steps._

## UI / manual
- [ ] Driver calls the rider and lets it ring out (30 seconds) with the rider's trip screen open → a red **1** on the rider's **Call** button within a couple of seconds → AC-11, AC-12
- [ ] Driver calls again and hangs up while it rings → the badge goes to **2** → AC-11, AC-12
- [ ] Rider taps **Call** → the badge clears at once and the call starts; reopen the screen → still no badge → AC-12
- [ ] Shared ride, driver's ride detail: passenger A calls twice and passenger B once, neither answered → A's Call button shows **2**, B's shows **1**; tap B's Call → only B's badge clears → AC-12
- [ ] Call someone who is already on another call → they get a missed call notice and a badge for the caller → AC-12, AC-13
- [ ] Callee's app **open**: a missed call shows a notice "Missed call from your driver" (or "...from your passenger") with a **Call back** button → AC-11
- [ ] Tap **Call back** on that notice → Drup comes to the front, asks for the microphone the first time, then calls the original caller on the same ride; that caller's badge is gone → AC-5, AC-11, AC-12
- [ ] Callee's app **closed**: the notice shows without a Call back button (Android's rule for pushes it shows itself); tap it → a rider lands on that ride's trip screen, a driver lands in the app; either way the badge for that caller is gone when the ride screen opens → AC-11, AC-12
- [ ] Callee signed in as a driver, app closed, tap the notice → the app opens to the driver side, never the rider's trip screen → AC-11
- [ ] Call back after the caller has left the ride (driver cancelled, or the passenger's seat was cancelled) → "They're no longer on this ride." → AC-11
- [ ] With the Call button showing, **Call by phone instead** sits next to it, smaller, on the rider's trip screen, the rider's ride details, the driver's ride detail and each passenger on a shared ride; tapping it opens the dialer with the other person's number → AC-20
- [ ] Switch `audio_calls_enabled` off (or open a ride after the 15 minute window) → neither Call nor Call by phone instead shows; the screen looks as it did before in app calls → AC-1, AC-20
- [ ] Turn on TalkBack and focus a Call button with a badge → it reads "2 missed calls from your driver" (or "your passenger") → AC-12

## Value sourcing
- [ ] The badge counts come from the server, per caller: clear a badge on one phone, then open the same ride on another phone signed in as the same person → no badge there either → AC-12
- [ ] On a driver's shared ride, each passenger's missed calls come from that passenger's own ride: a call saved on passenger B's ride shows only on B's button, never A's → AC-2, AC-12
- [ ] Call back uses the notice's `callerId` and `rideId`: on a shared ride, Call back from passenger B's notice rings B, not A or the host → AC-11
- [ ] "Call by phone instead" uses the number the ride already shows: the rider side uses the driver's phone from the ride, the driver side the passenger's phone on the ride detail; no other number is shown → AC-20

## Commands
- [ ] drup-api: `NODE_OPTIONS='--experimental-vm-modules' NODE_ENV=test npx jest tests/regression/callMissed.test.js --forceExit` → 12 pass → AC-11, AC-12
- [ ] drup-api: `NODE_OPTIONS='--experimental-vm-modules' NODE_ENV=test npx jest tests/regression/call --forceExit` → 63 pass → AC-1 to AC-14
- [ ] drupapp: `flutter test test/calls` → 90 pass → AC-11, AC-12, AC-20
- [ ] drupapp: `flutter test` → 504 pass

## Acceptance-criteria coverage (Slice 5)
- AC-12: server tests (per caller counts, host ride across passengers' rides, seen per caller, access), notifier and widget tests, phone steps above
- AC-11 (missed call notice with Call back): tap handling tests (before and after sign in, rider and driver, Call back), phone steps above. The notice's Call back button and the cold launch path can only be checked on a real phone.
- AC-20 (Call by phone instead): widget tests (shown with a number, 48 px target, hidden with the Call button), phone step above

---

# Verify: in app audio calls, Slice 6 (safety net and admin) · spec 0009 · updated 2026-12-23
_Steps for Slice 6: presence, the minute sweep, and the admin Calls list. Server and drup-admin only; nothing changes in the app, so no patch or install is needed. The sweep ends orphaned and over long calls with `reason: dropped`, so the phones show "Call dropped."_

## UI / manual
- [ ] Start a call, then restart drup-api while it rings → within about a minute of the restart the call is `missed`, the caller sees "No answer." and the callee gets the missed call notice → AC-11
- [ ] Mid call, turn on airplane mode on **both** phones for 2 minutes → within about a minute after both went quiet the record is `ended` (no `endedBy`, a duration set); turn the phones back on → both can start a new call → AC-17, AC-19
- [ ] Mid call, turn on airplane mode on **one** phone only → the sweep leaves the call alone (the other phone's own 15 second reconnect ends it as "Call dropped.") → AC-17
- [ ] drup-admin, a ride with calls → a **Calls** card under the ride details: who called whom (name and Rider or Driver), when it rang, the outcome (Answered, Missed, Declined, Busy, Cancelled, Couldn't connect) and the duration for answered calls, newest first → AC-22
- [ ] A shared host ride's page lists the calls on its passengers' own rides too → AC-22
- [ ] A ride with no calls → "No calls on this ride." → AC-22
- [ ] A ride with more than 20 calls → pages of 20 at the bottom of the card → AC-22
- [ ] Sign in as an admin whose role lacks **rides.view** → no Calls card, and `GET /api/v1/admin/rides/:rideId/calls` answers 403 → AC-22

## Value sourcing
- [ ] Presence is the person's socket in either mode: a driver who switches to rider mode mid call still counts as connected, and the sweep leaves the call alone → AC-17
- [ ] The 2 hour cap counts from `answeredAt`: an active call answered 1 h 59 min ago stays; one answered over 2 h ago is ended at the next minute, even with both phones connected → AC-19
- [ ] Admin names follow the role on the call: a driver riding as a passenger shows by their rider name and role Rider, not their driver profile → AC-22
- [ ] Outcome words come from `status` in drup-admin: `ended` shows Answered, `failed` shows Couldn't connect; a call still ringing or live shows "Ringing now" or "On the call now" → AC-22

## Commands
- [ ] drup-api: `NODE_OPTIONS='--experimental-vm-modules' NODE_ENV=test npx jest tests/regression/callSweep.test.js tests/regression/callAdmin.test.js --forceExit` → 17 pass → AC-11, AC-17, AC-19, AC-22
- [ ] drup-api: `NODE_OPTIONS='--experimental-vm-modules' NODE_ENV=test npx jest tests/regression/call --forceExit` → 80 pass
- [ ] drup-admin: `npm run build` and `npx eslint src/features/rides` → clean

## Acceptance-criteria coverage (Slice 6)
- AC-11, AC-17, AC-19: sweep tests (stale ring, one phone still connected, both gone 30 s versus 61 s, the 2 hour cap, calling again after), plus the phone steps above
- AC-21: the sweep clears `live` on every call it ends, so nobody is stuck in a call; records still expire after 90 days through the TTL index from Slice 1
- AC-22: admin endpoint tests (names, host ride, paging, empty, 404, 403); the drup-admin card is built and type checked but needs a look in a browser
