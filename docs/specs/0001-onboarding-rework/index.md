# 0001. Onboarding rework for riders and drivers

**Date**: 2026-12-19
**Status**: In Progress

## Summary

This reworks how new people get started in Drup, for riders and for drivers. Drivers get one clear "Drive with Drup" page instead of two pitches that repeat each other, then a four step application (About you, Vehicle, Documents, Payout) that remembers where they stopped. Riders still go straight to sign in, with a clearer welcome line, then get a small "Getting started" card on Home. Permission prompts (location, notifications) move to the moment they are needed, each with a short plain words explainer. Everything is built in the app; the server stays as it is.

## Structure

This is an umbrella spec (one decision split into smaller ones). Each child below can be built on its own; the shared rules sit in this file.

| Child spec | What it is | Supports |
|---|---|---|
| [0002 Driver intro](0002-driver-intro.md) | The merged "Drive with Drup" page that replaces the swipe intro and the old benefits pitch | AC-1, AC-2 |
| [0003 Driver application](0003-driver-application.md) | The four step application, resume, the progress page, reapply, and the payout check before going online | AC-3 to AC-11 |
| [0004 Rider first run](0004-rider-first-run.md) | Sign in welcome copy, plain words errors on sign in and profile, and the Getting started card | AC-12 to AC-15 |
| [0005 Permission explainers](0005-permission-explainers.md) | Location and notification explainers shown right before each system prompt | AC-16 to AC-18 |

## Requirements

**User stories**:
- As someone thinking about driving, I want one page that tells me what I get and what I need, so I can decide quickly and start.
- As a driver applying, I want one task per screen and a clear finish line, so I don't give up halfway.
- As a driver who stopped partway, I want to come back exactly where I left off, without retyping.
- As a rejected driver, I want to see why and fix only that part.
- As a new rider, I want to sign in fast, then get a light hint on how booking works, without a tour blocking me.
- As anyone, I want to know why the app asks for my location or notifications before my phone asks.

**Acceptance criteria** (the contract; each child spec repeats the ones it owns):
- **AC-1**: A signed in person who switches to Driver Mode with no application sees the "Drive with Drup" page (spec 0002). The old three page swipe intro never shows again, for anyone.
- **AC-2**: The "Drive with Drup" page shows the benefits, the fixed "What you'll need" list, and one primary button, "Start application", which opens step 1 of the application.
- **AC-3**: The application is four screens in order, About you, Vehicle, Documents, Payout, with a progress bar showing "Step N of 4". Payout is labelled optional.
- **AC-4**: About you and Vehicle answers are sent together in one request when the person taps "Send application" on the Vehicle step. Documents and Payout cannot open before that request succeeds.
- **AC-5**: Answers typed on About you and Vehicle survive leaving the app, a crash, or a failed send, and are cleared after a successful send or on sign out.
- **AC-6**: On the Documents step, the list comes from the server, and "Continue" unlocks only once every required document is uploaded. "Finish later" saves and leaves.
- **AC-7**: A failed document upload shows "Didn't upload" with "Retry" on that row only; other rows keep their state.
- **AC-8**: The Payout step can be skipped with "Skip for now". A driver with no bank account who taps Go online is asked to add payout details first, and is not put online.
- **AC-9**: A driver coming back lands on the first unfinished step (About you or Vehicle if nothing was sent, Documents if a required document is missing), otherwise on the progress page.
- **AC-10**: An application that was sent but still misses required documents shows "Finish your application" with what is left and a "Continue" button, never "Application sent".
- **AC-11**: A rejected driver sees the reason, and "Update and reapply" opens the Documents step if any document was rejected, otherwise About you, with all answers prefilled.
- **AC-12**: A brand new rider sees no intro: the app opens on sign in, which shows the line "Get a ride or send a package, in minutes."
- **AC-13**: Errors on sign in, OTP, Complete profile and Verify email are plain words: what happened and what to do. Raw server text that looks technical never shows.
- **AC-14**: On Home, a new rider sees one dismissible "Getting started" card with three tips. It never covers the map controls or the booking sheet.
- **AC-15**: The card goes away for good on this phone when the rider closes it or once any booking (single, shared or delivery) succeeds.
- **AC-16**: The app never asks for notification permission at launch or at sign in.
- **AC-17**: Before the phone's own location or notification prompt, the app shows a short explainer with "Allow" and "Not now". "Not now" skips the system prompt.
- **AC-18**: After a "Not now" or a phone level "Don't allow", the app does not ask again unprompted. A rider without location sees a small banner on Home with "Turn on in Settings".

## Decision

**Chosen option**: Option 2: Rework in place, page by page, inside the existing screens and routes.

Merge the two driver pitches into one page, turn the apply form into a four step flow that resumes from server state plus a local draft, add a Getting started card and welcome copy for riders, and move permission prompts to the moment of need. No server change.

## Shared rules (cross child contract)

