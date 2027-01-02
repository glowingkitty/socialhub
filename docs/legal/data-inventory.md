**DRAFT for legal review. Not legal advice.**

# Data inventory

Version: 2026-12-19-draft (section 1 rewritten from the code on 19 Dec 2026, `origin/main` `9789e6f8c` plus the at-rest fixes). Earlier: 2026-11-28-draft. Written from the code on 28 November 2026 (main at `b709673`, plus the
unmerged moderation branch `moderation-v2` at `e82b6f1`, marked **[branch]**). Re-check it whenever
a migration, a storage key or a provider changes. Update: the moderation branch (the **[branch]** items) was merged into main on 28 November 2026 (`26dc0cb`); those items are now live code. The [Privacy Policy](privacy-policy.md) and the
[record of processing activities](ropa.md) are written from this file.

Legend for "server can read":

- **plaintext**: the server and its operators can read it.
- **E2EE**: end-to-end encrypted; the server stores ciphertext and cannot decrypt it.
- **metadata**: routing data that the server sees even when the content is E2EE.

Legal bases: **Contract** = Art. 6(1)(b) GDPR (the service the person asked for). **LI** =
Art. 6(1)(f) (legitimate interest: security, abuse prevention). **Legal** = Art. 6(1)(c).
**Consent** = Art. 6(1)(a). **§ 25(2) TDDDG** = storage on the device that is strictly necessary.

## Calls (docs/specs/calls.md)

