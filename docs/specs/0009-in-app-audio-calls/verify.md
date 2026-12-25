# Verify: in app audio calls · spec 0009 · updated 2026-12-23
_Steps derived from spec 0009 acceptance criteria. `/check verify` runs these; `/test` locks the durable ones. This covers Slice 1 (one call end to end, both apps open); later slices add their steps here._

> Changed 2026-12-25: there is no Call by phone any more, and riders and drivers never see each other's numbers (spec AC-20). Steps below that mention "Call by phone" or "Call by phone instead" are kept as the record of earlier runs; read them now as "that button is absent", and "Call by phone instead" in a refusal as "You can send a message instead."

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

# Verify: in app audio calls, Slice 7 (hardening) · spec 0009 · updated 2026-12-24
_Steps for Slice 7: the error wording check and the test suites, plus the whole feature's two phone check list (from Critical test scenarios). The app change is Dart only (call errors now always show plain words), so a `shorebird patch android` over a build that already has the call plugins is enough. Run the phone steps on two real Android phones on mobile data, against the live API and the VPS relay._

## Two phone check list (the whole feature)
- [ ] Happy path: a rider calls the driver of an `in_progress` ride; the driver's app is fully closed and the phone locked; it rings full screen; the driver taps Accept, unlocks, and both hear each other; the rider hangs up → both see "Call ended · mm:ss", the record is `ended` with a duration, and coturn's log shows two relay allocations → AC-6, AC-7, AC-9, AC-18, AC-23
- [ ] Missed: the callee does nothing for 30 seconds → the caller sees "No answer." with Call again and Call by phone; the callee gets "Missed call from your driver" (or "...your passenger") and a badge on the Call button → AC-11, AC-12
- [ ] Missed across a restart: restart drup-api while it rings → it still ends as `missed` within about a minute (the sweep) → AC-11
- [ ] Both at once: rider and driver tap Call at the same moment → one call, both land in it, and neither phone keeps ringing → AC-14
- [ ] Busy: A calls B while B is on a call with C → A sees "They're on another call. Try again in a moment.", B gets a missed call notice, and C's call carries on → AC-13
- [ ] Window and who: a shared passenger tries to call another passenger (no Call button for them, and the API answers 403); 16 minutes after `completedAt` the Call button is gone; a driver who cancelled loses the button at once; a partner delivery has no Call button (an app delivery has one since Slice 8) → AC-2, AC-3, AC-26
- [ ] Rate limit: call and hang up 7 times within 10 minutes → the 7th says "You've called a lot in a short time. Please wait a few minutes." → AC-4
- [ ] Drop: mid call, put the caller's phone out of signal for about 5 seconds → "Reconnecting…", then the audio comes back; for about 20 seconds → both see "Call dropped." and the record is `ended` → AC-17
- [ ] Asleep callee: with the callee's app fully closed, the call still connects (the offer waits for the callee's `ready`) → AC-9
- [ ] Relay: from a laptop, coturn refuses an expired credential, a relay to `127.0.0.1`, and a TCP relay request → AC-23, AC-24
- [ ] Admin: an admin without `rides.view` gets no Calls card (API 403); a shared host ride's page shows its passengers' calls → AC-22
- [ ] Plain words: against a local drup-api with `TURN_SECRET` left empty (never the live one), tapping Call says "Calling in the app isn't set up yet. Call by phone instead.", never a code or raw text → AC-25

## Value sourcing
- [ ] The words on a refused call come from the server's own sentence when it reads like one, otherwise the app's fallback "Something went wrong with the call. Try again, or call by phone." (no underscores, Dart errors or code words reach the screen) → AC-25

## Commands
- [ ] drup-api: `NODE_OPTIONS='--experimental-vm-modules' NODE_ENV=test npx jest tests/regression/call --forceExit` → 93 pass (13 new in `callHardening.test.js`: check order, races, credentials, retention) → AC-1 to AC-4, AC-13, AC-14, AC-18, AC-21, AC-24
- [ ] drupapp: `flutter test test/calls` → 104 pass (new: `call_screen_test.dart` for every call screen state, `call_errors_test.dart` for the error words) → AC-6, AC-9, AC-10, AC-11, AC-13, AC-15 to AC-19, AC-25
- [ ] drupapp: `flutter test` → all pass; `flutter analyze lib test` → no new issues (201, the same as before)

