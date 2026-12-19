# 0001. Onboarding rework: rationale

## Context

Drup is a Flutter app (iOS and Android) where one account can ride or drive. A ride can be single, shared (`shared_2`, `shared_3`) or a package delivery. The backend lives in a separate repository (drup-api) and is not part of this change.

**How it works today (read from the code on 2026-12-19).** A rider signs in with a phone number (or Google), enters an OTP, fills Complete profile if email or phone is not verified, and lands on Home with no guidance. The phone's notification prompt fires at launch (`splash_screen.dart`) and again whenever a push token is fetched at sign in (`ApiService.getFcmToken` calls `requestNotificationPermission`). Location is asked cold by `LocationService.getCurrentLocation` when Home loads; drivers already get a location explainer sheet before Go online.

A rider becomes a driver from the drawer's "Driver Mode" button. With no application, they see a three page swipe intro ("Start Earning", "Safe & Secure", "Get Started"), shown once, then the Verify driver page, which repeats a benefits pitch ("Flexible Schedule", "Weekly Payouts", "Safety First") above "Apply Now". The apply form asks for name, date of birth and vehicle details in one long screen and sends them in one request (`applyAsDriver`, or `updateApplication` for a reapply). Only after that request does the app get the driver token that the document endpoints need, so documents can only be uploaded afterwards, from the progress page. Bank details live only in the driver account page. The progress page says "Application Submitted" straight after the form, even with no documents.

**The problems the engineer named**: drivers drop off before finishing, and new riders feel lost. Contributing causes: the driver pitch is said twice; the "submitted" label tells drivers they are done when they are not; documents and bank details are scattered across other pages; anything typed and not sent is lost; riders get no hint after sign in; permission prompts appear with no reason.

**Constraints**: no server change in this round; the send order is fixed by the API (form first, then documents and bank); the app has no `design.md` and only small icons as assets; there is no recorded build approach.

## Options considered

### Option 1: Copy and visual refresh only

Keep every screen and route, rewrite the words and restyle the pages.

**Pros**:
- Smallest change, lowest risk.
- No new state to manage.

**Cons**:
- Leaves the causes of drop off in place: the double pitch, the false "submitted", the scattered documents and bank steps, the lost draft.
- Does nothing for riders after sign in.

### Option 2: Rework in place, page by page (chosen)

Merge the pitches into one page, turn the apply form into a four step flow inside the existing route set, derive "Finish your application" and the resume point from server data the app already fetches, keep a local draft, add rider help and permission explainers. No server change.

**Pros**:
- Targets each named cause directly.
- Ships with app releases only; each page can ship alone.
- Reuses existing screens, endpoints, translator and theme.

**Cons**:
- Some rules live only in the app (incomplete status, payout before Go online), so the server and admin side can disagree.
- More app state (draft, resume logic) to keep correct.

### Option 3: Rework with server changes

Same app rework, plus an "incomplete" status, a required document list before applying, and a bank check in `canGoOnline`, all in drup-api.

**Pros**:
- One source of truth for status and rules across app and admin.
- No fixed lists in the app.

**Cons**:
- Needs coordinated releases across two repositories and a server deploy; slower to ship.
- The engineer chose app only for this round.

### Option 4: Full guided tour for riders and drivers

Swipe intros before sign in for riders, coach marks over Home, plus the driver rework.

**Pros**:
- Explains every feature up front.

**Cons**:
- Puts screens between a rider and their first ride; most people skip tours, and ride apps conventionally go straight to sign in.
- More screens to keep in step with the product.

## Rationale

The engineer named two outcomes: fewer drivers dropping off, and riders who don't feel lost. Option 1 changes words but leaves the mechanics that cause drop off, so it cannot meet the first outcome. Option 4 adds friction exactly where riders are least patient, before the first ride, which works against the second.

Option 2 fixes each cause where it happens: one pitch, one task per screen with a visible finish line, a resume point so nothing is redone, an honest "Finish your application" state, and help that appears on Home without blocking it. Every value it needs already comes from an existing endpoint (`getDriverApplicationStatus`, `getDocuments`, `getBankAccount`, the booking calls), so it ships without touching drup-api.

Option 3 is the better long term shape, and its server pieces are listed as follow ups. They are not required to fix the problem now, and the app side logic is written so the server status can replace the derived one later without changing the screens.

The driver path goes first in the build plan because drop off is the larger, measurable loss; the rider pieces are smaller and independent.