| Data | Where | Encrypted | Deleted |
|---|---|---|---|
| Call id, chat id, caller id, voice or video, started, answered (and by which account), ended, end reason | `calls` | no (opaque ids and times; needed to ring, for missed-call pushes and rate limits) | 30 days after the call; with the account or the chat |
| Call set-up signals (offer, answer, ICE candidates, ringing, accept, decline, hang up) | `call_signals.envelope`, one row per recipient | yes (call signal key from the chat's MLS archive key; signed by the sender) | 2 minutes |
| Apple VoIP push tokens | `voip_tokens` (token, account, platform, environment) | no | when Apple reports them invalid; at most 10 per account; with the account |
| Audio | never stored; relayed by coturn only when needed | end to end (AES-GCM frame encryption) on top of DTLS-SRTP | not stored |
| Device IP addresses during a relayed call | coturn memory | n/a | when the allocation ends; coturn runs without logs |
| TURN credentials | given to the device: `expiry:random` and an HMAC | n/a (no account id in them) | expire after 10 minutes |
| Call history line in the chat | an ordinary chat message | yes (MLS) | like messages (30 days on the server) |

## Group chats (docs/specs/group-chats.md)

| Data | Where | Encrypted | Deleted |
|---|---|---|---|
| Group flag, creator, sealed name/photo record and version, photo media ids | `conversations.kind/owner_id/info/info_version/photo_objects` | name and photo yes (epoch archive key); the rest no | with the group (last member gone) or the creator's direct chats |
| Members, admin role, joined time, left-but-not-yet-removed flag | `conversation_members.role/joined_at/pending_removal` | no (needed for delivery and admin rules) | with the account or the group |
| Group photo (two variants) | media objects, purpose `group` | yes | a day after it is replaced or removed |
| Group photo check result and SHA-256s | `image_checks` kind `group` | no (no image) | as other image checks |
| Group name during the guidelines check | memory only, sent to the checker | TLS | not stored |

## Marco's question: are chat messages only relayed, or stored?

> Update 11 Dec 2026: Marco decided that history belongs to the devices
> ([chat-history.md](../specs/chat-history.md)). Each packet now records which devices should store
> it; with phase 2 switched on, the server's copy ends once they all confirmed durable storage and
> each recipient has a native copy or a backup. Until then (phase 1) the description below holds.

**Stored.** Every chat message (the MLS-encrypted packet) is written to the `chat_messages` table and
kept for **30 days after sending** (`crates/socialhub-server/src/chat.rs:616-617`). It is **not**
deleted when it has been delivered: the server has no delivery receipt. Each device of each member
pulls messages by sequence cursor (`GET /chats/{id}/messages?after=N`) for as long as they exist, so a
newly linked device can catch up. The maintenance worker (every 5 s) deletes rows whose
`expires_at` has passed (`worker.rs:102`).

What the server sees per message (metadata): message id, conversation id, sequence number, **sender
account/device id**, kind (`application`, `welcome`, `commit`, `reset`…), the MLS epoch id, for
welcome messages the destination account and device, **the packet size** (the packet is stored
whole), the request hash (idempotent retries), `created_at` (microseconds) and `expires_at`. It also
knows the **conversation membership** (`conversation_members`) and, while the device is connected,
its **IP address** (in memory only, see "Logs and IP addresses").

Chat attachments and chat media are stored as encrypted objects for **7 days**
(`media.rs:37` `CHAT_RETENTION_DAYS = 7`, `chat.rs:758`). The server sees size, chunk count, chunk
digests of the ciphertext and the conversation id, never keys, file names or types.

**Fix suggestion (F1):** 30 days is longer than needed for delivery. Options: (a) shorten to 7 or 14
days to match attachments; (b) add per-device delivery acknowledgements and delete a message once
every current member device has acknowledged it, with 30 days as the upper bound. (b) is the most
minimal; it needs a client-core change. Recommendation: (a) now, (b) later.

## 1. On the device

Owner rule (19 Dec 2026, AGENTS.md "Private data at rest"): **nothing private is kept in clear on
any client.** Private data lives in the core's sealed device journal or in the platform's sealed
store; only public data (public events, spaces, public profiles and posts) and preferences without
personal data are kept unencrypted. Audit and fixes:
[privacy-at-rest-2026-12-19.md](../reports/privacy-at-rest-2026-12-19.md). Every direct storage
write in client code is counted by `scripts/check-private-storage.mjs` against the reviewed list
`scripts/private-storage-allowlist.json`; new storage needs a row here.

"Sealed" = AES-GCM under a random 256-bit key held only by this device: a **non-extractable
WebCrypto key** in IndexedDB on the web (`frontend/src/lib/secure-store.ts`), a **Keychain item
`AfterFirstUnlockThisDeviceOnly`**, never synchronized and never in backups, on Apple
(`apple/SocialHub/Sources/Core/SecureStore.swift`; kit `PrivateFiles.swift`). Older builds' clear
stores are moved into the sealed stores once and then deleted (Apple: overwritten first).

### Web (browser)

There are two builds. The public demo (`VITE_BACKEND_MODE` unset) uses browser-local fixtures; the
"real" build ships the WASM core. No cookies, no OPFS. Both builds follow the rule (people type
real data into the demo too).

| Data | Where | At rest | In backups | Removed by |
|---|---|---|---|---|
| Device journal: session token, account id, email, keys, MLS state, chat history, contacts (notes, messengers, where you met, home address), username, connections, close friends, peer names, outbox, upload state; chat pages | IndexedDB `socialhub-device-v1` / `journal`, `pages` (`backend/core.worker.ts`, `chat-page-store.ts`) | **sealed** by the core under the master key (pages: device key); `api_url`, `device_id`, public `bundle` in clear | browser profile only | sign-out, account deletion (`wipeDevice`) |
| Wrapped master key; device key; device epoch | `socialhub-device-v1` / `keys` | AES-GCM under the non-extractable device key; key non-extractable; epoch is a counter | — | sign-out, deletion |
| Chat list cache (titles, members, last message, names, small pictures) | `socialhub-chat-list-v1` | sealed | — | sign-out, deletion, another account |
| Offline feed (10 posts with card media, 20 events, 50 spaces, avatars) | `socialhub-feed-v1` | sealed | — | sign-out, deletion |
| A scanned code while it connects: code, profile key, one-time ticket, the public answer about the person (`lib/connect-claim.ts`) | sessionStorage `socialhub-connection-claim`, this tab only | clear | — | connected, closed or refused; at most 10 minutes; with the tab |
| Own profile photo | `socialhub-own-photo-v1` | sealed | — | sign-out, deletion |
| Kept chat photos (thumb, feed, full); on-device summaries | `socialhub-media-v1` / `parts`, `voice-maps` | sealed bytes **and metadata** (type, sent time, file name); readable: part id (chat/message ids), chat id, size | — | Settings → Storage, sign-out, deletion |
| Voice message drafts (audio, chat id and name) | `socialhub-voice-drafts-v2` (`lib/voice-session.ts`) | **sealed** (was clear `socialhub-voice-drafts` until 19 Dec 2026, migrated) | — | sending/deleting, sign-out, deletion |
| Unsent post (text, audience, place, media, audio, transcript, poll); demo/guest drafts | `socialhub-post-draft-v2`, `socialhub-post-drafts-v2` (`lib/post-draft-store.ts`) | **sealed** (was clear, migrated) | — | posting, discarding, sign-out, deletion |
| Text, links and files shared into the installed web app | `socialhub-share-v2` (written by `static/reminder-sw.js`) | **sealed** (was clear Cache Storage `socialhub-share`, deleted) | — | when the app opens it; after 24 h; deletion |
| Private name; own city and coarse point (~5 km); own city per account; blocked ids; catch-up marks (contact ids); event reminder and cancelled-summary marks; starred conference sessions already announced; check-in spaces dismissed today, the meeting place last chosen on the code screen (counts until 4 in the morning), own demo check-ins; default maps app (Google or Apple Maps); lockdown mode on this device; people just scanned and not connected yet, with the text not sent to them (until connected, at most 30 days) | IndexedDB `socialhub-private-prefs-v2`, one sealed row per key (`privatePrefs`, `lib/secure-store.ts`) | **sealed** (was localStorage, migrated) | — | sign-out, deletion |
| Home: cards shown or hidden and when (person, event, post and chat ids), last city seen per contact; posts seen on Home; interests picked on Home; events joined without an account (ids) | same sealed record, `socialhub-home-v1`, `socialhub-home-seen-v1`, `socialhub-home-picks-v1`, `socialhub-guest-joins-v1` (`lib/home/state.ts`, `lib/home/picks.ts`, `lib/guest-joins.ts`) | **sealed**, never sent | — | sign-out, deletion |
| Demo state (profile, people, posts, events, spaces, chats, contacts with phone, email, notes, home address and coordinates), demo own profile, birthday, scheduled messages, moderation | same sealed record | **sealed** (was localStorage `socialhub-ui-demo-v1`, `socialhub.demo*`, migrated) | — | demo reset, sign-out, deletion |
| Demo contact photos; own demo posts with media | `socialhub-ui-demo-photos-v2`, `socialhub-ui-demo-posts-v2` | **sealed** (was clear, migrated) | — | demo reset, deletion |
| Reminder snapshot for the service worker (chat names, reminder → chat); shown-reminder ids | `socialhub-reminders` | snapshot sealed; ids in clear (opaque) | — | sign-out, deletion |
| Notification key (X25519) | `socialhub-notify` | non-extractable | — | sign-out, deletion |
| Demo sticker packs (own images; demo build only) | `socialhub-stickers` | **clear (open item)** | — | deletion |
| Public directory (public profiles, 24 h) | localStorage `socialhub-directory-v1` | clear (public profiles); the lookup key (account and coarse own point) only as a salted hash | — | sign-out |
| Whether this device is paused | localStorage / UserDefaults `socialhub.device-paused` | clear (yes or no, no personal data) | — | when it goes on, sign-out, deletion (`wipeDevice`) |
| When a guest was last asked to sign up for Plus | localStorage / UserDefaults `socialhub.keep-safe-asked` | clear (a time, no personal data) | — | sign-out, deletion (`wipeDevice`) |
| That a sign-up for Plus is under way | sessionStorage `socialhub.plus-signup` | clear (a flag, no personal data) | — | end of the sign-up, closing the tab, sign-out |
| Consent record `{acceptedAt, terms, privacy}` | localStorage `socialhub-consent` | clear (no personal data) | — | sign-out, deletion (`wipeDevice`) |
| App lock: on/off, delay, check value of the PIN (salt + Argon2id) | localStorage `socialhub-app-lock` | hash only | — | lock off, sign-out, deletion |
| Preferences (appearance, design preview, palette, language, demo settings, recent emoji and stickers, people view and filters, map layers, notification switches, reply-reminder delay, auto-download, video muted, last-seen on/off, calendar prompt on/off, composer defaults keyed by account id, one-time notes) | localStorage `socialhub-*` (reviewed in `scripts/private-storage-allowlist.json`) | clear (no personal data) | — | sign-out, deletion |
| Push subscription id | localStorage `socialhub-push-subscription-v1` | clear (technical) | — | sign-out |
| Invite token, group invite key, profile link code (until opened) | sessionStorage `socialhub-invite`, `socialhub-group-invite`, `socialhub-profile-link` | clear, tab lifetime **(open item: keep in memory)** | browsers may keep it for session restore | opening it, tab close |
| Diagnostics (numbers only), model and translation files, photo-check licence | `socialhub-diagnostics`, Cache Storage `socialhub-model-*`, `socialhub-whistle-v1`, `socialhub-private-photo-*`, `socialhub-private-photo-license` | clear (no personal data) | — | retention, deletion |
| Notification previews (sender, up to 200 characters) | the operating system's notification centre | system | system | the OS |

Legal basis for all of it: § 25(2) TDDDG (strictly necessary) and Contract. Nothing is used for
tracking.

### Apple (iPhone, iPad, Mac, Watch, extensions)

On iOS, iPadOS and watchOS sealed files also get Data Protection ("complete until first user
authentication" or "complete"); macOS has no per-file Data Protection, so there the sealing is
the protection. Every app folder is excluded from device and iCloud backups.

| Data | Where | At rest | Backups | Removed by |
|---|---|---|---|---|
| Master key; notification, share and widget keys; sealed-store keys | Keychain `dev.socialhub.core`, `dev.socialhub.<purpose>[.<container>]` | `AfterFirstUnlockThisDeviceOnly`, not synchronized | never | sign-out, deletion |
| Lockdown's own code (salted Argon2id check value, wrong-code count and wait) and the neutral-notifications flag | Keychain `dev.socialhub.app-code`, `dev.socialhub.notification-style` | `WhenUnlockedThisDeviceOnly` / `AfterFirstUnlockThisDeviceOnly`, not synchronized | never | lockdown off, sign-out, deletion |
| Device journal (same as web) | `Application Support/SocialHub/core-journal.json` | sealed by the core | excluded | sign-out |
| Chat list, offline feed, own profile photo, message summaries | `SocialHub/{chat-list,feed,own-profile-photo}.sealed`, `summaries-v2/` | sealed | excluded | sign-out, deletion |
| Decrypted chat photos, videos, voice and files, and their index | `SocialHub/chat-media/` | **sealed** (was clear `SocialHub/ChatMedia/`, migrated and overwritten) | excluded | Storage settings, sign-out, deletion |
| Voice message drafts (audio, chat id and name) | `SocialHub/voice-drafts/`; the recording in progress in `tmp/SocialHubVoiceWork/` | **sealed** on pause, stop and when the app goes to the background (was clear `VoiceDrafts/`, in backups; migrated); in progress: protected temp file | excluded | sending, deleting, sign-out |
| Post drafts and their media; prepared chat media | `SocialHub/PostDraft/`, `ChatMediaDrafts/` | **sealed** (was clear) | excluded | posting, discarding, sign-out |
| Own post media; demo state and settings (live mode: ids only); demo contact photos; own stickers | `SocialHubLive|Demo/post-media/`, `…/demo-state.json.sealed`, `SocialHubDemo/ContactPhotos/`, `SocialHubStickers/` | **sealed** (was clear; F4 contacts in live mode were already only in the journal) | excluded | demo reset, sign-out, deletion |
| Private settings: private name and username, own location, blocked ids, saved space and event names, RSVPs, calendar ids, directory city, catch-up and birthday marks, starred conference sessions already announced, transcript corrections, demo transcripts, lockdown mode on this device, people just scanned and not connected yet with the text not sent to them (until connected, at most 30 days; the scan's ticket for 10 minutes) | `SocialHub/private-prefs.plist.sealed`, `transcript-corrections.sealed` | **sealed** (were UserDefaults, in backups; migrated and removed) | excluded | sign-out, deletion |
| Catch-up queue (planned reminder texts with names) | App Group `CatchUp/catchup-queue.sealed` (macOS `Application Support/CatchUp/`) | **sealed** (was clear, in backups, not wiped) | excluded | re-planning, sign-out |
| Widget snapshot; notification previews, sender thumbnails, quick-reply outbox | App Group `Widgets/`, `NotificationPreviews/`, `NotificationAvatars/`, `NotificationActionOutbox/` | sealed | excluded | sign-out, TTL |
| Files and voice notes shared through the share extension; share manifests | App Group `ShareInbox/` | **sealed** with the share key (files were clear) | excluded | delivery, expiry, sign-out |
| Live contact photos | Caches `SocialHubContactPhotos/` | AES-GCM (key from the master key) | Caches | sign-out |
| Debug UI-test builds without a Keychain (unsigned CI simulator) | temporary `SocialHubPostTest-<UUID>/` and other synthetic fixture files of `-SHUITest` runs | stay unsealed; not compiled into Release (`#if DEBUG`, SocialHubApp.init) | n/a (temporary folder) | end of the test run |
| Watch state and People snapshot | Watch `socialhub-watch-{state,people}.sealed` | sealed | excluded | Watch sign-out |
| Watch voice messages waiting to send (audio, chat, transcript) and the transcript the iPhone returns | Watch `Application Support/WatchVoiceOutbox/<id>.sealed`; short-lived protected temp copy for the iPhone hand-off (`tmp/voice-handoff-*.m4a`, iPhone `tmp/watch-voice-*.m4a`) | sealed (AES-GCM, this-device-only Keychain key); temp files protected | excluded | after sending, 7 days at most; temp files after the transfer or transcription |
| Watch public events and community spaces of the last visit (shown at once while the network answers) | Watch `socialhub-watch-{events,spaces}.json` | clear (public catalog data only, no personal data) | excluded | overwritten on refresh |
| Decrypted feed media of this launch; copies for players, Quick Look, share sheet, export, the recovery-key file, Watch videos | `tmp/SocialHubLiveMedia/<launch>/`, `tmp/socialhub-open/`, `tmp/SocialHubExport-*` and similar | protected temp files | not backed up | after use; swept at launch and sign-out (`PrivateTemporaryFiles.sweep`) |
| Consent, app lock on/off, preferences (recent emoji, video muted, map layers, model consents, notification switches, calendar mode off/add/keep) | UserDefaults | clear (no personal data) | in backups | sign-out (prefix) |
| Spotlight: contacts and public posts, events, spaces (only when "Show in Search" is on) | CoreSpotlight | system index (friends-only posts are no longer indexed) | system | sign-out, app lock, switch off |
| Chat reminder, birthday, catch-up and message notifications | UNUserNotificationCenter / lock screen | system | system | delivered; withdrawn on sync and sign-out |
| Public directory pages: up to 96 people with their public profile and distance from the own city, and that city's point (~10 km); shown for 24 h | Caches `public-directory-*.json` | clear | Caches | sign-out here or elsewhere, account deletion, system |
| Public HTTP responses, MapKit tiles | Caches | clear (public) | Caches | sign-out, system |

Privacy manifests (`PrivacyInfo.xcprivacy`): app (UserDefaults CA92.1, FileTimestamp C617.1/3B52.1,
DiskSpace E174.1/85F4.1, SystemBootTime 35F9.1), notification extension, share extension, widgets
and Watch (F6).

- **Check-in geofences** (iPhone, docs/specs/check-ins.md): with "Suggest check-ins near saved spaces"
  on and location access "Always", iOS Core Location watches up to 20 saved spaces (150 m) on the
  device. The position and the regions never leave the device; nothing is sent until the person taps
  "I'm here". "Not now" choices for the day, saved spaces and Live Activity marks are in the sealed private settings.
- **Event reminder pictures** (iPhone and Watch; web: the browser notification's icon): a small
  thumbnail of the event's picture (or its space's photo), made on the device from the already
  downloaded or decrypted image and handed to the system notification store with the scheduled
  reminder, which deletes it once the reminder is shown or removed. None while app lock is on.
- **Event Live Activity** (iPhone): event title, space name and times on the Lock Screen from 2 hours
  before a joined or Interested event; no title while app lock is on. The Navigate link is built on
  the device for the default maps app; nothing is sent until it is tapped.

### CLI and TUI

| Data | Where | At rest | Removed by |
|---|---|---|---|
| Device journal | `$SOCIALHUB_SESSION` (default `.local/client/default.json`), 0600 | sealed by the core (header with the password-wrapped master key in clear, as on web/Apple) | `socialhub logout` / TUI Logout (zeroed, then deleted) |
| Media chunk cache | `<session>.media-cache/`, 0600 | ciphertext | size cap (512 MiB); `socialhub logout` / TUI Logout |
| Exports the person asks for (`--export`, `download-file`, `event-ics`) | the path they give, 0600 | clear (user-directed output) | the person |


## 2. On the server (PostgreSQL)

All tables are in one PostgreSQL database. Unless noted, rows are kept "while the identity exists"
(until account deletion, which this change adds) and only the owner, the server and the operators
can access them. "Guest" = device-origin account (`accounts.device_origin = true`, no email).

### Identity and sign-in

| Table | Content | Server can read | Retention | Basis |
|---|---|---|---|---|
| `accounts` | id, **email**, **username**, `bundle` (public keys and encrypted key wrappers), public keys, revision, `share_met_history`, version counters, whether the recovery-key card was shown, plan, profile status, **`public_profile` (plaintext JSON)**, `device_origin`, `created_at` | email, username, public profile: plaintext; private keys: E2EE | while the account exists; **guest identities are never cleaned (F7)** | Contract |
| `email_verifications` | email, code purpose, keyed code verifier, attempts | email and purpose plaintext | 10-minute validity | Contract |
| `signup_allowed` | keyed hash (HMAC) of an approved email, added_at | keyed hash only, no address | until removed by an operator | LI (closed preview) |
| `challenges` | sign-in and registration challenges, password-reset authorization with a factor reference and account revision | metadata | sign-in expiry 2 min, reset expiry 5 min | LI |
| `login_sessions` | SHA-256 of the bearer token, account id, expiry, the device it belongs to, until when it counts as recently confirmed (10 min) | hash only | 1 day; deleted when its device is signed out | Contract |
| `account_devices` | per signed-in device (docs/specs/account-security.md): when it was paused (without a paid plan, off for now), SHA-256 of a random device secret, the MLS device id, a **platform label** (`iphone`, `ipad`, `mac`, `watch`, `cli`, `tui` or `web/<os>`), created and last-seen time (updated at most hourly), signed-out time, recently-confirmed-until time. **No IP address, location or user agent** | plaintext (no content) | 30 days after sign-out; 90 days after last use; account deletion | Contract (account security) |
| `email_settings` | account id, which optional emails are on, SHA-256 of the signed email-settings link | plaintext, link hashed | while the account exists | LI |
| `account_device_gate` | account id and the time it first signed out another device (after that, only an email code, passkey or device link brings in a new device) | plaintext | while the account exists | Contract (account security) |
| `security_events` | account id, kind (`new_device`, `key_release`, `password_changed`, `passkey_added`, `passkey_removed`, `backup_codes_changed`, `backup_code_used`, `recovery_key_changed`, `recovery_key_removed`, `recovery_key_used`), platform label, method (`email_code`, `passkey`, `authenticator`, `pairing`), whether an alert was sent, time | plaintext | 90 days; account deletion | LI (account security, alert rate limit) |
| `passkeys` | credential id, public key, sign count, PRF salt, encrypted key wrapper, optional encrypted name | public key and metadata are readable. The wrapper and name are E2EE | while the passkey is enrolled or until account deletion | Contract |
| `account_backup_codes` | account id, derived code id, hash of the code proof, encrypted key wrapper | derived id and proof hash. The code and decryption key stay with the user | until the code is used, the batch is regenerated, or the account is deleted | Contract |
| `account_authenticators` | TOTP secret (encrypted at rest with a server key), pending secret, last step | server-side decryptable | while enabled; pending part 10 min (row not deleted) | Contract |
| `auth_throttle` | key (account/email hash), failures, lock | metadata | **never deleted (F8)** | LI |
| `key_material_audit` | account, method, outcome, platform label (`ios`, `macos`, …), time | plaintext | 90 days | LI |
| `device_pairs` | new-device pairing: public key, poll token hash, approved packet | packet E2EE | 5 min | Contract |
| `device_packages` | MLS key packages per device | public key material | until claimed/account deleted | Contract |

### Social graph and contacts

| Table | Content | Server can read | Retention | Basis |
|---|---|---|---|---|
| `connection_codes` | issuer, rotating secret, uses (old server-issued codes, one more release) | metadata | ~25 s + 5 s | Contract |
| `qr_signing_keys` | per device: opaque key id, account, device, QR public key, tag secret, times ([offline QR](../specs/offline-qr.md)) | metadata | 90 days; revoked at sign-out, deleted a day later or with the identity | Contract |
| `qr_redemptions` | key id, nonce, issuer, window end, uses of a scanned QR code | metadata | the code's window + 10 min | Contract |
| `connection_requests` | sender, recipient, state, signed request/acceptance | **who asked whom: plaintext**; signed payloads | **never deleted, incl. declined and pending (F10)** | Contract |
| `connections` | owner, peer, active, version counters, revision | **plaintext graph** | while connected; inactive rows kept (F10) | Contract |
| `private_profiles` | the details shared with people who scan your QR code (including **private interests**), one signed packet | E2EE (version, size, time: metadata) | until replaced or deleted | Contract |
| `peer_cards` | name card sealed to one peer | E2EE (size, version, time: metadata) | while connected | Contract |
| `encrypted_records` + `record_sync` | contact book, close-friends list, settings, synced between own devices | E2EE (purpose, size, revision, object refs: metadata) | tombstones 180 days | Contract |
| `audience_epochs`, `audience_grants` | per-audience key versions and packets for each met connection (equal-size decoys hide close friends) | E2EE packets; who received a packet: metadata | while the account exists | Contract |
| `follow_edges` | keyed pseudonym (HMAC) of the follower, followed account | follower: keyed; followed and counts: plaintext | until unfollowed | Contract |
| `anonymous_daily_usage` | guest device, day, connection and profile-view counts | metadata | until the end of the UTC day | LI |

### Chats

| Table | Content | Server can read | Retention |
|---|---|---|---|
| `conversations`, `conversation_members` | owner, adapter, sequence, current epoch; members, active | metadata | while the conversation exists (**no cleanup, F11**) |
| `chat_messages` | see the top section | E2EE + metadata | **30 days** |
| `post_tombstones` (0113) | per post its author deleted: the opaque post id and when; no author, audience or content (docs/specs/chat-shared-items.md) | metadata | 30 days after deletion |
| `chat_send_log` (0069/0070) | per sent packet: id, conversation, sender, kind, sequence, destination, request digest, created and ordinary expiry; no packet or key material (docs/specs/chat-history.md) | metadata | 30 days after sending (kept while the packet is) |
| `scheduled_messages` (0105) | chat, sender, due time, expiry, revision and delivery outcome. Pending rows have a signed encrypted message packet, sealed notification previews and a copy encrypted to the sender's account for editing or refreshing the epoch. | E2EE + scheduling metadata | encrypted content removed at release, cancellation or terminal failure. A delayed item may wait for its sender for 30 days after its due time. |
| `chat_deliveries` (0070) | per packet and eligible device: account, MLS device id, acknowledged at, native or browser | metadata | with the packet |
| `chat_blobs`, `chat_blob_chunks`, `chat_backups`, `chat_backup_coverage` (0070, media 0071) | cloud backups (messages, and opt-in photos and files as one blob each, purpose `backup-media`, listed in `chat_backups.media_blob_ids`) and transfer ciphertext as chunk objects (size, SHA-256 digests); current-backup pointer and coverage time; a confirmed local backup's time | sizes, digests and times only (content sealed with the user's backup key or a transfer key) | current backup until replaced or turned off; unfinished uploads 24 hours; deleted with the account |
| `history_transfers` (0070) | new-device request (signed, ephemeral public key, platform), signed offer with a sealed key, status | metadata | 24 hours; ciphertext deleted after import |
| `chat_epochs`, `archive_grants` | MLS epoch manifests, archive keys per recipient | E2EE packets | while referenced |
| `chat_receipts` (migration 0054) | per chat, account and device: epoch, sealed receipt (delivered/read positions, one-to-one read-receipt choice and rough last seen: a local day number or `00000`, and the last-seen switch, docs/specs/last-seen.md; signed, AES-GCM with the epoch key), `updated_at` (docs/specs/chat-receipts.md) | update time only (content E2EE) | overwritten in place; deleted with the conversation or account; only current members' are returned; in the account export as chat, device and update time |
| `attachments` (legacy chat/contact files) | owner, conversation, purpose, size, digest, status | metadata | object: chat 7 days, other 1 hour, contact photos while referenced; **rows kept after expiry (F12)** |
| `reply_reminder_settings` | account, reply reminder delay (none = 2 days, NULL = off) | yes (no personal content) | while the account exists |
| `reply_reminder_state` | account, conversation, reminded/paused up to message sequence | metadata | while the account and conversation exist |
| `chat_clears` | conversation, cleared up to message sequence, the clear message's sequence, when | metadata | while the conversation exists |
| `chat_deletions` | account, conversation, deleted up to message sequence, when | metadata | while the account and conversation exist |
| `reminder_wakes` | random id, account, due time, sent time (the chat is only in the E2EE `chat_reminders` record) | id and time only | 7 days after sending, at most 30 days after due |
| `push_subscriptions` | random id, account, browser push service URL, browser's public push keys, created/last sent | yes | until sign-out in that browser, the push service reports it gone (404/410), more than 10 per account, or account deletion |
| `push_server_key` | the server's VAPID signing key (one row; not personal data) | yes | permanent |
| `encrypted_records` purpose `chat_reminders` | manual reminders {chat → time, wake id}, padded to 4 KB | E2EE | while the account exists |
| `encrypted_records` purpose `transcript` | a voice message transcript the receiver made on their own device {chat/message/index, text, language}, padded to 1 KB steps; at most `limits.transcripts` (20,000) per account | E2EE | while the account exists (deleted with it) |

Basis: Contract.

### Posts, media and public content

| Table | Content | Server can read | Retention |
|---|---|---|---|
| `posts` | author, parent/root, visibility, header, signatures, payload, wrapped key, status, moderation verdict, `deleted_at`, scheduled publication time; private schedules have a dedicated audience key with fixed grants; **[branch]** `labels` (AI-generated score) | public posts: plaintext; met/close-friends: E2EE + metadata | until deleted; **a deleted post keeps its row (author, time, visibility, signature) forever (F13)** |
| `scheduled_post_creations` (0106) | post id, author id and when the scheduling allowance was used | metadata | 24 hours |
| `media_objects`, `media_chunks`, `post_media` | owner, purpose (`chat`, `chat_file` for voice messages and files up to 100 MB, `post`, `profile`, `group`), conversation, size, chunk count/digests | metadata; public-post media keys are in the plaintext manifest | chat and chat_file 7 days; post media while the post exists; unfinished/unattached 1 day; **expired rows kept (F12)** |
| `post_share_links` | keyed hash of a share-link token, post id, time | metadata (the content key is only in the link, never sent to the server) | until the author stops sharing, changes the audience or deletes the post |
| `media_ai_checks` | per uploaded public-draft media object: owner, the checked object ids, AI score and label, provider calls, time | metadata (the verdict only; never the media or its key) | as long as the media object (unattached uploads: one day) |
| `ai_recheck_queue` | an AI-generated check of public post media that waits for Sightengine: post id and media index (profile pictures are never queued; migration 0132 dropped earlier entries); a fingerprint of the media object ids or the check id; attempts, status, the AI verdict | metadata (never the media or its key) | finished entries 7 days; unfinished ones are given up after 30 days |
| `post_likes` | post, account, time | plaintext | until unliked or post deleted |
| `post_hides` | what a reader hid | plaintext | while the account exists |
| `events`, `event_attendance` | title, description, times, link, curated interest ids; attendees | plaintext | while the account exists |
| `event_rsvps` (real events, `posts.kind='event'`) | event, account, answer (going, interested, not going), **sign-up approval** (none, pending, accepted, declined), **sign-up answers sealed on the attendee's device to the host's receiving key** (`answers`: envelope + HPKE packet), their deletion time | answer and approval: plaintext metadata (also for private events); answers: **E2EE, readable only by the host's devices** | until the person leaves, the event is deleted or the account is deleted; **answers 30 days after the event ends** (public: from the event's end; private: the time the attendee's device computed from the end it can read), deleted by maintenance. A declined sign-up stays as "not going" without answers until the event or account is deleted |
| `event_guest_joins` (rush guard, docs/specs/events-projects.md) | event, guest account, time of joining, whether they were let in at once; only for guests whose profile is younger than a day | plaintext metadata | about a day (25 hours), also after the guest leaves the event; deleted with the account or event |
| `event_joining` | event, who can join (everyone or people with Plus), number of new guests let in per hour, until when new guests wait, time of the last notice to the host | plaintext metadata about the event, no people | until the event is deleted |
| `event_settings` (docs/specs/events-projects.md "Address and sign-ups") | per event: whether sign-ups need approval and whether answers are required; for a **public** event whose address only people who sign up see: the **exact place** (address, label, coordinates, a random salt) and the **area circle** (a centre offset at random within 500 m of the place, the radius) | public: plaintext (the exact place goes only to the host and accepted attendees; everyone else gets the circle); private: the two flags only (the place stays inside the E2EE payload) | with the event (deleted or account deleted) |
| `spaces`, `space_saves` | title, category, description, **address, hours, city, coordinates**, curated interest ids; saves | plaintext | while the account exists |
| `event_checkins` (0130, docs/specs/check-ins.md) | account, event id (an account event, a community listing or an event bundled in the apps such as `40c3`), check-in time, the event's end | plaintext metadata, written only after the person taps "I'm here"; shown only to accounts checked in to the same event, and then only for listed (public) profiles with their public directory fields; **never a location** | until the event ends (maintenance deletes it), "I left", a check-in elsewhere, switching to another account, or account deletion |
| space check-ins (docs/specs/check-ins.md) | **not stored on the server.** The running check-in (space id, until, audience) is in the E2EE `preferences` record and in the sealed peer cards of the chosen audience; the opt-in notification is a preview sealed on the sender's device to each audience device and passed on as an Apple background push, never stored | E2EE | 3 hours at most |
| **[branch]** `profile_images` | current public (plaintext objects) and private (E2EE object ids) profile pictures and backgrounds. No AI label: the `ai`/`ai_generated` columns stay false/empty (migration 0132 cleared earlier ones; no profile picture goes to an outside service, owner 19 Dec 2026) | public: plaintext; private: E2EE | until replaced/deleted |
| `image_checks` | account, kind, SHA-256 of each checked variant, result (public: passed the size and known-CSAM checks; private: the device's check, attested or unverified) | metadata + verdict | 1 day unless a profile image uses it |
| `quota_usage` | account, quota (public posts, public media units, Met/close posts, private media items, video minutes, upload bytes), month or day, count | counts only | the worker drops rows older than two months; with the account |
| `server_limits` | the guest limit and when it was changed (the change itself is in `moderator_audit`) | plaintext, no personal data | kept |
| `daily_totals` | per day: how many guests, people with Plus and other accounts, new and active ones, bytes stored by kind, photos and videos checked, emails sent, estimated cost and income. Sums only: no ids, names, lists or places | plaintext, no personal data | kept |
| `daily_counters` | per day: how many emails were sent and photos and videos checked | plaintext, no personal data | 60 days |
| `operator_messages` | the texts of reports and warnings to the operator (the sums above) and whether they were sent | plaintext, no personal data | 60 days |
| `promo_grants`, `promo_counters` | launch promo: account, grant time, expiry (no email or other data); one counter of grants handed out | plaintext | grant: while the account exists; counter: kept (a number, no personal data) |
| `accounts.public_profile.interests` | **public interests**: curated ids and up to 5 custom tags the person made public (docs/specs/interests.md) | plaintext, shown to signed-in people and in the public preview | until changed or the account is deleted |
| `interest_checks` | account, kind (public/private), SHA-256 of the normalized tag, outcome, category, time; **the tag text only for a rejected public tag** (for appeals) | hash + verdict; rejected public tag: plaintext | passed checks 1 day (needed 60 min); rejected 90 days (`rejected_retention_days`); deleted with the account |
| `profile_verifications` | account, SHA-256 of the verified private image, check id, method, verified/expiry time, the signed result (no biometric data: no frames, landmarks, embeddings or scores) | metadata | until the private image changes or is removed, the owner removes it, or the account is deleted; not shown after 12 months |
| `previous_private_images` (+ a `profile_images` row of kind `private_previous`) | a verified private picture that was replaced and couldn't be confirmed as the same person: account, SHA-256 of its large variant, the verification it had (as above), saved/expiry time; its encrypted media objects stay referenced | metadata; the picture itself stays end-to-end encrypted | 30 days, or until restored, the private picture is removed, or the account is deleted |
| `crossposts` | per public post cross-posted through the author's own Buffer account (docs/specs/crossposting.md): author, post, Buffer channel id, organisation id, network and display name, now/queue/schedule, status, Buffer's error message, Buffer post id and link, due time, attempts, times. **No Buffer key** (the key lives only in the E2EE settings record and passes through the server per request, never stored or logged) | metadata, shown only to the author | with the post or the account (cascade) |

Basis: Contract.

### Moderation and safety

| Table | Content | Retention | Basis |
|---|---|---|---|
| `reports` | reporter, target, subject, reason, **free-text note**, evidence (disclosed post key or reporter's plaintext), verdict, decision | decided reports and evidence deleted after six months. Undecided evidence deleted after six months (F15). | LI; DSA Art. 16/17 |
| `expired_post_report_receipts` | opaque keyed lookup scoped to one reporter and signed post version, post reference, date and outcome | until the post changes or is deleted. Contains no reporter identity, report ID, note, or evidence. | LI; prevent duplicate reports |
| **[branch]** `strikes` | account, post (null for a rejected public interest tag, whose reason names the tag), category, reason, 30-day expiry, revocation | **rows never deleted (F16)** | LI |
| **[branch]** `account_restrictions` | public-post ban / suspension until, note | never deleted | LI |
| `message_requests.intro` | sealed private name and picture of the sender, fixed size; only the recipient can open it (not sent by the apps yet) | with the request; 30 days after a decline | contract |
| the commitment in `chat_messages.packet`, `message_requests.commitment` | a keyed fingerprint of the encrypted message, made by the sender; only people in the chat have its key, so it says nothing about the content. Lets a recipient prove what they report (docs/specs/report-evidence.md) | with the message or request |
| `account_freezes` | account, category (threat), frozen and lifted time; the review request is a row in `appeals` | until 90 days after it was lifted; erased with the account | LI; DSA Art. 16-20 |
| **[branch]** `rejected_posts` | full rejected public post, media refs, verdict | 90 days, longer while a strike it caused is active | LI |
| `rejected_attempts` | account, time, category, the attempted post's opaque id (no content), the strike it counted towards | 30 days (counts for 7: 3 within 7 days are one strike) | LI |
| `moderation_notices` | account, hidden post or comment id, category, generic reason, strike, sent/seen times (no content, never the reporter) | 90 days | LI; DSA Art. 17 |
| `removal_notices` (DSA Art. 16 removal requests from anyone, no account) | what it is about (link or description), reason, **free-text explanation**, **contact email** (used only to confirm receipt and to answer), status, decision. The sender's address is rate-limited by a keyed hash in Dragonfly (counter only, expires with its window); confirmation emails per address are capped the same way | 183 days after the decision, or after it was sent while still open | Legal (DSA Art. 16) / LI |
| `csam_reports` (no content stored, ever) | account (for an unverified match in report pictures: the reporter), the reported account (`related_account_id`), `verified`, context, reference, provider, image SHA-256s, status, `retain_until` | deleted after `retain_until` once reported; never automatically while unreported | Legal (Art. 18 DSA) / LI |

| `moderator_audit` (migration 0060, append-only) | operator name, action, target kind and id, the account it is about, the **reason text**, a detail object (counts, statuses, an order reference; never content), time | at least 1 year (`retain_until`), and as long as the account is suspended or under a legal hold; a trigger refuses updates and earlier deletes | Legal (DSA Art. 17, 20: decisions and complaints) / LI (accountability, insider misuse) |
| `legal_holds` | account id, order reference, the operator who set it, created, `expires_at` (at most 1 year per order) | deleted when it expires or is cleared; the audit rows stay | Legal obligation (the order) |
| `legal_hold_preserved` | the export document (same rows as the person's own export) of a held account that was deleted | until the hold ends | Legal obligation (the order) |
| `legal_hold_objects` | storage keys of a deleted held account, kept out of the deletion queue | until the hold ends, then queued for deletion | Legal obligation (the order) |
| `transparency_counts` | year, metric name, number (no ids, no personal data) | kept (yearly report) | Legal (DSA Art. 15, 24) |

Access: operators (moderation and legal CLI), and for reports the decision is shown to the parties. Every operator read of report evidence, rejected posts or media, and every decision, is written to `moderator_audit` (docs/legal/authorities.md). The person sees that a person decided an appeal and when (`decided_at`), never who.

While a **legal hold** is active for an account (only on a valid order, docs/legal/data-requests.md), the retention jobs skip that account's rows in `key_material_audit`, `connection_requests`, `reports` (and their evidence), `strikes`, `rejected_attempts`, `rejected_posts`, `moderation_notices`, `account_restrictions`, `csam_reports`, deleted posts kept for a report, and the chat messages it sent; guest expiry skips it; account deletion keeps a copy in `legal_hold_preserved` and its storage objects in `legal_hold_objects`. Nothing new is collected. Chat files and media still expire after 7 days (they are encrypted and unreadable to us).

### Paid plans (docs/specs/subscriptions.md section 7)

Stripe sells the web plans as merchant of record (Managed Payments); Apple sells the in-app plans.
Neither receives a username, contact, post or activity from us, and no email address is sent to
Stripe from the server. Card data, names, billing addresses and the buyer's email are collected by
Stripe on its own Checkout page and never reach us.

| Table | Content | Server can read | Retention | Basis |
|---|---|---|---|---|
| `billing_refs` | account, a random reference (16 random bytes, base64url) sent to Stripe as `client_reference_id` and metadata, and a random UUID the apps pass to Apple as `appAccountToken`, both **instead of the account id** | plaintext | with the account | Contract |
| `billing_customers` | account, Stripe customer id | plaintext | with the account | Contract |
| `billing_subscriptions` | subscription id (Stripe) or original transaction id (Apple), account, customer id, source, plan, monthly/yearly, status, billing anchor and period, cancel-at-period-end, last payment result (paid, failed, refunded), newest applied event time | plaintext | with the account | Contract |
| `billing_events` | ids and types of handled Stripe events and Apple notifications (no content) | plaintext | 60 days | Contract (duplicate protection) |
| `billing_cancellations` | subscription ids of erased accounts still to cancel at Stripe (no account) | plaintext | until Stripe confirms | Contract |
| `billing_sync` | when the worker last reconciled with Stripe (no personal data) | — | kept | — |

Secrets: the live Stripe restricted key and the webhook signing secret exist only on the production
VM (`/etc/socialhub/local.env`, root-only, set with `app-secret`); never in Vault, git, logs or
backups. Billing log lines pass through a redaction of every Stripe credential.

### Infrastructure

| Table | Content | Retention |
|---|---|---|
| `outbox` | topic, object id (e.g. message id), created/delivered | **never deleted (F18)** |

## 3. Object storage (S3, bucket `socialhub-encrypted`; Garage on the dev host today, Hetzner Object Storage after the move)

Ciphertext chunks of chat media, private-post media, legacy attachments and contact photos (E2EE).
Plaintext exceptions: **public-post media** (its key is public) and **[branch]** public profile
images (`public-image-{account}-{i}`). **[branch]** CSAM evidence is encrypted with a server-held
evidence key. Objects are deleted by the worker at expiry; the metadata rows stay (F12).

Hosting move (prepared, [runbook](../runbooks/hetzner-migration.md)): the bucket moves to Hetzner Object
Storage (Falkenstein, Germany) in SocialHub's own Hetzner account, and Postgres and Dragonfly run on a Hetzner
Cloud VM in the same location. The server writes each chunk with a single PUT and never hands out presigned
URLs, so browsers and apps never contact the bucket. Bucket lifecycle rules (defence in depth, the worker
remains the owner of deletion): abandoned multipart uploads are aborted after 7 days, and the temporary prefix
`tmp/` expires after 2 days. Durable objects have no bucket expiry. Postgres is backed up nightly
(`pg_dump`, encrypted with `age` before it leaves the VM; only the public key is on the VM) to a second
bucket in a separate Hetzner project in Nuremberg, 14 days of retention; the restore is tested monthly. Deleted
data is therefore gone from the backups after at most 14 days, which the privacy policy must state (F23).

## 4. Cache (Dragonfly)

Rate-limit counters, keyed by account/device id, an **unsalted SHA-256 of the email address**, or an
**unsalted SHA-256 of the client IP** (`limits.rs:244`). Windows of 1 minute to 24 hours, TTL =
window + 5 s. No persistence volume. Pub/sub notifications (`socialhub:events`). IPv4 hashes can be
reversed by brute force **(F19)**.

Since 6 Dec 2026 signups are also counted per client address (`signup-ip`, keyed hash, windows up
to a day, nothing in PostgreSQL). When Dragonfly is unreachable, the counters for signup, guest
registration, reports and message requests are kept in the server process's memory instead
(same keys, at most 50,000, dropped when their window ends or the process restarts). The guest
proof-of-work level keeps only a per-minute count, no identifiers.

## 5. Logs and IP addresses

- The server has **no request logging**: no tracing, no access log. The only lines are
  "database operation failed" and "maintenance failed: <code>". IP addresses, user agents, account ids
  and emails are never logged.
- The client IP is read per request (`X-Forwarded-For`, rightmost non-internal entry) and used only
  in memory and as a hashed rate-limit key (above). It is never written to PostgreSQL.
- Container logs go to Docker's default json-file driver **without rotation (F20)**. The bundled
  Caddy has no access log; the host's front proxy is outside the repo **(confirm, F20)**.
- Development only: the dev mailbox writes `{email, code}` files to `.local/development-mailbox/`
  and is never cleaned. **[branch]** admin emails land there in full.
- Operator CLI prints emails (`signup-access list`) and report evidence (`moderation queue`) to the
  operator's terminal. Each `moderation` and `legal` command needs a named operator (`--operator`
  or `SOCIALHUB_OPERATOR`) and is written to `moderator_audit`.

## 6. Emails sent

| Email | To | Content | Provider |
|---|---|---|---|
| Verification code (signup, sign-in on a new device, guest upgrade) | the user | 6-digit code, 10-minute validity | Brevo HTTP API (staging), else SMTP |
| **[branch]** CSAM match | `SOCIALHUB_ADMIN_EMAIL` | report id, account id, context, no content | same |
| **[branch]** suspension after 3 strikes | admin | account id, username, strike list | same |
| Account frozen for a verified threat | `SOCIALHUB_ADMIN_EMAIL` | account id and freeze id; no content, no name | same |
| Priority report (threat, hate, sextortion, intimate image, fake image, impersonation, child safety) | `SOCIALHUB_ADMIN_EMAIL` | report id, reported item's kind and id, category; no content, never the reporter; once per reported item a day | same |
| Removal request received | admin; the sender | admin: notice id and reason only. Sender: confirmation with the reference (DSA Art. 16(4)), at most 3 a day per address | same |
| Decision on a removal request | the sender | the decision, the reviewer's note, the reference and how to dispute it (DSA Art. 16(5)) | same |
| Post or comment hidden after a confirmed report | the author | the category, a link to the hidden post, what the strike means next; no post content, never who reported it | same |
| Account deletion confirmation | the user | that the account was deleted, what stays with recipients | same |
| Account deletion code | the user | 6-digit code, 10-minute validity | same |
| Security alert (also as a push to the account's devices) | the user | one short line: what happened (new device signed in, access with an email code/passkey/authenticator/device link, password, passkey or recovery key changed, recovery key used), the platform label and the time in UTC, "Not you? Open Settings > Security." No IP address or location. At most one per kind per 10 minutes and 20 per day | same |
| Confirm-it's-you code (before a password, passkey or recovery-key change) | the user | 6-digit code, 10-minute validity | same |

## 7. Third parties

| Party | Role | Data | Where | Status |
|---|---|---|---|---|
| Hetzner Online GmbH (Germany): Cloud VM and Object Storage, own account and projects | processor | everything in sections 2-5 (database, ciphertext objects, encrypted backups, TLS termination) | Falkenstein (DE) for the VM and objects, Nuremberg (DE) for backups. **Until the cutover the staging stack still runs on the OpenMates dev host** (F21) | Art. 28 DPA to be concluded in the Hetzner account **before** the cutover (Hetzner provides a standard AV contract); technical measures in the runbook (client-side encrypted objects, age-encrypted backups, key-only SSH, firewall) |
| Brevo (Sendinblue SAS, France) | processor | email address, code, email text; opens and link taps with time and IP address, recorded without the email address (docs/specs/emails.md) | EU | DPA needed |
| TypeSafe AI "Jev" (USA), fallback OpenRouter (USA) | processor | public post, event and project text and images; group names, tags; reported text (reports with pictures go to a person). **Never profile pictures or backgrounds, public or private, or group photos** (owner, 19 Dec 2026) | USA | off by default (`none`); DPA + SCC/DPF needed |
| **[branch]** Sightengine (France) | processor | public post, event and project images and video frames only, checked once Post is pressed with Everyone (never while drafting). **Never profile pictures or backgrounds, public or private, or group photos** (owner, 19 Dec 2026) | EU | off by default; DPA needed |
| Desert Ant Labs | SDK licensing | random installation ID, app identity, platform, model and SDK versions, licence key or token, and network headers. [Exact fields](../reports/private-photo-sdk.md) | — | used for on-device model licensing |
| Shield (C3P, Canada) | known abuse material matching | PDQ hashes (computed on our server) of public post images, sampled public video frames and public profile pictures and backgrounds; never an image | Canada | enabled on staging; EU Standard Contractual Clauses where required |
| Vercel Inc. (USA) | processor | IP and request data when loading the web app | USA | DPA (DPF) needed |
| OpenStreetMap tiles (OSMF, UK), Photon (komoot, Germany), Overpass API (FOSSGIS, Germany) | **independent controllers**, called from the browser | IP, viewed map area, typed search text, coordinates for "near me"; the contact form reverse-geocodes the current position automatically when permission was granted earlier **(F22)** | UK/DE | to decide: proxy or disclose |
| Apple (MapKit, CLGeocoder, App Store, TestFlight) | independent controller | search text, coordinates | — | disclosed |
| Stripe (merchant of record for web plans, Managed Payments) | independent controller as the seller (to confirm) | from us: the random billing reference, the chosen price, return addresses; Stripe collects the buyer's email, payment details and country itself | EU / USA (Stripe) | live mode off until the owner switches it on; disclosed in the privacy policy |
| Apple In-App Purchase | independent controller (App Store) | from the app: a random per-account UUID as `appAccountToken` (Apple's mechanism to link a purchase to the account), never the account id | — | disclosed |
| Buffer Inc. (USA), only when a person connects their own Buffer account | independent controller under the person's own Buffer agreement; we pass data on at their request | the person's Buffer API key (per request, not stored), text and full-quality, metadata-stripped media of the public posts they choose to cross-post | USA | disclosed in the privacy policy; role split to confirm |
| Backups | — | **none exist yet (F23)** | — | — |

## 8. Findings and fixes

| # | Finding | Fix | Status (28 Nov 2026) |
|---|---|---|---|
| F1 | Chat messages kept 30 days, not deleted on delivery | shorten (recommend 14 days) or per-device acks | open: Marco to decide |
| F2 | Web sign-out leaves the device key and local username | clear them on sign-out; full wipe on deletion | **fixed**: sign-out and deletion wipe the browser completely (owner decision 28 Nov) |
| F3 | Demo contacts unencrypted in localStorage | real build keeps contacts in the encrypted journal; demo stays a demo | documented |
| F4 | Apple contacts plaintext JSON, in backups, no macOS protection | move contacts into the core journal; exclude from backup | **fixed**: live mode keeps contacts only in the encrypted core journal; app files excluded from backups. Correction 19 Dec: file protection was iOS-only; since 19 Dec every private file is sealed, so macOS is covered (F24) |
| F5 | Apple decrypted feed media orphaned after relaunch | clear at launch in the background; memory cache; wipe on sign-out | **fixed** |
| F6 | No `PrivacyInfo.xcprivacy` | add the manifest (UserDefaults CA92.1) | **fixed**; 19 Dec: manifests for the notification extension and Watch, DiskSpace and SystemBootTime reasons added |
| F7 | Inactive guest identities never cleaned | delete after 90 days without the device connecting; tell guests once | **fixed** (90 days, `accounts.last_seen_at`) |
| F8 | `auth_throttle` never cleaned | delete rows idle > 1 day | **fixed** |
| F9 | `key_material_audit` with User-Agent never cleaned | keep 90 days | **fixed** |
| F10 | Declined/pending requests kept | declined deleted at once, pending after 30 days | **fixed** |
| F11 | Empty conversations kept | delete conversations without active members | **fixed** (approved) |
| F12 | Expired `attachments`/`media_objects` rows kept | delete expired metadata after 30 days | **fixed** |
| F13 | Deleted posts keep a row forever | delete post, comments, likes and media at once; reported posts hidden until the report is decided | **fixed** (owner decision) |
| F14 | `image_checks` never cleaned | delete after 1 day unless referenced | **fixed** |
| F15 | Report rows kept forever | decided reports and evidence 6 months (DSA Art. 20); open evidence 6 months | **fixed** (6 months) |
| F16 | Strikes kept forever | delete 90 days after expiry/revocation | **fixed** |
| F17 | `csam_reports.retain_until` unused; matched images kept encrypted | never store matched content; delete reported records after `retain_until` | **fixed** (hashes and metadata only) |
| F18 | `outbox` never cleaned | delete delivered rows after 1 day | **fixed** |
| F19 | Unsalted IP/email hashes | keyed HMAC with a server secret | **fixed** (`SOCIALHUB_IDENTIFIER_KEY`) |
| F20 | No log rotation | Docker `max-size`/`max-file`, 14 days | **fixed** (size rotation in compose.staging.yaml) |
| F21 | Hosting not decided | Hetzner Cloud + Object Storage in SocialHub's own account (decided 18 Dec 2026); conclude the DPA, then run the migration ([checklist](../runbooks/hetzner-checklist.md)); record the DPA date here | Marco |
| F22 | Map/search calls to third parties from the browser | proxy or disclose; stop the automatic reverse-geocode | automatic reverse-geocode **removed**; disclosed; proxy is an open question |
| F23 | No backups | encrypted nightly backups, 14 days; deleted data not restored | Marco/ops |
| F24 | Private data in clear on clients: web voice and post drafts, shared forms, media metadata, private name/location/ids in localStorage, demo state; Apple chat media, voice and post drafts, transcripts and private values in UserDefaults, catch-up queue, shared files, temp leftovers, Spotlight friends-only posts | seal everything private (owner rule 19 Dec 2026), migrate, add a CI check | **fixed** ([report](../reports/privacy-at-rest-2026-12-19.md)); open: web session-only invite tokens, demo stickers, Apple demo chat media copies |
| F25 | Composer AI check sends a picture to Sightengine while the audience is Everyone, also when the post is then switched to Met | check only when posting publicly | open: Marco to decide (report, "Review only") |

## 9. Added by the deletion feature (migration 0016)

| Table | Content | Retention |
|---|---|---|
| `object_deletions` | storage keys still to delete (no personal data) | until the object is gone |
| `deletion_log` | kind (guest/account), time, row counts per table (no ids, no email) | 1 year |
| `account_tombstones` | the deleted identity's random id | 90 days |
| `revoked_sessions` | token hashes of a deleted identity | until they would have expired (≤1 day) |
| `peer_removals` | for a surviving person: which connection deleted their account | 90 days |
| `moderation_holds` | hash of the email of an account deleted while suspended, restriction end | until the restriction ends (as long as the suspension or posting ban; since 6 Dec 2026 no 90-day cap, so a long suspension can't be escaped by signing up again) |
| `connection_requests.created_at/decided_at` | timestamps for request retention | with the row |

## 10. Owner decisions of 28 November 2026 (implemented)

- **Keyed hashes** (HMAC-SHA256 with `SOCIALHUB_IDENTIFIER_KEY`, from Vault; staging falls back to
  the former `evidence_key` value until `identifier_key` is set):
  - `signup_allowed.email_key` replaces `signup_allowlist.email`; no address is stored and the CLI
    can only count or check;
  - `follow_edges.owner_key` replaces `follows.owner_id`; the followed account and counts stay
    plain;
  - rate-limit and throttle keys of emails and IP addresses;
  - moderation holds.
- **Key-release log** keeps a platform label (`ios`, `macos`, …), not the user agent.
- **CSAM**: matched content is never stored, not even encrypted; hashes and report metadata only.
  See [csam-and-logging.md](csam-and-logging.md).
- **Logging**: no legal duty to log sign-ups, log-ins or IP addresses for this service; we log only
  what [csam-and-logging.md](csam-and-logging.md) lists.
- **Retention** (findings above): F7, F10, F11, F13, F14, F15, F16, F17.

### What remains readable on the server, and why

| Data | Why it stays readable |
|---|---|
| Public posts, public events, public spaces, public profile, username | Meant to be public |
| Account email | Needed to send sign-in codes and account email |
| Connections and connection requests (who met whom) | See the trade-off below |
| Likes, attendance, saves, follower counts | Counts stay plain (owner decision); likes link an account to a post the server already authorises |
| Report notes, moderation decisions | DSA duties; kept 6 months |

### Trade-off: connections, connection requests, follows

- **Follows → keyed pseudonyms (chosen).**
  - The feed needs "authors this reader follows". It computes `HMAC(key, reader)` once per request
    and looks up the followed ids, at the same cost as before.
  - A database copy without the key shows how many people follow an account, not who.
  - Limit: the running server, holding the key, can still compute it.
  - Encrypting follows in the user's own record (like close friends) would mean sending the whole
    list with every feed request and losing server-side follower counts. That costs more and helps
    little for following public accounts.
- **Connections → kept readable (chosen), with shorter retention.**
  - The server checks a connection on almost every request: chat creation and key-package claims,
    audience key grants for private posts, which private posts and media a reader may open, peer
    cards, mutual-connection hints and the connection revision sync.
  - Pseudonymising both sides breaks the joins between connections, audiences and posts. It would
    need HMAC computed inside PostgreSQL for every row compared (pgcrypto with the key passed per
    query) in about 40 queries.
  - Moving the graph into users' own encrypted records would need the client to prove each
    relationship with every request (signed acceptance tokens) and a new delivery model. That is a
    protocol redesign, not a storage change.
  - Unkeyed hashes of ids would give no protection, since ids are known to every connected client.
  - Mitigations now: declined requests are deleted at once, pending ones after 30 days, and a
    connection goes with either account. Encrypted, keyed backups are planned (F23).
  - Revisit with the planned redesign of audience grants.
- **Connection requests → readable, short-lived.** The recipient must find incoming requests by id,
  and the signed acceptance proves the meeting. Declined: deleted at once. Pending: 30 days.
  Accepted: kept with the connection.
