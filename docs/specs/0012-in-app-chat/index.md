# 0012. In app chat for rides, deliveries and shared ride groups

**Date**: 2026-12-25 (updated 2027-01-01: the old Messages menu item removed, AC-28a)
**Status**: In Progress

## Summary

Everywhere the Drup app lets two people call each other, they can now also chat, WhatsApp style: text, photos, voice notes, short videos and a location pin, with ticks, typing, replies, emoji reactions and a push that you can answer straight from the notification. Riders who share one trip also get a temporary group chat (riders only, the same group spec 0010 calls). Chat is open for the same time as calling (from when a driver is matched until 15 minutes after the trip), then read only, and everything, files included, is deleted 30 days after it was sent. It runs on what Drup already has: drup-api with Socket.IO for live delivery, MongoDB for messages, Cloudinary for private media, and Firebase push. The phone keeps its own copy in a local database (drift), so chats open instantly and messages typed offline send when the connection comes back.

> Spec numbers: this is **drupapp spec 0012**. The older repo `../drup logistic` also has a spec 0012 (onboarding roles and navigation), so cite this one as `drupapp spec 0012`.

## Rationale

Reasoning and options: see [rationale.md](rationale.md).

## Requirements

**User stories**:
- As a rider, I want to message my driver from the trip screen, so that I can say exactly where I'm standing without a call in a noisy terminal.
- As a driver, I want one tap replies like "I'm here", so that I can answer without typing while I drive.
- As a rider on a shared trip, I want a group chat with the other riders, so that we can agree where to meet the car.
- As a delivery sender, I want to chat with my driver, so that I can send a photo of the gate or the parcel.
- As a rider or driver, I want to send a voice note, a photo, a short video or my location, so that I can show rather than explain.
- As anyone in a chat, I want to see ticks and "typing…", and reply from the notification, so that it feels like the chat app I already use.
- As anyone in a chat, I want to report an abusive message, so that Drup can act on it.
- As a Drup admin, I want to read a ride's chats and handle reports, with every view logged, so that I can settle complaints fairly.
- As the business, I want every message and file deleted after 30 days, so that we keep as little personal data as we can.

**Acceptance criteria** (the contract):

*Switches and who can chat*
- **AC-1**: Two new config values in `systemConfig`: `chat_enabled` (default `true`) and `group_chat_enabled` (default `true`; group chat also needs `chat_enabled`). `GET /api/v1/config/app` returns them as `chat` and `groupChat`. The app reads them fresh, through `AppConfigRepository`, each time a ride screen, the Chats screen or a chat opens. While that read is loading, or if it fails, or if the value is false, the Chat buttons, the Chats menu item and the Group chat button are hidden. When chat is off, every app chat route answers 403 "Chat isn't available right now." Group chat routes answer the same when group chat is off. Stored messages stay and are deleted on schedule. A switch change takes effect the next time a screen opens; there is no live push for it.
- **AC-2**: One to one chats exist only between the pairs that may call each other (drupapp spec 0009, AC-2 and AC-26): the ride's rider (`rideUserId(ride)`) and the ride's current driver. On a shared ride, that means the driver and each passenger, with the chat keyed by that passenger's own ride (`passengers[].ride`). On an app delivery, the sender and the driver. Recipients and stop contacts are never in a chat. Anyone else gets 403 "You can't chat on this ride."
- **AC-3**: A shared ride's group chat has the riders who are members of the spec 0010 group (`groupMembers(host)` in `src/utils/callWindow.js`). The driver is never a member. The chat can first be opened once the group has at least 2 members. Anyone who has been a member can read it until it is deleted.
- **AC-4**: Sending (messages, reactions, uploads) is open exactly while the matching calling window is open. For a one to one chat that is the spec 0009 AC-3 window for that pair (`callingForRide` / `seatCalling`). For a group chat it is the rider's group seat window (`groupSeatCalling`). So no chat opens before a driver is matched, and sending closes 15 minutes after the rider leaves the trip. Outside the window, sending gets 403 "This chat has closed." Reading stays open to members until the chat is deleted.
- **AC-5**: A one to one chat is keyed by ride and driver. If the ride's driver changes (a driver cancel and a new accept), the old driver's chat closes at once for both people and stays read only, and the new driver gets a new, empty chat. The new driver never sees the old chat. If an earlier driver later takes the same ride again, their earlier chat with that rider opens again (same ride and driver, same chat).
- **AC-6**: People in a chat see each other's first name, profile photo (or first letter) and a role line: "Driver", "Rider", or "Sender" on a delivery. Group members see first names and photos (spec 0010 AC-3), each with the role line "Rider" in the Members list. Last names and phone numbers are never shown.

*Retention*
- **AC-7**: Every message is deleted 30 days after it was sent. Its photo, voice note or video file is deleted from Cloudinary between 30 and 31 days after upload, and never before its message. A chat record is deleted 30 days after its last message (any new message, system notices included, pushes that date on; reactions do not). The phone deletes its own copies on the same 30 day rule, judged by the server's `createdAt` for each message (never the phone's clock), checking when the app starts and every 24 hours while it runs. Signing out wipes every chat, message and file from the phone.
- **AC-8**: A reported message is copied into its report (text, kind, and a copy of its media in a kept folder), inside the report request itself. If the media copy fails, the report is not saved and the reporter sees "We couldn't send your report. Please try again." The copy is kept while the report is open and deleted 30 days after an admin closes it.

*Sending and receiving*
- **AC-9**: A text message holds up to 2000 characters. Tapping Send shows the bubble at once with a clock icon and sends `POST /api/v1/chats/:chatId/messages` with a `clientId` (a UUID made on the phone). Sending the same `clientId` again returns the message already saved (200), never a second copy.
- **AC-10**: Every other member's phone receives a new message within 2 seconds while its app is open, through the socket event `chat:message` sent to their `person:<userId>` room. The phone ignores a message it already has (same id or `clientId`). A `chat:receipt` or `chat:reaction` that names a message the phone doesn't have yet is ignored; the next catch up (AC-12) brings it in. Messages show in server order (message id), never by the phone's clock.
- **AC-11**: A message written while offline waits in the phone's outbox with a clock icon. It sends by itself when the connection returns, in the order written for each chat. Retries come after 2, 5, 15 and 30 seconds, then every 60 seconds while online, and right away when the connection or the app comes back. A message the server refuses (403 closed, 422 invalid) turns red with "Not sent. Tap to retry." and the choices Retry or Delete. A waiting message stays at the bottom of the chat, below anything that arrives meanwhile, until the server saves it; then it takes its place in server order.
- **AC-12**: When the app opens, when the socket reconnects, and when a chat opens, the phone asks for messages after the newest one it has (`GET /api/v1/chats/:chatId/messages?after=<id>`) and refreshes the Chats list, so nothing sent while it was away is missed.
- **AC-13**: A person can send at most 10 messages in any 10 seconds across all chats. Beyond that they get 429 "You're sending messages too fast. Wait a moment and try again." Limits are kept in the same store `src/middleware/rateLimiter.middleware.js` already uses.

