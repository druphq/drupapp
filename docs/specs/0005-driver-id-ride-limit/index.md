# 0005. Five free rides until a driver's BVN or NIN is approved

**Date**: 2026-12-20 (updated 2027-01-02: review visibility, AC-11 to AC-17)
**Status**: In Progress

## Summary

New drivers can finish 5 rides before they must add their BVN or NIN (Nigeria's bank and national identity numbers) and have an admin approve it. After the 5th completed ride, they stop getting ride requests until an admin approves the number and a photo of the matching ID. The numbers are stored encrypted, shown only as the last 4 digits, and every time an admin reveals one it is logged. Drivers already past 5 rides on launch day get 14 days to submit.

**Update 2027-01-02.** The first build only listed waiting submissions, so a reviewed one vanished from the back office and nothing told an admin a new one had arrived. This update keeps every submission visible (Waiting, Approved and Not approved tabs with search, plus an identity card on each driver's page) and tells admins when one is waiting (a sidebar count, a dashboard card, an email per submission and a daily summary, each email switchable in Config).

## Requirements

**User stories**:
- As Drup, I want every driver who does more than a handful of trips to have a checked identity, so riders are safer and bad actors can be traced.
- As a new driver, I want to start earning right away and verify my identity soon after, so signing up stays quick.
- As an admin, I want to check a driver's BVN or NIN against an ID photo and approve or reject it, so only real identities lift the limit.

**Acceptance criteria**:
- **AC-1**: A driver whose identity is not `approved` gets ride requests and can accept rides while their completed ride count is below the limit (admin setting `driver_unverified_ride_limit`, default 5).
- **AC-2**: Once an unapproved driver's completed ride count reaches the limit (and any grace period has ended), they get no new ride requests (no push, no socket `ride:new`, nothing in their nearby requests list), and accepting any ride returns 403 with code `identity_required` and the message "Add your BVN or NIN to keep taking rides. You've used your 5 free rides." Rides they had already accepted, including scheduled ones, can still be started and finished. They can stay online.
- **AC-3**: A driver can submit an ID type (`bvn` or `nin`), an 11 digit number, and a photo of the matching document from a new "BVN or NIN" item in the Documents checklist. The number is checked for 11 digits, accepting spaces or dashes, which are removed. Submitting sets the status to `pending`. A driver can't submit while `pending` or `approved`.
- **AC-4**: The driver home shows a banner while the identity is not `approved`: "2 of 5 free rides used. Add your BVN or NIN." (counts from the real numbers), "Your BVN or NIN is being checked." while `pending`, "Your BVN or NIN was not approved: <reason>. Fix it and send again." when `rejected`, and the grace end date for drivers in a grace period. Tapping it opens the form (except while `pending`). The banner is gone once `approved`.
- **AC-5**: In the back office, an admin sees a list of pending identities, oldest first. Each shows the driver, the ID type, the last 4 digits, and the photo. An admin can tap Reveal to see the full number, Approve, or Reject with a required reason. Approving lifts the limit at once; rejecting lets the driver submit again.
- **AC-6**: Every reveal, approve, and reject writes an audit log entry with the admin, the driver, the action, and the time. The full number is never written to logs, audit entries, API responses other than the reveal response, or push messages.
- **AC-7**: The number is stored encrypted (AES-256-GCM). API responses to the driver app and admin lists carry only `last4`. The ID photo is stored privately and only admins can open it, through a short lived link.
- **AC-8**: Drivers with `completedRides` at or above the limit and no approved identity on launch day get `identityGraceUntil` = launch + 14 days. Until then they work normally with the grace banner; after it, AC-2 applies.
- **AC-9**: Pushes go out once each: "Approved: you can keep taking rides." on approve; "Your BVN or NIN was not approved: <reason>" on reject; "1 free ride left. Add your BVN or NIN to keep driving." after the completed ride that leaves one ride; "You've used your 5 free rides. Add your BVN or NIN to keep taking rides." after the ride that reaches the limit; "3 days left to add your BVN or NIN." 3 days before a grace period ends. None go to approved drivers.
- **AC-10**: Changing `driver_unverified_ride_limit` in the back office takes effect on the next request check with no release. The pushes and banner use the current value.

*Added 2027-01-02 (review visibility):*

- **AC-11**: The ID checks page has three tabs, Waiting, Approved and Not approved, each with its count. Waiting lists oldest submission first; Approved and Not approved list the most recently reviewed first and show when and by whom (admin name) each was reviewed, and the reason for Not approved. A reviewed submission never disappears from the back office.
- **AC-12**: Each tab has a search box that finds drivers by name or phone. Phone search accepts any format (`0803 123 4567`, `+2348031234567`, `803-123-4567`) and matches the same driver. Search runs when the person stops typing for 300 ms or presses Enter, and keeps the current tab.
- **AC-13**: Opening a row in any tab shows the review dialog with the ID photo and Reveal. Approve and Reject appear only for Waiting. Reveal works for every status and is audited as in AC-6.
- **AC-14**: Each driver's detail page shows an "Identity (BVN or NIN)" card: status (Not added, Waiting, Approved, Not approved), BVN or NIN, ••••last 4, a View photo link, submitted date, reviewed date and reviewer name, the reject reason when Not approved, free rides used out of the current limit, and the grace end date while one applies. While Waiting it has a Review button that opens the same dialog; reviewing there updates the card, the tabs and the count at once. Only admins with `drivers.documents` see the card; other admins with `drivers.view` see the driver page without it.
- **AC-15**: The sidebar "ID checks" item shows a count of Waiting submissions when above 0 (hidden at 0, "99+" above 99), and the Dashboard shows an "ID checks waiting" card beside "Pending driver approvals" that opens the Waiting tab. Both refresh every 60 seconds and right after any approve or reject. Admins without `drivers.documents` see neither.
- **AC-16**: When a driver submits (status becomes `pending`), every active admin whose role has `drivers.documents` gets one email: subject "New BVN or NIN to check", body with the driver's name, whether it is a BVN or NIN, and a button linking to the Waiting tab. It never carries the number, last 4 digits, phone, or photo. A failed email is logged and never fails or slows the driver's submission. Controlled by the Config switch `identity_alert_email_each` (default on).
- **AC-17**: Every day at 09:00 Lagos time, if one or more submissions are waiting, the same admins get one summary email: subject "BVN or NIN checks waiting", body with the count, how long the oldest has waited (for example "3 days"), and a link to the Waiting tab, with the same privacy rule as AC-16. No email on days with nothing waiting. Controlled by the Config switch `identity_alert_email_daily` (default on). A switch turned off takes effect on the next send with no release.

## Decision

**Chosen option**: Option 2: An identity record on the driver, checked by an admin, enforced in one server check.

Add an `identity` sub document to `Driver`, an admin review queue in drup-admin, and one function `rideLimitState(driver, limit, now)` in drup-api that every ride request and accept path calls. The limit is a system setting. Numbers are encrypted with a key from the environment.

## Feature design

**Data model sketch** (confirmed):

| Where | Field | Type | Notes |
|---|---|---|---|
| `Driver.identity` (new sub document) | `idType` | `'bvn' \| 'nin'` | Required once submitted |
| | `numberEncrypted` | string | AES-256-GCM: `iv:authTag:ciphertext`, base64 |
| | `last4` | string | For masked display |
| | `photo` | `{ url, publicId }` | Private upload |
| | `status` | `none \| pending \| approved \| rejected` | Default `none`, indexed with `submittedAt` for the review queue |
| | `rejectionReason` | string, nullable | Required when `rejected` |
| | `submittedAt`, `reviewedAt` | Date, nullable | |
| | `reviewedBy` | ObjectId, nullable | References `Admin` |
| `Driver` | `identityGraceUntil` | Date, nullable | Set by the launch migration |
| `Driver.identityNotices` | `oneLeftAt`, `blockedAt`, `graceReminderAt` | Date, nullable | So each push goes once |
| `SystemConfig` (existing) | `driver_unverified_ride_limit` | number, default 5, min 1, max 50, category `drivers` | Seeded like `max_scheduled_bookings` |
| `AuditLog` (existing) | actions `identity.reveal`, `identity.approve`, `identity.reject` | | Who, which driver, when; no number |

One identity per driver. A new submission after a rejection replaces the old one. Rides are counted from the existing `Driver.stats.completedRides`.

**State transitions** (`identity.status`):
`none → pending` (driver submits) · `pending → approved` (admin) · `pending → rejected` (admin, with reason) · `rejected → pending` (driver submits again). `approved` is final for this feature; an admin who needs to undo it uses the existing driver suspend tools.

**The limit check**:
```
rideLimitState(driver, limit, now):
  if driver.identity.status == 'approved'          → { blocked: false }
  if driver.identityGraceUntil && now < graceUntil → { blocked: false, grace: true }
  used = driver.stats.completedRides
  → { blocked: used >= limit, used, limit, left: max(limit - used, 0) }
```
Called in: `acceptRide` (and any other accept path, such as accepting a scheduled ride or joining a shared trip as driver), `notifyNearbyDrivers` and the scheduled ride job (skip blocked drivers before pushing or emitting), and the driver nearby requests endpoint (return an empty list with `identityRequired: true`). Not called when starting or finishing a ride already accepted.

**API surface**:

| Endpoint | Method | Key inputs | Key outputs | Auth | Key errors |
|---|---|---|---|---|---|
| `/api/v1/drivers/identity` | GET | none | `status, idType, last4, rejectionReason, submittedAt, used, limit, left, graceUntil` | driver | none |
| `/api/v1/drivers/identity` | POST (multipart) | `idType: bvn\|nin` (req), `number: string` (req), `photo: image` (req, max 10 MB, jpg/png/heic) | same as GET | driver | 400 bad number or type, 409 `identity_pending` or `identity_approved`, 413 photo too large |
| `/api/v1/admin/drivers/identities` | GET | `status` (default `pending`), `page`, `limit` (default 20) | `items[{ driverId, name, phone, idType, last4, submittedAt, photoUrl }]`, `total` | admin with drivers permission | 403 |
| `/api/v1/admin/drivers/:driverId/identity/reveal` | POST | none | `number` (full) | admin with drivers permission | 404 no identity; writes `identity.reveal` |
| `/api/v1/admin/drivers/:driverId/identity` | PATCH | `action: approve\|reject` (req), `reason: string` (req for reject, 3 to 300 chars) | updated identity (masked) | admin with drivers permission | 400 missing reason, 409 not pending; writes `identity.approve` or `identity.reject` |
| Accept paths (existing) | | | | driver | new 403 `identity_required` with `data { used, limit }` |

`photoUrl` is a signed link that expires in 10 minutes.

**API changes for review visibility** (added 2027-01-02):

| Endpoint | Method | Change | Key outputs | Auth | Key errors |
|---|---|---|---|---|---|
| `/api/v1/admin/drivers/identities` | GET | New optional `q` (name or phone, 2 to 60 chars; see Search rule). Sort changes from one fixed order to: `pending` by `submittedAt` ascending; `approved` and `rejected` by `reviewedAt` descending (new index below) | items gain `reviewedAt`, `reviewedByName` | `drivers.documents` | 400 bad status |
| `/api/v1/admin/drivers/identities/counts` | GET | New | `{ pending, approved, rejected }` | `drivers.documents` | 403 |
| `/api/v1/admin/drivers/:driverId` | GET | Adds an explicit masked `identity` field only when the caller has `drivers.documents`; omitted otherwise. Built field by field in the existing whitelist response: never spread `driver.identity`, never select `+identity.numberEncrypted` here. A driver who never submitted gets `identity: { status: 'none' }` with every other field null | `identity { status, idType, last4, photoUrl, submittedAt, reviewedAt, reviewedByName, rejectionReason, used, limit, graceUntil }` (masked, never the number; `photoUrl` is a fresh 10 minute signed link from `identityPhotoLink` on every GET) | `drivers.view` | unchanged |
| `/api/v1/admin/dashboard/stats` (existing) | GET | Adds `pendingIdentityChecks` only when the caller has `drivers.documents` (kept for API consumers; the dashboard card reads the shared counts query instead, see design notes) | number | `dashboard.view` | unchanged |
| `/:driverId/identity/reveal` (existing) | POST | No change: already works for any status with a stored number | | | |

Register `/identities/counts` right after `/identities`, before the `/:driverId` route, so it is not read as a driver id.

**Who is asking**: `getDriverDetail` and `getDashboardStats` take no caller today. Export one shared `hasPermission(admin, key)` from `src/admin/middleware/permission.middleware.js` (built on the existing private `getAdminPermissions`, so a `legacyRole: 'super_admin'` admin gets every permission as now), and pass `req.user` from both controllers into the services, which call `hasPermission(admin, 'drivers.documents')`.

**New index**: `Driver` gets `{ 'identity.status': 1, 'identity.reviewedAt': -1 }` for the Approved and Not approved tabs.

**Search rule** (`q`, trimmed): the UI sends nothing for fewer than 2 characters. If `q` is at least 4 characters and only digits, spaces, dashes, brackets or a leading `+`, it is a phone search: normalise with the existing `formatPhoneNumber` from `src/utils/helpers.js`, take the digits after the country code, and match them as an escaped regex anchored to the end of `Driver.phone` (no index; the identity lists are small). Otherwise it is a name search: split on spaces; one word matches `firstName` or `lastName` (case insensitive, regex escaped, anchored at the start); two or more words match first word on `firstName` and the rest on `lastName`, or the reverse, through `$or`. A mix like "ada 0803" is a name search. The list returns `total` for the search; the tab counts stay unfiltered totals, and the page shows "N results" under the search box while a search is active.

**New settings** (`SystemConfig`, category `drivers`, boolean, seeded like the ride limit, read fresh through the config cache):

| Key | Label in Config | Default |
|---|---|---|
| `identity_alert_email_each` | Email each new ID check | `true` |
| `identity_alert_email_daily` | Daily ID check summary | `true` |

**Alert recipients**: looked up at send time. Find the `AdminRole` ids whose `permissions` include `drivers.documents`, then `Admin.find({ status: 'active', $or: [{ role: { $in: roleIds } }, { legacyRole: 'super_admin' }] })`, so old super admins with no role record are included. Pending, suspended and deactivated admins get nothing. One email per admin, no CC list.

**Sending**: the per submission email is sent after the `pending` write succeeds, without awaiting it in the request (fire and forget with its own catch and a log line naming the driver id, never the number). Recipients are sent to in parallel with `Promise.allSettled`, and the nodemailer transport gets connection and send timeouts (10 seconds each), so a slow mail server never stalls anything. The daily summary claims the day before sending: a `findOneAndUpdate` on a `SystemConfig` style record `identity_digest_last_sent` that only succeeds when its stored Lagos date is not today, so with several API instances exactly one sends. The daily summary is a `node-cron` task in `server.js` at `0 9 * * *` with timezone `Africa/Lagos`, pushed to `cronTasks` like the other jobs. Both reuse `email.service.js` (`sendEmail`) with two new templates, `sendIdentityCheckEmail` and `sendIdentityDigestEmail`. Both greet the admin by first name ("Hi Ada,"), put the driver's name in the body only (never the subject), and end with a button "Open ID checks". The link is `${config.urls.admin}/drivers/identities` (the existing `ADMIN_URL`).

**Value sourcing**:

| Action | Value | Source |
|---|---|---|
| Limit check | the limit | `SystemConfig` `driver_unverified_ride_limit` via the existing system config reader (cached as other settings are) |
| Limit check | rides used | `Driver.stats.completedRides` (already incremented on completion) |
| Limit check | approved | `Driver.identity.status` |
| Limit check | grace | `Driver.identityGraceUntil` vs server time |
| Launch grace | who gets it | migration: drivers with `completedRides >= current limit` and identity not `approved` |
| Launch grace | end date | migration run time + 14 days |
| Banner | "2 of 5", left | `GET /drivers/identity` `used`, `limit` |
| Banner | reason | `identity.rejectionReason` |
| "1 left" push | when | after `completedRides` increments, if not approved, no grace, `limit - used == 1`, `identityNotices.oneLeftAt` empty |
| "Used up" push | when | same point, `used == limit`, `identityNotices.blockedAt` empty |
| Grace reminder push | when | daily job at 09:00 Lagos: `identityGraceUntil` within 3 days, `graceReminderAt` empty, not approved |
| Admin reveal | number | decrypt `numberEncrypted` with `IDENTITY_ENCRYPTION_KEY` |
| Masked number | last 4 | `identity.last4` |
| Photo for admin | link | signed URL from `identity.photo.publicId`, 10 minute expiry |
| Tab counts, sidebar badge | pending, approved, rejected | `countDocuments` on `identity.status` (covered by the existing `{identity.status, identity.submittedAt}` index) via `/identities/counts` |
| Dashboard card | waiting count | `pendingIdentityChecks` = count of `identity.status: pending` in the dashboard stats |
| Reviewed rows, driver card | reviewed when | `identity.reviewedAt` |
| Reviewed rows, driver card | reviewer name | `identity.reviewedBy` populated from `Admin` first and last name; "A removed admin" when `reviewedBy` is null or the admin no longer exists; suspended admins still show their name |
| Search | name match | case insensitive, regex escaped match on `firstName`, `lastName`, or both joined |
| Search | phone match | `q` with spaces, dashes, brackets removed; a leading `0`, `234` or `+234` dropped; then matched against the end of `Driver.phone` (the last 10 digits) |
| Driver card | free rides used, limit, grace | same as `GET /drivers/identity`: `stats.completedRides`, `getRideLimit()`, `identityGraceUntil` when in the future. The card hides the free rides line once Approved |
| Emails | who | active admins whose role has `drivers.documents`, at send time |
| Emails | on or off | `identity_alert_email_each`, `identity_alert_email_daily` via the config cache |
| Daily email | count, oldest wait | count of `pending`; now minus the oldest `identity.submittedAt`, rounded down: "less than an hour", "1 hour", "N hours" under a day, then "1 day", "N days" |
| Emails | link | `config.urls.admin` (`ADMIN_URL`) + `/drivers/identities` |

**Key invariants**:
- A blocked driver is never offered a ride and can never accept one; rides accepted before the block can always be finished.
- The full number exists in plain form only in memory during submit and reveal; never in logs, audit entries, push text, or normal responses.
- `rejectionReason` is set if and only if `status` is `rejected`.
- Each notice push is sent at most once per driver (guarded by its `identityNotices` date).

**Security model**:
- Drivers read and submit only their own identity. They never get the number back, only `last4`.
- Only admins with the existing drivers permission can list, reveal, approve, or reject. Each reveal, approve, and reject is audited.
- Compliance: BVN and NIN are sensitive personal data under the Nigeria Data Protection Act. Collected for driver identity checks only, encrypted at rest, minimal display, access logged. The driver terms and privacy policy should say this.
- Photo uploads: private storage (not a public URL), image types only, 10 MB cap, rate limit submit to 5 per hour per driver.
- Review visibility (2027-01-02): the tabs, counts, driver card and dashboard count need `drivers.documents`; the server leaves the `identity` block and `pendingIdentityChecks` out of responses for anyone without it, rather than only hiding them in the UI. Alert emails carry no number, no last 4, no phone and no photo, because inboxes sit outside the audited dashboard.

**Configuration required**:
- `IDENTITY_ENCRYPTION_KEY`: 32 byte key, base64, for AES-256-GCM (drup-api). Losing it makes stored numbers unreadable; keep it in the secrets store with a backup.

**App design notes** (UI):
- Documents checklist: new item "BVN or NIN" with its status chip (Not added, Checking, Approved, Not approved).
- Form: a choice of BVN or NIN, an 11 digit number field (number keyboard, spaces allowed), a photo picker (camera or gallery) with the hint "A photo of your NIN slip, national ID card, or a bank document showing your BVN", and Send. Errors in plain words on submit, not while typing.
- Driver home banner above the map's bottom sheet, 48 px tall tap target, with the copy in AC-4.
- At the limit, any accept attempt shows the AC-2 message with a "Add BVN or NIN" button.

**Admin design notes for review visibility** (drup-admin):
- Tabs use MUI `Tabs` above the existing `DataTable`, labels "Waiting (3)", "Approved (12)", "Not approved (1)"; the chosen tab lives in the URL (`?tab=approved`) so a link and the back button keep it; the search text stays in page state only, so names and phone numbers never land in browser history or access logs.
- Reviewed tabs add columns "Reviewed" (relative time, exact date on hover) and "By"; Not approved adds "Reason" (one line, full text in the dialog).
- Empty states per tab: "No ID checks waiting" / "No approved IDs yet" / "No rejected IDs"; a search with no match says "No driver matches that name or phone."
- The driver card reuses the layout of the Documents card on `DriverDetailPage`; the Review button is the one primary action in the card.
- The sidebar badge, the tab counts and the dashboard card all read one query, `["admin","drivers","identities","counts"]` from `/identities/counts`, refetched every 60 seconds, so only one count request runs per open tab. Approve or reject (from the ID checks page or the driver page) invalidates `["admin","drivers","identities"]` (lists and counts), the driver list and that driver's detail query, and the dashboard stats query, so every screen agrees at once.
- Config page: the two new settings must render as toggles under the Drivers group with the labels in New settings; check the Config page handles `boolean` settings in `drivers` and add the label entries where the page expects them.
- Errors come through the existing plain error translation; a failed count shows no badge rather than a wrong number.

**Critical test scenarios**:
- Happy path: a driver completes 5 rides, gets the pushes at 4 and 5, stops getting requests, submits, an admin approves, and requests come back at once, verifies **AC-1**, **AC-2**, **AC-3**, **AC-5**, **AC-9**.
- Already accepted: a blocked driver can still start and finish a scheduled ride accepted earlier, verifies **AC-2**.
- Race: a driver on their 5th ride accepts a 6th request at the same moment the 5th completes; the accept is checked against the count at accept time, and if it wins it may finish (at most one ride over), verifies **AC-2**.
- Grace: a driver with 40 rides on launch day keeps working for 14 days, gets the reminder at day 11, then is blocked, verifies **AC-8**, **AC-9**.
- Privacy: no response, log line, or audit entry contains the full number except the reveal response, verifies **AC-6**, **AC-7**.
- Permission: a driver calling the admin endpoints, or reading another driver's identity, gets 403, verifies **AC-5**, **AC-7**.
- Setting: an admin changes the limit to 10; a blocked driver with 7 rides gets requests again, verifies **AC-10**.
- Review visibility: approve a waiting submission; it leaves Waiting, appears at the top of Approved with your name and time, the badge drops by one, and the driver page card reads Approved, verifies **AC-11**, **AC-14**, **AC-15**.
- Search: the same driver is found by `0803 123 4567` and `+2348031234567`, verifies **AC-12**.
- Alerts: a driver submits; each admin with `drivers.documents` gets one email with no digits of the number; a support agent gets none; turning `identity_alert_email_each` off stops the next one, verifies **AC-16**.
- Email failure: with the mail server unreachable, the driver's submit still returns within its normal time and succeeds, verifies **AC-16**.
- Daily summary: with 2 waiting at 09:00 Lagos one email goes to each reviewer; with 0 waiting none goes, verifies **AC-17**.
- Permission: an admin with `drivers.view` but not `drivers.documents` gets a driver detail response with no `identity` field and a dashboard response with no `pendingIdentityChecks`, verifies **AC-14**, **AC-15**.

## Build plan

Tracer bullet order (no approach recorded for this project; thin end to end slices first):

1. drup-api: add the `identity`, `identityGraceUntil`, and `identityNotices` fields, the `driver_unverified_ride_limit` setting, the encryption helper, and `IDENTITY_ENCRYPTION_KEY` config, satisfies **AC-7**, **AC-10**
2. drup-api: `rideLimitState` and its use in `acceptRide` and every other accept path, `notifyNearbyDrivers`, the scheduled ride job, and the nearby requests endpoint, with the 403 `identity_required` error, satisfies **AC-1**, **AC-2**, **AC-10**
3. drup-api: `GET` and `POST /drivers/identity` with validation, private photo upload, and rate limit, satisfies **AC-3**, **AC-7**
4. drup-api: admin list, reveal, and approve or reject endpoints with audit entries, satisfies **AC-5**, **AC-6**
5. drup-api: the pushes on ride completion and on review, plus the daily grace reminder job, satisfies **AC-9**
6. drup-api: the launch migration that sets `identityGraceUntil` for drivers already at the limit, satisfies **AC-8**
7. App (driver): the Documents item and form, the home banner, and the `identity_required` message on accept, satisfies **AC-2**, **AC-3**, **AC-4**
8. drup-admin: the pending identities page with photo viewer, Reveal, Approve, and Reject with reason, plus the new setting in the settings page, satisfies **AC-5**, **AC-10**
9. Tests across all three: limit check, accept refusal, request filtering, grace, privacy of the number, admin permissions, the setting change, satisfies **AC-1** to **AC-10**

Review visibility (added 2027-01-02), again tracer bullet: each slice runs from the API to the admin screen before the next starts. No schema migration (every field already exists); the two settings are seeded.

10. [x] drup-api + drup-admin: the `{identity.status, identity.reviewedAt}` index, `/identities` sort by status, `reviewedAt` and `reviewedByName` in items, `/identities/counts`; ID checks page gets the three tabs with counts, reviewed columns, and the dialog in read only mode for reviewed rows, satisfies **AC-11**, **AC-13**
11. [x] drup-api + drup-admin: the `q` search per the Search rule (phone or name); the search box with 300 ms pause, "N results", tab only in the URL, satisfies **AC-12**
12. [x] drup-api + drup-admin: export `hasPermission` and pass the caller into `getDriverDetail` and `getDashboardStats`; the masked `identity` field on the admin driver detail (permission gated); the Identity card on `DriverDetailPage` with the Review button, satisfies **AC-14**
13. [x] drup-api + drup-admin: `pendingIdentityChecks` in dashboard stats; the sidebar count and the dashboard card on the shared counts query, with the invalidation list, satisfies **AC-15**
14. [x] drup-api + drup-admin: the two settings as Config toggles, recipient lookup (roles plus legacy super admins), mail timeouts, `sendIdentityCheckEmail` after submit (fire and forget, parallel sends), satisfies **AC-16**
15. [x] drup-api: the 09:00 Lagos daily summary job with the once a day claim, and `sendIdentityDigestEmail`, satisfies **AC-17**
16. [x] Tests: sort and search (phone formats), counts, permission gating of the card and dashboard field, email recipients and privacy (no digits), email failure not failing submit, switch off, digest skip at zero, satisfies **AC-11** to **AC-17**

## Consequences

**Positive**:
- Every driver past a handful of trips has a checked identity, which protects riders and the brand.
- New drivers still start earning on day one.
- One check function keeps the rule in one place, so new ride paths can't skip it by accident.

**Negative / tradeoffs**:
- Manual review is slow and can be fooled by a good fake photo; it also needs someone checking the queue every day, or drivers sit blocked.
- Drivers who stall at the limit reduce supply until they're approved.
- The encryption key becomes a critical secret: losing it loses every stored number.
- A driver can go one ride over the limit in the race case.

- Review visibility: more BVN and NIN metadata (names, last 4, photos of reviewed drivers) is now browsable in the back office, so more admin screens hold sensitive data; it stays behind `drivers.documents`.
- Alert emails go to every reviewer; with both emails on and a busy day, inboxes get noisy until someone turns one switch off.
- The per submission email is fire and forget: if the mail server is down or the API restarts between the write and the send, that email is lost (logged, not retried); the daily summary and the badge are the safety net.

**Neutral**:
- A launch migration is needed for the grace period.
- Audit log gains three new actions.
- Review visibility needs no schema change, only two seeded settings and a new cron task.

## Follow-up

- [ ] Release checklist: run `npm run identity:grace` in drup-api on the first release with this feature, before drivers update. The server logs a warning at start up while any driver at the limit is missing the launch grace.
- [ ] If drup-api runs on more than one instance, note that the 5 sends an hour limit is kept per instance (in memory), so the real limit is higher.
- [ ] Agree who checks the review queue and how quickly (for example within 24 hours), so blocked drivers aren't left waiting.
- [ ] Update the driver terms and privacy policy to cover BVN and NIN collection.
- [ ] Consider an automatic check with a Nigerian identity provider later if manual review can't keep up; the `identity` record already fits that.
- [ ] A new submission after a rejection overwrites the old one, so earlier rejections are visible only in the Audit log. A per driver history of every attempt is out of scope for this update.
- [ ] Make sure `ADMIN_URL` and the SMTP settings are set on the live API before releasing the alert emails, or the links and emails fail.

## Rationale

Reasoning and options: see [rationale.md](rationale.md).
