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

### 9. A placeholder plate number shows on the rider's driver card
- **Found**: 2026-12-18.
- **What you see**: the matched driver card shows "ABC-123-XY" whatever the real plate is.
- **Where**: `lib/features/passenger/ui/widgets/driver_info_card.dart` (line 66) and `driver_matched_widget.dart` (line 115) hard code `'ABC-123-XY'`.
- **Suggested fix**: show the driver's `vehicle.licensePlate` from the ride, and hide the chip when it is missing.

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
