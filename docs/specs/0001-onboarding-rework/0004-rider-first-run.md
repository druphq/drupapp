# 0004. Rider first run: welcome line, plain errors, Getting started card

## Summary

New riders still go straight to sign in, with no tour. The sign in screen gets a clear line saying what Drup does, and every error on sign in, OTP, Complete profile and Verify email becomes plain words. On Home, a new rider sees one small "Getting started" card with three tips. It goes away for good when they close it or once their first booking goes through.

## Requirements

- **AC-12**: A brand new rider sees no intro: the app opens on sign in, which shows the line "Get a ride or send a package, in minutes."
- **AC-13**: Errors on sign in, OTP, Complete profile and Verify email are plain words: what happened and what to do. Raw server text that looks technical never shows.
- **AC-14**: On Home, a new rider sees one dismissible "Getting started" card with three tips. It never covers the map controls or the booking sheet.
- **AC-15**: The card goes away for good on this phone when the rider closes it or once any booking (single, shared or delivery) succeeds.

## Design

### Sign in welcome (`login_screen.dart`)

Above the current heading (`AppStrings.enterYourNumberTxt`), add:
- The DRUP wordmark already used on the splash, small.
- Line, body large, centred: **Get a ride or send a package, in minutes.**

Keep the existing heading, caption, phone field, Google button and terms text. Put the new line in `AppStrings` as `signInValueLineTxt`.

### Plain words errors

Every place below that shows `result.message ?? '<fallback>'` changes to `plainServerMessage(result.message, '<fallback>')` from `lib/network/api_exceptions.dart`, with these fallbacks:

| Screen | Action | Fallback |
|---|---|---|
| Sign in | send OTP (phone and Google paths) | We couldn't send your code. Check the number and your connection, then try again. |
| OTP | verify | That code didn't work. Check it and try again, or tap Resend. |
| OTP | resend | We couldn't send a new code. Wait a moment and try again. |
| Complete profile | send email code | We couldn't send a code to that email. Check the address and try again. |
| Complete profile | save | We couldn't save your details. Check your connection and try again. |
| Complete profile | user missing | Your session ended. Please sign in again. |
| Verify email | verify | That code didn't work. Check it and try again, or tap Resend. |
| Verify email | resend | We couldn't send a new code. Wait a moment and try again. |
| Verify email | code too short | Enter all 6 numbers from the email. |

Errors keep using the current error snackbar. Success messages stay as they are.

### Getting started card (`home_screen.dart`)

**When it shows**: rider mode, Home, and the pref `rider_getting_started_done` is not true. Shown under the top of the map area, above the booking sheet's collapsed position, never overlapping the location button or the sheet. It does not show while a ride or delivery is active (the active ride UI takes that space).

**Content**:
- Title: **Getting started**
- Close button (X, 48 px hit area, label "Close tips" for screen readers).
- Three rows, each an icon from `assets/icons/` and one line:
  - `pin.png` **Tap "Where to?"** and pick your drop off.
  - `ride.png` **Choose your ride**: on your own, shared to pay less, or send a package.
  - `wallet.png` **Pay and track** your driver live on the map.

**Motion**: slides down 12 px and fades in 220 ms after Home settles; on close it fades and collapses 180 ms ease in. None with reduce motion.

**Goes away for good** (sets `rider_getting_started_done = true`) when:
- the rider taps Close, or
- a booking succeeds: in `ride_notifier.dart`, after a successful `bookRide`, `requestRide`, or the delivery booking (`_deliveryRepository.bookDelivery`).

### Local storage

| Key | Holds | Cleared |
|---|---|---|
| `rider_getting_started_done` | bool | never (per phone; survives sign out) |

### Value sourcing

| Action | Value | Source |
|---|---|---|
| Show the card | done? | pref `rider_getting_started_done` |
| Hide on booking | booking succeeded | success branch of `bookRide`, `requestRide`, delivery booking in `ride_notifier.dart` |
| Hide while a ride is active | active ride | the existing active ride state Home already reads |
| Error text | words | `plainServerMessage(result.message, fallback)` |

## Build plan

1. Add the value line to sign in, satisfies **AC-12**
2. Swap every listed error to `plainServerMessage` with the fallbacks, satisfies **AC-13**
3. Add the Getting started card, the pref, and the hide hooks in `ride_notifier.dart`, satisfies **AC-14**, **AC-15**

**Critical test scenarios**:
- Fresh install: sign in screen with the value line, no intro, verifies **AC-12**
- Server returns a message with underscores on OTP verify: the fallback shows, verifies **AC-13**
- New rider on Home sees the card; closes it; restart: gone, verifies **AC-14**, **AC-15**
- New rider books a delivery without closing the card: card gone afterwards, verifies **AC-15**

## Rationale (short)

Ride apps conventionally open on sign in; a tour before the first ride adds friction where people are least patient. Help that sits on Home, in context and dismissible, explains the three things that differ in Drup (shared rides, deliveries, live tracking) without blocking. Keeping the flag per phone avoids a server field for something this light. Runner up was coach marks; they demand attention in sequence and break easily when Home's layout changes.
