# Verify: in app chat, slice 10 (reports and admin) · drupapp spec 0012 · updated 2026-12-26 (verified 2026-12-26 on the Samsung S938B, local drup-api and drup-admin)
_Steps derived from drupapp spec 0012 acceptance criteria. `/check verify` runs these; `/test` locks the durable ones._

## UI / manual

Phone (rider or driver, in a chat with someone else's messages):
- [x] Long press someone else's text message → the menu shows Report (red, flag icon) under Copy → AC-37
- [ ] Long press your own message, a system notice, or a message still waiting to send → no Report → AC-37
- [x] Long press someone else's photo, voice note and video → Report shows on each → AC-37
- [x] In a closed chat ("This chat is closed…"), long press someone else's message → Report still shows (Reply and reactions don't) → AC-37
- [x] Tap Report → sheet "Report this message" with Harassment or threats, Inappropriate content, Scam or fraud, Something else, and "Add a note (optional)" counting to 500; Send report is off until a reason is picked → AC-37
- [x] Pick a reason, add a note, Send report → spinner on the button, sheet closes, "Thanks. Our team will look into it." → AC-37
- [x] Report the same message again → the sheet stays open and says "You've already reported this message."; picking another reason clears the words → AC-37, AC-41
- [x] With the server's Cloudinary keys removed (or Cloudinary unreachable), report a photo → "We couldn't send your report. Please try again." and no report is saved → AC-8, AC-41
- [ ] Screen reader on a bubble → the long press hint reads "show message actions" → AC-32

drup-admin (signed in as an admin with `rides.chats`):
- [x] Sidebar Support group shows "Chat reports" → AC-40
- [x] Chat reports, Open tab → each report shows the reason, who reported it and when, the ride link, the copied message (original text, photo, voice player, video player or pin) and their note → AC-39, AC-40
- [x] Close report with an empty note → "Add a note before closing the report."; with a note → "Report closed." and it moves to the Closed tab with "The copy is deleted on <closed + 30 days>" → AC-39
- [x] Open a ride with chats → "Chats" section, read only: each chat with full names and roles, oldest message first, photos, voice notes, videos, pins, quotes and reactions; "Show older messages" when there are more than 50 → AC-38, AC-40
- [x] A shared host ride → its passengers' chats and the riders' group chat both show → AC-38
- [x] Sign in as an admin whose role lacks `rides.chats` → no Chats section on the ride page, no Chat reports in the sidebar, `/chat-reports` redirects → AC-38, AC-39
- [x] Audit Logs → each ride chat view shows `chat.view` with the ride, each reports list `chat_report.list`, each close `chat_report.close`; none contains message text → AC-38, AC-39

## Commands

- [x] `npm test -- tests/regression/chatReports.test.js` (drup-api) → 15 pass → AC-8, AC-37, AC-38, AC-39
- [x] `npm test -- tests/regression/chat tests/regression/callAdmin.test.js` (drup-api) → all pass → AC-7, AC-38
- [x] `flutter test test/chat/chat_screen_test.dart test/chat/chat_repository_test.dart` (drupapp) → all pass → AC-37, AC-41
- [x] `npm run build && npx eslint src/features/chats` (drup-admin) → clean → AC-40
- [ ] As a member, `POST /api/v1/chats/<chatId>/messages/<messageId>/report` `{"reason":"other"}` on someone else's photo, voice note and video → 201 each; the report's `copy.media.publicId` sits under `drup/chat-reports/<reportId>/` and a fresh private link to it downloads (JPEG, M4A, MP4) → AC-8
- [x] Same route with `{"reason":"boring"}` → 422 "Choose a reason for your report."; own message → 403 "You can't report your own message."; system notice → 403 "You can't report that message."; again → 409 → AC-37
- [x] With `chat_enabled` off: the report route → 403 "Chat isn't available right now."; `GET /api/v1/admin/rides/<rideId>/chats` still → 200 → AC-1, AC-38
- [x] `GET /api/v1/admin/rides/<rideId>/chats?before=<id>` with no `chatId` → 422 → AC-38
- [x] Close a report, set its `deleteAt` to yesterday, run the retention job → the report and its `drup/chat-reports/<id>/` folder are gone; an open report is untouched → AC-8

## Value sourcing checks

- [x] Report copy media: report a photo, then delete the original message → the report still shows the photo (from its own copy, not the original) → Value sourcing, "Report copy media"
- [x] Masked text: a message "Call me on 0803 123 4567" → the other member's phone shows "Call me on •••"; the admin ride Chats section and the report copy show the original number → AC-25, AC-38
- [x] Reporter name source: a driver reporting a rider's message → the reports list names the driver from their driver profile; a rider reporting → from their user account → AC-39
- [x] Report retention: a closed report's `deleteAt` is its `closedAt` plus 30 days, whatever the admin's time zone → AC-8, AC-39

## Acceptance-criteria coverage

- AC-1 (switch, report route) … Commands step 7
- AC-8 (copy before save, failure, retention) … phone step 8; Commands steps 5, 9; Value sourcing 1, 4
- AC-25 (admins see originals) … Value sourcing 2
- AC-32 (long press hint) … phone step 9
- AC-37 (Report, reasons, once, own and notices refused) … phone steps 1 to 7; Commands steps 1, 6
- AC-38 (admin read, host ride, audited, needs `rides.chats`) … admin steps 4 to 7; Commands steps 2, 7, 8
- AC-39 (reports list and close, audited) … admin steps 2, 3, 6, 7; Value sourcing 3, 4
- AC-40 (admin Chats section and Chat reports page) … admin steps 1, 2, 4; Commands step 4
- AC-41 (plain words) … phone steps 7, 8
