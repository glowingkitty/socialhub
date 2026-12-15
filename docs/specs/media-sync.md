# Media sync: devices keep media, the server only relays

Owner decision (Marco, 6 Dec 2026, 23:39), after one of his own chat photos showed a grey
"Expired" box on his iPhone. Like WhatsApp and Signal: **media lives on the devices**. The server
holds encrypted blobs only until every recipient device has fetched them. Applies to photos,
videos, voice messages and files in one-to-one and group chats, on web, iPhone, iPad and Mac.
View-once and timed media ([chat media](chat-media.md)) and
[disappearing messages](disappearing-messages.md) keep their own, shorter rules.

Code: server `crates/socialhub-server/src/media_sync.rs` (devices, acknowledgements, relay
deletion), `media.rs` (`CHAT_RETENTION_DAYS`); core `crates/socialhub-client-core/src/media_sync.rs`
(policy, acknowledgements, own-device requests and refills, new-device transfer); web-core ops in
`crates/socialhub-web-core/src/lib.rs` (`media_*`, `history_*`); web
`frontend/src/lib/media-store.ts`, `media-sync.ts`, Storage settings; Apple
`ChatMediaStore.swift`, `AppModel+MediaSync.swift`, `StorageSettingsView.swift`, SocialHubKit
`MediaSyncLogic.swift`.

## Root cause of the "Expired" photo (6 Dec 2026)

Marco's photo was sent on **29 Nov 2026 at 20:49 CET** (three encrypted sizes, staging
`media_objects` created 19:49 UTC) in a one-to-one chat. All three expired exactly seven days later,
**6 Dec 2026 at 20:49 CET**, through `CHAT_RETENTION_DAYS = 7`; the bubble shows only the time, so
it looked like a photo from that evening. It showed "Expired" because **no app kept media on the
device**:

- Apple kept decrypted sizes only in an in-memory cache (`ChatMediaCache`), and after sending it
  deleted the prepared files of the sender's own photo (`chatMediaDrafts.remove`). Every relaunch
  (each TestFlight update) downloaded again from the server, until the server copy was gone.
- Web had the same in-memory cache (`chat-media.ts`).
- The server deleted the ciphertext on a fixed 7-day clock, whether or not any device had a copy.