## Acceptance-criteria coverage (Slice 7)
- AC-25: every call `ApiError` message checked against the AC wording (all match); the app runs call refusals through `plainServerMessage` with the call fallback, and a success with an unreadable body shows the fallback instead of the server's success words
- AC-1 to AC-4, AC-13, AC-14: the start check order tested pair by pair (first rule that applies answers)
- AC-13, AC-18: the two races from Critical test scenarios (two callers to one driver, both hanging up at once)
- AC-21, AC-24: the 90 day TTL index, no audio fields, and relay credentials only in the start and accept answers
- Call screen: every state and outcome, its buttons, and the 48 px minimum (widget tests)
- Not covered by tests: the microphone refused sheet and the Audio output sheet with its Bluetooth permission (both need system permissions), and anything only real phones can show; those are in the two phone list above

## Run on one phone plus an emulator · 2026-12-24
_Your Samsung (SM-S938B) as driver Dan, an Android 35 emulator as rider Test, against a local drup-api with the relay on (every call is relay only). This does not replace the two real phone run above: both apps were open, the API was local, and the emulator's microphone is not a real one._
- [x] The phone rings with a full screen "Incoming call" alert carrying Decline and Answer → AC-7
- [x] No answer for 30 seconds: the server marks the call `missed` at exactly 30 s, the caller sees "No answer." with Call again, Call by phone and Close, and the phone shows "Missed call from your passenger · Open Drup to call back." → AC-11, AC-12
- [x] Answer on the phone, then the app's microphone sheet, then Android's own prompt, then the call connects with the timer running on both screens → AC-5, AC-9 (before the 2026-12-24 fix, a ring that ended during the sheet left a blank screen)
- [x] Sound through the relay: about 50 audio packets a second each way; the phone's microphone reached the emulator and was heard on the Mac's speakers → AC-23. The other way stayed silent because the emulator's microphone sent silence (a test setup limit, read from the call's own sound stats), so hearing the driver still needs two real phones
- [x] Speaker: one tap moves the sound to the loudspeaker and lights the button; a second tap puts it back on the earpiece (checked in Android's audio routing, not by ear). Before the 2026-12-24 fix, Android's call system kept the earpiece and ignored the switch → AC-15
- [x] Hang up from the emulator: both screens show "Call ended · 00:41" → AC-18
- [ ] Not checked here: a car or headset (Audio opens the list), Mute heard from the other side, a closed app and locked phone, the drop test, busy, and the relay refusals from a laptop
- Seen in passing, not chased: "Weak connection" showed once during a call between the debug build on the emulator and the phone on mobile data

## Run on one phone plus an emulator, later on 2026-12-24
- [x] Screen off at the ear: during an earpiece call the screen went off when the phone reached the ear and came back on when lowered (read from Android's display state); released when the call ended → AC-15
- [x] Ring with Drup in the background: it rang, Answer brought Drup to the front, the call connected and ended cleanly → AC-7
- [x] Ring with Drup fully closed (swiped away): the push woke the app and it rang; answering connected the call → AC-7. Bug found: the call screen was lost (the splash's `go()` replaced it), so the call looked dropped; fixed in b572880 with a call screen opener and its tests
- [x] Recheck on the phone: from a fully closed app it rang with the Drup ring, the phone answered and sent `ready` within half a second, the call connected in about 3 seconds and the call screen stayed with the timer running → AC-7, AC-9 (b572880, cd95ff8)
- [x] With the app open the same call connected in about 3 seconds
- Two "We couldn't connect the call." failures on the way were the emulator's: first its address lookup broke (no relay route), then once its borrowed Mac microphone took 17 seconds to open, past the 15 second limit. Restarting the emulator with public DNS fixed the first; the second did not repeat

## Calling, Ringing and the ringback · 2026-12-24
_Your phone (driver Dan) calling the emulator (rider Test), against a local drup-api with the new ringing endpoint (drup-api 8e32cf1, drupapp 994ac7f)._
- [x] Reached: "Calling…" in silence, then the emulator showed the ring and reported it (`reachedAt`), and the phone moved to "Ringing…" and started the ringback within a fraction of a second → AC-6
- [x] The ringback stopped the moment the call became "No answer." (played 20:02:08 to 20:02:34) → AC-6, AC-11
- [x] Unreachable: with Drup stopped on the emulator, the phone stayed on "Calling…", silent, for the full 30 seconds, then "No answer."; the call has no `reachedAt` → AC-6
- [ ] By ear on two real phones: the ringback's sound on the earpiece, and it stopping on answer and decline (covered by tests, not heard here)

# Verify: in app audio calls, Slice 8 (deliveries) · spec 0009 · updated 2026-12-24

## Deliveries on one phone plus an emulator · 2026-12-24
_Your phone (driver Dan) and the emulator (sender Test Rider), against a local drup-api on the Slice 8 code (drup-api b7e4af8, drupapp e6d9b6d). The delivery was a local fixture: a copy of an earlier single delivery, given to Test Rider and matched to Dan in the database. Every call, missed call and the cancel went through the real apps and API. An earlier session's leftover test ride for the same two accounts (`TEST-CALLS-my1buyef`) was marked completed so the delivery became Dan's active ride._
- [x] Sender's delivery details: a "Your driver" card under the map with Dan's name, car, plate, Call and "Call by phone instead" → AC-28
- [x] Driver's ride detail: the card is titled "Sender", with Call and "Call by phone instead" → AC-27
- [x] Sender calls driver: the phone rang with Decline and Answer; answered, the driver's call screen said "Sender" and the sender's "Your driver", timer running on both; hang up returned both to their screens → AC-26, AC-27
- [x] Driver calls sender: the emulator rang; left for 30 seconds, the driver saw "No answer." with Call again and Call by phone, and the sender got "Missed call from your driver" → AC-11, AC-26
- [x] With the sender on the home screen, tapping that notice opened the delivery's details, not the ride status screen → AC-29 (a first try, with two older missed notices stacked in the shade, only opened the app on its home screen; why was not pinned down, and every later tap on a single notice opened delivery details)
- [x] Sender calls, driver ignores: the driver got "Missed call from the sender", and the Call button's badge read "1 missed call from the sender"; the sender's card had its own badge ("1 missed call from your driver") → AC-12, AC-27, AC-28
- [x] Call back from the driver's notice rang the sender, with "Sender" on the driver's call screen → AC-11, AC-27, AC-29
- [x] Driver cancels back to matching: the sender's screen refreshed by itself to "Confirmed" and the driver card went away; the driver's app returned to its home map → AC-26, AC-28 (the refresh saw no driver, so `ride:cancelled` now lands after the requeue save)
- [x] With Drup fully closed (task removed, process gone, not force stopped): Dan's call woke the app and it rang; left to ring out, Android showed the push's own "Missed call from your driver", and tapping it opened the delivery's details, which stayed after the splash → AC-7, AC-29
- [x] The matched push, with a real accept: Dan was given the 14 day ID grace (`identityGraceUntil`, it had none) and the delivery was put back in the queue with its pickup next to the phone; Dan saw "1 ride request waiting", opened it and tapped Accept Ride (`POST /rides/:id/accept` 200). The sender, with Drup in the background, got "Driver Found! 🚗"; tapping it opened the ride status screen ("Your trip", "Driver on the way") with Dan, the car, the plate, Call and "Call by phone instead". Call from there rang Dan, who answered and saw "Sender" → AC-26, AC-27, AC-28
- [x] After that accept, the sender's delivery details showed the driver card with Call (opened after the accept, not watched appearing) → AC-28
- [ ] Not seen: the ring itself saying "Sender" (Android's heads up ring shows only the name; the push's `roleLabel` comes from the same server helper the call screen showed, covered by `callDelivery.test.js`)
- [ ] Not seen: the microphone explainer on answer saying "the sender" (both phones already had the permission; the words come from the label helper, covered by `test/calls/call_labels_test.dart`)
- [ ] Not run here: a multi stop delivery with a return stop, and 16 minutes after a completed delivery (both covered by `tests/regression/callDelivery.test.js`)
- Seen in passing: the fixture's first cancel answered 422 because the fixture had a payment method and status the Ride model refuses; fixed in the fixture, not a code bug

## Commands
- [x] `npm run test:regression` in drup-api → 58 suites, 601 tests pass (including `callDelivery.test.js`, 21 cases)
- [x] `flutter test` in drupapp → 581 pass
- [ ] `jest tests/driver` in drup-api → 3 failures (`driver.endpoints`, `driver.rides`, `admin.drivers`) that fail the same way without the Slice 8 changes

## Acceptance-criteria coverage (Slice 8)
- AC-26: who, both ways, window, driver cancel → phone run plus `callDelivery.test.js`
- AC-27: "Sender" on the card, call screen, badge, missed notice, Call back → phone run plus `driver_delivery_sender_test.dart`, `call_labels_test.dart`, `callDelivery.test.js`
- AC-28: the sender's driver card, its badge, hiding after a driver cancel → phone run plus `delivery_driver_card_test.dart`
- AC-29: `rideType` on the missed push, tap opens delivery details (app open and fully closed), Call back carries it → phone run plus `missed_call_tap_test.dart`, `callDelivery.test.js`; the matched push opens the ride status screen with its Call button (phone run)

