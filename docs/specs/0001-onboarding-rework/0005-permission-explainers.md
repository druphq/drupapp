# 0005. Permission explainers at the moment of need

## Summary

Today the phone's notification prompt pops at launch and at sign in with no reason given, and the rider location prompt fires cold when Home loads. This moves each prompt to the moment it matters, with a short screen saying why first. "Not now" is respected: the app does not keep asking, and a rider without location gets a small banner to turn it on later.

## Requirements

- **AC-16**: The app never asks for notification permission at launch or at sign in.
- **AC-17**: Before the phone's own location or notification prompt, the app shows a short explainer with "Allow" and "Not now". "Not now" skips the system prompt.
- **AC-18**: After a "Not now" or a phone level "Don't allow", the app does not ask again unprompted. A rider without location sees a small banner on Home with "Turn on in Settings".

## Design

### One shared explainer sheet

A bottom sheet widget, `PermissionExplainerSheet`, with an icon, a title, one or two lines, a primary **Allow** button and a text button **Not now**. Allow calls the system prompt; Not now closes the sheet. Rise and fade 220 ms ease out; none with reduce motion.

### When each one shows

| Who | Permission | Moment | Title | Lines |
|---|---|---|---|---|
| Rider | Location | first time Home loads and location is not determined | **Find rides near you** | We use your location to set your pickup and show drivers nearby. |
| Rider | Notifications | right after the first successful booking, if not yet asked | **Know when your driver arrives** | We'll tell you when a driver accepts, arrives, and when your trip ends. |
| Driver | Notifications | right after "Send application" succeeds (spec 0003), if not yet asked | **Hear when you're approved** | We'll tell you when your application is checked, and when new ride requests come in. |
| Driver | Location | Go online, as today | keep the existing driver location sheet in `driver_home_screen.dart` | unchanged |

"Not yet asked" for notifications: pref `notification_explainer_shown` is not true. For rider location: the phone reports not determined (`LocationService.checkPermissionStatus` returns `notDetermined`) and pref `location_explainer_shown` is not true.

Set the matching pref to true when the sheet is shown, whatever the answer.

### Removing the cold prompts

- `splash_screen.dart`: remove `ApiService.requestNotificationPermission()`.
- `ApiService.getFcmToken`: remove the call to `requestNotificationPermission()`; only read the token. (Firebase gives a push token on both platforms without the permission; the server stores it as today, and notifications simply don't display until allowed. Check this on a real iPhone during the build: if no token arrives before permission, send the token again right after the person taps Allow.)
- `LocationService.getCurrentLocation`: stop calling `requestPermission()` itself; return null when permission is not granted. Rider Home shows the explainer instead (table above). Check every caller of `getCurrentLocation` (rider Home through `user_notifier.dart`, driver `_fetchCurrentLocation`) still behaves: the driver path already asks through its own sheet before going online.

### After a no

- Rider location denied (from the explainer or the phone): on Home, a slim banner under the top bar: **Location is off. Turn it on to set your pickup faster.** with a button **Turn on in Settings** (opens app settings through `LocationService.openAppSettings`). Close hides it for this session only. This replaces the current "Location Permission Required" dialog on Home, which stops showing.
- Location services off on the phone: same banner with **Location services are off on your phone.** and **Open Settings** (location settings).
- Notifications denied: nothing is shown; the person can turn them on in phone settings.
- Never show an explainer twice for the same permission on this phone.

### Local storage

| Key | Holds | Cleared |
|---|---|---|
| `notification_explainer_shown` | bool | never (per phone) |
| `location_explainer_shown` | bool | never (per phone) |

### Value sourcing

| Action | Value | Source |
|---|---|---|
| Show rider location explainer | permission state | `LocationService.checkPermissionStatus()` + pref `location_explainer_shown` |
| Show notification explainer | asked before? | pref `notification_explainer_shown` |
| Trigger after first booking | booking succeeded | the same success hooks as spec 0004 in `ride_notifier.dart` |
| Trigger after application sent | send succeeded | the success branch of the Vehicle step send, spec 0003 |
| Banner state | denied or services off | `LocationService.checkPermissionStatus()` |

## Build plan

1. Build `PermissionExplainerSheet` and the two prefs, satisfies **AC-17**
2. Remove the launch and sign in notification prompts, satisfies **AC-16**
3. Driver notification explainer after sending the application, satisfies **AC-17**, **AC-18**
4. Rider location explainer on first Home, location banner replacing the Home dialog, rider notification explainer after first booking; stop `getCurrentLocation` from prompting, satisfies **AC-17**, **AC-18**

**Critical test scenarios**:
- Fresh install, sign in: no notification prompt at launch or sign in, verifies **AC-16**
- First Home: explainer, Not now: no system prompt, banner shows, and the explainer never returns, verifies **AC-17**, **AC-18**
- First booking: notification explainer, Allow: the phone prompt appears, verifies **AC-17**
- Driver sends application: notification explainer once, verifies **AC-17**

## Rationale (short)

A prompt with a reason, shown when the person can see why it helps, gets more yes answers and builds trust; a cold prompt at launch is often refused for good, and on iOS the phone will not ask twice. Prefs per phone keep it simple and match the phone's own once only behaviour. Runner up was one permissions screen after sign in; it asks before the person sees any value, so it is close to the cold prompt it replaces.