Not the cause: no blob was deleted early (all three expired on schedule), no media key was missing,
no device was new, no timer was set (no retirement rows), and the expiry calculation was right. The
photo could not be recovered: the server ciphertext was deleted and no device kept a copy. The
original stays only where it came from (the iPhone's Photos library).

## 1. Auto-download on arrival (iPhone, iPad, Mac)

Every native device, including the sender's other devices, downloads media **when the message
arrives** (sync after a push, a background refresh, or the app being open), not when the chat is
opened. The decrypted file goes into the device's media store (below), and only then does the device
acknowledge it to the server.

Defaults (Settings → Storage & data, each type separately for Wi-Fi and for mobile data):

| Type | Wi-Fi | Mobile data |
| --- | --- | --- |
| Voice messages | always | always |
| Photos | always | always |
| Videos | always | tap to download |
| Files other than PDFs | always | tap to download |
| PDF first-page previews | always | always |
| PDF originals | tap to open or download | tap to open or download |

Anything over **100 MB** waits for a tap, whatever the setting. A tile that wasn't downloaded shows
its blurred preview, the size and a download button.

**Unknown senders** (message requests and profile-link chats where you haven’t indicated that you’ve met):
text only, never any automatic download, whatever the settings. Their photos and videos show
blurred (the blurred preview inside the encrypted message, never the file) with "Tap to download",
voice messages and files show a download button. This closes the malicious-media path (a crafted
file reaching a decoder without any tap). Sending a met request from the profile-link chat also makes its media eligible for your own auto-download settings while confirmation is pending.

The policy is one pure function in the shared core (`media_policy`), used by web and Apple.

The sending device keeps its original: the prepared sizes move into the media store instead of
being deleted.

## 2. The server relays only

- Encrypted blobs stay until **every recipient device** has acknowledged the download (including
  the sender's other devices), then they are deleted. The server only ever has ciphertext.
- Devices register themselves (`POST /media/devices`, `{device_id, native}`, at most once a day
  per device). A device counts for an object when it is **native** (iPhone, iPad, Mac; browsers
  don't keep videos, so they never count and never acknowledge), belongs to a current member of the
  chat, was seen in the last 30 days and existed when the object was uploaded.
- The uploading device records itself on the object and counts as acknowledged.
- An object is deleted when it is at least 10 minutes old and, for every current member account
  (sender included), the account has at least one counting device and all of them have
  acknowledged. **A member with no counting device (web-only) keeps the object for the full
  retention.**
- **Maximum retention: 30 days** (`CHAT_RETENTION_DAYS`, was 7) for devices that never fetch.
- Acknowledgement: `POST /media/acks` `{device_id, objects: [...]}` (at most 200 ids, only objects
  the account may read). Idempotent.
- Own-device copies made for one device (refills and transfers, below) name that device
  (`for_device`); only that device's acknowledgement counts for them.

## 3. New device or reinstall: transfer from another device

When a new device is paired (QR) or the app is reinstalled and signed in, the chat history arrives
as before from the 30-day encrypted archive. In the background an existing device of the same user
then sends everything else, end-to-end encrypted, with a progress bar on the new device
("Transferring chats and media from your other device · 34 %"):

1. **Request.** The new device (`media_transfer_start`) writes an own-device record
   (`media_request`, purpose sealed with the account master key, so the server sees only an opaque
   envelope) for every media item in its history that it doesn't have, excluding PDF originals,
   in batches of 50 items,
   tagged with one transfer id, plus one `history_request`.
2. **Serve.** Any of the user's other native devices that is online picks the requests up on its
   next sync (`media_requests`). For each item it has, it re-encrypts the stored sizes with fresh
   keys and uploads them as chat media objects of that conversation marked `for_device`
   (`media_refill`), then writes a `media_refill` record with the new manifests for that device. For
   the history it seals its local chat history (all messages it has, older than the archive
   included) into one encrypted object and writes a `history_refill` record.
3. **Receive.** The new device applies refills (`media_refills_apply`): the new manifest replaces
   the message's manifest for reading on that device, the files are downloaded into the media
   store, acknowledged (the server then deletes those copies at once) and the refill record is
   deleted. History is merged by message id; nothing already there changes.
4. **Progress** comes from the core (`media_transfer_status`: items requested, received, missing).

Robust to interruptions: every step is idempotent and persisted (records survive restarts on both
sides, uploads resume chunk by chunk, a refill already applied is skipped). If the old device goes
offline the transfer pauses and resumes when it is back; the requests wait up to 30 days. Like
Signal's transfer, the server only relays chunks it can't read; unlike Signal it doesn't need both
devices on the same network.

## 4. Never "Expired" on native devices

If a file isn't on this device and the server copy is gone, the tile says **"Not available on this
device"** with **"Request from your other device"**. The tap writes a `media_request` for that item;
the tile then shows "Requested · waiting for your other device", and fills in once a refill arrives
(item 3, same path). If any of the user's devices still has it, it comes back. The chat's other
member is never asked.

View-once and timed media keep their own "Viewed" and "Media expired" states (that is their
purpose).

## 5. Storage screen (Settings → Storage & data)

- Total space used by media on this device, then **per chat** (largest first), each with its file
  count.
- **Largest files** across chats (thumbnail, chat name, size, date).
- Delete a single file, or all media of a chat ("Delete media in this chat").
- The auto-download settings from section 1.

Deleting frees space **on this device only**: other people and the user's other devices keep their
copies, and the message stays with "Not available on this device" and the request button.

## 6. Web

- Photos (thumb, feed and full size) are kept in the browser, encrypted: IndexedDB
  `socialhub-media-v1` (`media-store.ts`), AES-GCM per size with a **non-extractable** WebCrypto
  key generated per browser and stored in IndexedDB (it can't be read out by script). Photos show
  at once from there on the next visit, also after the server copy is gone. Chat text is not
  stored a second time: on accounts it already lives in the core's journal, which the core encrypts
  under the account master key (`backend/core.worker.ts`). Every IndexedDB access is guarded; without
  IndexedDB the web works as before, loading from the server each time.
- Videos, voice messages and files use an in-memory cache for the session only. Eligible voice messages are fetched automatically, and can be transcribed locally.
- Auto-download follows `media_policy` (network from `navigator.connection` where the browser offers
  it, else Wi-Fi). An item whose policy is "tap" shows its blurred preview with **"Tap to download"**
  (voice messages: a download button instead of play). The switches are kept per browser
  (localStorage), defaults from the core.
- When the server copy is gone (`410`): with a native app on the account (`media_device_seen`'s
  `native`), the browser writes a `media_request` at once (one record for every item found gone at
  the same moment) and shows **"Requested · waiting for your other device"**; refills are applied
  (`media_refills_apply`) when a chat opens and every 30 seconds while some are awaited. Without a
  native app it shows **"Not available on this device · Open on your phone"**. Never "Expired".
- **Web-only users** (no native app paired): under each photo and video bubble a small line
  **"Available for N more days · Get the app to keep it"** (N = 30 − whole days since the message
  was sent, at least 0; "Available until today" at 0), and once, above the composer, a note
  "Photos and videos are kept on the server for 30 days. Install the app on your phone to keep them
  for good." with OK (remembered in this browser). The line disappears as soon as a native app is
  paired.
- The browser registers itself once a day after sign-in (`media_device_seen {native: false}`); it
  never acknowledges (it isn't a counting device), so it never causes a deletion, and it never
  serves other devices' requests.
- Storage screen: photos kept in this browser, per chat and largest first; deleting frees space in
  this browser only (the bubble then loads from the server again while it still has the file).
- Demo (fixtures build): `?media-demo` (web-only account) or `?media-demo=native` turns on generated
  fixtures (`demo-media-sync.ts`) that show every state: kept photos for the Storage screen, a
  profile-link chat from someone not met, a recent photo with the web-only line, and one whose server
  copy is gone. `?media-demo=off` ends it.

Allowed differences: browser storage and its eviction (web-only list in AGENTS.md); the web Storage
screen shows what this browser keeps (photos), the native one everything; the one-time "kept for
30 days" note is web-only (native apps keep media).

## Security notes

- The server learns which devices downloaded which object ids and when (it saw the downloads
  already). It never learns content, file names or keys.
- Own-device requests and refills travel as account records sealed with the master key.
- Refill copies are fresh objects with fresh keys; the original manifest is never re-used.
- Unknown senders can't make a device fetch or decode anything without a tap.
