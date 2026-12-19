# Known issues

A living list of problems found in the app that are not fixed yet. Add new finds at the bottom of **Open**, and move an item to **Fixed** (with the commit) when it lands. Each item says what you see, where it lives, and a suggested fix.

## Open

### 1. A failed payment setup shows no message
- **Found**: 2026-12-18, dark mode walk against the local API.
- **What you see**: tap Make Payment on Ride Booked. If the server cannot start the payment (it answered 500 because Paystack refused the request), nothing happens on screen. No error, no hint to try again.
- **Where**: `lib/features/passenger/ui/bottomsheets/ride_detail_bottomsheet.dart`, the Make Payment `onPressed` (around line 135). It only acts when `authorizationUrl` comes back.
- **Suggested fix**: when there is no `authorizationUrl`, show a plain error, for example "We couldn't start the payment. Please try again." Route it through the one place that turns server errors into plain words.

### 2. Pay later leaves the Ride Booked screen open
- **Found**: 2026-12-18.
- **What you see**: on Ride Booked, tap Pay later, then Confirm. The dialog closes, but the Ride Booked screen stays, still asking for payment.
- **Where**: `ride_detail_bottomsheet.dart`, `_showPayLaterDialog` (around line 558). Confirm calls `clearRoute()` and closes only the dialog.
- **Suggested fix**: also close the sheet through the home ShellRoute's own navigator, the same way the Make Payment success path does (see its comment about `router.pop()` and `sheetNavigator.pop()`).

### 3. The email field capitalizes the first letter
- **Found**: 2026-12-18, Complete Profile.
- **What you see**: typing `rider1@…` shows `Rider1@…`, and the capital is saved and shown on the next screen.
- **Where**: `lib/core/widgets/custom_text_field.dart`. The widget takes `textCapitalization` and `keyboardType` parameters but ignores them: it always uses `TextCapitalization.words` and `TextInputType.text`.
- **Suggested fix**: use the parameters (`textCapitalization ?? TextCapitalization.words`, `keyboardType ?? TextInputType.text`), then pass `TextCapitalization.none` and `TextInputType.emailAddress` for email fields. Also trim and lower case emails before sending (be liberal in what the field accepts).

### 4. The code screen shows the phone number with an extra 0
- **Found**: 2026-12-18, Enter Code screen.
- **What you see**: "We sent a verification code to +23408030000001". The leading 0 of the local number is kept after +234. The server itself texts the right number (`+2348030000001`).
- **Where**: `lib/features/auth/ui/otp_screen.dart` shows `widget.phoneNumber` (around line 226), built from the login screen's input.
- **Suggested fix**: normalize once (drop a leading 0 after +234, strip spaces) and use the same value for display and for the request.

### 5. Raw server text in an error message
- **Found**: 2026-12-18, Driver Verification error state.
- **What you see**: "Something went wrong" with the subtitle "Not authorized to access this route", which is the server's own wording.
- **Where**: `lib/features/drivers/ui/screens/verify_driver_screen.dart` (around line 135) shows the error message as given; translation lives in `lib/network/api_exceptions.dart`.
- **Suggested fix**: map auth errors to plain words in `api_exceptions.dart`, for example "Your session has ended. Please sign in again." and offer a sign in button. Unknown errors get a friendly fallback.

### 6. Disabled button labels are hard to read
- **Found**: 2026-12-18, schedule form Confirm and ride type Continue.
- **What you see**: before the form is complete, the button label almost disappears. In dark, navy text sits on dark gray; in light, white text sits on light gray.
- **Where**: `lib/core/widgets/custom_button.dart` sets only `disabledBackgroundColor`; callers often pass a fixed text color in `textStyle`, which also wins when disabled.
- **Suggested fix**: when `onPressed` is null, use `context.colors.textSecondary` for the label. Disabled text is exempt from contrast rules, but people still need to read what the button will do.

### 7. Ride start code is never checked by the server
- **Found**: 2026-12-18, driver walk against the local API.
- **What you see**: Start Ride asks the driver for the passenger's 4 digit code, but any 4 digits start the ride.
- **Where**: `drup-api`, `src/services/ride.service.js`, `startRide(rideId, driverId, _otp)` ignores the code. The rider app also never showed a code to read out during the walk.
- **Suggested fix**: decide whether the code is wanted (it is a safety check that the right passenger is in the car). If yes, generate it at matching, show it on the rider's trip screen, and verify it in `startRide`. If no, remove the dialog so drivers aren't asked for something that does nothing.

### 8. Trip Completed shows "$0.00"
- **Found**: 2026-12-18, rider walk.
- **What you see**: after a ₦2,550 ride, the Trip Completed dialog says "Total Fare: $0.00".
- **Where**: `lib/features/passenger/ui/screens/ride_status_screen.dart`, lines 179 and 217 hard code `$` and read `estimatedFare`, which is 0 on this ride.
- **Suggested fix**: show `₦` with `formatThousand`, reading the ride's total fare (`fare.totalFare`), like the rest of the app.

