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
