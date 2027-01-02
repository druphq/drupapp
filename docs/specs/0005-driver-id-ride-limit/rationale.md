# 0005. Five free rides until a driver's BVN or NIN is approved: rationale

## Context

Drivers can sign up and start taking rides once their profile and documents are in. Nothing ties a driver to a checked national identity: the documents are a licence, vehicle photos, and proof of ownership, none of which confirm the person is who they say. If a rider is harmed or a driver commits fraud, Drup may have no reliable way to trace them.

Asking for identity up front would slow sign up and cost drivers who never take a trip. The goal is a short trial: let new drivers earn right away, then require an identity check before they become regulars. Nigeria has two common identity numbers, the BVN (Bank Verification Number, 11 digits, tied to bank accounts) and the NIN (National Identification Number, 11 digits, from NIMC). Either one identifies a person.

Forces: BVN and NIN are sensitive personal data under the Nigeria Data Protection Act, so storage, display, and access must be minimal and accountable. The engineer chose manual admin review over a paid verification service, so the admin needs something to compare against. The rule must not strand riders whose rides a driver already accepted, and must not cut supply overnight for drivers who already have many trips. The limit should be adjustable without a release, like the existing scheduled bookings limit.

## Options considered

### Option 1: Just collect the number

The driver types a BVN or NIN; saving it lifts the limit at once.

**Pros**:
- No review work, no waiting for drivers.

**Cons**:
- Any 11 digits work, so it checks nothing.
- Drup still stores sensitive data, with all the duty that brings, for no safety gain.

### Option 2: Identity record checked by an admin, enforced in one server check (chosen)

The driver submits the number plus a photo of the matching document; an admin compares them, then approves or rejects. One server function decides whether a driver is blocked.

**Pros**:
- Real check with no per verification cost.
- Works with the back office, roles, and audit log that already exist.
- One check function keeps every ride path consistent.

**Cons**:
- Needs someone reviewing the queue every day.
- A convincing fake photo can pass.

### Option 3: Automatic check with an identity provider

The server sends the number to a Nigerian identity verification service, which confirms it and returns the registered name to match against the driver.

**Pros**:
- Instant and hard to fake.

**Cons**:
- A fee per check and a new third party contract and integration.
- The engineer chose manual review for now.

## Rationale

Option 2 is the smallest change that actually checks something. Collecting a number alone (Option 1) would take on all the data protection duty of holding BVNs and NINs with none of the safety benefit. An identity provider (Option 3) is stronger, but the engineer chose manual review, and the `identity` record is shaped so a provider check could later fill the same fields and statuses without a redesign.

Counting completed rides keeps the rule fair: cancelled trips don't use up the allowance, and the count already exists on every driver. Blocking new requests rather than taking drivers offline protects riders who already have an accepted ride. Putting the decision in one function matters because drup-api has several ways a driver gets or takes a ride (instant accept, scheduled matching, nearby requests, shared trips); a rule copied into each would drift. The 14 day grace stops existing drivers from vanishing on launch day while still closing the gap. Encrypting the number with a key held outside the database, showing only the last 4 digits, and logging every reveal is the least access that still lets an admin do the check.

## Update 2027-01-02: review visibility

**Context.** After the first build, the engineer looked at the admin dashboard and could not see what happens when a driver submits a BVN or NIN. The cause: the ID checks page only asked for `pending` submissions, so the one approved driver in the local database had vanished from every screen, the driver detail page had no identity section, and nothing told an admin a new submission was waiting. The engineer had no way to notice the queue without opening that page.

**Options considered.**
- *Fix in place (chosen)*: keep the same `identity` record and endpoints, add tabs, search, a driver card, a count, and emails. No schema change. Con: more screens hold sensitive metadata; email adds a new channel outside the audited dashboard.
- *One list with a status filter*: fewer visible controls. Con: waiting submissions, the ones that block drivers, are less prominent. Rejected by the engineer in favour of tabs.
- *Live socket updates for the count*: instant. Con: the admin dashboard has no socket connection today, so it is new plumbing for a queue that moves a few times a day; a 60 second refresh is enough.
- *Per admin email preferences*: finer control. Con: a new settings surface per admin; two Config switches cover the need.

**Rationale.** The gap was visibility, not logic, so the fix reuses everything already built (the list endpoint already accepted `approved` and `rejected`, Reveal already worked for any status, the review dialog already hid the buttons for reviewed rows). Emails go to whoever holds `drivers.documents` at send time so they follow roles without a list to maintain, and they carry no digits, phone, or photo because an inbox is outside the audit trail. Both emails are on by default, since a missed submission keeps a driver blocked and off the road, with switches in Config so noise can be cut without a release.
