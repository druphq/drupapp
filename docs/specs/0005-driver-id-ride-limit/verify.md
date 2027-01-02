# Verify: driver ID ride limit · spec 0005 · updated 2026-12-20 (last /check verify: BLOCKED, banner fixes confirmed; push delivery and ID photo need real Firebase and Cloudinary)
_Steps derived from spec 0005 acceptance criteria. `/check verify` runs these; `/test` locks the durable ones._

Setup: drup-api has `IDENTITY_ENCRYPTION_KEY` set (32 bytes, base64). Use a test driver with no approved identity, online, with a sedan, near a test rider.

## UI / manual
- [ ] Driver with 2 completed rides opens the driver home → banner reads "2 of 5 free rides used. Add your BVN or NIN." → AC-4
- [x] Same driver: rider books nearby → ride card pops up, Accept works → AC-1
- [ ] Complete rides until 4 → push "1 free ride left. Add your BVN or NIN to keep driving." arrives once → AC-9
- [ ] Complete the 5th → push "You've used your 5 free rides. Add your BVN or NIN to keep taking rides." arrives once; no new ride cards, nearby requests list is empty → AC-2, AC-9
- [x] At the limit, accept a ride from the requests list → message "Add your BVN or NIN to keep taking rides. You've used your 5 free rides." with an "Add BVN or NIN" button that opens the form → AC-2
- [x] A scheduled ride accepted before the limit can still be started and finished; the driver can stay online → AC-2
- [ ] Documents page shows a "BVN or NIN" card with chip "Not added" → AC-3
- [ ] Form: type "2048" and leave the field → "Your NIN should be 11 digits." appears only after leaving, clears when typing again → AC-3
- [x] Form: send "204 8163-2649" with a photo → success, chip turns "Checking", banner "Your BVN or NIN is being checked.", tapping banner does nothing → AC-3, AC-4
- [ ] Form while pending shows "Your BVN or NIN is being checked." and no Send button → AC-3
- [ ] drup-admin, as an admin with drivers.documents: sidebar "ID checks" lists the driver, oldest first, with type, ••••2649 and waiting time; opening shows the ID photo → AC-5, AC-7
- [x] Reveal shows the full number; Audit log shows an `identity.reveal` entry with the admin, driver and time, without the number → AC-5, AC-6
- [ ] Reject with an empty reason → stays open, asks for a reason; reject with "The photo is blurry" → driver gets push "Your BVN or NIN was not approved: The photo is blurry", banner shows the reason, chip "Not approved", form opens again → AC-5, AC-9, AC-4
- [ ] Driver sends again, admin approves → push "Approved: you can keep taking rides.", banner disappears at once (app open), ride requests come back immediately → AC-5, AC-9, AC-4
- [x] An admin without drivers.documents does not see "ID checks", and /drivers/identities is refused → AC-5
- [x] drup-admin Config page shows "Free Rides Before BVN or NIN" under Drivers; set it to 10 → a blocked driver with 7 rides gets requests again, and their banner reads "7 of 10" → AC-10

## Commands
- [x] `npm run test:regression` in drup-api → all pass, including tests/regression/driverIdentity.test.js → AC-1 to AC-10
- [x] `flutter test test/drivers/driver_identity_test.dart` in drupapp → all pass → AC-2, AC-3, AC-4
- [x] `npm run build` in drup-admin → builds → AC-5, AC-10
- [x] `npm run identity:grace -- --dry` against a copy of production data → prints how many drivers at 5 or more rides would get 14 days → AC-8
- [x] Check the database after a submit: `identity.numberEncrypted` is `iv:tag:ciphertext`, no plain number anywhere in the driver document, API logs or audit log → AC-6, AC-7
- [ ] Check an admin photo link: it opens, then stops working after 10 minutes → AC-7

## Value sourcing
- [ ] Limit: change `driver_unverified_ride_limit` and confirm the check, banner and push text all use the new value → AC-10
- [ ] Rides used: `stats.completedRides` goes up on ride completion and on delivery completion, and the banner count follows → AC-1, AC-4
- [x] Approved: flipping `identity.status` to approved lifts the block on the next request → AC-5
- [x] Grace: a driver with `identityGraceUntil` tomorrow takes rides; set it to yesterday and they are blocked → AC-8
- [x] Launch grace: only unapproved drivers at or over the limit with no date get one, and running the script again changes nobody → AC-8
- [ ] Grace reminder: a driver whose grace ends within 3 days gets "3 days left to add your BVN or NIN." once, at 09:00 Lagos time → AC-9
- [x] Reveal: the revealed number matches what the driver typed (spaces and dashes removed) → AC-5
- [x] Masked: lists and the app show the real last 4 digits → AC-7

## Review visibility (added 2027-01-02)
- [ ] drup-admin ID checks: tabs Waiting, Approved, Not approved with counts; approve a waiting one and it moves to the top of Approved with your name and the time → AC-11
- [ ] Search finds the same driver by `0803 123 4567`, `+2348031234567` and part of the name, in every tab → AC-12
- [ ] Open an approved row: photo and Reveal work, no Approve or Reject buttons; the reveal appears in the Audit log → AC-13
- [ ] Driver detail page shows the Identity card (status, type, ••••last 4, photo, dates, reviewer, reason, rides used of limit); Review on a waiting one updates the card, tabs and badge at once → AC-14
- [ ] An admin with `drivers.view` but not `drivers.documents`: driver page has no Identity card and the API response has no `identity` field → AC-14
- [ ] Sidebar badge and Dashboard card show the waiting count, hide at 0, and update within a minute of a new submission → AC-15
- [ ] A driver submits: each admin with `drivers.documents` gets one "New BVN or NIN to check" email with no digits, phone or photo; a support agent gets none; with the switch off, none are sent → AC-16
- [ ] With SMTP unreachable, the driver's submit still succeeds at normal speed → AC-16
- [ ] A super admin with only `legacyRole: 'super_admin'` (no role record) also gets the emails → AC-16
- [ ] Two API processes running at 09:00: each reviewer gets exactly one summary → AC-17
- [ ] Searching keeps names and phones out of the address bar; only `?tab=` appears → AC-12
- [ ] Daily summary at 09:00 Lagos with waiting items sends once per reviewer with the count and oldest wait; with none waiting, nothing is sent; switch off stops it → AC-17

## Acceptance-criteria coverage
- AC-1 ride requests below limit · AC-2 refusal, no requests, already accepted rides finish · AC-3 form and validation · AC-4 banner states · AC-5 admin queue, reveal, approve, reject · AC-6 audit without the number · AC-7 encryption, last 4 only, private photo link · AC-8 launch grace · AC-9 one time pushes · AC-10 live setting · AC-11 review tabs · AC-12 search · AC-13 reviewed dialog · AC-14 driver card · AC-15 badge and dashboard · AC-16 email per submission · AC-17 daily summary
