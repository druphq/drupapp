# 0012. In app chat: decision record

This is the reasoning behind [index.md](index.md). You don't need it to build; it explains why.

## Context

Riders and drivers already call each other inside Drup (drupapp spec 0009), and riders on one shared trip can call as a group (drupapp spec 0010). A call isn't always the right tool. At a loud airport kerb, while driving, or when a picture says it faster ("this is the gate"), people reach for a chat app. Today that means swapping phone numbers and moving to WhatsApp, which takes the conversation out of Drup: no record if something goes wrong, no way to step in on harassment, and riders' numbers end up with drivers for good.

The forces in play:
- **Who and when is already decided.** `src/utils/callWindow.js` holds the rules for who may contact whom and for how long (from driver matched until 15 minutes after the trip, per seat on shared rides, with spec 0010's group membership). A second, separate rule set for chat would drift from it.
- **Retention is a product promise.** Messages must disappear after 30 days, files included, which matters under Nigeria's data protection rules (the NDPA) for names, photos, voice and location.
- **The network is poor where it matters most.** Airports and roads mean dropped signal, so sending must survive going offline, and the chat must open without waiting on the server.
- **The team is small and the VPS is one box.** Every new service, account or bill has a real operating cost. drup-api already runs Socket.IO, MongoDB, Cloudinary and Firebase push.
- **Something already exists.** drup-api has an unused, ride scoped `Message` model (text and image), REST routes and socket handlers, with no app screens. It keys chat by ride alone, which can't tell a host rider's driver chat from the shared ride group (both would use the host ride id), and it has no read state per member, no media beyond an image URL, and no deletion.
- **WhatsApp is the reference.** People expect ticks, typing, voice notes, replies, reactions and answering from the notification. Anything less feels broken.

If nothing is decided, people keep moving to WhatsApp with their phone numbers, and the unused chat code rots.

## Options considered

### Option 1: Extend Drup's own stack

Chat lives in drup-api: a `Chat` record per conversation (keyed by ride, kind and driver), a reshaped `Message` collection with a 30 day TTL index (MongoDB deletes expired documents by itself), media as private Cloudinary files in dated folders that a daily job deletes, Socket.IO for live events, Firebase for push, and a drift (SQLite) database on the phone with an outbox.

**Pros**:
- No new vendor, account or monthly bill; it reuses what drup-api already runs and its conventions (`ApiError`, `asyncHandler`, `recordAudit`, `callWindow.js`).
- Who can chat, and when, comes from the same code as calling, so the two features always agree.
- Full control of deletion: TTL indexes for messages and chats, a dated folder sweep for files.
- Admin reading and reports fit the existing admin API and audit log.

**Cons**:
- The most code to write and own: receipts, typing, the outbox and the notification reply are all yours.
- Media passes through the VPS on upload (up to 25 MB per video).
- Not end to end encrypted.

### Option 2: Firebase Firestore chat

The app already has `cloud_firestore` and `firebase_storage`. Messages would live in Firestore with a TTL policy, files in Firebase Storage with a 30 day bucket lifecycle rule, and Firestore's offline cache would replace drift.

**Pros**:
- Live sync and offline cache come built in; no socket code for messages.
- File deletion at 30 days is a bucket rule, with no job to run.

**Cons**:
- Drup signs people in with its own codes, not Firebase Auth, so Firestore security rules would need custom tokens minted by drup-api and a copy of the who and when rules written again in rules language. That second rule set is exactly the drift risk above.
- Ride data lives in MongoDB, so membership and window changes would have to be mirrored into Firestore.
- Admin reading and the audit log would sit outside the admin API.
- Firestore is billed per document read, which grows with every chat opened.

### Option 3: A hosted chat service (an in app chat SDK)

Use a hosted chat provider's SDK and backend: channels per ride, their push, moderation tools and Flutter UI kit.

**Pros**:
- Ticks, typing, reactions, media and moderation come ready made; the fastest route to a polished chat.
- Their servers carry the load and the media.

**Cons**:
- A monthly bill per active user, in dollars, for a Naira business.
- Ride membership and windows must be synced into their channels from drup-api, so the rules live in two places anyway.
- Messages and media sit with a third party, which adds a data processing agreement and makes "deleted after 30 days" depend on their retention settings.
- Their UI kits fight the app's own design system (`context.colors`, `prefersLessMotion`).

### Option 4: Keep the existing ride scoped `Message` model as it is

Build app screens on today's `/chat/:rideId` routes and socket handlers, adding fields only where needed.

**Pros**:
- The least server change; routes and handlers already exist.

**Cons**:
- It keys chat by ride alone, so a host rider's chat with the driver and the shared ride group would share one channel.
- No per member read state (needed for group ticks), mute, chat list, or idempotent sends; adding them means reshaping it anyway.
- No retention or media deletion at all.

## Rationale

Option 1 wins because the hardest part of this feature isn't messaging; it's the rule for who may talk to whom and for how long, and that rule already exists, tested, in `callWindow.js`. Every other option either writes it again somewhere else (Firestore rules, a vendor's channel membership) or can't express it (the old ride scoped model). Keeping chat next to calling means a driver who is replaced, a rider dropped off, or a no show is cut off from chat by exactly the same code that cuts off calls.

The rest follows from the forces in Context. Thirty day deletion is two TTL indexes plus a daily job that deletes whole dated Cloudinary folders, which also clears uploads that never became messages, with no tracking of each file. Poor signal is handled by a phone database and an outbox, with a `clientId` on every send so a retry can never duplicate. Media stays private with links that expire after an hour. Cloudinary's own expiring links for "authenticated" files need its paid token feature, so the build uses Cloudinary's `private` files with expiring download links, the pattern `privateImageLink` already uses. That keeps your intent (private files, links that go dead) on the plan you're on. Because links expire, the phone downloads each file once and shows it from its own storage, which also makes media work offline.

Some answers were refined while designing. The voice note bubble needs a waveform, so `media.waveform` (up to 48 numbers) joins the media fields. Upload first, then send needs a way to tie an upload to a message without a new collection, so the upload returns a signed `mediaToken` carrying the file's details. One to one chats are keyed by driver as well as ride, so a replacement driver gets a fresh chat (your answer to the new driver question). End to end encryption was weighed and set aside: it rules out admin reading and report copies, which you chose, and it would add key handling across devices that a small team shouldn't take on for 30 day trip chats.

A cross check by a second model (2026-12-25) found 28 groups of details the first draft left open, and all were closed with the recommended fixes. The main ones: every position (paging, read and delivered) compares message ids rather than dates, to avoid ties; push background code never opens drift and never refreshes the login, to avoid a locked database and a token rotation race; the retention job takes a lock and remembers where it stopped, because every API instance runs the cron; a media token works for one message only; and reports copy their media before they are saved. The suggestion to replace the media token with stored pending uploads was declined, because the unique `media.publicId` index closes the reuse gap without a new collection and its own cleanup.


### Calls made while building slice 3 (confirmed 2026-12-25)

Four details the spec left open were settled in the build, then confirmed by you:

- **Chats with no message stay out of the Chats list.** A tap on Chat and back would otherwise leave an empty row with no preview or time. That's not how chat apps people already use behave. The chat is still reached from its ride's Chat button. Runner up: list them after the rest.
- **The last message's id is looked up per row, not stored.** Ticks on a row need it. Reading the newest message by `_id` costs one indexed read per row (20 a page), needs no data model change, and can't drift from the real newest message. Runner up: store `lastMessage.id` on every send, which saves the read but changes the model and leaves older chats without it.
- **`call` is null while sending is closed.** Calling and sending share one window (AC-4), so a null call means no Call icon. The phone still checks the calls switch and `closesAt`. Runner up: always send the target and let the phone decide, which shows the same result with more data on the wire.
- **The driver's passengers read returns each passenger's `rideId`.** Each passenger's chat is keyed by their own ride (AC-2), and the driver already sees that seat. Runner up: a separate route to resolve it, which adds a request per passenger for nothing.

The list's `before` cursor carries the chat id as well as `lastMessageAt`, so chats with the same last message time are never skipped between pages.

### Calls made while building slice 4 (confirmed 2026-12-26)

Six details the spec left open were settled in the build, then confirmed by you:

- **The retention job's first run looks back 30 days past its cutoff.** With no memory of a last deleted day, it would otherwise delete only the folder exactly 31 days old, and any older folder from testing or a late deploy would stay in Cloudinary for ever. Thirty more days is about 30 quick calls, once. Runner up: only the cutoff day.
- **The lock and the last deleted day live in a `jobleases` collection.** One row per job, nothing new to run, and later jobs (report cleanup) can reuse it. Runner up: a row in `SystemConfig`, which needs no new collection but mixes admin settings with job state.
- **Location labels are cut at 200 characters on the server.** Real addresses fit easily, it matches the push preview length, and a long label is cut rather than refused, so a pin never fails to send over its wording. Runner up: no cap, which lets any length into the database and pushes.
- **A waiting photo is uploaded again once its token is 50 minutes old.** The token lasts an hour; the 10 minutes spare covers slow networks and a phone clock that runs a little off. Runner up: send with the old token and upload again only after a 422, which saves an upload now and then but adds a failed round trip.
- **The map card shows with no connection, or when no map appears within 8 seconds.** Google's lite map gives no clear failure signal, so the spec's "fails to load" needed a rule. Eight seconds covers both cases the spec names without leaving a grey box for long. Runner up: a shorter wait, which shows the card on slow phones whose map would have loaded.
- **A confirm sheet shows the address before a pin sends.** A location is personal, and one look prevents sending the wrong spot. Runner up: send at once on tapping Location.

### Calls made while building slice 5 (confirmed 2026-12-26)

Voice notes left these open. Each was settled in the build, then confirmed by you:

- **Hold to record is the only way to record, for now.** It is the pattern people know from WhatsApp, and TalkBack users can double tap and hold. It is hard for anyone who can't keep a finger down, so a tap to start, tap to send mode is a follow-up. Runner up: build that mode now, which costs a composer change for a rarer need.
- **A voice note can be up to 10 MB.** Two minutes of AAC is about 1 to 2 MB, so this never refuses a real note and keeps the photo's limit, which the upload route already holds. Runner up: a tighter cap near 3 MB, which saves little and needs its own words.
- **The server allows 2 seconds over 2:00 and stores such a note as 2:00.** The phone stops itself at 2:00, but the encoded file can read a little longer, and refusing the phone's own longest note would be wrong. A 2:10 note is still refused. Runner up: no grace, which refuses some notes the phone made correctly.
- **A note Cloudinary reads no length for is refused.** The length decides the 2 minute rule, and the phone's own number could be faked. Runner up: trust the phone's length, which is easy to get round.
- **M4A and AAC are taken under every name phones use for them** (`audio/x-m4a` and the `.mp4` extension too). Android and some browsers label the same file differently. Runner up: only the spec's first list, which refuses real files over a label.
- **The waveform floor is -50 dBFS, and each of the 48 bars shows the loudest reading in its share.** Quieter readings are room noise, and the loudest per share keeps short words visible. Runner up: averages, which flatten speech into a thin line.
- **"recording audio…" is sent every 4 seconds while the hold lasts.** That is past the server's 3 second limit for one state, so none is dropped, and inside the other phone's 5 second timeout, so the line never blinks out. Runner up: every 3 seconds, which some sends would hit the limit on.
- **Sliding 110 px left cancels.** Far enough not to cancel by accident, near enough for a thumb. Runner up: 80 px, which a wobbly hold can reach.
- **The speed picked (1x, 1.5x, 2x) stays for the next note.** People who like fast notes like them for all of them. Runner up: back to 1x each time.
- **Pressing the mic before it is allowed shows the explainer and records nothing; the next hold records.** A hold that started recording after the system prompt would catch whatever happened while the person read it. Runner up: start recording once allowed, mid hold.
- **No recording starts during a call, a call that starts mid hold throws the note away, and a call pauses a playing note.** A call owns the microphone and the speaker. Runner up: let them run together, which records the call or plays over it.
- **The Open Settings hint shows only once the microphone is refused for good.** One ordinary "Don't allow" can still be asked again, so sending people to Settings then is a step too far. Calls keep their spec 0009 rule of hinting after any refusal. Runner up: the calls' rule for both.

### Calls made while building slice 6 (confirmed 2026-12-26)

Videos left these open. Each was settled in the build, then confirmed by you:

- **The server allows 2 seconds over 30 s and stores such a video as 30 s; the phone refuses from 30.5 s.** As with voice, a camera stopped at 30 s and the shrinking can make a file that reads a little longer. A 40 s video is still refused. Runner up: no grace, which refuses the camera's own longest clip.
- **The preview image is optional on the server, and JPEG only.** A lost preview should never stop a video sending; the bubble falls back to a plain tile. Its link is always made as a JPEG, so other types would break it. Runner up: require it, which fails a video over its picture.
- **The video downloads only when tapped; its preview downloads when the bubble shows.** Mobile data costs real money for most Drup users, and the preview already shows what the video is. Runner up: download on Wi Fi by itself, which needs a connection type check and more storage.
- **Gallery offers photos and videos together and refuses any other file.** One row is fewer choices (Hick's law), and Android's picker can offer documents, which must not go down the photo path. Runner up: separate photo and video rows.
- **The attach sheet reads "Take a photo", "Record a video", "Photo or video from your gallery", "Location".** Plain verbs, most used first. Runner up: icons only, which some people can't read.
- **Recording a video asks for the microphone with its own line ("Drup needs your microphone to record sound with your videos."), and no video recording starts during a call.** The voice note line would be wrong here, and a call owns the microphone. Runner up: reuse the voice line.
- **Uploads may take 5 minutes to send and 2 minutes for the reply.** dio's send limit covers the whole body, so the usual 30 seconds would fail a 25 MB video on slow data. Runner up: no limit, which can leave an upload hanging for ever.
- **A shrunk copy over 25 MB is refused on the phone with its own words.** Uploading it only to be refused would waste the person's data. Runner up: let the server refuse it.

### Calls made before building slice 7 (confirmed 2026-12-26)

Two gaps came up when slice 7 was about to start. Each was settled here before any code, with you confirming the pick:

- **A reply quote stores the quoted message's sender id (`replyTo.senderId`).** AC-25 says the sender always sees their own text, but a quote is someone else's message copied into a new one, and the old `replyTo` shape gave no way to tell whose text it was. Storing the id when the reply is saved costs one small field, keeps working after the original message is deleted (it always goes first, being older), and lets the phone label a quote of your own message "You". The quote's text is cut at 200 characters, but never inside a number, because masking happens later, per viewer, and a number cut in half would have too few digits to be caught. Runner up: look the sender up from the original message each time a quote is read, which needs no new field but costs a read per quote and masks even the author's own number once the original is gone.
- **Reactions are refreshed from every page of messages the phone reads, plus the newest 50 on open and reconnect.** Catch up only asks for messages newer than the newest one the phone has, so a reaction change missed while offline on an older message would otherwise never arrive. Reading the newest page again when a chat opens or the connection comes back costs one request and no server change, and covers where nearly all reactions happen. Older messages pick up their reactions when you scroll up to them. Runner up: a `reactionsAt` time on each message with an index and a "changed since" read, which covers every message but adds an index, a route and a cursor to keep for a small benefit. Living with missed reactions was set aside because counts could stay wrong for the whole life of the chat.

Two smaller rules were written in with them: a reply can't quote a system notice (the phone never offers Reply on one), and a quote of a voice note or location has no text, so the phone shows its kind label instead.

### Calls made while building slice 7 (confirmed 2026-12-26)

Replies and reactions left these open. Each was settled in the build, then confirmed by you:

- **A bad reply and a bad reaction each get their own words and codes.** A reply quoting a message that's gone, in another chat or not a real id gets 422 "The message you're replying to is no longer available."; quoting a system notice gets 422 "You can't reply to that message." A reaction gets 422 "Choose one of the six reactions.", 422 "You can't react to that message." on a notice, 404 for a missing message, 403 once closed and 429 past 30 a minute. The reply is checked after the closed check, so a closed chat always says so first. Runner up: one generic refusal, which tells the person nothing.
- **A reaction is never queued offline.** It goes back at once with plain words. Reacting offline is rare, and a queued reaction could reach the server after sending has closed and fail where nobody sees it. Runner up: an outbox kind for reactions, which adds code for a late failure.
- **The driver chips still show while a reply is pending, and a chip tap carries the quote.** "I'm here" in answer to "Where are you?" is exactly the case chips exist for. Runner up: hide them while quoting.
- **The long press menu is a bottom sheet, and tapping the reactions under a bubble opens it too.** A sheet is a pattern people know, with big targets near the thumb (Fitts's law), and it works the same for every kind of bubble. Runner up: a popup over the bubble like WhatsApp, which is fiddly for long or tall bubbles.
- **Copy copies the text as you see it.** The phone never receives someone else's hidden numbers, so masked text is all there is, and that keeps AC-25's promise. Runner up: none possible without sending the original to the phone.
- **A swipe replies once the bubble has moved 64 px; it follows the finger to 96 px. A quote tap marks the original for 1.2 seconds.** 64 px is past an accidental drag yet short for a thumb, and a little over a second is long enough to spot. Runner up: 48 px, which vertical scrolls with a slight sideways drift would trigger.
- **A swipe that starts in Android's Back strip goes to Back.** Android decides this before the app sees the touch, and an app can exclude at most 200 dp of an edge, not a whole list. From about 46 dp in, swiping works, and long press, then Reply, is always there. Runner up: none an app can build.

## Evidence

**Existing code this builds on** (read during design, 2026-12-25):
- drup-api `src/models/message.model.js`, `src/services/chat.service.js`, `src/routes/chat.route.js`, `src/validators/chat.validator.js` and the `chat:*` handlers in `src/services/socket.service.js`: the unused ride scoped chat being replaced.
- drup-api `src/utils/callWindow.js`: `seatCalling`, `rideCalling`, `callingForRide`, `groupSeatCalling`, `groupMembers`, `hostRideFor`, `groupFor`.
- drup-api `src/utils/cloudinaryUpload.js` (`uploadToCloudinary`, `deleteFromCloudinary`, `privateImageLink`), `src/partner/mediaSweep.js` (a batched media sweep to copy), `src/middleware/upload.middleware.js` (multer limits per upload kind).
- drup-api `src/services/push.service.js` (`buildMessage`, channels), `src/config/socket.config.js` (`emitToUser`), `src/admin/utils/auditLogger.js` (`recordAudit`), `src/admin/constants/permissions.js` (`RIDES_*`).
- drupapp `lib/features/calls/` (layout to mirror; `CallButton`, `RidingWithCard`), `lib/core/notifications/push_notifications.dart` (channels and the missed call notification), `lib/features/app_config/app_config_repository.dart` (fail closed switches).
