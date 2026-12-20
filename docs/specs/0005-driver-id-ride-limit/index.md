# 0005. Five free rides until a driver's BVN or NIN is approved

**Date**: 2026-12-20
**Status**: In Progress

## Summary

New drivers can finish 5 rides before they must add their BVN or NIN (Nigeria's bank and national identity numbers) and have an admin approve it. After the 5th completed ride, they stop getting ride requests until an admin approves the number and a photo of the matching ID. The numbers are stored encrypted, shown only as the last 4 digits, and every time an admin reveals one it is logged. Drivers already past 5 rides on launch day get 14 days to submit.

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

**Configuration required**:
- `IDENTITY_ENCRYPTION_KEY`: 32 byte key, base64, for AES-256-GCM (drup-api). Losing it makes stored numbers unreadable; keep it in the secrets store with a backup.

**App design notes** (UI):
- Documents checklist: new item "BVN or NIN" with its status chip (Not added, Checking, Approved, Not approved).
- Form: a choice of BVN or NIN, an 11 digit number field (number keyboard, spaces allowed), a photo picker (camera or gallery) with the hint "A photo of your NIN slip, national ID card, or a bank document showing your BVN", and Send. Errors in plain words on submit, not while typing.
- Driver home banner above the map's bottom sheet, 48 px tall tap target, with the copy in AC-4.
- At the limit, any accept attempt shows the AC-2 message with a "Add BVN or NIN" button.

**Critical test scenarios**:
- Happy path: a driver completes 5 rides, gets the pushes at 4 and 5, stops getting requests, submits, an admin approves, and requests come back at once, verifies **AC-1**, **AC-2**, **AC-3**, **AC-5**, **AC-9**.
- Already accepted: a blocked driver can still start and finish a scheduled ride accepted earlier, verifies **AC-2**.
- Race: a driver on their 5th ride accepts a 6th request at the same moment the 5th completes; the accept is checked against the count at accept time, and if it wins it may finish (at most one ride over), verifies **AC-2**.
- Grace: a driver with 40 rides on launch day keeps working for 14 days, gets the reminder at day 11, then is blocked, verifies **AC-8**, **AC-9**.
- Privacy: no response, log line, or audit entry contains the full number except the reveal response, verifies **AC-6**, **AC-7**.
- Permission: a driver calling the admin endpoints, or reading another driver's identity, gets 403, verifies **AC-5**, **AC-7**.
- Setting: an admin changes the limit to 10; a blocked driver with 7 rides gets requests again, verifies **AC-10**.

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

**Neutral**:
- A launch migration is needed for the grace period.
- Audit log gains three new actions.

## Follow-up

- [ ] Release checklist: run `npm run identity:grace` in drup-api on the first release with this feature, before drivers update. The server logs a warning at start up while any driver at the limit is missing the launch grace.
- [ ] If drup-api runs on more than one instance, note that the 5 sends an hour limit is kept per instance (in memory), so the real limit is higher.
- [ ] Agree who checks the review queue and how quickly (for example within 24 hours), so blocked drivers aren't left waiting.
- [ ] Update the driver terms and privacy policy to cover BVN and NIN collection.
- [ ] Consider an automatic check with a Nigerian identity provider later if manual review can't keep up; the `identity` record already fits that.

## Rationale

Reasoning and options: see [rationale.md](rationale.md).
