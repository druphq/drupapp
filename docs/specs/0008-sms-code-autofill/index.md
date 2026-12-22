# 0008. Sign in code fills itself from the SMS

**Date**: 2026-12-22
**Status**: In Progress

## Summary

On Android, the 6 digit sign in code fills itself in from the text message and is checked at once, with no typing. If the zero tap route can't be used, Android shows its one tap "Allow" prompt instead. On iOS, the code shows up above the keyboard, ready to tap. To make the zero tap route work, the API adds an 11 character app hash (a short fingerprint of the app's signing key) to the end of the SMS. It does that only when the app sends a hash that is on the API's allowlist, so a bad app can't use the trick to steal codes. Android needs the new `smart_auth` plugin, so this goes out in a new store release (1.0.3+4), not a Shorebird patch.

## Requirements

**User stories**:
- As a rider or driver signing in, I want the code from the text message to fill itself in, so I don't have to switch apps and copy six digits.
- As Drup, I want autofill that can't be used to read someone else's code, so accounts stay safe.

**Acceptance criteria**:
- **AC-1**: On an Android phone with Google Play services, running a build whose hash is in `ANDROID_SMS_APP_HASHES`, the code arrives by SMS and fills all six boxes with no tap. Verification then starts on its own (button spinner, then the same routing as a typed code).
- **AC-2**: On Android, when the zero tap route can't be used (no hash from the device, a hash the API didn't accept, or the retriever fails to start), the app starts the SMS User Consent listener instead. Android's prompt asks to share the message. Tapping Allow fills the code and verifies as in AC-1. Tapping Deny leaves the boxes empty and typing still works.
- **AC-3**: On iOS, the code field carries the one time code hint, so iOS offers the code from Messages above the keyboard. Tapping it fills all six boxes and verifies as in AC-1.
- **AC-4**: The API adds the hash as the SMS's last line only when the request's `appHash` matches `^[A-Za-z0-9+/]{11}$` and is listed in `ANDROID_SMS_APP_HASHES`, and the full message is 140 bytes or less. Otherwise the SMS is exactly today's text. The sign in response says which happened: `smsAutofill: true | false`.
- **AC-5**: Old app versions (no `appHash` in the request) get today's SMS and today's response fields, plus `smsAutofill: false`. Nothing else changes for them.
- **AC-6**: Tapping Resend stops the old listener and starts a new one for the new code, so the second code also fills itself in (zero tap or one tap, by the new response's `smsAutofill`).
- **AC-7**: If the person has typed some digits when the code arrives, the typed digits are replaced by the SMS code, which is then verified. If a verify is already running, the arriving code is ignored.
- **AC-8**: Typing the code by hand always works: on phones without Play services, after a listener times out (5 minutes), after Deny, and on any platform error. None of these show an error to the person.
- **AC-9**: Leaving the code screen (back, or success) stops any listener. No consent prompt appears after the person has left the screen.
- **AC-10**: The full SMS text and the code are never logged in production. The API logs only whether a hash was added (`smsAutofill`), never the hash list or the code.

## Decision

**Chosen option**: Option 2: `smart_auth` on Android (zero tap SMS Retriever, with SMS User Consent as the backup), the iOS one time code hint, and an API that adds only allowlisted hashes.

The app keeps the current `otp_pin_field` boxes and their look, and leaves that package's own Android autofill off. A small `SmsCodeReader` class wraps `smart_auth` and is started by `AuthRepository.signIn`, so all four places that ask for a code get it for free. The API appends the hash in `sendOTPSMS`.

**Implementation skills**: none installed for Flutter SMS. The drup-api `twilio-sms-send-message` skill (in `drup-api/.agents/skills/`) is only relevant if the Twilio backup route needs a look.

## Feature design

**Flow (Android)**:
1. Any caller runs `AuthRepository.signIn(phone)`.
2. `signIn` asks `SmsCodeReader` for the app hash (`SmartAuth.getAppSignature()`, cached for the app's life), and starts the zero tap listener (`getSmsWithRetrieverApi`) before it sends the request, so it's already listening when the SMS lands.
3. It posts `{ phoneNumber, appHash }` to `/auth/user/sign-in`.
4. The response has `smsAutofill`. If it's `false`, the reader stops the retriever and starts the consent listener (`getSmsWithUserConsentApi`).
5. The OTP screen listens to the reader's code stream. When a code comes in, it fills the boxes and calls `_verifyOTP(code)`.

**Flow (iOS)**: no reader, no `appHash`. The code field is given `AutofillHints.oneTimeCode`. iOS reads the SMS itself and offers the code. The app never sees the SMS.

**Data model**: no database change. One new API env setting (below) and one new optional request field.

**Reader states** (`SmsCodeReader`, Android only):
`idle → retriever` (signIn starts it) · `retriever → consent` (response says `smsAutofill: false`, or the retriever fails to start) · `retriever | consent → idle` (code delivered, listener timed out, Deny, `stop()` from the screen leaving, or a new `signIn` restarting it). Only one listener runs at a time, so the person never sees a consent prompt after the code has already filled itself in.

**API surface**:

| Endpoint | Method | Key inputs | Key outputs | Auth | Key errors |
|---|---|---|---|---|---|
| `/api/v1/auth/user/sign-in` (existing) | POST | `phoneNumber` (req, as today), `appHash` (new, optional string, max 11 chars) | today's `message`, `phone`, plus new `smsAutofill: boolean` | none (as today) | as today. A bad or unlisted `appHash` is **not** an error: it's dropped, and `smsAutofill` is `false` |

The driver sign in and driver resend endpoints are not used by the app and stay as they are. `issuePhoneCode` and `sendOTPSMS` take the hash as an option, so those endpoints can opt in later with one line.

**SMS text** (when the hash is added):
```
Your DRUP verification code is: 123456. Valid for 10 minutes. Do not share this code with anyone.
AbCdEfGhIjK
```
About 110 bytes. The hash is always the last line. The first line stays exactly as it is today.

**Value sourcing**:

| Action | Value | Source |
|---|---|---|
| signIn (app) | `appHash` | `SmartAuth.getAppSignature()` on Android. Left out on iOS, or if the call fails |
| sign in (API) | allowed hashes | `ANDROID_SMS_APP_HASHES` env, comma separated, trimmed, empty by default (empty means never add) |
| sign in (API) | add the hash? | `appHash` matches `^[A-Za-z0-9+/]{11}$` AND it's in the allowlist AND `Buffer.byteLength(message + '\n' + hash) <= 140` |
| sign in (API) | `smsAutofill` | true exactly when the hash was added to the SMS that was sent |
| Reader (app) | which listener | the signIn response's `smsAutofill`. A missing field (older API) counts as `false` |
| Reader (app) | the code | `SmartAuthSms.code` from either listener, with the matcher `\d{6}`. A null code (SMS arrived, nothing matched) is ignored |
| OTP screen | code length | 6, as `_verifyOTP` checks today |
| SMS | validity minutes | `config.otp.expiryMinutes`, as today |

**Key invariants**:
- The API never puts a hash in an SMS unless that hash is on its allowlist. That's what stops a bad app from getting codes read to it with zero taps.
- At most one listener runs at a time.
- A filled code goes through the same `_verifyOTP` as a typed one. There is no second verify path.
- Manual typing is never blocked or replaced while a verify is running.

**Security model**:
- **Threat**: a bad app on the victim's phone asks Drup to send a code to the victim's number, with the bad app's own hash. **Guard**: the allowlist (AC-4). Unknown hashes are dropped quietly, so the response doesn't tell an attacker which hashes are allowed.
- The hash is not a secret (anyone can work it out from the APK). The allowlist is the control, not the hash itself.
- User Consent always needs a person to tap Allow, so it carries no such risk.
- iOS shares nothing with the app until the person taps the suggestion.
- The existing sign in rate limits (`otpLimiter`) still apply. No new endpoint is added.
- No new personal data is stored.

**Configuration required**:
- drup-api `ANDROID_SMS_APP_HASHES`: comma separated 11 character hashes. Add to the Joi env schema with `allow('')`, default `''`. Fill it with:
  - the hash of the current release signing key (today's Shorebird release is debug signed, so that's the debug key hash),
  - your local debug build's hash, for testing,
  - later, the Play App Signing key's hash, once the app is on Play.

  You get each hash by running the build once and logging `getAppSignature()` in debug mode, or from the signing certificate. Write each one down in the env example file with a comment saying which key it belongs to.
- App: add `smart_auth: ^4.0.1` (Android only, needs Flutter 3.44 or newer; you're on 3.50.1). No manifest permission is needed: neither API uses `READ_SMS`.

**App design notes** (UI):
- No new screen and no new visual element. The boxes fill in, the keyboard goes away, and the Verify button shows its spinner (the existing Doherty friendly feedback).
- Change the Resend success text from "OTP resent successfully" to "We sent you a new code." (plain words).
- The consent prompt is Android's own system sheet. Don't add an explainer before it.
- Respect reduced motion: no new animation is added.

**Critical test scenarios**:
- Zero tap: an allowlisted debug build on a real Android phone signs in with no typing, verifies **AC-1**, **AC-4**.
- Unlisted hash: remove the hash from the env, sign in, see the consent prompt, tap Allow, signed in, verifies **AC-2**, **AC-4**.
- Deny: tap Deny, type the code, signed in, verifies **AC-2**, **AC-8**.
- Resend: wait, tap Resend, the second code fills itself in, verifies **AC-6**.
- Typed first: type 3 digits, then the SMS arrives, the boxes show the SMS code, verified, verifies **AC-7**.
- Leave early: tap back before the SMS arrives. No prompt appears later, verifies **AC-9**.
- iOS real device: the code appears above the keyboard, one tap signs in, verifies **AC-3**. The simulator can't receive SMS.
- API unit tests: valid listed hash is added (last line, 140 byte check); unlisted, malformed, missing hash gives today's text and `smsAutofill: false`; an over long message drops the hash; nothing logs the code, verifies **AC-4**, **AC-5**, **AC-10**.
- Old app: a request with no `appHash` gets today's exact text, verifies **AC-5**.
- Bunce route: confirm on a real phone that Bunce's `message_type: 'otp'` route delivers the text unchanged, hash line included. Do the same for the Twilio backup, verifies **AC-1**.

## Build plan

Tracer bullet order (no approach on record for this project, so thin end to end slices first). The API ships first because it's safe for old apps.

1. drup-api: add `ANDROID_SMS_APP_HASHES` to the env schema and config, satisfies **AC-4**
2. drup-api: accept the optional `appHash` in the user sign in validator. Pass it through `sendUserSignInOTP` → `issuePhoneCode` → `sendOTPSMS`, which adds the hash line under the AC-4 rules and returns whether it did. Return `smsAutofill` in the response. Log only that flag, satisfies **AC-4**, **AC-5**, **AC-10**
3. drup-api: regression tests for the hash rules, old clients, and the logging, satisfies **AC-4**, **AC-5**, **AC-10**
4. App: add `smart_auth`. Create `lib/features/auth/services/sms_code_reader.dart` (Android only: cached hash, the retriever and consent listeners, one at a time, a broadcast code stream, `stop()`). Do nothing on iOS, satisfies **AC-1**, **AC-2**, **AC-8**
5. App: `SignInRequest` gets an optional `appHash`, and `SignInResponse` gets `smsAutofill` (default false). `AuthRepository.signIn` fetches the hash, starts the reader, sends the hash, and switches the reader to consent when `smsAutofill` is false, satisfies **AC-2**, **AC-5**, **AC-6**
6. App: the OTP screen listens to the reader. On a code, ignore it if `_isLoading`. Otherwise set the boxes (`currentState.code = code; currentState.codeUpdated()`) and call `_verifyOTP(code)`. Call `stop()` in `dispose`. Set `autoFillEnable: Platform.isIOS`, so iOS gets the one time code hint and Android keeps the package's own reader off. Update the Resend success copy, satisfies **AC-1**, **AC-3**, **AC-6**, **AC-7**, **AC-9**
7. App: widget tests with a fake reader (a code fills in and verifies, typed digits get replaced, ignored while loading, `stop` on dispose), satisfies **AC-1**, **AC-7**, **AC-9**
8. Release: put the release key and debug key hashes in the API env. Bump to 1.0.3+4, cut a new Shorebird release, then run the real device checks above on Android and iOS, satisfies **AC-1** to **AC-3**

## Consequences

**Positive**:
- Most Android sign ins need no typing at all, and every other phone needs at most one tap.
- No new screen, no new permission, and no database change.
- Old app versions keep working unchanged, so the API can ship on its own schedule.

**Negative**:
- The allowlist has to follow your signing keys. When the app moves to Play App Signing, or the release key changes, someone must add the new hash, or Android quietly falls back to the one tap prompt (still works, just less magic).
- A new native plugin means this can't ship as a Shorebird patch. It needs release 1.0.3+4, and it raises the floor to Flutter 3.44.
- Two packages now touch the code field (`otp_pin_field` draws it, `smart_auth` reads SMS). That's a small amount of glue to keep working when either package updates.
- The SMS carries an odd looking last line on Android builds.
- It depends on Google Play services. Phones without them (some Huawei models) just type the code.

## Follow-up

- When the app goes to Play with App Signing, add the Play signing key's hash to `ANDROID_SMS_APP_HASHES` before that release reaches users.
- If the app ever uses the driver sign in endpoints, pass `appHash` through them too (one line, since `issuePhoneCode` already takes it).
- The email code screen is out of scope (it's email, not SMS).
- Neither repo has a `docs/scope`, and the app has no `AGENTS.md`. Running `/audit` would let later skills read the stack from one place.

## Rationale

See [rationale.md](rationale.md).