### 10. Driver ride detail says the passenger is not assigned
- **Found**: 2026-12-18, driver walk.
- **What you see**: on an accepted, in progress or completed ride, the driver's Ride Details says "Passenger details will appear once assigned". The Ride Request screen before accepting did show the passenger's name.
- **Where**: `lib/features/drivers/ui/screens/driver_ride_detail_screen.dart` (around line 92) only shows the passenger when the ride carries `passenger` or `user` as a full object. Most likely the accepted ride sends `user` as a plain id (not yet confirmed against the API response).
- **Suggested fix**: read the passenger the same way the ride request screen does, or have the driver ride endpoint populate it.

### 11. Awkward copy
- **Found**: 2026-12-18.
- **What you see**: "Arriving in Tomorrow at 3:10 PM" (rider driver card), "Ride in progress successfully." and "Ride arrived successfully." (driver snackbars).
- **Suggested fix**: "Arriving tomorrow at 3:10 PM", "Ride started", "Marked as arrived".

### 12. The rider's ride details don't update live
- **Found**: 2026-12-18, local API (push notifications off).
- **What you see**: Ride Details stays on "Matched" after the driver arrives and starts; the rider only reaches the trip screen through a push notification.
- **Where**: `ride_details_screen.dart` loads once. Home does not show an active trip either.
- **Suggested fix**: listen for ride status socket events (or refresh on resume), and give the home screen an "ongoing trip" card that opens the ride status screen. Check this on the hosted server too, where pushes are on.

## Code audit, 2026-12-18 (app and API)

Found by reading the code (six reviewers, one per area) and **cross checked by a second model** (Claude Sonnet 5.5) that re-read the code and confirmed or rejected each claim. Rejected claims are left out. Tags:
- **Proven**: reproduced on a local copy of the API (throwaway database, never the hosted server).
- **Confirmed**: both models agree from the code.
- **Partly**: only the part described here was confirmed.

API paths are in `drup-api/src`, app paths in `drupapp/lib`.

### Critical: fix first

**A1. Anyone can sign in to any account knowing only its phone number** (Proven)
- `POST /auth/driver/resend-otp` with `{phoneNumber, method: "email", email: "<attacker>"}` emails that number's sign in code to the attacker (`services/auth.service.js` `resendDriverOTP`: `const targetEmail = email || user.email`). `verifyDriverOTP` then issues tokens for the victim. Works for riders and drivers; reproduced locally up to reading the victim's driver profile and bank details.
- Fix: never accept an email from the caller here; send only to the account's own verified email (or drop the email option).
- **Fixed in drup-api (2026-12-18, not yet committed):** the code goes only to the account's own verified email; the caller's email is ignored. Test: `tests/regression/resendOtpEmail.test.js`. Rechecked on the local API.

**A2. One live message with no data shuts the whole API down** (Proven)
- Socket handlers destructure `data` without a guard (`services/socket.service.js`, e.g. `handleUserLocationUpdate`), and `server.js` exits on any uncaught error. Sending `42["user:location:update"]` from any signed in socket killed the local API (`UNCAUGHT EXCEPTION … TypeError`, exit code 1). Anyone can sign up, so anyone can take production offline repeatedly.
- Fix: validate every socket payload (or wrap handlers in try/catch), and don't exit the process from socket handlers.
- **Fixed in drup-api (2026-12-18, not yet committed):** every socket event goes through `listen()`, which logs a throwing or rejecting handler instead of letting it reach the exit handlers. Test: `tests/regression/socketGuard.test.js`. Rechecked on the local API: the same message is now logged and the server keeps running.

**A3. Wallet top up can be credited again and again** (Confirmed; checked by hand)
- The public `GET /payments/wallet/callback` (registered before `router.use(protect)`) calls `verifyWalletTopUp`, which credits `user.wallet.balance` whenever `verifyPayment` reports success, and that includes "already verified". Reloading the callback URL for a paid top up adds the money again each time.
- Fix: credit inside the same atomic step that marks the payment completed (or skip if a credit with that reference exists).
- **Fixed in drup-api (2026-12-18, not yet committed):** the wallet is credited in `updateEntityPaymentStatus` by one atomic write that skips a reference the wallet already holds. Test: `tests/regression/walletTopUpOnce.test.js`. Note: top ups can't start today at all (see A42), so this was not yet exploitable.

**A4. Admin two factor sign in can be bypassed with the old admin login** (Confirmed)
- Legacy `POST /auth/admin/login` checks only the password (no lockout, no TOTP) and stores a 365 day refresh token with `userType: 'admin'`. The new `POST /admin/auth/refresh-token` accepts any such token and returns a real admin access token. Needs an admin's password.
- Fix: remove the legacy admin login and its refresh path.
- **Fixed in drup-api (2026-12-18, not yet committed):** the `/auth/admin` routes are removed, the rider and driver refresh routes refuse admin tokens, and the admin refresh route refuses any token living longer than `ADMIN_REFRESH_EXPIRES_IN_HOURS` (old ones lived 365 days). Test: `tests/regression/adminLegacyLogin.test.js`.

### High

