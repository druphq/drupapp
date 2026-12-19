# 0003. Driver application: four steps that resume

## Summary

The driver application becomes four short screens: About you, Vehicle, Documents, Payout. The first two are sent together at the end of Vehicle, because that is how the server takes them; typed answers are kept on the phone until then. Documents need every required item before moving on, with a "Finish later" exit. Payout can be skipped, but a driver with no bank account can't go online until they add one. Coming back lands on the first unfinished step, and the progress page tells the truth about what is left.

## Requirements

- **AC-3**: The application is four screens in order, About you, Vehicle, Documents, Payout, with a progress bar showing "Step N of 4". Payout is labelled optional.
- **AC-4**: About you and Vehicle answers are sent together in one request when the person taps "Send application" on the Vehicle step. Documents and Payout cannot open before that request succeeds.
- **AC-5**: Answers typed on About you and Vehicle survive leaving the app, a crash, or a failed send, and are cleared after a successful send or on sign out.
- **AC-6**: On the Documents step, the list comes from the server, and "Continue" unlocks only once every required document is uploaded. "Finish later" saves and leaves.
- **AC-7**: A failed document upload shows "Didn't upload" with "Retry" on that row only; other rows keep their state.
- **AC-8**: The Payout step can be skipped with "Skip for now". A driver with no bank account who taps Go online is asked to add payout details first, and is not put online.
- **AC-9**: A driver coming back lands on the first unfinished step (About you or Vehicle if nothing was sent, Documents if a required document is missing), otherwise on the progress page.
- **AC-10**: An application that was sent but still misses required documents shows "Finish your application" with what is left and a "Continue" button, never "Application sent".
- **AC-11**: A rejected driver sees the reason, and "Update and reapply" opens the Documents step if any document was rejected, otherwise About you, with all answers prefilled.

## Design

### Flow and routes

`apply_driver_screen.dart` becomes the host of the step flow (one route, `applyDriverRoute`, with an optional starting step argument: `about`, `vehicle`, `documents`, `payout`). Inside it, one `PageView` (swipe disabled) or an indexed body switches between four step widgets. The Documents and Payout steps reuse the logic of `documents_screen.dart` and `bank_detail_screen.dart` by moving their bodies into widgets both places use; the standalone pages stay for the driver account.

Common frame for every step: back arrow top left (step 1: close the flow; later steps: previous step), the progress bar with "Step N of 4" (step 4 reads "Step 4 of 4 · Optional"), a heading, the content, and one primary button fixed at the bottom. Moving between steps slides 24 px with a fade, 220 ms ease out (instant when reduce motion is on).

### Step 1: About you

- Heading: **About you**
- Line: **This should match your driver's licence.**
- Fields: First name, Last name, Date of birth (the existing date picker).
- Prefill: from the signed in user (first and last name) or, for a reapply, from `applicationStatus['driverProfile']`, exactly as `_prefillFromProfile` does today. A local draft, if present, wins over both.
- Date of birth on a reapply comes from `applicationStatus['driverProfile']['dateOfBirth']`, the `drivers.dateOfBirth` value saved with the first application. `GET /users/driver-status` must return it (drup-api change, build task 10). It arrives as an ISO date at midnight UTC; show its UTC year, month and day. If it is missing, the field stays empty and the person picks it again.
- Button: **Next** (validates this step only; nothing is sent).
- Validation: on Next and when leaving a field, never while typing; an error clears as soon as the person edits. Messages: "Enter your first name", "Enter your last name", "Choose your date of birth".

### Step 2: Vehicle

- Heading: **Your vehicle**
- Line: **Tell us about the car or motorcycle you'll drive.**
- Fields: Type (Sedan, SUV, Van, Luxury, Motorcycle, as today), Make (hint "e.g. Toyota"), Model ("e.g. Corolla"), Year (existing year picker), Colour ("e.g. White"), Plate number ("e.g. ABC 123 XY").
- Normalising (forgiving input): trim all fields; plate number in capitals with spaces and dashes removed before sending.
- Button: **Send application**. On tap: `applyAsDriver(firstName, lastName, dateOfBirth, vehicle)`, or `updateApplication(...)` when `applicationStatus['hasApplication'] == true` (reapply), as the current form decides. The notifier already switches role to driver on success.
- While sending: the button shows a spinner and is disabled.
- On success: clear the draft, show the notification explainer for drivers (spec 0005), then open Documents.
- On failure: stay on the step, keep every answer (the draft stays), show the error above the button in plain words with **Try again**. Fallback text: "We couldn't send your application. Check your connection and try again."