*Media*
- **AC-14**: Photos come from the camera or the gallery (`image_picker`). The phone shrinks each one to at most 1600 px on the long side as JPEG before upload, and the server refuses anything over 10 MB. While uploading, the bubble shows the photo with a progress ring. Tapping it opens it full screen with pinch to zoom. A photo may carry a caption of up to 1000 characters.
- **AC-15**: For a voice note, the person holds the mic button to record (AAC in `.m4a`, using `record`), slides left to cancel, and releases to send. A recording under 1 second is dropped with the hint "Hold to record". At 2 minutes the recording stops and sends by itself. While recording, the others see "recording audio…". The bubble shows play and pause, a waveform, the length, and a 1x, 1.5x or 2x speed button (`just_audio`); the speed picked stays for the next note. Pressing the mic before the microphone is allowed shows the explainer (AC-42) and records nothing; the next hold records. No recording starts during a call ("You can't record a voice note during a call."), a call that starts mid hold throws the note away, and a playing note pauses when a call starts. The server takes a voice note of up to 10 MB in M4A or AAC (`audio/mp4`, `audio/aac`, `audio/m4a`, `audio/x-m4a`; `.m4a`, `.aac`, `.mp4`) and measures its length with Cloudinary's `duration`, never the phone's: no length refuses it ("We couldn't read that voice note. Please record it again."), and up to 2 seconds over 2:00 is allowed and stored as 2:00.
- **AC-16**: A video is recorded (capped at 30 seconds) or picked. A picked video longer than 30 seconds is refused with "Videos can be up to 30 seconds." The phone compresses it to about 720p with `video_compress` and makes a preview image (JPEG, at most 1 MB, sent as `thumb` with the video). The server refuses a video over 25 MB or a preview over 1 MB, and deletes both files when it refuses either. The bubble shows the preview with a play icon and the length. Tapping plays it full screen (`video_player`). A video may carry a caption. The phone refuses a video once its length rounds past 30 seconds (30.5 s or more), and a shrunk copy over 25 MB ("That video is too big to send, even after shrinking. Videos can be up to 25 MB."); the server allows up to 2 seconds over 30 s and stores such a video as 30 s. The preview is optional on the server (a video still sends without one) and JPEG only. Gallery offers photos and videos together and refuses any other file ("That file isn't a photo or a video. Please choose another one."). No video recording starts during a call ("You can't record a video during a call."). The video file downloads only when tapped, to save mobile data; its preview downloads when the bubble shows.
- **AC-17**: A location pin sends the phone's current position (`geolocator`) with an address label (`geocoding`). Before it sends, a sheet shows the address with a "Send location" button, so the person sees what they share. The server trims the label and cuts it at 200 characters (an empty label becomes "Shared location"). The bubble shows a small lite mode Google map with the pin and the label. If the map can't load (no Google Play services or no connection), the bubble shows a card with a pin icon, the label and "Open in Maps": the card shows when the phone has no connection, or when no map has appeared within 8 seconds. Tapping either opens Google Maps at that spot.
- **AC-18**: Media is uploaded first, with `POST /api/v1/chats/:chatId/media`, which returns a `mediaToken`. The token is valid for 1 hour, for that chat and that uploader only. The message is then sent with the token. A photo waiting in the outbox is uploaded again once its token is 50 minutes old, so a send never reaches the server with an expired token. A token can be used for one message only (a unique index on `media.publicId`; a second use gets 422). A failed upload can be retried on its own. The server checks type, size and length (Cloudinary's reported `duration`) and refuses a breach with 422 and plain words, deleting the uploaded file.
- **AC-19**: Media files are private Cloudinary assets in `drup/chat/<YYYY-MM-DD>/`. Members (and admins) receive download links that work for 1 hour. The phone downloads each file into its own storage and shows it from there. When a link has expired before the download, the phone asks `GET /api/v1/chats/:chatId/messages/:messageId/media` for a fresh one.

*WhatsApp touches*
- **AC-20**: Ticks on your own messages: a clock while waiting, one grey tick once saved on the server, two grey ticks once delivered to every other member who was in the chat when it was sent, and two blue ticks once all of them have read it. "In the chat when it was sent" means `joinedAt` at or before the message and no `leftAt` before it; if no such member is left, the message keeps one tick. Delivered and read are per person, not per phone: the first of their devices to report counts. The phone reports "delivered" when the push arrives (even with the app closed) or when the message comes in over the socket or a catch up. It reports "read" when the message is on screen in an open chat. Some Android makers (Tecno, Infinix, Xiaomi) stop apps running in the background, so on those phones the second tick may only appear once the app opens; this is accepted.
- **AC-21**: "typing…" or "recording audio…" shows in the chat header within 1 second ("Ada is typing…" in a group). It clears 5 seconds after the last signal, or when the message arrives.
- **AC-22**: Swiping a message right (or long press, then Reply) puts a quote of it above the composer. The sent message shows the quote, and tapping the quote scrolls to the original when it is still loaded, marking it for a moment; when it isn't, the phone says "That message isn't loaded. Scroll up to find it." A long press opens a bottom sheet with the reactions (AC-23), Reply and Copy. Reply and the reactions show only while sending is open, and only on a saved message that isn't a system notice; Copy shows on any message with text and copies it as you see it (someone else's numbers stay masked). A swipe that starts in Android's Back strip at the left edge (about the first 30 dp) goes to Back; this is accepted, since long press, then Reply, covers it.
- **AC-23**: Long press shows six reactions: 👍 ❤️ 😂 😮 😢 🙏. Each person has at most one reaction per message: picking the same one removes it, picking another changes it. Reactions show under the bubble with a count, and the others see changes within 2 seconds. Reacting works only while sending is open. A reaction sends no push, doesn't count as unread, and doesn't move the chat up the Chats list. Each change is saved in one database update, so two quick taps never leave two reactions from one person. A phone that missed a change (offline, or the socket dropped) shows it once it reads that message again: every page of messages it fetches updates the reactions of messages it already holds, and it reads the newest 50 when a chat opens and when the connection comes back. A reaction is never queued offline: when the server can't be reached or refuses it, the reaction goes back to what it was and the person sees plain words.
- **AC-24**: In driver mode, while sending is open and the composer is empty, chips show above it: "I'm here", "On my way", "Running 5 minutes late", "Where exactly are you?". One tap sends the chip's text. The chips also show while a reply is pending, and a chip tap carries that quote.
- **AC-25**: Phone numbers are hidden: any run of digits, optionally starting with `+`, that may include spaces, dots, dashes or brackets and holds 10 or more digits shows as "•••". This applies to message text and captions in chats, Chats list previews, reply quotes and pushes, but not to location labels. It depends on who is looking: the sender always sees their own text as written (on every device), and everyone else sees it masked. For a reply quote, "the sender" is whoever wrote the quoted message. A date written as one long run of digits may also be masked; that is accepted. The server keeps the original text, and admins and report copies see the original.

*Push*
- **AC-26**: Each message sends a push to every other member, except members who muted the chat (unless mentioned, AC-35) and members who have left. The push is data only, high priority, on the Android channel `drup_chat` ("Messages"). The app shows one Android MessagingStyle notification per chat (chat title, sender first names, recent messages) with two actions: Reply (inline text) and Mark as read. A reply sends a message with a new `clientId`, even when the app is closed. Tapping the notification opens the chat. While the app is in front with a live socket, no system notification shows for chats (badges and the open chat cover it). The push's background code never opens the drift database: it reports "delivered" over HTTP and keeps each chat's last 8 notification lines in SharedPreferences, cleared when the chat is opened or read. Reply from the notification sends with the stored access token and never refreshes the login in the background; if the token has expired, it keeps the text and shows "Open Drup to send your reply", and the app sends it on next open. The preview is the masked text, cut at 200 characters, or "📷 Photo", "🎤 Voice note (0:12)", "🎥 Video" or "📍 Location". System notices send no push.
- **AC-27**: Mute and Unmute sit in the chat's menu. A muted chat shows a muted icon in the Chats list and still counts unread messages.

*Chats screen and placement*
- **AC-28**: The rider and driver menus get a "Chats" item next to "Calls", with a badge for the total unread from `GET /api/v1/chats/unread` (shown as 99+ above 99). The Chats screen lists chats newest first by last message, 20 at a time as you scroll, with pull to refresh. A chat with no message yet is not listed; it is still reached from its ride's Chat button. Each row shows the avatar (stacked avatars for a group), the title (the other person's first name, "Sender" as the fallback on a delivery for the driver, or "Shared ride" for a group), the last message preview (with ticks if it's yours), the time, an unread count (shown as 99+ above 99), a muted icon, and a "Chat closed" tag. Rider mode lists the chats where the person is the rider or sender; driver mode lists their driver chats; the mode is the role in their login token. Row times use the phone's time zone: the time (12 or 24 hour, as the phone is set) for today, "Yesterday", then "d MMM" (with the year when not this year). Loading shows placeholder rows. Empty shows "No chats yet. Chats with your driver show up here." ("…with your riders…" in driver mode). An error shows plain words with Try again.
- **AC-28a** (added 2027-01-01): The old "Messages" item is removed from both menus (rider and driver), with its screen (`lib/features/passenger/ui/screens/messages_screen.dart`, a placeholder whose list was always empty) and its `/messages` route (`AppRoutes.messagesRoute`, used only by the two menu items). "Chats" is the one place for conversations, so nobody opens an empty screen thinking their messages are lost.
- **AC-29**: A Chat button with an unread badge sits next to every in app Call button: the rider's trip screen driver card (`ride_status_screen.dart`), the rider's ride details (`ride_details_screen.dart`), the driver's ride detail (the rider card, or each passenger on a shared ride, `driver_ride_detail_screen.dart`), the sender's delivery driver card (`delivery_driver_card.dart`) and the driver's Sender card. The "Riding with" card (`riding_with_card.dart`) gets a Group chat button. Each Chat button shows while the pair may chat (AC-4) or a chat between them already exists (then it opens read only). Where a ride has more than one chat with the caller as a member (a replaced driver), the button opens the newest. Each target is at least 48 by 48 px.
- **AC-30**: The chat's top bar shows a Call icon that starts the spec 0009 call (one to one) or the spec 0010 group call (group). It shows only when that call is allowed right now, by the same rules `CallButton` and `RidingWithCard` use. The menu holds Mute or Unmute, plus Members in a group.
- **AC-31**: Once sending has closed, the composer is replaced by "This chat is closed. You can read it until 24 Jan." (the chat's `expiresAt`, as "d MMM" in the phone's time zone). An open chat swaps to this bar on its own: the phone sets a timer for `closesAt` and fetches the chat again when it fires, and the server sends `chat:updated` whenever the ride's status, seats or driver change.
- **AC-32**: The chat shows date separators in the phone's time zone (Today, Yesterday, then "d MMM", with the year when not this year), system notices centred in small text, and the sender's first name above their bubbles in a group. Body text is at least 16 px. Every touch target is at least 48 by 48 px. Every animation honours `prefersLessMotion(context)`.

*Group chat*
- **AC-33**: A group chat starts with the notice "Riders on this trip can chat here. Messages are deleted after 30 days." Once it exists, it gets notices as the group changes: "Ada joined the trip" (her seat is matched to the host's driver), "Tunde was dropped off", and "Kemi left the trip" (cancelled or no show). The notice posts when the seat changes. The member's `leftAt` is set when they drop out of `groupMembers(host)`, which for a drop off is 15 minutes later, so a dropped off rider can still send during those 15 minutes. From `leftAt` on, they get no pushes and don't count for ticks, but can still read and still receive live `chat:*` events.
- **AC-34**: A rider who joins the group later sees every earlier message.
- **AC-35**: Typing `@` in a group lists the current members. The list shows photos, so two riders with the same first name can be told apart. A picked name is written into the text as `@Ada` and the member's id goes into `mentions[]`; the highlight is drawn from `mentions[]` matched to member names. A mentioned member gets the push even if they muted the chat, worded "Ada mentioned you: …".

*Deliveries*
- **AC-36**: On a delivery chat, the driver sees the sender as "Sender" (the title fallback and role line), and the sender sees "Driver". Recipients never get a chat.

*Reports and admin*
- **AC-37**: Long pressing someone else's message offers Report, with these reasons: "Harassment or threats", "Inappropriate content", "Scam or fraud", "Something else", plus an optional note of up to 500 characters. A person can report a message once; a second try gets 409 "You've already reported this message." After reporting, they see "Thanks. Our team will look into it." System notices and your own messages can't be reported (403).
- **AC-38**: `GET /api/v1/admin/rides/:rideId/chats` (new permission `rides.chats`) returns the ride's chats, including, on a host ride, its passengers' chats and the group chat, with original text and media links. Without `chatId` it returns the ride's chats with their latest 50 messages each; paging further back (`before`) needs a `chatId`. It is read only. Every call is recorded with `recordAudit` (action `chat.view`, the ride id and the chat ids).
- **AC-39**: `GET /api/v1/admin/chat-reports?status=open|closed` lists reports newest first, 20 per page. `PATCH /api/v1/admin/chat-reports/:id` with a note closes a report and sets `deleteAt` to 30 days later. Both are audited.
- **AC-40**: The drup-admin ride detail page gets a read only "Chats" section, and drup-admin gets a "Chat reports" page to read and close reports.

*Errors, permissions, security*
- **AC-41**: Every error a person sees in chat is plain words from an `ApiError`, translated in `ErrorInterceptor` / `plainServerMessage`, or the app fallback "Something went wrong with the chat. Please try again."
- **AC-42**: Camera, microphone and location are each asked for through `showPermissionExplainer` before the system prompt: "Drup needs your camera to send photos and videos", "Drup needs your microphone to record voice notes", "Drup needs your location to share where you are". Recording a video asks for the camera, then the microphone if it hasn't been granted yet, each with its own explainer (for a video the microphone line is "Drup needs your microphone to record sound with your videos."). If the person refuses, nothing is sent. If they refused for good, a plain hint with an Open settings button shows.
- **AC-43**: All chat traffic goes over HTTPS and secure sockets only. Messages are stored in MongoDB and media in Cloudinary, both encrypted at rest by those services. Chats are not end to end encrypted, so admins can read them (AC-38).

## Decision

**Chosen option**: Option 1: Extend Drup's own stack (drup-api REST plus Socket.IO, MongoDB with TTL indexes, private Cloudinary media, Firebase push, and a drift database on the phone).

You build chat on the servers and services Drup already runs, reshaping the unused `Message` model and keying every chat to a ride, so the existing calling rules decide who may chat and when.

**Implementation skills**: `socket-io` (`claude-dev-suite/claude-dev-suite`, drup-api `.agents/skills/socket-io/`) · `firebase-expert` (`jeffallan/claude-skills`, drup-api `.agents/skills/firebase-expert/`) · `cloudinary-transformations` (`cloudinary-devs/skills`, drup-api `.agents/skills/cloudinary-transformations/`) · `mongodb-schema-design` (`mongodb/agent-skills`, drup-api `.agents/skills/mongodb-schema-design/`) · `zod` (`pproenca/dot-skills`, drup-api `.agents/skills/zod/`) · `javascript-typescript-jest` (`github/awesome-copilot`, drup-api `.agents/skills/javascript-typescript-jest/`) · `flutter-apply-architecture-best-practices`, `flutter-add-widget-test`, `dart-add-unit-test`, `flutter-implement-json-serialization` (`flutter/agent-plugins`, `.claude/skills/<name>/`)

## Feature design

**Where the code lives**:
- drup-api: `src/models/chat.model.js` (new), `src/models/message.model.js` (reshaped), `src/models/messageReport.model.js` (new), `src/services/chat.service.js` (rewritten), `src/services/chatMedia.service.js` (new: upload, links, the media token), `src/utils/maskPhones.js` (new), `src/utils/chatAccess.js` (new: who may read and send, built on `callWindow.js`), `src/routes/chat.route.js` (rewritten, mounted at `/chats`), ride scoped open routes in `src/routes/ride.route.js`, `src/jobs/chatRetention.jobs.js` (new, started in `src/server.js`), admin `src/admin/routes/chat.admin.route.js` with service and validator, a `RIDES_CHATS` permission in `src/admin/constants/permissions.js`, and config keys in `src/constants/chat.js`, `systemConfig.service.js` and `appConfig.controller.js`.
- drupapp: `lib/features/chat/{model,provider,repository,service,ui}` following the calls feature layout. `service/` holds the drift database (`chat_database.dart`), the outbox (`chat_outbox.dart`), the media cache (`chat_media_store.dart`), the recorder and player (`voice_recorder.dart`, `voice_player.dart`) and the push glue (`chat_push.dart`). `ui/` holds `chats_screen.dart`, `chats_menu_item.dart`, `chat_screen.dart` and `widgets/` (bubbles, composer, `chat_button.dart`); `provider/chat_list_notifier.dart` holds the Chats list, the menu total and each ride's chats for its Chat button. Plus routes in `ApiRoutes` and `app_router.dart`, socket events in `socket_events.dart`, the `drup_chat` channel in `push_notifications.dart`, `chat` and `groupChat` in `AppConfigRepository`, and the menu items in both drawers.
- drup-admin: the ride detail Chats section and the Chat reports page.

**Data model sketch** (confirmed; Mongoose, timestamps on):

| Entity | Field | Type | Notes |
|---|---|---|---|
| **Chat** | `kind` | `'direct' \| 'group'` | required |
| | `ride` | ObjectId → Ride | required. Direct: the rider's own ride (a shared passenger's `passengers[].ride`). Group: the host ride |
| | `driver` | ObjectId → Driver \| null | required for direct (the driver profile at creation), null for group |
| | `rideType` | String | copied from the ride (`individual`, `shared_2`, `shared_3`, `delivery`) |
| | `members[]` | `{ user → User (req), role: 'rider' \| 'sender' \| 'driver' (req), joinedAt (req), leftAt \| null, deliveredUpTo → Message \| null, readUpTo → Message \| null, mutedUntil \| null }` | `deliveredUpTo` and `readUpTo` are message ids (ObjectIds are time ordered), and only move forward (`$max`) |
| | `lastMessage` | `{ kind, text (original), senderId, senderName } \| null` | short copy for the Chats list |
| | `lastMessageAt` | Date \| null | |
| | `expiresAt` | Date | required. `createdAt` + 30 days, then `lastMessageAt` + 30 days (every new message, system notices included, moves it on; reactions don't) |
| **Message** | `chat` | ObjectId → Chat | required |
| | `sender` | ObjectId → User \| null | null for a system notice |
| | `kind` | `'text' \| 'photo' \| 'voice' \| 'video' \| 'location' \| 'system'` | required |
| | `text` | String \| null | up to 2000 for text and system; an optional caption of up to 1000 on photo and video |
| | `media` | `{ publicId, resourceType ('image' \| 'video'), format, mime, sizeBytes, durationMs, width, height, thumbPublicId, waveform[] } \| null` | required for photo, voice and video. Voice notes are Cloudinary `video` resources. `waveform` holds up to 48 numbers from 0 to 1, for voice only |
| | `location` | `{ lat, lng, label } \| null` | required for location |
| | `replyTo` | `{ message (ObjectId), senderId → User, senderName, kind, text (up to 200) } \| null` | a copy of the quoted message taken when the reply is saved, built on the server from the `replyTo` id the phone sends; the quoted message must be in the same chat and not a system notice. `senderId` is the quoted message's `sender`. `text` is its original text or caption (null for voice and location), cut at 200 characters, but never inside a number: a cut that lands inside a run AC-25 would mask moves back to before that run |
| | `mentions[]` | ObjectId → User | group only, must be current members |
| | `reactions[]` | `{ user → User, emoji }` | emoji is one of the six; at most one per user |
| | `clientId` | String (UUID) | required unless `system` |
| **MessageReport** | `message`, `chat`, `ride`, `reporter` | ObjectIds | all required. `message` is an id only (the original gets deleted) |
| | `reason` | `'harassment' \| 'inappropriate' \| 'scam' \| 'other'` | required |
| | `note` | String \| null | up to 500 |
| | `copy` | `{ senderId, senderName, kind, text (original), media { publicId, resourceType, format, mime, durationMs } \| null, location \| null, sentAt }` | media copied into `drup/chat-reports/<reportId>/` |
| | `status` | `'open' \| 'closed'` | default `open` |
| | `closedBy` → Admin, `closedAt`, `closeNote` | | set on close |
| | `deleteAt` | Date \| null | `closedAt` + 30 days |

Indexes and constraints:
- Chat: unique `{ kind: 1, ride: 1, driver: 1 }`. `{ 'members.user': 1, lastMessageAt: -1 }` for the Chats list. TTL on `{ expiresAt: 1 }` with `expireAfterSeconds: 0`.
- Message: `{ chat: 1, _id: -1 }` for paging, unread counts and ticks (all positions compare message ids). Unique `{ sender: 1, clientId: 1 }`, partial where `clientId` exists. Unique `{ 'media.publicId': 1 }`, partial where it exists, so one upload can't be attached twice. TTL on `{ createdAt: 1 }` with `expireAfterSeconds: 2592000` (30 days); changing that later needs `collMod`, not a rebuilt index.
- MessageReport: unique `{ message: 1, reporter: 1 }`, plus `{ status: 1, createdAt: -1 }`. No TTL index: the retention job deletes due reports after removing their media.
- The old `Message` fields (`ride`, `senderRole`, `senderName`, `content`, `messageType`, `imageUrl`, `readAt`) and their two indexes are removed. Old documents (no `chat` field) are deleted by a one off script, `scripts/migrate-chat-messages.js`.

**State transitions**:
- Chat sending: `not open` (no driver matched yet) → `open` (trip live) → `closing` (trip ended, `closesAt` set, 15 minute window) → `read only` (window passed, or the driver was replaced) → deleted (at `expiresAt`). Sending state is never stored. It is worked out on each request from `chatAccess` (AC-4, AC-5), and `sendOpen` plus `closesAt` are returned with the chat.
- Message on the phone: `pending` (outbox) → `sent` (server saved it, one tick) → `delivered` → `read`. Also `pending` → `failed` → `pending` (Retry), or deleted locally (Delete).
- Group membership (a member entry): joined (seat matched to the host's driver) → left (`leftAt` set once they drop out of `groupMembers(host)`: at once for cancelled or no show, 15 minutes after a drop off; can still read).
- Report: `open` → `closed` (admin, `deleteAt` set) → deleted by the retention job.

**API surface** (app routes use `protect`; `{ success, message, data }` envelope; every chat route also checks AC-1):

| Endpoint | Method | Key inputs | Key outputs | Auth | Key errors |
|---|---|---|---|---|---|
| `/api/v1/rides/:rideId/chat` | POST | `rideId` (the rider's own ride, or the passenger's ride for a driver) | chat (below); creates it if missing (upsert on the unique key) | rider of that ride, or its current driver | 403 not a pair, 400 "You can chat once a driver accepts your ride." |
| `/api/v1/rides/:rideId/group-chat` | POST | `rideId` (the rider's own ride; the host is found with `hostRideFor`) | group chat; created when the group has 2 or more members | a group member | 403 group off or not a member, 409 "The group chat opens once another rider joins your trip." |
| `/api/v1/chats` | GET | `before` (the previous page's `nextCursor`, optional: opaque to the phone, built from the last row's `lastMessageAt` and chat id so equal times never skip), `limit` (default 20, max 50), `rideIds` (comma list of up to 20, optional, for ride screen buttons) | `{ chats: [{ chatId, kind, rideId, rideType, title, photo, members, lastMessage { id, kind, text (masked), senderId, senderName }, lastMessageAt, unreadCount, muted, sendOpen, closesAt, expiresAt, call }], nextCursor }`. Without `rideIds`: only chats with a message, newest `lastMessageAt` first. With `rideIds`: every chat on those rides with the caller as a member, empty and closed ones included, newest chat first, no paging (`nextCursor` null) | the caller is a member (one member entry matching both the caller and the mode's role); rider mode returns rider and sender roles, driver mode returns driver | 422 "We couldn't load your chats. Please try again." for a cursor or ride id list it can't read |
| `/api/v1/chats/unread` | GET | none | `{ total }` (sum of each chat's unread, each capped at 100) for the caller's mode | authenticated | none |
| `/api/v1/chats/:chatId` | GET | none | chat with `members[]` (`userId`, `firstName`, `photo`, `role`, `deliveredUpTo`, `readUpTo`, `joinedAt`, `leftAt`), `sendOpen`, `closesAt`, `muted`, `call` (what the Call icon may start; null while sending is closed) | member | 403, 404 |
| `/api/v1/chats/:chatId/messages` | GET | `before` or `after` (message id, optional), `limit` (default 50, max 100) | messages (masked text, media links valid 1 hour, reactions, replyTo), newest first for `before`, oldest first for `after` | member | 403 |
| `/api/v1/chats/:chatId/messages` | POST | `clientId` (req), `kind` (req), `text`, `mediaToken`, `location {lat,lng,label}`, `replyTo`, `mentions[]` | message, 201 (200 when the `clientId` was seen before) | member, sending open | 403 closed, 422 invalid or expired token, 422 "The message you're replying to is no longer available." (bad id, another chat, or gone) or "You can't reply to that message." (a system notice), checked after the closed check, 429 |
| `/api/v1/chats/:chatId/media` | POST multipart (written to a temp file on disk, not memory) | `file` (req), `thumb` (video, JPEG up to 1 MB), `kind` (`photo`, `voice` or `video`), `durationMs`, `width`, `height`, `waveform` | `mediaToken`, `previewUrl` (1 hour link) | member, sending open | 413 too big, 422 wrong type or too long, 429 (30 uploads in 10 minutes) |
| `/api/v1/chats/:chatId/messages/:messageId/media` | GET | none | fresh links `{ url, thumbUrl }` | member | 404 gone |
| `/api/v1/chats/:chatId/messages/:messageId/reaction` | PUT | `emoji` (one of six, or null to remove) | `reactions[]` | member, sending open | 403 "This chat has closed.", 404 "That message is no longer available.", 422 "Choose one of the six reactions." or "You can't react to that message." (a system notice), 429 "You're reacting too fast. Wait a moment and try again." (30 a minute) |
| `/api/v1/chats/:chatId/delivered` | POST | `upTo` (message id) | `deliveredUpTo` | member | 404 |
| `/api/v1/chats/:chatId/read` | POST | `upTo` (message id) | `readUpTo` (also moves `deliveredUpTo`) | member | 404 |
| `/api/v1/chats/:chatId/mute` | PUT | `muted` (bool) | `muted` | member | 403 |
| `/api/v1/chats/:chatId/messages/:messageId/report` | POST | `reason` (req), `note` | 201 (media copied before saving) | member, not the sender | 409 already reported, 403 own message or system notice, 503 media copy failed |
| `/api/v1/admin/rides/:rideId/chats` | GET | `chatId` (optional), `before` (needs `chatId`) | chats and messages with original text and links | admin with `rides.chats`, audited | 403, 404 |
| `/api/v1/admin/chat-reports` | GET | `status`, `page` | reports with copies and links | admin with `rides.chats` | 403 |
| `/api/v1/admin/chat-reports/:id` | PATCH | `status: 'closed'`, `note` | report | admin with `rides.chats`, audited | 409 already closed |

The existing driver read `GET /api/v1/rides/:rideId/passengers` also returns each passenger's own `rideId` (their `passengers[].ride`), which their one to one chat is keyed by (AC-2), so each passenger gets their own Chat button (AC-29).

The old `/api/v1/chat/:rideId/*` routes and the socket handlers for `chat:message` and `chat:read` are removed (no app ever used them).

**Socket** (sent to `person:<userId>` rooms, as in spec 0009):
- Server to phone: `chat:message` `{ chatId, message }` · `chat:reaction` `{ chatId, messageId, reactions }` · `chat:receipt` `{ chatId, userId, deliveredUpTo, readUpTo }` · `chat:typing` `{ chatId, userId, firstName, state }` · `chat:updated` `{ chatId }` (membership or window changed; the phone fetches the chat again).
- Phone to server: `chat:typing` `{ chatId, state: 'typing' | 'recording' | 'idle' }`, at most once every 3 seconds, sent on only to members while sending is open. The socket keeps each chat's "may send" answer for 30 seconds, so typing doesn't read the database every time.
- `chat:message`, `chat:reaction` and `chat:receipt` go to every member of the chat, including those with `leftAt` (they can still read). Pushes skip them.
- `chat:updated` is sent to the chat's members from the ride status changes (matched, arriving, started, completed, cancelled), driver changes (cancel and new accept) and seat changes (spec 0010's seat paths) in `src/services/ride.service.js`.

**Push** (data only, `priority: high`, through the spec 0009 sender to the person's tokens; the app builds the notification itself):
`{ type: 'chat_message', chatId, messageId, kind, chatTitle, isGroup, senderName, senderPhoto, preview, rideId, rideType, mentioned, sentAt }`, with an FCM TTL of 24 hours (after that the phone catches up on open, AC-12). The whole data payload must stay under FCM's 4 KB limit: `preview` is cut at 200 characters and `senderPhoto` is a small image link. Android channel `drup_chat`, importance high. Notification id = the hash of `chatId`, so one notification per chat.

**Value sourcing**:

| Action | Value produced / displayed | Source |
|---|---|---|
| Open a one to one chat | the two members and their roles | `rideUserId(ride)` (role `sender` when `rideType` is `delivery`, else `rider`) plus the user behind `ride.driver` (role `driver`); for a shared passenger, the passenger's own ride |
| Open a group chat | members | `groupMembers(hostRideFor(ride))` from `callWindow.js`, synced into `members[]` (new ones added, gone ones given `leftAt`) on open, send, list, and the seat change hooks |
| Any send | `sendOpen`, `closesAt` | one to one: `callingForRide` / `seatCalling` for that pair, plus `chat.driver` equal to `ride.driver`; group: `groupSeatCalling(host, seat)`; worked out per request, never stored |
| Chats list | title and photo | the other member's `User.firstName` and `User.profileImage`; "Sender" when that is missing on a delivery for the driver; "Shared ride" plus member photos for a group; "Drup user" when the account is gone |
| Chats list | which chats | the caller's chats in their mode that have a message (`lastMessageAt` set); chats opened but never written in are left out and stay reachable from the ride's Chat button |
| Chats list | `lastMessage.id` (for ticks on your own last message) | the newest message in the chat by `_id`, looked up per listed row; not stored on the chat |
| Chats list | `unreadCount` | count of messages in the chat with `_id` after my `readUpTo` and a `sender` that isn't me (system notices excluded), counted with a limit of 100; one count per listed chat (20 per page), fine at this scale |
| Menu badge | `total` | `GET /chats/unread`: the sum of each of the caller's chats' capped unread counts, shown as 99+ above 99 |
| Read and delivered | `readUpTo`, `deliveredUpTo` | the `upTo` message id posted by the phone, checked to be in that chat, saved with `$max` |
| Chats list | `muted` | my `mutedUntil` is in the future (Mute sets it to `expiresAt`) |
| Read only bar | "read it until <date>" | `chat.expiresAt`, formatted in the phone's local date |
| Ticks | delivered or read | the other members with `joinedAt` at or before `message.createdAt` and no `leftAt` before it, each with `deliveredUpTo` or `readUpTo` at or after the message id (from `GET /chats/:chatId` and `chat:receipt`); no such member means one tick |
| Delivered with the app closed | `upTo` | `messageId` in the push data, posted over HTTP from the FCM background handler with the stored access token, without opening drift and without refreshing the login (skipped silently if the token has expired; reported on next open) |
| Notification lines | last 8 messages per chat | SharedPreferences, keyed by `chatId`, written by the push handler and cleared on open or read |
| Reply with an expired token | the reply text | SharedPreferences, sent by the app on next open; the notification shows "Open Drup to send your reply" |
| Waiting bubble position | where it sits | the bottom of the chat until the server returns its id, then server id order |
| Who sees the original text | masked or not | the viewer: a message's own sender always gets the original, everyone else gets `maskPhones(text)` |
| Who sees a quote's original text | masked or not | `replyTo.senderId`: the person who wrote the quoted message gets the original, everyone else gets `maskPhones(replyTo.text)`. The phone shows "You" as the quote's name when `senderId` is the viewer |
| Reactions on messages the phone already holds | `reactions[]` | every page from `GET /chats/:chatId/messages` (catch up, older pages, and a read of the newest 50 when a chat opens or the socket reconnects) overwrites the stored reactions of each message it returns; a live `chat:reaction` does the same for one message |
| Chat button target | which chat | while the pair may chat, `POST /rides/:rideId/chat`; once sending has closed, the newest chat for that ride (by `createdAt`) that lists the caller as a member, from `GET /chats?rideIds=`, opened read only without a new open request |
| Chat button ride id | the ride a passenger's chat is keyed by | the rider's own ride on the rider's screens; `rideId` on each passenger from `GET /rides/:rideId/passengers` on the driver's shared ride |
| Dates and times on the phone | separators, row times, the closed bar date | the phone's own time zone and locale through `intl`; 12 or 24 hour from `MediaQuery.alwaysUse24HourFormat` |
| Rider or driver list | which chats `GET /chats` returns | `req.user.role` from the login token |
| Typing line | name and state | the `chat:typing` payload (`firstName` filled in by the server from `User`) |
| Masked text | "•••" | `maskPhones(text)` in `src/utils/maskPhones.js`, applied when a message, preview, quote or push leaves the server for a member; admins get raw `text` |
| Media upload | `mediaToken` | a JWT signed with `CHAT_MEDIA_SECRET` (audience `chat-media`, 1 hour), carrying `chatId`, `uploaderId`, `publicId`, `resourceType`, `format`, `mime`, `sizeBytes`, `durationMs` (from Cloudinary's upload result for voice and video, else from the phone), `width`, `height`, `thumbPublicId`, `waveform` |
| Media links | `url`, `thumbUrl` | `cloudinary.utils.private_download_url(publicId, format, { resource_type, type: 'private', expires_at: now + 3600 })`, through a new `privateMediaLink(publicId, format, resourceType, ttlSeconds)` beside `privateImageLink` in `src/utils/cloudinaryUpload.js` (today's helper is images only); `format` is the stored upload format, so voice (`m4a`) and video (`mp4`) links match their files |
| Media folder | `drup/chat/<YYYY-MM-DD>/` | the server's UTC upload date |
| Voice waveform | `waveform[]` | the `record` amplitude stream every 100 ms, mapped from dBFS to 0..1 with a -50 dBFS floor, then the loudest reading in each of 48 equal shares |
| "recording audio…" while a hold lasts | how often it is sent | `recording` every 4 seconds: past the server's 3 second limit for one state, inside the other phone's 5 second timeout |
| Upload time limits | when an upload gives up | dio's send limit of 5 minutes and reply limit of 2 minutes, for uploads only (its send limit covers the whole body, so the usual 30 seconds would fail big files on slow data) |
| Video length and preview | `durationMs`, `thumb` | `video_compress` on the phone; length checked against Cloudinary's `duration` |
| Location label | `label` | `geocoding` reverse lookup on the phone, shown in the confirm sheet before sending; "Shared location" when the lookup fails or the label is empty; trimmed and cut at 200 characters (`LABEL_MAX`) by the server |
| Push preview | `preview` | masked text cut at 200 characters, or the kind label with `durationMs` as m:ss |
| Push `mentioned` | true or false | the recipient's id is in `message.mentions` |
| Report copy media | kept file | Cloudinary upload from a fresh private download link into `drup/chat-reports/<reportId>/`, done before the report is saved (a failure answers 503 and saves nothing) |
| Map fallback | card instead of a map | shown when `connectivity_plus` reports no connection, or when the lite mode map has not appeared within 8 seconds |
| Outbox photo token age | upload again or reuse | the time the token was received, stored with the waiting photo; uploaded again once it is 50 minutes old (10 minutes short of its 1 hour life) |
| Chat button badge | unread count | `GET /chats?rideIds=` for the screen's rides, then live from `chat:message` |
| Call icon in a chat | which call, enabled | the chat's `call` field from the server (`{ kind: 'direct', rideId, calleeId }` or `{ kind: 'group', rideId }`), null while sending (the same window as calling, AC-4) is closed. A driver's call names the ride they drive (the host ride for a joined passenger) and the passenger; a rider's names their own ride and the driver, the same call the ride's Call button starts. Shown only when `call` is set, `audioCalls` (plus `groupCalls` for a group) is on, and `closesAt` has not passed |
| Quick replies | chip texts | fixed constants in `lib/features/chat/model/quick_replies.dart` |
| Phone retention | what to delete | local `createdAt` older than 30 days, and chats past `expiresAt` |

**Key invariants**:
- One chat per (`kind`, `ride`, `driver`), enforced by the unique index. Opening a chat is an upsert, so two taps never make two chats.
- A message is never saved twice for the same (`sender`, `clientId`), and an upload (`media.publicId`) is attached to at most one message.
- At most one reaction per person per message, set or cleared in a single update (an update pipeline, never a separate `$pull` and `$push`).
- Every position (paging cursors, `readUpTo`, `deliveredUpTo`, unread counts) compares message ids, never dates.
- Only a current member may send, react or upload, and only while `chatAccess` says sending is open. Reading needs membership (past or present).
- A driver is never a member of a group chat. A recipient or stop contact is never a member of any chat.
- `deliveredUpTo` and `readUpTo` only move forward, and `readUpTo` never trails `deliveredUpTo` (read moves both).
- A media file is never deleted before the message that uses it: messages are deleted at 30 days, and media date folders at 31 days or later.
- The masked text is what other members see. The original reaches only its sender's own devices, admins and report copies, never another member's phone or push.
- Only one server runs the retention job at a time: a lease row in a small `jobleases` collection (`_id` the job name, `owner`, `lockedUntil` 30 minutes ahead, `doneThrough` the last folder date deleted as `YYYY-MM-DD`), taken by an upsert that fails on a duplicate key while another server holds it. `doneThrough` is saved after each day, so a failed day is tried again on the next run.
- On its first run (no `doneThrough` yet), the retention job deletes the folder that is 31 days old and the 30 days before it, to catch folders from testing or a late deploy.
- Mentions and reply targets are checked on the server: mentions must be current members, and reply targets must be in the same chat.
- Every chat message pushed to a person is one they could read with `GET /chats/:chatId/messages`.

**Security model**:
- Riders, senders and drivers read only the chats they are (or were) members of, and write only while sending is open (AC-2 to AC-5). The token's role picks rider or driver mode, so a person's own rides never mix the two lists.
- Media is private on Cloudinary. Links last 1 hour and go only to members and admins. The upload endpoint checks type by MIME and extension (`image/jpeg`, `image/png`, `image/webp`, `image/heic`; `audio/mp4`, `audio/aac`, `audio/m4a`; `video/mp4`), size and length.
- Admins need the new `rides.chats` permission. Every chat view and report action goes through `recordAudit`.
- Personal data (names, photos, messages, voice, location) is in scope for Nigeria's data protection rules (the NDPA). That is why there is 30 day deletion, minimal display (first names only, phone numbers hidden), audited admin access, and a sign out wipe on the phone.
- Logs never contain message text, captions or locations: only ids, kinds, sizes and error causes.
- Rate limits: 10 messages per 10 seconds per user, 30 uploads per 10 minutes per user, 30 reactions per minute per user, typing at most every 3 seconds. They use the store `src/middleware/rateLimiter.middleware.js` already uses; with several API instances that store must be shared for the limits to hold exactly.

**Configuration required**:
- `CHAT_MEDIA_SECRET` (drup-api): signs the media tokens. Add it to the Joi schema (required when `NODE_ENV` is `production`) and to `.env.example`.
- Existing `CLOUDINARY_CLOUD_NAME`, `CLOUDINARY_API_KEY` and `CLOUDINARY_API_SECRET` must be set (chat media uploads fail with 503 "Sending photos and voice notes isn't available right now." when they are empty).
- `systemConfig` keys `chat_enabled` and `group_chat_enabled` (admin switches, no env).
- nginx in front of drup-api must accept chat uploads: `client_max_body_size` of at least 30m and a 120 second read timeout on `/api/v1/chats/`.
- drupapp: no new `.env` keys. Android: `CAMERA` permission for recording photos and video (an `AndroidManifest.xml` change). New native plugins (`drift` with `sqlite3_flutter_libs`, `record`, `just_audio`, `video_compress`, `video_player`) mean a full `shorebird release`, not a patch.

**Critical test scenarios** (each maps to an acceptance criterion):
- Happy path: a rider sends text to the matched driver, the driver's open app shows it within 2 seconds, and ticks go one, two grey, then blue as the driver reads. Verifies **AC-9**, **AC-10**, **AC-20**.
- Idempotent send: the same `clientId` posted twice returns one message; an offline message sends once on reconnect. Verifies **AC-9**, **AC-11**.
- Window: sending is refused with 403 "This chat has closed." 15 minutes after drop off, while reading still works; a replaced driver gets a new chat and the old one is read only. Verifies **AC-4**, **AC-5**.
- Auth: a rider from another ride, a delivery recipient, and the driver on a group chat each get 403; a non member gets 403 on media links. Verifies **AC-2**, **AC-3**, **AC-19**.
- Retention: messages older than 30 days are gone (TTL), the retention job deletes the 31 day old media folder and due reports, and an open report keeps its copy. Verifies **AC-7**, **AC-8**.
- Media: a 2 minute 10 second voice note or a 40 second video is refused with 422 and its upload deleted; an expired `mediaToken` is refused. Verifies **AC-15**, **AC-16**, **AC-18**.
- Masking: "call me on 0803 123 4567" reaches the other phone and the push as "call me on •••", and the admin sees the original. Verifies **AC-25**, **AC-38**.
- Push: a muted member gets no push except when mentioned; Reply from the notification sends a message with the app closed. Verifies **AC-26**, **AC-35**.
- Group: a third rider joining sees all earlier messages and the "joined the trip" notice; the driver can't open the group. Verifies **AC-33**, **AC-34**, **AC-3**.
- Switch off: with `chat_enabled` false, buttons and the menu item are hidden and routes answer 403. Verifies **AC-1**.

## Build plan

Tracer Bullet, as both repos use: slice 1 runs a thin thread through every layer (text only, one to one, rider and driver), then each slice thickens one strand and is checked on a real phone before the next. The data model is the target; its fields land in the slice that first needs them.

**Slice 1: text chat, rider and driver, end to end**
1. drup-api: add `src/constants/chat.js`, the `chat_enabled` and `group_chat_enabled` config keys, and the `chat` and `groupChat` fields in `GET /config/app`; satisfies **AC-1**.
2. drup-api: create `chat.model.js`, reshape `message.model.js` (text and system kinds first, `clientId`, all indexes including both TTLs), and add `scripts/migrate-chat-messages.js`; satisfies **AC-7**, **AC-9**.
3. drup-api: `src/utils/chatAccess.js` (pairs, window, driver replacement, built on `callWindow.js`) and the open route `POST /rides/:rideId/chat`; satisfies **AC-2**, **AC-4**, **AC-5**, **AC-6**.
4. drup-api: `GET /chats/:chatId`, `GET` and `POST /chats/:chatId/messages` (idempotent, rate limited, message id cursors), the `chat:message` socket emit, `chat:updated` from the ride status and driver change paths, removal of the old `/chat/:rideId` routes and the old `chat:message`, `chat:typing` and `chat:read` handlers in `src/services/socket.service.js` (around lines 280 to 286, so no stale handler survives with the new payloads), and Jest tests; satisfies **AC-5**, **AC-9**, **AC-10**, **AC-13**, **AC-31**, **AC-41**.
5. drupapp: `lib/features/chat` skeleton, the drift database (chats, messages, outbox tables; opened only by the main app, never by background code), the repository, the outbox with retries and bottom of chat waiting bubbles, server id ordering, catch up on open and reconnect, ignoring events for unknown messages, and the `chat:message` socket event; satisfies **AC-10**, **AC-11**, **AC-12**.
6. drupapp: `chat_screen.dart` with bubbles, the composer, date separators and the read only bar (with the `closesAt` timer and `chat:updated` refresh); `chat_button.dart` beside `CallButton` on the rider trip screen and the driver ride detail; `chat` in `AppConfigRepository`; widget and unit tests; satisfies **AC-1**, **AC-29**, **AC-31**, **AC-32**, **AC-41**.

**Slice 2: ticks, typing, push, mute**
7. drup-api: `delivered` and `read` routes, `chat:receipt`, `chat:typing` relay, `mute`, and the `chat_message` push (skipping senders, muted members and members who left); satisfies **AC-20**, **AC-21**, **AC-26**, **AC-27**.
8. drupapp: tick rendering, typing line, the `drup_chat` channel with a MessagingStyle notification (last 8 lines per chat in SharedPreferences), Reply and Mark as read actions (background handler, no login refresh, "Open Drup to send your reply" when the token has expired), the background delivered report over HTTP, no chat notifications while the app is in front with a live socket, and Mute in the menu; satisfies **AC-20**, **AC-21**, **AC-26**, **AC-27**.

**Slice 3: Chats screen and every Chat button**
9. drup-api: `GET /chats` with the cursor, `rideIds`, unread counts and role filtering, plus `GET /chats/unread`; satisfies **AC-28**, **AC-29**.
10. drupapp: `chats_screen.dart` (skeleton, empty, error, pull to refresh, paging), Chats menu items with the unread badge in both drawers, Chat buttons on the remaining screens (rider ride details, driver shared passengers), the Call icon in the chat header, the phone's 30 day cleanup, and the sign out wipe; satisfies **AC-7**, **AC-28**, **AC-29**, **AC-30**.

**Slice 4: photos, location and media retention**
11. Gate before building media: upload a test photo, an `m4a` (as a `video` resource) and an `mp4` as Cloudinary `private` files, make `private_download_url` links for each, and confirm an Android phone downloads all three and plays the audio and video from the downloaded file. If any fails, stop and route back through `/architect`; satisfies **AC-19**.
12. drup-api: `chatMedia.service.js` (private upload into the date folder from a disk temp file, `mediaToken`, the unique `media.publicId` index, the new `privateMediaLink` helper, fresh link route), photo and location message kinds, `CHAT_MEDIA_SECRET`, the nginx upload size and timeout, and `src/jobs/chatRetention.jobs.js` (daily at 03:00 Africa/Lagos; takes a lease lock in Mongo so only one server runs it; remembers the last folder date it deleted and deletes only `drup/chat/<date>/` folders from the day after that up to 31 days ago, both resource types); satisfies **AC-7**, **AC-14**, **AC-17**, **AC-18**, **AC-19**.
13. drupapp: attach sheet (Camera, Gallery, Location) behind permission explainers, photo compression, upload with a progress ring and retry, the media cache, the full screen viewer, captions, and the lite mode map bubble with its card fallback; satisfies **AC-14**, **AC-17**, **AC-18**, **AC-19**, **AC-42**.

**Slice 5: voice notes**
14. drup-api: voice kind (`video` resource type, a 2 minute check against Cloudinary's `duration`, `waveform`); satisfies **AC-15**, **AC-18**.
15. drupapp: hold to record with slide to cancel (`record`), the recording typing state, the waveform bubble with speed control (`just_audio`), and the microphone explainer wording; satisfies **AC-15**, **AC-21**, **AC-42**.

**Slice 6: videos**
16. drup-api: video kind with the thumbnail upload and a 30 second, 25 MB check; satisfies **AC-16**, **AC-18**.
17. drupapp: record or pick (30 second cap), `video_compress`, the preview bubble, and full screen `video_player`; satisfies **AC-16**.

**Slice 7: replies, reactions, quick replies, hidden numbers**
18. drup-api: `replyTo` checks and its saved copy (with `senderId`, cut never inside a number), the reaction route (one update pipeline per change) and `chat:reaction`, and `maskPhones` applied per viewer (the sender gets the original) to messages, previews, quotes and pushes, with tests; satisfies **AC-22**, **AC-23**, **AC-25**.
19. drupapp: swipe to reply, the quote bar and quoted bubble, the long press menu (reactions, Reply, Copy), reactions kept in step (`chat:reaction`, every fetched page, and a read of the newest 50 on open and reconnect), and driver quick reply chips; satisfies **AC-22**, **AC-23**, **AC-24**.

**Slice 8: shared ride group chat**
20. drup-api: `POST /rides/:rideId/group-chat`, member syncing (`leftAt` when a rider drops out of `groupMembers`), the group switch, mentions, `chat:updated` on seat changes, and notices from the seat change paths (matched to the host's driver, `dropped_off`, `cancelled`, `no_show`); satisfies **AC-1**, **AC-3**, **AC-33**, **AC-34**, **AC-35**.
21. drupapp: the Group chat button on `riding_with_card.dart`, the group header (members, stacked avatars, Call group icon), sender names on bubbles, the `@` picker, and `groupChat` in `AppConfigRepository`; satisfies **AC-29**, **AC-30**, **AC-32**, **AC-35**.

**Slice 9: deliveries**
22. drup-api and drupapp: delivery chats between sender and driver, "Sender" and "Driver" labels, and Chat buttons on `delivery_driver_card.dart` and the driver's Sender card; satisfies **AC-2**, **AC-29**, **AC-36**.

**Slice 10: reports and admin**
23. drup-api: `messageReport.model.js`, the report route (media copied before the report is saved, 503 on failure, system notices refused), admin chat and report routes with `rides.chats` and `recordAudit`, and report deletion in the retention job; satisfies **AC-8**, **AC-37**, **AC-38**, **AC-39**.
24. drupapp: Report in the long press menu (reasons, note, thanks message); satisfies **AC-37**.
25. drup-admin: the ride detail Chats section and the Chat reports page; satisfies **AC-40**.
26. Release: switch `.env` to the live API, run a full `shorebird release android` for the new plugins and the manifest change, then check on two phones (rider and driver) and, for slice 8, three; satisfies **AC-43** and confirms every slice on device.

*Tidy up (added 2027-01-01)*
- drupapp: remove the "Messages" item from `passenger_app_drawer.dart` and `driver_app_drawer.dart`, delete `messages_screen.dart`, and remove `messagesRoute` from `app_routes.dart` and `app_router.dart`; `flutter analyze` and the drawer tests stay green; satisfies **AC-28a**.

## Consequences

**Positive**:
- Riders and drivers can coordinate without a phone call, and with photos, voice and location where words fail, at no per message cost.
- One rule decides who can call and who can chat (`callWindow.js`), so the two features can never disagree.
- Chats open instantly and survive bad signal at airports, thanks to the phone database and the outbox.
- 30 day deletion and masked phone numbers keep the personal data held small and short lived.

**Negative / tradeoffs**:
- Not end to end encrypted. Drup can read chats, which is a trust and legal responsibility, and the audit log must be watched.
- More moving parts on your VPS: a daily retention job with a lock, and media uploads through drup-api (videos up to 25 MB pass through the server and nginx).
- Five new native plugins mean a full Shorebird release, a bigger APK, and more native code that can break on Android updates.
- The phone database adds a schema to migrate whenever chat fields change.
- The phone number filter will sometimes hide a harmless long number (a booking reference) and can be got round by spelling digits out.
- Cloudinary storage and bandwidth grow with media; private download links can't be served from Cloudinary's CDN cache the way public ones are.
- Media can outlive its message by up to a day (the date folder rule), which is still well inside the promise.
- iOS gets the chat screens but not the Android MessagingStyle reply until its own slice.
- Phones whose makers stop background apps (common in Nigeria: Tecno, Infinix, Xiaomi) may get pushes late and show the second tick only once the app opens.
- A reply from a notification after the login has expired waits until the person opens Drup.

**Neutral**:
- The unused `Message` model, its routes and its socket send handler are replaced. The `chat:typing` socket event stays, with a new payload.
- A new admin permission (`rides.chats`) must be granted to the right admin roles (`npm run seed:roles` or the roles screen).
- The `drup_chat` notification channel appears in Android settings as "Messages", where people can change its sound.

## Follow-up

- [ ] Grant `rides.chats` to the admin roles that handle complaints, and decide which roles those are.
- [ ] Confirm the MongoDB host encrypts data at rest (Atlas does by default; a self hosted MongoDB on the VPS needs encrypted storage) before claiming AC-43.
- [ ] iOS slice: notification reply (UNTextInputNotificationAction), push delivery reports, and the camera and microphone usage strings.
- [ ] Agent Skills to consider for the new packages (registry listings found during design, not yet checked or installed): `madteacher/mad-agents-skills@flutter-drift` (drift), `thienqo/flutter-skills@flutter-notifications` (local notifications), `evanca/flutter-ai-rules@firebase-messaging` (FCM), `ariaramin/flutter-skills@flutter-video-player-production-engineering` (video_player). No credible skill was found for `record`, `just_audio` or `video_compress`.
- [ ] Optional MCP: the official Cloudinary Asset Management MCP server (`npx @cloudinary/asset-management-mcp`, with a dev key) would let the agent check uploads and the 30 day deletes live during slices 4 and 10.
- [ ] `/sync` after the build: a `lib/features/chat/AGENTS.md` (the drift schema, outbox and push glue), the new packages in root `AGENTS.md`, and the chat routes and retention job in drup-api's `AGENTS.md` (including the cron gotcha line).
- [ ] A way to record a voice note without holding a finger down (tap to start, tap to send, like WhatsApp's lock), for people who find holding hard; hold to record is the only way today (AC-15).
- [ ] The phone's picker leaves a copy of every picked or taken photo in the app's cache (`cache/<uuid>/`, and `scaled_*` files) since slice 4; delete it once the photo is sent, refused or given up, as slice 6 does for videos.
- [ ] Group chat follows the open known issue A52 in `docs/known-issues.md` (riders left on a cancelled host ride): whatever is decided there also decides who stays in the group chat.
