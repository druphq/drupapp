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

## Not checked yet in dark mode

These screens need a second, verified driver account (or two simulators), so the 2026-12-18 walk did not reach them:
- Rider: finding a driver (ripple and ad slot), driver matched, ride status, live tracking, Trip Completed dialog, delivery booking and details.
- Driver: incoming ride popup, accepted rides sheet, ride request detail, driver ride detail with Arrived, Start and Complete buttons.

## Testing against the local API

Notes from the 2026-12-18 walk, so the next one starts faster:
- `drup-api` on this Mac uses a local MongoDB, Paystack test keys, and writes sign in and email codes to its log instead of sending them.
- The app reads `API_BASE_URL` from `.env` (it ends in `/api/v1`). It points at the hosted server by default; switch it to the local API for testing, rebuild, and switch it back before committing.
- Start the API with `SERVER_URL` set to its own address (for example `http://localhost:5077`). Without it, Paystack sends you back to port 3000 after paying, and the payment stays "pending".
- Paystack refuses made up emails ending in `.test`. Use an `example.com` address for test riders.
- Seed airports and prices with `node scripts/seed-airports.js` (set `MONGODB_URI`).
- `mongosh` on this Mac is broken (a missing Homebrew library), so query the local database with a small Node script using the API's `mongoose`.
- Set the simulator's location to Lagos, the service area: `xcrun simctl location <device> set 6.5244,3.3792`.

## Fixed

_Nothing yet._