**A5. Riders signed in by text code never get push notifications** (Confirmed; checked by hand)
- App sends `fcmToken` (`features/auth/repository/auth_repository.dart` verifyOtp); API reads only `deviceToken` (`controllers/auth/user.auth.controller.js`), and the validator drops the unknown field. Riders get no matched/arrived/started/completed pushes until Firebase rotates their token. Logout also never clears the server token (A27), so a shared phone can get someone else's pushes.
- Fix: send `deviceToken`, and register the token after every sign in.
- **Fixed in the app (2026-12-18, not yet committed):** sign in sends `deviceToken`, and the token is registered after every rider sign in and on relaunch. Clearing it at logout needs an API change (A43).

**A6. Rides booked 5 to 60 minutes ahead can never be paid** (Confirmed; checked by hand)
- `calculatePaymentDeadline` (`services/ride.service.js`) falls back to `scheduled − 1h`, which is already in the past, so payment is refused ("Payment deadline has passed") and the ride expires. Undoes the "book from 5 minutes ahead" change on the server side.
- Fix: for short lead times, set the deadline to a few minutes before pickup (or now + N minutes, capped at pickup).
- **Fixed in drup-api (2026-12-18, not yet committed):** the deadline never falls below 10 minutes from booking, or 2 minutes before pickup. Rechecked live: a ride 10 minutes out got an 8 minute window and could be paid.

**A7. Any signed in user can watch any ride's live locations and every SOS alert** (Confirmed)
- `socket.on('ride:join')` joins any room with no ownership check. Ride rooms carry `driver:location`, `user:location` and `sos:alert`; SOS also goes to room `ride:admin:support`, which anyone can join, while admin tokens can't connect at all, so no admin ever sees SOS. Spoofed `ride:cancelled` and locations can also be sent into a ride's room.
- Fix: check the caller belongs to the ride before joining; send SOS to a real admin channel.
- **Fixed in drup-api (2026-12-18, not yet committed):** `ride:join` checks the caller is the ride's rider, a sharing passenger or its driver; location and SOS only go to a joined ride; fake accept and cancel relays are gone. SOS (socket and REST) opens one urgent `safety_concern` ticket per ride, and drivers can now press SOS. Rechecked live: another rider was refused.

**A8. Paid rides that can't be confirmed keep the money with no refund** (Confirmed)
- `verifyPayment` marks the payment completed before confirming the ride. If the ride expired, was cancelled, or an older payment session gets paid late, the confirm throws; the webhook swallows it and returns 200. A double charge is possible when a superseded Paystack page is paid.
- Fix: confirm and mark paid in one step; refund automatically when the ride can't be confirmed.
- **Fixed in drup-api (2026-12-18, not yet committed):** a payment whose ride can no longer take it is refunded automatically (`services/refund.service.js`), once, back to where it came from.

**A9. Cancelling a paid ride never refunds, and the cancellation fee is never charged** (Confirmed)
- `cancelRideByUser` only records `cancellationFee`; no refund call anywhere outside the admin route. Admin cancel is the same.
- Fix: refund (minus the fee) on cancel, automatically.
- **Fixed in drup-api (2026-12-18, not yet committed):** rider, driver, no show and admin cancels refund automatically, keeping the cancellation fee when a driver was on the way. A refund that fails opens an urgent `refund_request` ticket.

**A10. Top ups paid but never credited** (Confirmed)
- Only the callback credits the wallet. If the webhook or `/payments/verify/:reference` completes the payment first, or the in app browser closes before the callback, the money is taken and the wallet stays empty.
- Fix: credit in the shared completion step (same fix as A3).
- **Fixed with A3 (2026-12-18, not yet committed):** the webhook and verify call now credit too.