### Step 3: Documents

- Heading: **Your documents**
- Line: **Take a clear photo of each one, or choose it from your gallery.**
- List: `getDocuments` (the server's list with `required`, `uploaded`, `status`). Required documents first, then any optional ones under "Optional".
- Each row: name, status chip (Not uploaded, Uploading, Uploaded, Approved, Rejected), and a button: **Add** (or **Replace** once uploaded). Add opens the existing camera or gallery picker.
- Upload failure: only that row shows "Didn't upload" in the error colour with **Retry**. Other rows are untouched.
- Counter above the list: "**2 of 5** required documents added".
- Primary button: **Continue**, enabled only when every required document is uploaded or approved.
- Secondary text button: **Finish later**. Goes to the progress page (Verify driver), which then shows "Finish your application".

### Step 4: Payout (optional)

- Heading: **Where should we pay you?**
- Line: **Add the bank account your earnings should go to. You can do this later, but you'll need it before you go online.**
- Fields and logic: the existing bank detail form (bank search, 10 digit account number, account name check through `verifyBankAccount`, save through `updateBankAccount`). Account number: digits only, spaces stripped.
- Primary button: **Save and finish**. Secondary: **Skip for now**.
- Both go to the progress page.

### Progress page (Verify driver), by state

The state is worked out in this order (first match wins):

| State | Condition | What shows |
|---|---|---|
| No application | status null | Drive with Drup page (spec 0002) |
| Rejected | status `rejected` | Today's rejected view, with button renamed **Update and reapply** and routed per AC-11 |
| Approved, not yet seen | status `approved` or `active`, and `getDriverApprovalSeen` false | Today's approval view, unchanged |
| Needs documents | application exists, and any required document in `getDocuments` is not uploaded | **Finish your application** (below) |
| Under review | any other application status that today shows the progress timeline (`pending`, `pending_verification`, `under_review`) | **We're reviewing your application** (below) |
| Other | `expired`, `suspended`, `deactivated`, `banned` | Unchanged from today |

**Finish your application**:
- Heading: **Finish your application**
- Line: **You're almost there. Add these so we can start checking:**
- List of the missing required documents by name.
- Button: **Continue** (opens the Documents step).

**We're reviewing your application**:
- Heading: **We're reviewing your application**
- Line: **We'll let you know as soon as it's done.**
- Timeline: **Application sent** (done), **Documents checked** (in progress), **Approved** (to do).
- If `bankAccount` is null: a row **Add payout details** with the line "Needed before you go online" and a chevron, opening the Payout step.
- Keep today's "Upload documents" and "Vehicle info" shortcuts.

### Resume rule (AC-9)

When Verify driver or the apply flow opens without an explicit step:
1. No application, and the draft has a complete About you: open Vehicle. No application otherwise: the Drive with Drup page shows; "Start application" opens About you (or Vehicle if the draft has About you complete).
2. Application exists, and a required document is missing: the page shows "Finish your application"; Continue opens Documents.
3. Otherwise: the progress page. Payout is never forced on resume; it shows as the "Add payout details" row.

### Reapply rule (AC-11)

"Update and reapply" opens the flow at Documents if `applicationStatus['rejectedDocuments']` is not empty, otherwise at About you. The rejection reason (`applicationStatus['rejectionReason']`, else `driverProfile['rejectionReason']`) shows at the top of that step in a tinted box: "**Why it wasn't approved:** <reason>". All fields are prefilled. Sending uses `updateApplication`.

### Payout check before going online (AC-8)

In `driver_home_screen.dart` `_toggleOnline`, when going online (the `isOnline == false` path), before the location check: `fetchBankAccount`; if `bankAccount` is still null, show a bottom sheet and stop.
- Sheet title: **Add payout details first**
- Line: **We need your bank account before you go online, so we can pay you.**
- Primary: **Add bank account** (opens `bankDetailRoute`). Secondary: **Not now**.
If the fetch itself fails (no connection), do not block: carry on with the current flow (the server's own `canGoOnline` still applies).

### Local storage

| Key | Holds | Cleared |
|---|---|---|
| `driver_application_draft` | JSON of first name, last name, date of birth, vehicle type, make, model, year, colour, plate, plus `aboutComplete: bool` | after a successful send; on sign out |

Write the draft on every field change, debounced 300 ms.

### Value sourcing

| Action | Value | Source |
|---|---|---|
| Prefill About you and Vehicle | names, date of birth, vehicle fields | local draft, else `applicationStatus['driverProfile']` (reapply: `firstName`, `lastName`, `dateOfBirth`, `vehicle`), else signed in user (names) |
| Reapply date of birth | date | `driverProfile.dateOfBirth` in `GET /users/driver-status`, read from `drivers.dateOfBirth` (added in drup-api `getDriverApplicationStatus`) |
| Send application | which call | `applicationStatus['hasApplication']`: true means `updateApplication`, false means `applyAsDriver` |
| Documents list, required, uploaded, status | per document | `getDocuments` → `DriverDocument.required`, `.uploaded`, `.status` |
| "N of M required" | counts | derived from the `getDocuments` list |
| Continue enabled | all required uploaded | derived: every `required` document has `uploaded` true or `isApproved` |
| Progress page state | which view | `applicationStatus['status']` + `getDocuments` + `getDriverApprovalSeen`, in the table order above |
| "Add payout details" row, Go online check | bank account exists | `driverNotifierProvider.bankAccount` after `fetchBankAccount` (null means none) |
| Reapply start step | documents or about | `applicationStatus['rejectedDocuments']` empty or not |
| Rejection reason | text | `applicationStatus['rejectionReason']`, else `driverProfile['rejectionReason']` |
| Error text | words | `plainServerMessage(raw, fallback)` with the fallbacks in this spec |

### Key invariants

- Documents and Payout never open before a successful send (no driver token before it).
- Only one send in flight; the button is disabled while sending.
- The draft never holds documents or bank details.
- The progress page never shows "Application sent" as done while a required document is missing.

## Build plan

1. Turn `apply_driver_screen.dart` into the step host with the frame, progress bar and step argument, satisfies **AC-3**
2. About you and Vehicle steps with the copy, validation and normalising above; single send at the end of Vehicle, satisfies **AC-3**, **AC-4**
3. Local draft: save on change, restore on open, clear on send and sign out, satisfies **AC-5**
4. Documents step: extract the documents body into a shared widget, add the counter, per row retry, Continue rule and Finish later, satisfies **AC-6**, **AC-7**
5. Payout step: extract the bank form into a shared widget, add Save and finish and Skip for now, satisfies **AC-8**
6. Payout check in `_toggleOnline` with the sheet, satisfies **AC-8**
7. Progress page states in `verify_driver_screen.dart`, including Finish your application and the payout row, satisfies **AC-10**
8. Resume rule on opening Verify driver and the apply flow, satisfies **AC-9**
9. Reapply routing and the reason box, satisfies **AC-11**
10. drup-api: `getDriverApplicationStatus` in `src/services/user.service.js` adds `dateOfBirth: driver.dateOfBirth` to `driverProfile`; the app already reads it, satisfies **AC-11**

**Critical test scenarios**:
- Happy path: About you, Vehicle, send, upload all required, add bank, land on "We're reviewing", verifies **AC-3**, **AC-4**, **AC-6**, **AC-8**
- Kill the app on Vehicle after typing; reopen: answers are there, verifies **AC-5**, **AC-9**
- Send fails (airplane mode): stay on Vehicle, answers kept, plain error, Try again works, verifies **AC-4**, **AC-5**
- One upload fails: only that row shows Retry, verifies **AC-7**
- Finish later with 2 of 5 documents: progress page shows Finish your application listing 3, verifies **AC-6**, **AC-10**
- Approved driver with no bank account taps Go online: sheet shows, not online, verifies **AC-8**
- Rejected with rejected documents: Update and reapply opens Documents with the reason; without: opens About you, verifies **AC-11**
- Reapply with no local draft (fresh install): About you shows the date of birth from the first application, same day as entered, verifies **AC-11**

## Rationale (short)

One task per screen with a visible finish line is the most direct fix for drop off. The first two steps must send together because the server takes them in one call, so the draft is what keeps the split from losing answers. "Finish your application" is derived from the document list the app already fetches, which fixes the false "submitted" without a server change. Payout is skippable to avoid a hard stop at the end, and the Go online check makes sure it is never forgotten. Runner up was a checklist hub; it gives more freedom but no clear next step, which is the opposite of what drop off needs.
