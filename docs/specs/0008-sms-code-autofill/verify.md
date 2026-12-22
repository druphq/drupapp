# Verify: sign in code fills itself from the SMS · spec 0008 · updated 2026-12-22
_Steps derived from spec 0008 acceptance criteria. `/check verify` runs these; `/test` locks the durable ones._

Before you start: run a debug build on a real Android phone once and copy the hash it logs (`Pinput/SmartAuth` or `SmsCodeReader.appHash()`), then set `ANDROID_SMS_APP_HASHES=<that hash>` in drup-api's `.env` with live SMS on (`SMS_LOG_ONLY=false`). The simulator and emulator can't receive real texts.

## UI / manual
- [ ] Android, hash listed: enter your number, tap Continue → the six boxes fill with no tap, the Verify spinner shows, you're signed in → AC-1
- [ ] Android, hash removed from the env (restart the API) → Android's "Allow Drup to read this message?" sheet appears → tap Allow → the code fills and verifies → AC-2, AC-4
- [ ] Same, but tap Deny → the boxes stay empty, typing the code still signs in, no error shows → AC-2, AC-8
- [ ] iPhone (real device): request a code → it appears above the keyboard → tap it → the boxes fill and verify → AC-3
- [ ] Android: wait, then tap Resend → "We sent you a new code." → the new code fills itself in → AC-6
- [ ] Android: type 3 digits before the text lands → the SMS code replaces them and is verified → AC-7
- [ ] Android: tap back before the text lands → no consent sheet shows later → AC-9
- [ ] Phone without Google Play services (or Play services disabled): the code can still be typed, no error → AC-8
- [ ] Read the received text on the phone: line 1 is exactly today's message, line 2 is the 11 character hash, nothing else changed by Bunce → AC-1, AC-4
- [ ] Same check with Bunce failing (wrong `BUNCE_SECRET_KEY`) so Twilio sends: the hash line arrives intact → AC-1

## Value sourcing
- [ ] `appHash` comes from `SmartAuth.getAppSignature()`: compare the request body in the API log with the hash the build logs → AC-4
- [ ] Allowlist from `ANDROID_SMS_APP_HASHES`: a listed hash → `smsAutofill: true`; an unlisted one → `false` and no hash line → AC-4
- [ ] The add rule: shape, allowlist, 140 bytes → covered by `tests/regression/smsAutofill.test.js` → AC-4
- [ ] `smsAutofill` picks the listener: `true` → no consent sheet; `false` → consent sheet → AC-1, AC-2
- [ ] An older server with no `smsAutofill` field → the app uses the consent sheet → AC-2
- [ ] The code is the first six digit run in the text (the hash on line 2 never wins) → AC-1
- [ ] Validity minutes still come from `OTP_EXPIRY_MINUTES` in the text → AC-4

## Commands
- [ ] `cd ../drup-api && NODE_OPTIONS='--experimental-vm-modules' NODE_ENV=test npx jest tests/regression/smsAutofill.test.js tests/regression/sms.test.js tests/regression/signInHardening.test.js --forceExit` → all pass → AC-4, AC-5, AC-10
- [ ] `flutter test test/auth/sms_code_autofill_test.dart` → all pass → AC-1, AC-2, AC-6 to AC-9
- [ ] An old client: `curl -s -X POST localhost:<port>/api/v1/auth/user/sign-in -H 'Content-Type: application/json' -d '{"phoneNumber":"+2348000000001"}'` → `smsAutofill: false`, today's text in the log → AC-5
- [ ] In production logs after a sign in: only `(smsAutofill: true|false)`, never the code or the hash list → AC-10

## Acceptance-criteria coverage
- AC-1 zero tap fill · AC-2 one tap backup and Deny · AC-3 iPhone keyboard · AC-4 API hash rules · AC-5 old clients · AC-6 Resend · AC-7 typed first, ignored while checking · AC-8 manual always works · AC-9 stop on leave · AC-10 logging