**A11. Delivery drivers are never paid, and the delivery code can be skipped** (Confirmed)
- `deliverPackage` completes deliveries without crediting earnings; only `completeRide` pays. `completeRide` has no delivery check, the code is sent to drivers (`deliveryCode` isn't hidden), and the app has no pickup/deliver screens at all, so deliveries finish through the normal ride buttons without the recipient's code.
- Fix: pay in `deliverPackage`, block `/complete` for deliveries, hide `deliveryCode`, and add pickup/deliver steps in the driver app.
- **Fixed in both (2026-12-18, not yet committed):** `/complete` refuses deliveries, the driver is paid on handover, `deliveryCode` is removed from every answer to a driver, and the driver app has Picked up package, then Deliver package with a code dialog. Partner deliveries now pay drivers the same commission. Walked in the app on the local API: offer arrived live, Arrived, Picked up package, a wrong code got the plain message, the right code finished it and paid the driver ₦2,000 of ₦2,500. The walk caught a crash on Confirm in the code dialog (text fields disposed during the closing animation); fixed.

**A12. Instant deliveries paid by wallet or saved card are never sent to drivers** (Confirmed)
- These payment paths set the ride confirmed directly and skip `confirmDeliveryPayment`, so no driver is notified and the recipient gets no text. Scheduled rides are rescued by the background job; instant deliveries aren't.
- Fix: route every payment method through the same confirm function.
- **Fixed in drup-api (2026-12-18, not yet committed):** wallet and saved card payments go through the same confirm step as Paystack, and the wallet debit is one atomic write.

**A13. Any 4xx error counts as success in the app** (Confirmed)
- `network/dio_client.dart` treats every status below 500 as fine, and `_safeRequest` returns success, so about 25 call sites that check only `.success` act on errors. Examples: "OTP resent successfully" on a 400; delete account signs the user out on a 403/404/429 and says the account was deleted.
- Fix: treat 4xx as failures in one place (`validateStatus` or `_safeRequest`).
- **Fixed in the app (2026-12-18, not yet committed):** only 2xx is success; 4xx errors carry the server's plain words or a plain default.

**A14. A failed token refresh, even a network blip, logs the user out without telling them** (Confirmed)
- `refresh_token_interceptor.dart` returns null on any error (including timeouts) and wipes the tokens, but the router still thinks the user is signed in, so every screen fails until a cold restart.
- Fix: only clear tokens on 401/403 from the refresh call, and sign out through the auth notifier so the router sends the user to login.
- **Fixed in the app (2026-12-18, not yet committed):** tokens clear only when the refresh call answers 401 or 403; the person then lands on login with "Your session has ended. Please sign in again."

**A15. Rider "Personal Info → Save" saves nothing** (Confirmed)
- `personal_info_screen.dart` `_saveChanges` makes no API call for riders but shows "Profile updated successfully!"; the email "Verify" button is a TODO that says "Verification email sent!".
- Fix: call `updateProfileInfo` / `uploadPhoto`, and wire Verify to `/users/email/resend-verification`.
- **Fixed in the app (2026-12-18, not yet committed):** Save calls the profile and photo endpoints, and Verify sends the verification email.

**A16. Driver can't start a ride after reopening it** (Confirmed)
- `driver_ride_detail_screen.dart` shows Start only when status is `'arrived'`; the server's status is `'driver_arriving'`. It only works in the same visit because the screen sets `'arrived'` locally. The home card also shows "Driver_arriving".
- Fix: use `driver_arriving`.
- **Fixed in the app (2026-12-18, not yet committed):** Start shows for `driver_arriving`, and status labels are plain words.

**A17. After relaunch a driver looks online but sends no location and gets no polling** (Confirmed)
- Tracking and polling only start inside `toggleAvailability`; restoring `isOnline` from the server doesn't start them. Meanwhile the server keeps offering rides at the old location.
- Fix: start tracking/polling whenever the restored state is online.
- **Fixed in the app (2026-12-18, not yet committed):** a driver restored as online starts tracking, polling and the ride listener once.

**A18. A ride the passenger cancelled stays on the driver's screen** (Partly)
- `fetchActiveRide` uses `copyWith(activeRide: null)`, which keeps the old ride, so it can't be cleared; every action then fails with a generic message.
- Fix: clear the active ride explicitly when the server returns none.
- **Fixed in the app (2026-12-18, not yet committed):** an empty active ride clears the screen; a network error keeps the ride.

**A19. Shared rides don't work in the app** (Confirmed)
- Riders never join an existing shared ride: `joinRideId` is never sent and the seat icons count matching rides, not seats. Drivers: `_isShared` checks `'shared'` but the server uses `shared_2`/`shared_3`, so the shared passenger UI never shows and the plain Arrived call gets a 400.
- Fix: send `joinRideId` for a chosen slot; compare ride types correctly.
- **Fixed in the app (2026-12-18, not yet committed):** riders join the open shared ride closest in time (`joinRideId`), seat icons count seats, and the driver's shared screens use `shared_2`/`shared_3` with passenger status `waiting`.

**A20. Live socket updates never work** (Confirmed)
- `SocketClient.connect` is never called, and it targets `/driver` and `/passenger` namespaces the server doesn't have. Drivers rely on a 15 second poll and push; riders on push only.
- Fix: connect to the default namespace after sign in and on role switch (and fix A7 first).
- **Fixed in the app (2026-12-18, not yet committed):** the socket connects to the default namespace while signed in (`lib/network/socket_session.dart`), reconnects on role switch with a fresh token, parses server payloads, refreshes the rider's ride on live status events, and clears a driver's ride on a live cancel.

**A42. Wallet top ups always fail before reaching Paystack** (Found while fixing A3)
- `topUpWallet` saves the payment with `entityModel: 'User'`, but the Payment model only allows `Ride`, `Delivery`, `Cruise` and `Subscription` (`models/payment.model.js`), so `Payment.create` throws and no top up can start. This has been true since the first commit of both files.
- Fix: add `'User'` to the `entityModel` list (the A3 guard already makes crediting safe), then walk a test top up end to end.
- **Fixed in drup-api (2026-12-18, not yet committed):** `User` is allowed as a payment's entity. Rechecked live: a top up now opens the Paystack page. Walked end to end with Paystack's test checkout: the wallet was credited ₦1,500 once, and reloading the return page added nothing. The app has no screen to start a top up yet (A47).

**A43. Signing out leaves the phone registered for the account's pushes** (Found while fixing A5)
- `PATCH /users/device-token` refuses an empty token and logout takes only the refresh token, so the app can't clear it. A shared phone keeps getting the last person's pushes.
- Fix: clear the device token in the logout service (or accept an empty token).
- **Fixed in both (2026-12-18, not yet committed):** the app sends this phone's push token with sign out, and the API clears it only where it still matches, so an old phone never silences a newer one.

**A44. A driver editing their name on Personal Info gets an error** (Found while fixing A15)
- `PATCH /users/profile` is for the rider role only, and there's no driver equivalent for name and email.
- Fix: allow the driver role on that route, or add a driver route.
- **Fixed in drup-api (2026-12-18, not yet committed):** `GET`/`PATCH /users/profile` accept the driver role, and a name change is copied to the driver profile.

**A45. Short notice bookings promise matching "about 1 hour before pickup"** (Seen on the local API)
- `bookRide`'s message says a driver is matched about an hour before pickup, which can't be true for a ride 10 minutes away.
- Fix: word the message by lead time.
- **Fixed in drup-api (2026-12-18, not yet committed):** rides under about 70 minutes away are told matching starts as soon as they pay.

**A46. The rider's map doesn't use live driver location yet** (Follow up to A20)
- The socket and room are ready (`SocketClient.joinRide`), but the trip map doesn't listen for `driver:location`.
- Fix: join the ride's room on the trip screen and move the driver marker from `driver:location`.
- **Fixed in both (2026-12-18, not yet committed):** a driver's location update is sent to the ride they are on now (scheduled rides never set `currentRide`, so the API looks the ride up), and the Trip in Progress screen loads the ride, places pickup and drop-off from it and moves a driver marker live. Walked: the marker followed three location updates.

**A47. The app has no way to top up the wallet** (Found on the app walk)
- `RideNotifier.topUpWallet` and the repository call exist, but no screen calls them, so riders can only use a wallet that is already funded.
- Fix: add a Top up action on the wallet or payments screen that opens the Paystack page in the in app browser, like ride payment.
- **Fixed in the app (2026-12-18, not yet committed):** Payments has a wallet card with Top up: an amount sheet (₦100 to ₦5,000,000), Paystack in the app, then the balance and history refresh however the page closes. Walked with Paystack test payments of ₦5,000 and ₦1,000.

**A48. "Start" on the driver's Accepted Rides sheet only selects the ride** (Found on the app walk)
- The button makes the ride the active one on the home card without telling the server anything, and for deliveries the wording suggests the trip begins.
- Fix: label it "Open" or "Go to pickup", or open the ride detail directly.
- **Fixed in the app (2026-12-18, not yet committed):** the button reads "Open ride".

**A49. The rider's Trip in Progress screen has a "Complete Trip" button** (Found on the A46 walk)
- `ride_status_screen.dart` shows Complete Trip to the rider and calls `completeRide`, which only a driver may do, so it fails.
- Fix: remove it for riders; the trip ends when the driver completes it.

**A50. Riders with wallet entries, saved places or contacts couldn't load their profile** (Found on the A46 walk)
- Embedded entries arrive with `_id`, but the app required `id`, and saved places carry `coordinates.latitude` while the app read `latitude`. One bad entry failed the whole profile, so a verified rider was sent to Complete Profile on every launch.
- **Fixed in the app (2026-12-18, not yet committed):** entries accept `_id` or `id`, saved places read either shape, and an unreadable wallet entry is skipped instead of failing the profile.

**A51. Switching mode stored a user without the verified flags** (Found on the A46 walk)
- `POST /users/switch-role` returned a short user with no `isPhoneVerified`/`isEmailVerified`; the app stored it as the signed in user and read both as false.
- **Fixed in both (2026-12-18, not yet committed):** the switch answer includes the flags and photo, and the splash checks the freshly loaded profile.

### Medium

> Walked on the simulator on 2026-12-19 against a local API (access tokens set to 3 minutes): sign in with the resend wait and a wrong code; a full ride booked 15 minutes out, paid by card on Paystack's test page (the new amount check passed), accepted, arrived, started and completed, driver paid once; tokens refreshed and rotated with no sign out; a ride accepted 3 hours ahead survives a relaunch; a declined ride stays hidden; Passenger Mode goes offline first; history shows local times; a push tapped with the app closed opens that ride. Second walk the same day: A32 typed drop off with no pick (no crash), A34 "0803 000-0099" saved as +2348030000099, A22 (own ride refused, joiner gets the host's time), A21 (driver can't take a joiner alone, host keeps its driver when a joiner cancels, joiner refunded minus ₦200), A38 rejected screen and prefilled reapply form, and account deletion (found A60 and A61, both fixed and re-walked).


- **A21. Shared ride cancellations free or block drivers** (Confirmed): a joiner cancelling frees the host's driver mid trip; driver cancel on a host leaves joiners matched and blocks the driver from accepting. `services/ride.service.js` cancel paths. **Fixed in drup-api: a joiner cancelling leaves the host's driver alone and frees their seat; a driver cancelling a host ride unassigns the joiners too and can accept again. (2026-12-19, committed, not pushed)**
- **A22. Shared ride join skips checks** (Confirmed): join returns before `canUserBook`/overlap checks, allows self join and joining a joiner, uses the caller's time, and the seat count races. Cancelled joiners stay in `passengers` and can be revived by `pickUpPassenger`/`startRide`. **Fixed in drup-api: joining runs the normal booking checks, refuses your own or a joiner's ride, uses the host's time, takes the last seat atomically, and cancelled joiners can't be revived. (2026-12-19, committed, not pushed)**
- **A23. One matched future ride blocks drivers and riders** (Confirmed): `findActiveRideForDriver`/`canUserBook` count `matched`, so a ride days away blocks accepting or booking anything else. **Fixed in drup-api: only rides in progress, at pickup, or matched within 60 minutes block a driver or rider; later rides count by time overlap. (2026-12-19, committed, not pushed)**
- **A24. `acceptRide` checks too little** (Confirmed): no vehicle type, notified list, distance or schedule check; arrived/start allowed long before pickup. **Fixed in drup-api: accept checks vehicle type, notified or within radius, and time clashes; arrived and start are refused more than 30 minutes before a scheduled pickup. (2026-12-19, committed, not pushed)**
- **A25. Reconnects silently drop live events** (Confirmed): `socket.service.js` deletes the user/driver map entry when the old socket disconnects, even if a new one already registered. **Fixed in drup-api: a closing socket only removes its own entry, so a reconnect keeps live events. (2026-12-19, committed, not pushed)**
- **A26. Wallet double spend and other read then write races** (Confirmed/Partly): wallet debit, `completeRide` (duplicate earnings entries on a double tap), cancel vs accept (driver left `isOnRide`), `rateRide` double count. **Fixed in drup-api: wallet debit, complete (earnings once), cancel vs accept, and ratings are atomic. (2026-12-19, committed, not pushed)**
- **A27. Logout doesn't clear the server push token** (Confirmed), see A5. **Fixed with A43. (2026-12-19, committed, not pushed)**
- **A28. Push tapped while the app is closed loses its target** (Confirmed): splash `context.go` replaces the pushed route, or the login redirect wins while auth loads. **Fixed in the app: a tapped push is held and opened after start up when signed in. (2026-12-19, committed, not pushed)**
- **A29. Push opened trip screen is mock data** (Confirmed): `ride_status_screen.dart` always says "Trip Started", falls back to a San Francisco map, and "Complete Trip" calls an in memory mock, not the API. **Fixed in the app (with A46, A49): the trip screen loads the ride, shows its real status, follows the driver live, and has no rider Complete Trip. (2026-12-19, committed, not pushed)**
- **A30. Times shown in UTC** (Partly): `createdAt`, `paymentDeadline`, payment dates are parsed without `toLocal()`; "pay before" is an hour early in Lagos. Scheduled pickup times are correct. **Fixed in the app: dates are shown in local time. (2026-12-19, committed, not pushed)**
- **A31. "Make Payment" shown on cancelled rides** (Confirmed): details screens check only `paymentStatus`; tapping fails. **Fixed in the app: Make Payment only shows while the ride awaits payment (ride and delivery details). (2026-12-19, committed, not pushed)**
- **A32. Location picker crashes** (Partly): delivery picker does `currentLocation!.name` with location off; both live pickers use `_selectedPickupLocation!` when only text was typed, and keep a stale pickup after editing. **Fixed in the app: no crashes; typed text must be picked from suggestions; editing clears the old pick. (2026-12-19, committed, not pushed)**
- **A33. Searching sheet never ends on failure** (Confirmed), and stale fares carry over to the next route (Partly). `provider/ride_notifier.dart`. **Fixed in the app: a failed search ends with Try again; changing the route clears old fares. (2026-12-19, committed, not pushed)**
- **A34. Recipient phone with spaces or dashes fails with "Validation failed"** (Confirmed): normalise before sending. **Fixed in the app: recipient numbers are normalised (spaces, dashes, leading 0) and checked on submit. (2026-12-19, committed, not pushed)**
- **A35. Ride history** (Partly): errors become empty lists, only the first 20 rides load, expired rides show under Upcoming, and the Upcoming loader can stick on a parse error. **Fixed in the app: error state with retry, paging, expired rides under Cancelled, no stuck loader. (2026-12-19, committed, not pushed)**
- **A36. Slot price can differ from booked price** (Confirmed): available slots estimate ignores `scheduledTime`, so night surcharges differ. **Fixed in drup-api: slot prices use the asked time, so night charges match the booked price. (2026-12-19, committed, not pushed)**
- **A37. Driver avatar logic inverted** (Confirmed): `driver_info_card.dart` shows an icon when there is a photo and `NetworkImage('')` when there isn't. **Fixed in the app: the photo shows when there is one. (2026-12-19, committed, not pushed)**
- **A38. Driver app** (Confirmed unless noted): declined rides come back on the next poll; Passenger Mode leaves the driver online (Partly); GPS stream leaks, adding a listener per online toggle; passenger info lost after accept because the API doesn't populate `user`, and photos are objects passed to `NetworkImage` as text (Partly); reapply after rejection always fails (Partly); going online without location permission silently does nothing; delete account route `/drivers/account` doesn't exist. **Fixed in both: declined rides stay hidden, Passenger Mode goes offline first, the GPS listener no longer leaks, driver screens get the rider's name, phone and photo, reapplying updates the existing application, going online without location explains and opens Settings, and driver delete account uses DELETE /users/account. (2026-12-19, committed, not pushed)**
- **A39. Sign in hardening** (Confirmed/Partly): wrong code guesses never count (only a per IP limit); no per phone send cooldown (each send voids the last code, texts cost money); 30 day access and 365 day refresh tokens, no rotation; codes from `Math.random`, stored in plain text; admin 2FA failures not counted; driver status visible to anyone by phone number; codes written to logs if production runs with `SMS_LOG_ONLY` or no SMS keys. **Fixed in drup-api: 5 wrong tries per code, 60 second resend wait, secure random codes stored hashed, admin 2FA failures counted, no driver status leak at sign in, no codes in production logs; access tokens 1 hour and refresh tokens 60 days, rotated on every refresh. Check production's JWT_EXPIRES_IN and JWT_REFRESH_EXPIRES_IN: the local .env sets 7d/30d, which override the new defaults. (2026-12-19, committed, not pushed)**
- **A40. Payment hardening** (Confirmed): `/payments/verify/:reference` returns anyone's payment including the card authorization code; saved card charge skips ownership and deadline checks; admin refunds can't refund wallet or cash payments and leave refunded rides running; webhook signature checked on re-serialised JSON; amount and currency never compared. **Fixed in drup-api: verify returns only your own payment, card authorization codes are never returned, saved card charges check ride owner and deadline, admin refunds use the refund service, the webhook signature is checked on the raw body, and Paystack's amount and currency must match. (2026-12-19, committed, not pushed)**
- **A41. Account deletion leaves the driver side running** (Partly): driver stays online, rides and device token untouched. **Fixed in drup-api: deletion works for drivers, is refused mid trip, takes the driver offline, clears push tokens and signs out everywhere. (2026-12-19, committed, not pushed)**

**A52. When the rider who started a shared ride cancels, riders who joined stay on a cancelled ride** (Found while fixing A21)
- Their rides still point at the cancelled host and driver. Needs a product decision: should the driver still take the joiners, or should they be matched again?

**A53. "Waive fee" on admin cancel is dropped** (Found while fixing A40)
- `ride.admin.service.js` sets `cancellationFeeWaived`, which the ride schema doesn't have, so it is never saved.

**A54. Admin cancel always failed** (Found while fixing A40)
- **Fixed in drup-api (2026-12-19, committed, not pushed):** `admin` is now allowed as who cancelled; before, every admin cancel failed on save.

**A55. A driver cancelling refunded the rider, then found them another driver** (Found while fixing A21)
- **Fixed in drup-api (2026-12-19, committed, not pushed):** a driver cancel reopens the ride for another driver, so the payment is kept (this was introduced by the A9 refund work, never deployed).

**A56. A refresh answer lost in transit signed the person out** (Found reviewing A39)
- **Fixed in drup-api (2026-12-19, committed, not pushed):** a token a refresh just replaced is accepted again for 60 seconds, so a dropped answer or two parts of the app refreshing at once never sign someone out. Signing out ends that grace.

**A57. A wrong sign in code showed nothing** (Found on the walk)
- **Fixed in the app (2026-12-19, committed, not pushed):** the code screen now says "That code isn't right. Please check it and try again." (or that it expired / too many tries) and clears the boxes. It used to stop silently, hidden before because 4xx answers counted as success.

**A58. Rides accepted for later vanished after reopening the app** (Found on the walk, caused by A23)
- **Fixed in the app (2026-12-19, committed, not pushed):** the driver app loads its upcoming accepted rides into Accepted Rides on start up. Walked: a ride 3 hours ahead was still there after a relaunch.

**A59. A push about a finished ride left the trip screen loading forever** (Found on the walk)
- **Fixed in the app (2026-12-19, committed, not pushed):** ride pushes carry the ride ID to the trip screen, which loads that exact ride (showing "Trip complete" or "Trip cancelled"), and shows "No trip right now" when there is none.

**A60. Deleting your account left you signed in on dead screens** (Found on the walk)
- **Fixed in the app (2026-12-19, not yet committed):** after deletion the app clears its saved session and goes to the login screen with "Account deleted successfully". Re-walked.

**A61. A deleted driver kept the rides they had accepted** (Found on the walk)
- **Fixed in drup-api (2026-12-19, not yet committed):** deleting a driver account gives their accepted rides back to the riders (still paid, reopened for another driver) and marks the driver deactivated; a deleted rider's booked rides are cancelled with the usual refund rule. Regression tests in `tests/regression/accountDeletion.test.js`.

**A62. A rejected driver never sees why** (Found on the walk)
- The server has no "rejected" driver status: admin reject sets `pending_verification` and saves the reason in `suspensionReason`, which the app never shows. The app's "Application Rejected" screen says "review the issues below" but lists nothing.
- **Fixed in both (2026-12-19, not yet committed):** `GET /users/driver-status` reports `status: "rejected"` and `rejectionReason` while a rejected application hasn't been resubmitted (no new database status, so the admin dashboard is unchanged). New vehicle details or a new document clear the rejection. The app shows "Reason: …" and reads rejected documents from `rejectedDocuments`, where the server puts them. Walked: an admin rejection (through the real admin reject code) showed its reason, and Update & Reapply brought back "Application Submitted".

**A63. A matched ride whose pickup time has passed never clears** (Found on the walk)
- If a matched ride's pickup passes without the driver starting it, it stays matched and blocks the rider from booking ("You have a ride currently in progress").
- **Fixed in drup-api (2026-12-19, not yet committed):** a minute job (`expireStaleMatchedRides`, beside the payment expiry job) cancels a ride still matched an hour after pickup (or an hour after matching, for instant rides): cancelled by the system, no fee, full refund, driver freed, rider and driver told. Rides where the driver arrived are left to the no show flow. Walked: a ride matched 61 minutes past pickup was cancelled within a minute; a ride booked for later that night was left alone.

**A64. Vehicle year had to be typed** (User request)
- **Fixed in the app (2026-12-19, not yet committed):** Apply as Driver and Vehicle Info now open a year list (next year down to 2000, the range the server accepts) instead of a number keyboard; Vehicle Info used to allow 1990 to 2030, which the server rejected. The date of birth field was already a picker; its hint now says "Choose date", and all three fields announce as buttons to screen readers. Walked on both screens. Every other date and time in the app already uses a picker.

**A65. Apply as Driver asked for a name the account already has** (Found on the walk)
- **Fixed in the app (2026-12-19, not yet committed):** first time applicants start with their account's first and last name filled in.

### Low

- Tokens stored in plain SharedPreferences, Android backup on.
- Upload size/type errors return 500 (`handleMulterError` never mounted).
- `GET /drivers/rides` always 500 (missing service function; the app doesn't call it). Legacy `POST /rides/delivery` validator mismatches the model (app uses `/deliveries`).
- Drivers never marked offline on disconnect; matching ignores stale locations.
- Driver cancel reopens the ride without clearing cancel fields and re-offers it to the same driver.
- Host rider sees co-passengers' phone numbers.
- `setState` after `await` without `mounted` in several screens. (The vehicle year part is fixed by A64.)
- Driver ride detail map preview never renders (reads GeoJSON wrongly).
- Home X clears map markers before the user confirms.
- Recent locations survive logout.
- Raw exception text in address search and delete account.
- Payment method blank on receipts (`paymentMethod` vs `method`).
- Messages screen is an empty stub.
- Saved places would break `User.fromJson` (latitude nested under `coordinates`), latent.
- Admin search builds regexes from raw input.

## Not checked yet in dark mode

The 2026-12-18 walks covered sign in, booking, payment, the rider trip (through a push), and the full driver flow (request, accept, arrive, start, complete). Still not walked:
- Delivery booking and delivery details, for rider and driver (package pickup and drop off).
- Shared rides (several passengers, pickup order, no show).
- Messages with real conversations, and rating a ride.

## Testing against the local API

Notes from the 2026-12-18 walk, so the next one starts faster:
- `drup-api` on this Mac uses a local MongoDB, Paystack test keys, and writes sign in and email codes to its log instead of sending them.
- The app reads `API_BASE_URL` from `.env` (it ends in `/api/v1`). It points at the hosted server by default; switch it to the local API for testing, rebuild, and switch it back before committing.
- Start the API with `SERVER_URL` set to its own address (for example `http://localhost:5077`). Without it, Paystack sends you back to port 3000 after paying, and the payment stays "pending".
- Paystack refuses made up emails ending in `.test`. Use an `example.com` address for test riders.
- Seed airports and prices with `node scripts/seed-airports.js` (set `MONGODB_URI`).
- `mongosh` on this Mac is broken (a missing Homebrew library), so query the local database with a small Node script using the API's `mongoose`.
- Set the simulator's location to Lagos, the service area: `xcrun simctl location <device> set 6.5244,3.3792`.
- To get a test driver: sign up a user, call `POST /users/apply-driver`, then set the driver's `status: 'active'`, `profileStatus: 'complete'`, `vehicle.isVerified` and a `bankAccount` in the test database (standing in for the admin review), and sign in through `/auth/driver/*`.
- Every ride is scheduled; drivers see paid rides under Ride Requests. Pay through Paystack's test checkout (choose Success) so the server confirms the ride itself.
- The rider's trip screen opens from a push: allow notifications, then `xcrun simctl push <device> com.drup.app payload.json` with `"gcm.message_id"` and `"type": "ride_started"` in the payload, and tap the banner.
- The start ride code can be any 4 digits (see issue 7).

## Fixed

- **Tapping a ride matched, driver arrived or ride started push showed "GoException: no routes for location: /ride-status".** The ride status screen (`AppScreens.riderStatusRoute`) was defined but never registered in the router. Now registered, with a test that fails if any declared route is left out (`test/notifications/routes_registered_test.dart`). Found 2026-12-18.
- **The driver's Ride Requests list crashed ("type 'int' is not a subtype of type 'double'") for whole number fares.** `formatThousand` only took a `double`; it now takes any number (`test/utils/format_thousand_test.dart`). Found 2026-12-18.
- **The navy pickup pin almost vanished on the dark map** (rider home and the driver's own location). Dark now uses `assets/icons/pickup_dark.png`, the same pin with a light outline. Found 2026-12-18.
- **Riders saw a made up plate ("ABC-123-XY"), a made up driver, ETA and rating, and never the car** (was open issue 9). The driver card, the driver matched view and the trip screen now show the driver's name and photo, "colour make model" and the real plate from the ride (`driver_vehicle_row.dart`); the plate hides when the driver has none. A driver with no car or rating, or sent as a plain id, no longer breaks parsing (`test/passenger/driver_vehicle_card_test.dart`). Found 2026-12-18, fixed 2026-12-19, not committed yet.
