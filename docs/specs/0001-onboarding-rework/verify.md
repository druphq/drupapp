# Verify: onboarding rework · spec 0001 · updated 2026-12-19
_Steps derived from spec 0001 acceptance criteria and the children's value sourcing tables. `/check verify` runs these; `/test` locks the durable ones._

## UI / manual

### Driver intro (0002)
- [x] Signed in rider with no driver application taps Driver Mode → lands on "Drive with Drup" (heading, three benefit rows, "What you'll need" list of six, "Start application" at the bottom); never the old swipe pages → AC-1, AC-2
- [ ] Same, on a phone that saved the old `driver_onboarding_shown` flag as false → still "Drive with Drup" → AC-1
- [ ] Back arrow on "Drive with Drup" → rider Home in passenger mode → AC-1
- [x] Tap "Start application" → About you, "Step 1 of 4" → AC-2, AC-3

### Driver application (0003)
- [x] Progress reads "Step 1 of 4" to "Step 4 of 4 · Optional"; back arrow on step 1 closes, on later steps goes back one step → AC-3
- [x] About you: tap Next with empty fields → "Enter your first name", "Enter your last name", "Choose your date of birth"; typing clears the error at once; no error appears while typing → AC-3
- [x] Vehicle: plate typed as "abc-123 xy" → sent as "ABC123XY" (check the request or the Vehicle info page) → AC-4
- [x] Vehicle: tap Send application → one request; button shows a spinner and can't be tapped twice; Documents opens only after it succeeds → AC-4
- [ ] Open the flow with `?step=documents` before any application exists → falls back to About you → AC-4
- [x] Type on About you and Vehicle, kill the app, reopen Driver Mode, tap Start application → opens on Vehicle with every answer kept → AC-5, AC-9
- [x] Airplane mode, tap Send application → stays on Vehicle, answers kept, plain error above the button, button reads "Try again"; back online, Try again works → AC-4, AC-5
- [x] After a successful send, sign out and back in → no draft left (fields come from the account, not the old draft) → AC-5
- [x] Documents: counter "N of M required documents added"; Continue disabled until every required document is in → AC-6
- [x] Documents: make one upload fail (drop the connection mid upload) → only that row shows "Didn't upload" with Retry; Retry resends the same photo; other rows unchanged → AC-7
- [x] Documents: tap "Finish later" with 2 of 5 added → progress page shows "Finish your application" listing the 3 missing by name, with Continue → AC-6, AC-10
- [x] Payout: "Skip for now" → progress page "We're reviewing your application" with the "Add payout details" row → AC-8
- [ ] Payout: check and save an account, "Save and finish" → progress page with no payout row → AC-8
- [x] Approved driver with no bank account taps Go online → "Add payout details first" sheet, driver stays offline; "Add bank account" opens Bank details → AC-8
- [x] Same, with no connection → no sheet; the normal go online flow carries on → AC-8
- [x] Reopen Verify driver after sending with a required document missing → "Finish your application", Continue opens Documents → AC-9, AC-10
- [x] Rejected driver with rejected documents → reason shown; "Update and reapply" opens Documents with "Why it wasn't approved: …" at the top → AC-11
- [ ] Rejected driver with no rejected documents → "Update and reapply" opens About you, all fields prefilled, reason box shown; Send uses the update call → AC-11
- [ ] Standalone Documents page (driver account): tap an uploaded document → photo, status and dates sheet → (regression)

### Rider first run (0004)
- [x] Fresh install → sign in with the wordmark and "Get a ride or send a package, in minutes."; no intro → AC-12
- [x] OTP verify with a server message containing underscores → "That code didn't work. Check it and try again, or tap Resend." → AC-13
- [ ] Sign in send code failure → "We couldn't send your code. Check the number and your connection, then try again." → AC-13
- [x] Complete profile and Verify email failures → the spec's fallbacks, never raw server text; Verify email with 5 digits → "Enter all 6 numbers from the email." → AC-13
- [ ] New rider on Home → "Getting started" card with three tips under the top bar; not over the location button, the booking sheet, or the centre pickup pin (check on a small phone) → AC-14
- [ ] Card hidden while a route is planned or a ride is active → AC-14
- [x] Close the card, restart → gone → AC-15
- [ ] New rider books a delivery without closing the card → card gone afterwards, and after a restart → AC-15

### Permission explainers (0005)
- [x] Fresh install, sign in → no notification prompt at launch or at sign in → AC-16
- [ ] First Home → "Find rides near you" explainer; Not now → no phone prompt, "Location is off" banner shows; restart → explainer never returns → AC-17, AC-18
- [ ] Banner "Turn on in Settings" after Not now on iPhone → the phone's own prompt appears (iOS has no Location switch in Settings before the app asks once); after a phone level "Don't allow" → opens the app's Settings → AC-18
- [ ] Location services off → banner "Location services are off on your phone." with "Open Settings" → AC-18
- [ ] Banner close → hidden for this session only; back from Settings with location allowed → banner goes, map centres → AC-18
- [ ] First booking → "Know when your driver arrives" explainer before the booking details; Allow → phone prompt → AC-17
- [x] Driver sends the application → "Hear when you're approved" once; never again on this phone → AC-17, AC-18
- [ ] Real iPhone: a push token reaches the server before notification permission; if not, it is sent right after Allow (unverified in build) → AC-16

## Value sourcing (one per row)
- [x] 0002 show page: status null → Drive with Drup; any status → not shown
- [ ] 0003 prefill: draft beats server profile beats account name (set all three different and check which shows)
- [ ] 0003 reapply date of birth: fresh install, sign in as a rejected driver, Update and reapply → About you shows the same date of birth as the first application → AC-11
- [x] 0003 send call: `hasApplication` false → apply; true → update (reapply)
- [x] 0003 documents list, required, uploaded, status: rows match `GET /drivers/documents`; a document failing to load shows "We couldn't load your document list" and Continue stays off
- [x] 0003 "N of M required": counts only required documents (optional ones don't change it)
- [x] 0003 Continue enabled: a rejected required document counts as missing
- [ ] 0003 progress state: rejected, approved/active, needs documents, under review, blocked, each lands on its view
- [x] 0003 payout row and Go online check: `bankAccount` null after a successful fetch → shown/blocked; fetch failure → not shown/not blocked
- [x] 0003 reapply start step: `rejectedDocuments` empty → About you; not empty → Documents
- [x] 0003 rejection reason: `rejectionReason`, else `driverProfile.rejectionReason`
- [x] 0004 card shown: pref `rider_getting_started_done` false → shown; survives sign out
- [ ] 0004 hide on booking: single ride, shared ride and delivery each set the pref
- [ ] 0005 rider location explainer: shown only when not allowed and `location_explainer_shown` false
- [ ] 0005 notification explainer: shown only when `notification_explainer_shown` false; set whatever the answer
- [ ] 0005 banner state: denied vs services off picks the right wording

## Commands
- [x] `flutter analyze` → no errors, no new warnings
- [x] `flutter test` → all pass

## Acceptance-criteria coverage
- AC-1, AC-2: Driver intro steps · AC-3 to AC-11: Driver application steps · AC-12 to AC-15: Rider first run steps · AC-16 to AC-18: Permission explainer steps
