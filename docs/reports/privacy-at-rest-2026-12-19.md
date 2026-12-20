**DRAFT for legal review. Not legal advice.**

# Private data at rest on clients: audit and fixes (19 Dec 2026)

Owner rule (Marco, 19 Dec 2026): **nothing private is stored in clear on any client** (web, iOS,
iPadOS, macOS, watchOS, extensions, CLI/TUI). Only already-public data (public events, spaces,
public profiles and posts) and preferences without personal data may be kept unencrypted. The
permanent rule is in AGENTS.md "Private data at rest"; the storage tables are in
[data-inventory.md](../legal/data-inventory.md) section 1.

Audit from the code on `origin/main` at `9789e6f8c`. Each finding names where it was and what was
done. "Sealed" means AES-GCM under a random 256-bit key that only this device holds: a
non-extractable WebCrypto key on the web, a Keychain item `AfterFirstUnlockThisDeviceOnly`
(never synchronized, never in backups) on Apple.

## One storage API per platform

- **Web** `frontend/src/lib/secure-store.ts`: `sealedRecord` (one JSON record), `sealedBlobs`
  (many blobs with sealed metadata), `sealedValues` (structured values with Blobs), `privatePrefs`
  (small private values, loaded before the app's modules), `migrateClearDatabase` (moves a
  plaintext store of an older build in once, then deletes it), `clearContainer`.
- **Apple** `apple/SocialHub/Sources/Core/SecureStore.swift`: `SealedFile`, `SealedFolder`,
  `KeychainKey`, `SecureStore.prepare` (backup exclusion), `SecureStore.shred`,
  `SealedFolder.temporaryCopy` / `purgeTemporary` for system APIs that need a file URL.
- Both take a **container** (one per account on the device, multi-account work); none = the
  single-account names, so existing installs are container #1.
- **Check**: `scripts/check-private-storage.mjs` (run by `pnpm --dir frontend check`, so in E2B
  and CI) counts every direct storage write per file on web, Apple and the Rust clients and fails
  on any that is not in the reviewed `scripts/private-storage-allowlist.json`.

## Findings: web (browser)

| # | What | Where | Before | Now |
|---|---|---|---|---|
| W1 | Voice message drafts: audio, chat id and name | IndexedDB `socialhub-voice-drafts` | **clear** | sealed `socialhub-voice-drafts-v2`; old store migrated and deleted |
| W2 | Unsent post (text, audience, exact spot, media, audio, transcript, poll); demo/guest drafts | `socialhub-post-draft`, `socialhub-post-drafts` | **clear** (not in the inventory) | sealed `-v2` stores; migrated |
| W3 | Text, links and files shared into the installed web app | Cache Storage `socialhub-share` (up to 24 h) | **clear** | sealed by the service worker in `socialhub-share-v2`, read once; old cache deleted |
| W4 | Kept chat photos: file name, sent time, type | `socialhub-media-v1` rows | **clear** next to sealed bytes | sealed with the bytes; only ids and size readable; old rows resealed |
| W5 | Private name, own coarse location and city point, blocked ids, catch-up marks (contact ids), event and summary marks | localStorage | **clear** | sealed `privatePrefs` (`socialhub-private-prefs-v2`, one row per key) |
| W6 | Demo state (contacts with phone, email, notes, home address; chats; posts), demo own profile, birthday, scheduled messages, moderation | localStorage `socialhub-ui-demo-v1`, `socialhub.demo*` | **clear** (fixture build, but people type real data into it) | sealed `privatePrefs` |
| W7 | Demo contact photos, own demo posts with media | `socialhub-ui-demo-photos`, `socialhub-ui-demo-posts` | **clear** | sealed `-v2`; migrated |
| W8 | Wipe list missed post drafts, reminders, notification key, stickers, photo-check licence (old Firefox without `indexedDB.databases()`) | `DEVICE_DATABASES` | gap | all listed |
| W9 | Invite token, group invite key, profile link code | sessionStorage (tab only) | clear, tab lifetime | **open** (see below) |
| W10 | Demo sticker packs (own images) | `socialhub-stickers` | clear (demo build only) | **open** |
| W11 | Notification previews (sender and up to 200 characters) | the OS notification centre | system | unchanged: opt-out exists; the OS owns that store |
| W12 | App lock check value | localStorage `socialhub-app-lock` | Argon2id hash | unchanged (a hash, not the PIN; the lock is a UI lock) |

Already sealed before: device journal, chat list, feed, own photo, media bytes, reminder snapshot.

## Findings: Apple (iPhone, iPad, Mac, Watch, extensions)