- **Design source**: the existing app look. Use the current theme (`lib/theme/app_colors.dart`, `lib/theme/fixed_colors.dart`, `TextStyles`), `CustomButton`, the current text fields, and icons from `assets/icons/` (car, wallet, verified, delivery, file, bank, person, ride, pin). No new image files. There is no `design.md`; nothing here creates one.
- **Copy**: the copy in each child spec is the approved draft. Use it word for word unless the engineer changes it at review. No dashes in user facing copy. Never claim things nobody has confirmed (no "thousands of drivers", no "every ride is monitored", no payout schedule).
- **Errors**: every error goes through the existing translator in `lib/network/api_exceptions.dart` (`plainServerMessage` with a screen specific fallback, or `plainErrorMessage`). No new translator.
- **Motion and UX** (per the user level UI rules): press feedback on every button, ease out on enter and ease in on exit, 150 to 250 ms, honour reduce motion. Touch targets at least 48 px. One primary button per screen, at the bottom where the thumb is.
- **Local storage**: all new flags and the draft live in the existing prefs store used by `UserRepository` (`_cacheManager.storePref` / `getPref`). Keys are listed in each child spec. The draft is cleared on sign out together with the other user data.
- **Security and privacy**: no new data goes to the server and no new permissions are added. One server change: `GET /users/driver-status` now also returns the driver's own date of birth, which only that signed in person can read. The application draft holds personal data (name, date of birth, plate number) in the phone's prefs, the same store and protection level the app already uses for the signed in user, and is deleted on a successful send and on sign out. It never holds documents or bank details. Nothing here is logged.
- **Server**: unchanged. Every server value used here already exists (see the value sourcing tables in the children).

## Build plan

No build approach is recorded for this project (no `AGENTS.md`, no scope). This plan assumes **Journey** (finish one person's path fully before the next), driver path first because drivers dropping off is the main problem. Each step is one page or one small piece and can ship alone.

1. Driver intro: build the "Drive with Drup" page into the Verify driver "no application" state; route no application to it; delete the swipe intro, the unused driver splash, their routes and the "intro seen" flag (spec 0002), satisfies **AC-1**, **AC-2**
2. Driver application steps 1 and 2 with the local draft and the single send (spec 0003, tasks 1 to 3), satisfies **AC-3**, **AC-4**, **AC-5**
3. Documents step with per row retry and Finish later (spec 0003, task 4), satisfies **AC-6**, **AC-7**
4. Payout step and the payout check on Go online (spec 0003, tasks 5 and 6), satisfies **AC-8**
5. Resume routing, the progress page states, and reapply (spec 0003, tasks 7 to 9), satisfies **AC-9**, **AC-10**, **AC-11**
6. Permission explainers, driver side: notifications after sending the application; remove the launch and sign in prompts (spec 0005, tasks 1 to 3), satisfies **AC-16**, **AC-17**, **AC-18**
7. Rider sign in welcome copy and plain words errors (spec 0004, tasks 1 and 2), satisfies **AC-12**, **AC-13**
8. Rider Getting started card (spec 0004, task 3), satisfies **AC-14**, **AC-15**
9. Permission explainers, rider side: location on first Home, notifications after first booking, the location banner (spec 0005, task 4), satisfies **AC-17**, **AC-18**

## Consequences

**Positive**:
- One driver pitch instead of two; a clear finish line that should cut drop off.
- Nobody loses typed answers; returning drivers skip what they already did.
- No backend work, so this ships with app releases only.
- Permission prompts with a reason usually get more "Allow" answers than a cold prompt at launch.

**Negative / tradeoffs**:
- "Finish your application" is worked out in the app from the document list. The server still calls these drivers pending, so the admin side and the app can describe the same driver differently until the server gets a real status.
- The "What you'll need" list is fixed in the app and can drift from the server's required list. The Documents step is the real checklist.
- The payout check before Go online is app only. An older app version, or a direct API call, can still go online without a bank account.
- The apply screen grows from one file into a small step flow; more code to keep in step with the server's application fields.

**Neutral**:
- `driver_onboard_screen.dart`, `driver_splash_screen.dart`, their routes, and the `driver_onboarding_shown` key are removed. People who saw the old intro are not affected.

## Follow-up

- [ ] Confirm the payout schedule. Copy says "Get paid straight to your bank account" with no schedule until it is confirmed.
- [ ] Consider a real "incomplete" application status in drup-api so the admin side and the app agree (removes the first negative above).
- [ ] Consider enforcing "bank account before going online" in drup-api (`canGoOnline`), so the rule holds for every client.
- [ ] Consider exposing the required document list before applying, so "What you'll need" can come from the server.
- [ ] Out of scope for now, raised in design: a lighter Complete profile step (name and email only) and entering the email code inline. Not chosen.
- [ ] No `AGENTS.md` exists. `/audit` could record the Flutter conventions and a build approach so later specs don't assume one.

## Rationale

Reasoning and options: see [rationale.md](rationale.md).
