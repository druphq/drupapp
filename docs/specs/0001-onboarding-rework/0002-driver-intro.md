# 0002. Driver intro: one "Drive with Drup" page

## Summary

The three page swipe intro and the benefits pitch on Verify driver say the same thing twice. This replaces both with one page, shown whenever a signed in person in Driver Mode has no application. It says what they get, what they will need, and has one button to start applying. The old intro screen, an unused driver splash screen, and the "intro seen" flag are removed.

## Requirements

- **AC-1**: A signed in person who switches to Driver Mode with no application sees the "Drive with Drup" page. The old three page swipe intro never shows again, for anyone.
- **AC-2**: The "Drive with Drup" page shows the benefits, the fixed "What you'll need" list, and one primary button, "Start application", which opens step 1 of the application.

## Design

**Where it lives**: the "no application" state of the existing Verify driver page (`verify_driver_screen.dart`, the block that today shows Flexible Schedule, Weekly Payouts, Safety First and Apply Now). No new route.

**When it shows**: Driver Mode, signed in, and the application status is null (no application). `splash_screen.dart` `_handleDriverNavigation` and `otp_screen.dart` already route a null status to `verifyDriverRoute`; the only change is removing the `getDriverOnboardingShown` branch so null always goes to `verifyDriverRoute`.

**Layout, top to bottom**:
1. App bar: back arrow (goes back to rider mode, as the current "back to home" does: store passenger mode, go to Home). Title: none (the heading says it).
2. Heading: **Drive with Drup**
3. Line under it: **Earn on your own time, with your own car or motorcycle.**
4. Three benefit rows, each an icon in a tinted circle, a bold title and one line:
   - `assets/icons/schedule.png` **Choose your hours**: Go online when it suits you, and off when it doesn't.
   - `assets/icons/wallet.png` **Get paid to your bank**: Your earnings go straight to your bank account.
   - `assets/icons/verified.png` **Riders you can trust**: Every rider signs in with a verified phone number.
5. Section title: **What you'll need**
6. Checklist (icon `assets/icons/file.png` per row, plain text):
   - Driver's licence
   - National ID
   - Vehicle registration
   - Vehicle insurance
   - Photos of your vehicle, inside and out
   - A clear photo of you
7. Small line: **Takes about 10 minutes. You can stop and pick up where you left off.**
8. Bottom, fixed: primary button **Start application** (opens the About you step of spec 0003).

Enter motion: content fades and rises 8 px, benefit rows staggered 40 ms apart, 200 ms ease out; none when reduce motion is on.

**Removed**:
- `lib/features/drivers/ui/screens/driver_onboard_screen.dart` and `AppRoutes.driverOnboardRoute` (route, path constant, entry in `app_router.dart`).
- `lib/features/drivers/ui/screens/driver_splash_screen.dart` and `driverSplashRoute` (nothing navigates to it; it is the other reader of the intro flag).
- `UserRepository.getDriverOnboardingShown`, `storeOnboardingShown`, and `onboardingShownKey`. Grep for every caller first; after removal nothing may reference them.
- `FixedColors.onboardBlue`, `onboardBlueMid`, `onboardBlueLight` if nothing else uses them after the two screens go.

**Value sourcing**:
| Action | Value | Source |
|---|---|---|
| Decide to show this page | application exists? | `driverNotifierProvider.applicationStatus['status']` parsed by `DriverApplicationStatus.fromString`, null means none (already fetched in splash and OTP) |
| Benefits and checklist | all text | fixed copy in this spec |
| Start application | next screen | About you step, spec 0003 |

## Build plan

1. Replace the "no application" block in `verify_driver_screen.dart` with the layout above, satisfies **AC-2**
2. Remove the intro flag branch in `splash_screen.dart` so a null status always goes to `verifyDriverRoute`, satisfies **AC-1**
3. Delete the swipe intro, the driver splash, their routes and the flag methods; confirm with a grep that nothing references them, satisfies **AC-1**

**Critical test scenarios**:
- New driver: Driver Mode with no application lands on Drive with Drup, never the swipe pages, verifies **AC-1**
- A phone that saved the old flag as false still lands on Drive with Drup, verifies **AC-1**
- Tapping Start application opens About you, verifies **AC-2**

## Rationale (short)

One page removes the repeat and puts the "what you'll need" list before the person starts, so nobody is surprised by the documents step. Keeping it inside Verify driver avoids a new route and the second "seen" flag. The benefit lines stay to things that are true today (no payout schedule, no driver counts).