| # | What | Where | Before | Now |
|---|---|---|---|---|
| A1 | Decrypted chat photos, videos, voice and files, and their index | `Application Support/SocialHub/ChatMedia/` | **clear**; no protection on macOS | sealed `SealedFolder` |
| A2 | Voice drafts (audio and a note with chat id and name) | `Application Support/VoiceDrafts/` | **clear, in device backups** | sealed, excluded from backups |
| A3 | Post drafts and their media | `SocialHub/PostDraft/` | **clear** | sealed |
| A4 | Voice transcript corrections (full transcript text) | UserDefaults | **clear, in backups** | sealed private prefs |
| A5 | Private name, own location, blocked ids, saved space/event names, RSVPs, calendar ids, catch-up and birthday marks | UserDefaults | **clear, in backups** | sealed private prefs |
| A6 | Catch-up queue (planned notification texts with names) | App Group / `CatchUp/` | **clear, in backups, not wiped** | sealed, excluded, wiped |
| A7 | Files and voice notes shared through the share extension | App Group `ShareInbox/` | **clear** | sealed with the share key |
| A8 | Demo/guest state and photos, own demo post media, own stickers | `SocialHubDemo/`, `SocialHubStickers/` | **clear** (stickers never wiped) | sealed; stickers wiped |
| A9 | Temporary decrypted copies: data export, recovery-key text file, chat media export, sending copies, Watch chat videos, Watch people transfer | tmp | **left behind** | removed after use and swept at launch and sign-out |
| A10 | Spotlight indexed the text of every post, also friends-only | CoreSpotlight | private text in the system index | public posts only |
| A11 | Privacy manifests | `PrivacyInfo.xcprivacy` | app, share, widgets only; DiskSpace and SystemBootTime reasons missing | added for the notification extension and the Watch; reasons completed |
| F4 | Live contacts | `SocialHubLive/demo-state.json` | — | already only in the sealed core journal (fixed earlier); the table wrongly still said plaintext, and "protected on macOS too" was not true (iOS-only option) |
| F5 | Decrypted feed media | tmp per launch | — | fixed earlier (swept at launch, wiped at sign-out) |

The exact Apple file list is in the commit and in the data inventory.

## Findings: CLI and TUI

| # | What | Before | Now |
|---|---|---|---|
| C1 | Device journal file (sealed, 0600) and media chunk cache (ciphertext, 0600) stay after "log out" | kept | **fixed**: `socialhub logout [--local-only]` and the TUI's Logout delete both (journal zeroed first) |
| C2 | The journal header holds the password-wrapped master key | Argon2id 64 MiB | unchanged (by design; same as web/Apple journal header) |
| C3 | Exports the user asks for (`--export`, `download-file`, `event-ics`) | clear, 0600, user's path | unchanged: user-directed output |

## Not changed, by design or for Marco

- Notification text in the OS notification centre (W11, Apple A22): the OS owns that store.
- System indexes the person opts into (Spotlight contacts, Siri donations): removed on sign-out.
- Session-only tokens (W9): sessionStorage lives until the tab closes, but browsers may write it
  to disk for session restore. Follow-up: keep them in memory or seal them.

## Review only: profile pictures and Sightengine

What the code does today (`9789e6f8c`):

- **Private profile pictures, private backgrounds and group photos are not sent to Sightengine**
  (or Jev) since 11/12 Dec 2026. `POST /images/check` refuses those kinds with 503 before reading
  the image (`crates/socialhub-server/src/profile_images.rs:226-233`); clients check on the device
  (web: Desert Ant Moderator and Face Detector in a network-locked worker; Apple: the same SDKs,
  App Attest makes the result "attested") and send only SHA-256 digests to
  `POST /images/private-check`. A test (`crates/socialhub-server/tests/private_media_providers.rs`)
  asserts zero provider requests for private pictures.
- **Sent to Sightengine** (`ai_detect.rs:229-330`, `https://api.sightengine.com/1.0/check.json`,
  models `genai,nudity-2.1`): public profile pictures and backgrounds, and images of public posts.
  What goes out: one server-made JPEG rendition (at most 1568 px, 1 MB, metadata dropped), our API
  credentials and our server's IP. No account id, no storage URL, no keys. The server decrypts
  (clients upload public pictures in clear; public post media with a disclosed key).
- **Gap 1**: the post composer runs the AI check (`POST /media/ai-check`) while the audience is
  "Everyone"; if the author then switches to Met, that picture has already gone to Sightengine.
- **Gap 2**: before 11 Dec, private pictures were checked on the server (Jev, Sightengine); their
  `image_checks` rows (scores only) stay while a picture references them.
- **Gap 3**: the web on-device check is "unverified" (a modified browser can skip it).
- Stale docs: `docs/specs/trust-moderation.md:33` still mentions AI analysis of private-post and
  chat images; the Jev row in data-inventory section 7 lacks "public only".

Options for Marco:

| Option | What changes | For | Against |
|---|---|---|---|
| (a) Fully on device (current design, hardened) | fix gap 1 (check only when posting publicly, or re-key on audience change), delete old private `image_checks` results, fix the docs | no private image leaves the device; no cost; already built | web check can be skipped; weaker than Sightengine; no AI label for private pictures |
| (b) Hash-only matching on top of (a) | device computes a PDQ hash, server matches it against known-abuse lists | catches known abuse material; no pixels leave | finds only known material; hashes of private pictures leave the device (disclosure needed) |
| (c) Opt-in per upload | consent dialog; picture sent to Sightengine only when chosen | better detection, AI label | breaks "private never leaves the device"; consent of people in the photo; cost; DPA |

Recommendation: (a), and fix gap 1 now; (b) only if known-abuse matching of private pictures is
wanted. Nothing was changed here (review only).
