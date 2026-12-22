# 0008. Rationale: sign in code fills itself from the SMS

## Context

Signing in to Drup (riders and drivers alike) sends a 6 digit code by SMS through Bunce, with Twilio as the backup. People switch to Messages, remember six digits, come back and type them. On Android and iOS that's the slowest step of sign in, and the step where people make mistakes.

Forces at play:
- **Platform limits.** iOS never lets an app read SMS. Android lets an app read one matching message with no tap only if the SMS ends with an 11 character hash tied to the app's signing key (SMS Retriever). Without a hash, the only way is a system prompt the person must accept (SMS User Consent). The broad `READ_SMS` permission is not an option: Play restricts it for apps like this.
- **Signing keys move.** Today's release (1.0.2+3) is debug signed through Shorebird. A Play signed build would have a different key and so a different hash. Local debug builds differ again.
- **Security.** A hash the server trusts blindly lets a bad app on the victim's phone request the victim's code with its own hash and read it silently. Google's guide warns against putting client computed hashes in the SMS for this reason (basis: SMS Retriever verify guide).
- **Existing code.** The code screen uses `otp_pin_field` 1.4.1. It has a built in Retriever, but it has bugs: a 4 digit default matcher, which matches an empty string on a 6 digit code; no restart on Resend; no call to verify after a fill; it pastes the whole SMS if the match fails; and no User Consent (basis: reading the package source in the pub cache).
- **Release path.** Shorebird patches can only change Dart code. Any new native plugin needs a store release.
- **Old clients.** Installed 1.0.2+3 apps must keep signing in unchanged.

## Options considered

### Option 1: Turn on `otp_pin_field`'s own autofill

Set `autoFillEnable: true` and `smsRegex: '\\d{6}'`, and add a hash to the SMS.

- Pro: the native code is already in release 1.0.2+3, so it could likely ship as a Shorebird patch today.
- Pro: no new dependency.
- Con: no User Consent backup. Any hash mismatch means no autofill at all, quietly.
- Con: its listener starts once in `initState`, so Resend can't restart it without rebuilding the widget.
- Con: a fill doesn't call `onSubmit`, and a failed match pastes the whole message into the boxes. You'd need workarounds around a package that isn't well kept.

### Option 2: `smart_auth` for reading, keep `otp_pin_field` for drawing, allowlisted hash on the API (chosen)

- Pro: one plugin covers both the Retriever and User Consent, with typed results and explicit listener removal (basis: smart_auth API docs).
- Pro: the current look stays. Only the reading changes.
- Pro: the allowlist keeps every build type working and blocks the bad app attack.
- Con: needs a new store release (1.0.3+4) and Flutter 3.44 or newer.
- Con: two packages around one field.
- Con: someone has to look after the allowlist when signing keys change.

### Option 3: Switch to `pinput` + `smart_auth`

- Pro: `pinput` is built by the same author and pairs neatly with `smart_auth`. It's polished, with good autofill behaviour on iOS.
- Con: the field's look must be rebuilt and checked again, for no change the person would notice.
- Con: a bigger change for the same result.

### Option 4: Our own Kotlin method channel

- Pro: no third party plugin, and full control.
- Con: you own Retriever and Consent code, intent handling, and Android version quirks forever. That's the plugin's job.

### Option 5 (hash source): the app sends any hash and the API trusts it

Considered and picked at first, then dropped once the security issue surfaced.

- Pro: every build matches with no config.
- Con: it lets a bad app read codes with zero taps. Not acceptable for account sign in.

## Rationale

Option 2 gives the zero tap result you asked for and keeps a one tap path whenever zero tap can't work. That matters because signing keys are already in flux (debug signed release now, Play signing later), so a quiet failure is likely at some point (basis: User Consent as the documented backup to the Retriever). `smart_auth` is a small, focused plugin by the `pinput` author, and its API is the one Google's two SMS APIs map onto cleanly. Keeping `otp_pin_field` for drawing avoids redoing a screen that already looks right.

Starting the listener inside `AuthRepository.signIn` puts the logic in the one place all four "send code" callers go through (two on the login screen, Resend, and the auth notifier). It also starts listening before the SMS can arrive, which both APIs need: they don't see messages that arrived before they started (basis: User Consent request guide).

The allowlist turns the hash from a security hole into a safe convenience. The server decides which builds may get zero tap codes. Every other build still gets one tap, and nothing tells an attacker why. `smsAutofill` in the response lets the app pick the right listener without guessing, so only one listener runs and the person never sees a stray prompt.

Auto verify after a fill matches what already happens when the sixth digit is typed. It's the fewest steps.

## References

*Project sources*
- `lib/features/auth/ui/otp_screen.dart`, `login_screen.dart`, `auth_repository.dart`, `auth_notifier.dart` (the four code callers and the screen)
- `drup-api/src/services/sms.service.js` (`sendOTPSMS`, Bunce `message_type: 'otp'`, Twilio backup) and `auth.service.js` (`issuePhoneCode`)
- `otp_pin_field` 1.4.1 source in the pub cache (`otp_pin_field_state.dart`, `OtpPinFieldPlugin.kt`)
- Spec 0004 (plain words error handling on this screen)

*Practices & standards*
- Server side allowlisting of client supplied values that affect security
- Graceful fallback: zero tap, then one tap, then manual

*Links* (web verified during the design conversation)
- smart_auth package: https://pub.dev/packages/smart_auth
- smart_auth API (`SmartAuth` class): https://pub.dev/documentation/smart_auth/latest/smart_auth/SmartAuth-class.html
- `getAppSignature`: https://pub.dev/documentation/smart_auth/latest/smart_auth/SmartAuth/getAppSignature.html
- SMS Retriever, message format and hash rules: https://developers.google.com/identity/sms-retriever/verify
- SMS User Consent, trigger rules and 5 minute timeout: https://developers.google.com/identity/sms-retriever/user-consent/request
- Flutter `AutofillHints.oneTimeCode` (Flutter API docs; link not verified)
