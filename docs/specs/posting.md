# Real posting, private close friends, moderation and reports

Status: implemented 27 Nov 2026 (server, shared Rust core, web; Apple written, unrun). Equal
rules, reports with an immediate answer, editing, comments and paid partnership: server and
core 30 Nov 2026; web UI 30 Nov 2026 (Apple follows).
It builds on the selected envelope design in [architecture.md](architecture.md#b-one-post-key-and-one-audience-wrapper--selected):
one random content key per post, wrapped once with the author's audience key.

## Audiences and keys

| Post | Body | Key |
| --- | --- | --- |
| Public | Plaintext, signed by the author | none; media keys are in the plaintext payload |
| Met | Encrypted with a per-post key | wrapped with the author's **met** audience key |
| Close friends | Encrypted with a per-post key | wrapped with the author's **close-friends** audience key |

Media: every photo and video has its own file key and is encrypted in 1 MiB chunks
(`media.rs`, chunked for seeking). Its manifest (with the key) sits inside the post body.
A video carries a poster frame and four keyframes (still images) so a public video can be
checked without decoding video. The client takes them from frames decoded with WebCodecs (rotation
applied), else through a `<video>` element; when this browser can read the file but decode it
neither way (e.g. HEVC where nothing decodes it), the poster is a plain generated placeholder and
there are no keyframes, and the video's own streams are remuxed into a new MP4 (within the
100 MB cap; the original file is never uploaded, see "Media metadata").
"Couldn’t be played on this device" is shown only when not even the container can be read.

### Composer toolbar

Camera, location, audience and "+" on the left, Post on the right. Once there is a draft the
camera gives its place to a clock button, so the row keeps its width and Post is never pushed
out, even at 375 pt (owner, 23 Dec 2026; replaces the "press-and-hold only" rule of 11 Dec).

### Refined design's post box

Behind the refined design's switch (`docs/ui/refined`, `PostBox.tsx`, web first; Apple follows). The
behaviour is the composer's own; only what differs is listed here.
- Closed: one line of text, +, microphone, who can see it (Close friends, Met, Everyone; one tap), the
  place, and the chosen Buffer profiles as small icons. Open: the text always shows all of itself; ×
  closes the box and keeps the draft.
- Everyone: one round button per connected profile. A tap turns it on or off for this post only (the
  saved choice stays) and shows its username, which opens the profile. A problem is marked on its
  profile and explained below; the text over 2,200 characters is marked inside the text.
- + opens "Add to your post": camera, photo, file, project, event, poll, sketch, later, drafts.
- "Post later" (Later, press and hold on Post, or a tap on the time): Tonight, Tomorrow or a date and
  time, then the waiting posts. The time stands in the box with its own × and Post reads "Schedule".
  Another own post within 2 hours is pointed out and never blocks.
- The place comes from the shared picker (`place-picker.md`); country only is no longer offered.
- Post never leaves the row: where the three audience buttons don't fit they become one, which opens
  "Who can see it?".

### Scheduling

- One sheet for everything (`PostScheduleSheet`, Apple `PostScheduleSheet`): "Schedule this
  post" with date and time on top, "Upcoming" with the scheduled posts below (edit, cancel).
  With an empty draft only the list. The clock button, press-and-hold on Post and "Scheduled
  posts" in the + menu all open it.
- "Set time" doesn't post yet: the time shows as a card above the buttons ("Fri 25 Dec, 15:00 ·
  Buffer at the same time") with an × that removes it, and Post reads "Schedule". The full
  "Schedule, Fri 15:00" doesn't fit next to the other buttons on an iPhone, so the time lives on
  the card (proposal sent to the owner with the before/after picture).
- The sheet says that the Buffer accounts are scheduled for the same time. The core sends them
  with mode `schedule` (Buffer `customScheduled` at the post's due time); editing the time or
  the text cancels and recreates the Buffer jobs, cancelling the post deletes them
  (`crates/socialhub-server/tests/crosspost.rs`, mocked Buffer API only).
- While scheduling, progress says "Scheduling…", then "Scheduled for today at 19:30"; never
  "Posting" or "Publishing". Afterwards the composer closes back to Posts.

### Audio clips

The Posts composer’s More menu records one clip of up to three minutes. The browser uses
Whistle locally and the Apple apps use the same local speech engine as voice messages. The
transcript is appended to the editable post text. The shared waveform player sits above that
field with a close button that immediately removes the recording and preserves the text.
The Posts tab hides its floating view controls and add button while the inline composer is
expanded. Scheduled sends use the same payload and frozen audience as other posts.

Met and close-friends clips use the normal encrypted post media pipeline. The core accepts
canonical 16 kHz mono PCM WAV without metadata chunks (up to 5,760,044 bytes). The clip is one
media item for the quota. It can sit alongside a post video. Speech from new recordings is
part of the regular post text. Previously published clips with word timings still highlight
aligned words. The player reduces inline video sound while the clip plays. Automatic playback requires a confirmed headphone
route or Loud mode. A browser without an available headphone sink falls back to tap-to-play
until Loud mode is chosen.

Audio never goes to an outside service (owner decision, 11 Dec 2026). Sightengine checks photos
and video frames only and never receives audio, and no other provider gets the recording
(tests: `one_public_clip_beside_photos_never_as_an_image`, `audio_is_never_sent_to_the_image_check`).

A post for Everyone may carry its clip (owner decision, 13 Dec 2026):

- The first time an account posts a clip to Everyone, a bottom sheet says "Anyone can hear and
  download this audio, and voices can be copied by AI." with Post with audio, Post transcript
  only (only the edited post text is shared with any other attachments) and Cancel. The choice is kept
  per account in the encrypted preferences (`public_post_audio`, synced to the account's devices,
  with a device copy) and is applied without asking again. Settings → Privacy shows it and "Ask me
  again" resets it. People I've met and Close friends never see the notice.
- Before posting, public or private, the author sees and can edit the on-device transcript
  (Apple speech natively, Whistle on the web). The edited transcript is what the post shows, and
  for a public post it is checked as post text (Jev).
- A modified client could send any transcript, so the server checks what a public clip actually
  says (`audio_moderation.rs`): it transcribes the clip itself with the web's small Whistle model
  (~17 MB, Apache-2.0, pinned and hash-checked, shipped in the server image) and runs the normal
  text check on that. The post stays pending until the verdict; the most severe of the post's and
  the clip's outcomes wins, and a blocked clip is named as the flagged item. Only the verdict and
  the job's resource use are stored; the text is dropped as soon as the verdict exists and the
  clip's manifest is cleared from the queue. A clip that cannot be transcribed goes to a person.
- The work is bounded so it never takes the server over: a queue (`audio_moderation`), one job at
  a time per worker, a child process at the lowest CPU priority with one thread, a 2 GiB address-space
  limit (`SOCIALHUB_AUDIO_MEMORY_MB`; it reserves about 1.2 GB on arm64 but uses about 120 MB) and a timeout, for clips of at most three minutes.
  `socialhub-server audio-moderation-usage` prints the measured CPU, wall time and peak memory per
  minute of audio; `scripts/e2b/bench-audio-moderation.sh` measures them in E2B.
- Buffer gets the text and the photos or video only, never the clip; the composer says the audio
  stays on SocialHub when cross-post accounts are selected.

The clip is part of the post: it plays inside the post card after its photos or video, in the
feed, on the profile, in "Your latest post" and in the full-screen viewer.

### Media metadata

Owner decision, 30 Nov 2026. Implemented in web, shared core and server; the Apple app follows
(it runs the same core dispatcher, so the cleaning already applies to it).

- **No originals.** Only the prepared variants are uploaded: photos as thumb (480 px), feed
  (1280 px) and full (2560 px), re-encoded through a canvas; videos transcoded (H.264, at most
  1080p) or, where this browser can't encode H.264, the source's streams remuxed into a new MP4
  by `mediabunny` (at most 100 MB). A video the browser can neither convert nor remux is refused
  ("This video can’t be prepared in this browser…"); before 30 Nov 2026 the original MP4/MOV was
  uploaded in that case. No original is kept anywhere and there is no "keep originals" setting.
  The only on-device copy of an original is the composer's in-memory source for photo edits,
  dropped when the post is sent (never stored or uploaded). Files sent *as files* in chats
  (`chat_file`) are not re-encoded, but lose their metadata since 6 Dec 2026
  ([chat files](chat-files.md) "Metadata").
- **No metadata.** Every photo and video is cleaned by the shared core right before it is
  encrypted (`socialhub-media-meta`, called by the web-core/Apple dispatcher for `media_begin`,
  `media_prepare`, `media_preview`/`media_feed`/`media_poster`/`media_keyframe`, profile images,
  backgrounds, group photos, contact photos and stickers). JPEG keeps only its image segments, a
  thumbnail-free JFIF header and Adobe's colour-transform segment (no EXIF, GPS, XMP, ICC, MPF,
  maker notes, comments); PNG keeps image, transparency, gamma/sRGB and APNG chunks; WebP keeps
  VP8X (flags cleared), ANIM/ANMF, ALPH, VP8/VP8L; GIF loses comments and non-looping application
  blocks. MP4/MOV are cleaned in place so no sample offset moves: `udta`, `meta`, `uuid` and free
  space become zero-filled `free` boxes, `mvhd`/`tkhd`/`mdhd` creation and modification times
  are zeroed, handler names blanked, and tracks other than video and sound (timed location,
  camera data, timecode) are removed with their samples zeroed. HEIC/AVIF and WebM are refused by
  the core for posts (the apps convert them first); as chat files they are cleaned in place
  ([chat files](chat-files.md) "Metadata"). The canvas re-encode already drops EXIF; the core makes
  it hold for every browser and for the Apple app.
- **One field: the AI marker.** A public post's item that the check at Post
  (`POST /media/ai-check`) finds AI-generated is uploaded once more with `media_begin {ai: true}`:
  the core writes IPTC Digital Source Type in XMP (`Iptc4xmpExt:DigitalSourceType` =
  `http://cv.iptc.org/newscodes/digitalsourcetype/trainedAlgorithmicMedia`) into the file and
  every variant (JPEG APP1, PNG iTXt `XML:com.adobe.xmp`, WebP `XMP ` chunk with VP8X, MP4 XMP
  `uuid` box at the end). Media that are not AI get **no field** (never "digitalCapture": nothing
  proves a camera took them). Original provenance is removed from the file and travels as the
  small manifest flag described under “AI labels”. Leaving the public audience
  uploads the item again without the marker (Met and close-friends media are never checked and
  carry no field); returning to Everyone reuses the item's verdict without a new check. Posting a
  public draft waits for every item's check (a failed check is retried once), so the stored bytes
  match the label. The server labels media whose decrypted images carry the marker as AI without
  another provider call (`moderation_flow::collect` → `declared`); declaring AI only adds the label.
  A check that fails at upload and at Post leaves the media unlabelled and unmarked, as before.
- **Download and export.** The author's post menu offers "Download photo/photos/video/videos/
  photos and videos": the stored full variant of each photo and the processed video, decrypted on
  the device (`post-download.ts`); one item saves as its file, several as one ZIP with a file per
  item. Others' posts have no Download. The data export already contains the author's own post
  media at the same full stored quality (`media/server-posts/…`, decrypted on the device). Both
  are the stored bytes, so they carry the same stripped metadata plus the AI marker where set.
- **Tests.** `crates/socialhub-media-meta` unit tests (JPEG APP1 and WebP/PNG XMP writer/reader,
  EXIF/GPS/ICC/comment removal with identical pixels, MP4 dates/location/camera/metadata tracks,
  the fixture video); `crates/socialhub-server/tests/ai_preview.rs` (a marked item is labelled with
  no provider call); `frontend/tests/unit/post-uploads-ai.spec.ts` (re-upload with and without the
  marker, posting waits); `frontend/tests/flows/post-download.spec.ts` (own vs others' posts);
  `frontend/tests/real/media-metadata.spec.ts` (a phone JPEG with EXIF/GPS/camera/XMP/comment and
  a video with date/location/camera stored clean; an AI public photo carries only the marker;
  Download and export give the stored bytes).

Audience keys are independently random and versioned (`audience_epochs`). Each recipient
gets one packet per version (`audience_grants`: an HPKE grant signed by the author).
Publishing creates no per-recipient data.

### Connecting

A QR scan or request plus acceptance creates the connection, as before. The chat keys are
exchanged by MLS key packages, and both people's clients grant their met key to the other
(`share_audiences`). With "share earlier posts" on (the default), the newcomer also gets the
earlier met versions.

A QR scan is accepted by the server (`/connections/code/redeem`) without an `accept` on either
device, so the grants come from the card sync every app runs (`sync_peer_cards`, polled every
few seconds): when the set of connections changes, once per app start (self-heal for older
connections), and after a failure again with backoff (1 min doubling to 1 h). It fills missing
grants only; a required rotation stays lazy. A guest met by QR reads the met posts it holds
grants for, like an account (the post read routes and `/posts/likes` accept a guest device
session; writing still needs an account); see private-profile.md "QR connect and self-heal".
Fixed 6 Dec 2026 (Marco: a
QR-met connection saw no met posts). A guest who signs up gets the account default "share
earlier posts" on (it kept the guest's off before; migration 0052 heals those accounts).

### Close friends are private

- The close-friends list is an end-to-end encrypted owner record (`close_friends`, padded to
  4 KiB buckets so its size does not reveal the count). The server's `close` column is retired
  and `PUT /connections/{id}/close` answers 410.
- **Every** met connection gets a packet for every close-friends version: close friends get
  the real key, everyone else a random 32-byte decoy. Both are HPKE grants of the same size
  and context. The signed epoch manifest carries `key_check` (SHA-256 commitment to the key),
  so a recipient can tell which one it holds; the server cannot.
- A close-friends post is delivered to all met connections. Clients that hold a decoy cannot
  open the post key and hide the post (`body_access: "hidden"`).
- Promotion or demotion rotates the close-friends key for every met connection at once (one
  packet each). A promoted friend can read earlier close-friends posts made since they
  connected through `previous`: the previous version's key sealed under the new one (history
  chain, on unless the promotion was made without history). A demoted friend never receives
  the new key.
- The list also decides who sees a home address set to close friends only
  (docs/specs/private-profile.md, "Home address and who sees it"): a promotion or demotion then
  sends every connection a new peer card, each with an equally sized `home` field, so the cards
  reveal no more than the key packets do.

### Removal and rotation

Ending a connection raises both minimum versions on the server. The next key share (eager, in
`disconnect`) creates a fresh met **and** close-friends version for the remaining people:
about 1,000 small packets for 1,000 contacts. Rotating close friends on every removal hides
whether the removed person was one. Nobody else's keys change. Old posts stay readable for
everyone who already had their key (a removed person may have kept old keys and copies).

### What the server can still infer

- Who is connected to whom, and how many met contacts an author has.
- That a post is public, met or close friends, its author, time and size, and which audience
  version it uses.
- When an author changes their close-friends list (a close-friends rotation without a
  removal), but not who changed or how many close friends there are.
- **Activity on close-friends posts.** Only people who can read a post like it, reply to it or
  download its media. A like, a reply or a media download on a close-friends post therefore
  reveals that this person is a close friend. Possible mitigations, not implemented:
  cover downloads of close-post previews by every recipient, and anonymous likes.
- Report metadata (who reported what, when) and the content of reported posts.

## Drafts

People can keep several unfinished posts. The composer's + row has a Drafts button. The list opens a
draft, starts a new one (the open draft stays stored) or deletes one after a confirmation step.
The open draft is stored about a second after each change. Posting removes it.

**Accounts: end-to-end encrypted and synced.** Each draft is an owner record (`PUT /records/{id}`,
purpose `post_draft`) sealed with the account's master key, like the account's other private
records. The server sees that the account has a draft record of some size, its revision and the
ids of the media objects it references. It never sees the text, audience, location, poll, file
names or media keys. An account keeps at most 50 drafts (`post_draft_limit`). A draft holds at
most 20 media items, and its sealed size is at most 360,000 bytes (`draft_too_large`).

- **Media.** Attachments upload while the draft is written, as before (`media_begin`). A draft
  references its uploaded post media objects (at most 300). The maintenance worker keeps
  unattached post media that a live draft references instead of expiring them after a day.
  `DELETE /media/{id}` refuses with `409 media_in_use` while a live draft references the object or
  a post carries it. Another device opens a draft by decrypting the media from the stored objects
  (`post_draft_open`, then `draft_media` per part), so nothing is uploaded again.
- **Exact media reuse.** The sealed draft manifests carry each item's SHA-256 of the processed
  bytes and its size. When the same bytes are attached again in any draft of the account,
  `media_begin` answers `reused: true` with the stored object, and nothing is uploaded. The hash
  never leaves the encrypted records, and matching is scoped to the account.
- **Posting from a draft.** `post` with `draft` uses the draft's objects. The core first copies an
  item under fresh keys (`copy_post_media`) when another draft still uses it, when a post already
  carries it, or when its key was disclosed to the public upload-time check and the post is not
  public. It then deletes the draft record and releases the objects no other draft uses.
- **Conflicts.** A save carries the revision it started from. When another device changed or
  deleted the draft meanwhile (`409`/`410`), this version is kept as a new draft and the composer
  says so. Text is never lost. Media whose objects are gone (expired or removed) are left out on
  save, and the composer says how many were dropped.
- **Restore.** Each device keeps its own copy of the open draft (with its id and revision) to
  restore after a restart. On start it lists the account's drafts. If a newer revision exists, the
  device opens that one. If the draft was posted or deleted on another device, it drops the copy.

**Demo and guests:** the drafts stay in this browser (IndexedDB) or on this device (Application
Support), with the same list and actions. The list says "Kept in this browser only." or
"Kept on this device only." in place of the synced note.

## Documents in posts

A document may be attached to a public or private post and may be up to 10 MiB. The sender
renders a JPEG preview or a fallback image with the filename. The post displays that image.
Download document retrieves the stripped original separately as an attachment. The filename
comes from the attachment picker, without copying embedded title or author metadata.

Private post media manifests remain encrypted with the audience. Public posts accept PDF,
macro-free DOCX/XLSX/PPTX, and UTF-8 text, Markdown, CSV or TSV. The server verifies the
document format from its bytes before publication, including Office package types, and checks
the preview and filename through the public post moderation path. These checks cover what
appears in SocialHub, including the preview, and do not read every page of the original file.
The public document response uses attachment disposition and disables MIME sniffing.

## Server API

| Route | Purpose |
| --- | --- |
| `POST /posts` | Create a post or reply (`media_refs` for public and private media). Rate limited per account (`limits.account.posts`). Public posts are checked before anyone else sees them. |
| `GET /feed?before&limit` | Root posts of connections, followees and oneself, newest first. Own posts include `status` and `moderation`. Hidden (reported) posts are left out. |
| `GET /people/{id}/posts?before&limit` | One person's posts as the reader may see them (profile Posts tab). |
| `GET /posts/{id}`, `DELETE /posts/{id}` | Read one post; the author deletes it (body, key wrapper, likes and media references at once; media chunks by maintenance). |
| `GET /audiences/of/{author}?kind=close` | The author's versions the caller holds packets for, with signed manifests (key check, chain). |
| `POST /reports` | Report a post, comment, profile or chat message; the answer comes back at once (see "Reports"). Rate limited (`limits.account.reports`). |
| `POST /reports/{id}/human-review` | The reporter disagrees with the answer: a person looks at it (`{note?}` → `{id, status: "review_requested"}`). |
| `PUT /posts/{id}` | The author edits a post or comment (see "Editing"). Rate limited (`limits.account.post_edits`). |
| `DELETE /posts/{post}/comments/{id}` | The post's author deletes any comment under it (see "Comments"). |
| `POST /posts/{id}/appeal` | The author appeals a strike or a removal (`{note?}` → `{id, post_id, status, strike_id}`). |
| `PUT /posts/{id}/paid-partnership` | The author sets or clears the paid partnership label of a public post (`{paid_partnership}`). |
| `PUT /posts/{id}/audience` | The author changes who can see a root post (see "Changing the audience"). Rate limited like item edits. |
| `POST /posts/{id}/share-link`, `DELETE …` | The author makes a share link for a met or close-friends post (`{token}`), or stops every link of it. |
| `GET /shared/{token}`, `GET /shared/{token}/media/{object}/chunks/{n}` | No account: the signed ciphertext of a shared post and its media chunks (see "Share links"). Rate limited per client address. |
| `POST /short-links`, `GET /short-links/{code}` | Stable short codes for sharing (see [short-links.md](short-links.md)). |

Limits live in the same `Limits` configuration as before (`SOCIALHUB_LIMITS` JSON, `limits.rs`):
`posts` (default 10/min, 120/h, 500/day per account), `comments` (10/min, 120/h, 500/day),
`post_edits` (5/min, 30/h, 100/day; also the paid partnership label) and `reports` (5/min,
30/h, 100/day).
On top of them, each plan has monthly and daily posting quotas (`quotas`, `GET /me/quota`, errors
`quota_*`; see [subscriptions.md](subscriptions.md)).

## Moderation of public posts

`moderation.rs` (providers) and `moderation_flow.rs` (posts). Configuration:
`SOCIALHUB_MODERATION` JSON, keys in `SOCIALHUB_TYPESAFE_API_KEY` / `SOCIALHUB_OPENROUTER_API_KEY`.

- `none` (default): nothing leaves the server; every public post is **held** for a person.
- `mock`: a deterministic keyword and marker-image test double (development and tests only;
  refused outside development).
- `jev`: TypeSafe's Jev 1.14 decision model, called the way OpenMates calls it: `POST
  https://api.typesafe.ai/v1/systemone` with `{model, state, questions}`, `choice` questions
  with `criteria`, images as a top-level `assets` map referenced from `state` (at most four per
  call, PNG/JPEG renditions ≤ 1 MiB, with up to 1568 px on the longest side). Each edge must be
  at least 280 px. The adapter adds padding to shorter edges, including the 270 px edge of
  a 480 px widescreen video preview. The adapter sends the `TypeSafe-Danger-Zone-Images` header
  for images and uses OpenRouter `typesafe/jev-1.14` as a text-only fallback.

Flow: the post is stored as `pending_moderation`, then checked right away (text, every photo
decrypted with its plaintext key and re-encoded at most 1568 px, video poster and keyframes).
Outcomes: `published`, `blocked` (the author sees the reason) or `held` (a person reviews it).
A provider error leaves the post pending with a scheduled retry. Maintenance backs off between
attempts and sends the post to a person after eight failures or 30 minutes. Nothing pending, held or
blocked is shown to others. Thresholds: block when p(block) ≥ 0.8 with a named category,
review from 0.4 or when the model is uncertain; anything touching child safety from 0.4 is
blocked.

Met and close-friends posts are not scanned automatically. When someone reports one, it is
checked like a public post and the same rules apply (see "Strikes" and "Reports").

## AI labels

Web and Apple read the original public photo or video on the device before resizing, metadata
stripping, transcoding or frame extraction. C2PA must validate both the asset binding and the
signature against the bundled C2PA conformance trust list (snapshot
`c68494b5954bcd19ec528d092377665ae9f62879`). The reader checks the active manifest's actions and
uses no remote manifests or online revocation requests. IPTC Digital Source Type is an uploader
self-declaration. The accepted IPTC values are `trainedAlgorithmicMedia` and
`compositeWithTrainedAlgorithmicMedia`. Ordinary edits and computational photography fall
through to detection. Supported embedded XMP inputs include JPEG, PNG, WebP and MP4/MOV XMP
UUID boxes. Unreadable or unsupported provenance falls through to detection.

The device includes only `ai_provenance: {version: 1, source: "c2pa" | "iptc"}` in the
signed post media manifest. The same positive-only flag is available on checked public profile
pictures and backgrounds. The flag adds the label and bypasses Sightengine for that item,
including its video frames. Independent guidelines, explicit-content and required
known-content safety checks still run. The original metadata and credentials do not travel
with the prepared file. [C2PA trust list](https://github.com/c2pa-org/conformance-public/tree/c68494b5954bcd19ec528d092377665ae9f62879/trust-list) · [IPTC source types](https://cv.iptc.org/newscodes/digitalsourcetype/)

Without a positive declaration, Sightengine `genai` checks the photo's feed variant or the
video's poster and keyframes. Use the maximum full-precision score and label at or above 0.90.
Deployments may raise the cutoff. The previous default was 0.80. Below the cutoff, on failure
or while a retry is pending, the UI shows no AI label. Met and close-friends media are
end-to-end encrypted and never sent to Sightengine.

**At Post, never while drafting** (owner decision, 19 Dec 2026; replaces "at upload" of
29 Nov 2026, where a draft that was Everyone for a moment had already disclosed its pictures
before the author switched to Met): the composer shows a local declaration directly, but asks
for no check while the post is written. Only when Post is pressed with Everyone as the audience
does each item go to its check (`POST /media/ai-check` with the item's manifest; web-core and
Apple op `media_ai_check`, from the posting path `ready(publicDraft: true)` in
`frontend/src/lib/backend/post-uploads.ts` and `PostUploads.swift`). The tile shows the quiet
"checking" dot while posting, then, for AI media, the same AI label as published posts.

- **Only public posts, only at Post.** The server sees public media anyway; the manifest (with its
  key) is sent only once Post is pressed with Everyone. A Met or close-friends post is never
  checked, also when the draft was Everyone before; switching audience drops a label from an
  earlier public attempt. Tests: `frontend/tests/unit/post-uploads-ai.spec.ts` ("only posting with
  Everyone checks"), `PostComposerTests.testDraftingNeverChecksOnlyPostingWithEveryoneDoes`.
- The upload also starts the independent explicit-content check. A short-lived, account-scoped
  verdict is keyed to the exact renditions and safety policy. Posting reuses verifiable matches,
  including when the same rendition was uploaded as a different object. For the beta Jev check,
  a match covers the same image set in the same order. The final contextual guidelines check and
  the required CSAM matching still run at publication.
- AI-label scores are kept with the media object and its variant IDs. Unattached uploads and their
  rows expire together. The server discards the disclosed keys and rendered bytes after the check.
- **Owner only, rate limited:** the caller must own every object (uploaded, post media);
  20/min, 200/h, 600/day per account (`ai_check_rate_limited`).
- **Failures show nothing.** A provider error or a check slower than 30 s leaves the tile as it
  is (`{ai: null}`); the check runs again at Post and posting applies its result.
- **Removing** an item drops its pending result (the provider call itself may still finish).

## Strikes

The community guidelines apply equally to public, met and close-friends posts and comments
(owner decision, 30 Nov 2026). Strikes come from two places, treated differently (owner
decisions, 30 Nov 2026, `strikes.rs`):

**1. Rejected before publishing: lenient.** A public post, comment, edit or public interest tag
the automatic check rejects before anyone sees it is a rejected **attempt**. Nothing was
published, so:

- **One attempt gives no strike.** The composer shows exactly what is wrong, per item: the
  blocked response has `moderation.flagged = {text: bool, media: [index]}` (each part is checked
  on its own, only for blocked posts; when only the combination is blocked, the text is named,
  or every item without text). A flagged picture is marked "Remove this image" with the reason;
  flagged text is highlighted with the reason. While a flagged picture is attached, Post is
  disabled; the composer keeps SHA-256 hashes of the flagged items' prepared bytes with the
  draft, so the same picture is never sent again (it is marked as soon as it is attached).
- **Only repeated attempts count:** the third attempt not yet counted within 7 days gives one
  strike and those three count towards it (`rejected_attempts.strike_id`), so attempts 4–6 give
  the second, and so on. `moderation.attempt.strike` says whether this attempt gave one.
- **Exception: credible threats of violence** (category `threat`) give a strike and freeze the
  account at once, even as an attempt (see "Freeze"). Other categories (graphic violence, nudity, spam, …) stay lenient. Known CSAM is
  unchanged (immediate suspension, csam.rs).
- Attempts are stored minimally in `rejected_attempts` (account, time, category, the attempted
  post's opaque id; kept 30 days). The content stays only in the admin-only `rejected_posts`
  record below, under its own retention.
- The author can appeal a rejected attempt (`POST /posts/{id}/appeal` with the rejected post's
  id); upheld, it stops counting.

A public post the check rejects is **never published**, not even to its author's own feed. It
leaves the feed tables and goes to an admin-only `rejected_posts` record (content, media
references, category, the model's verdict and score, timestamps, account) so people can review
false positives. The author keeps the draft in the composer and can edit and try again or discard
it. Records are kept 90 days (`moderation.rejected_retention_days`), or longer while a strike or
suspension they caused is active.

**2. Published or reported: a strike at once.** A reported post or comment of any audience that
the check confirms breaks the guidelines is hidden for everyone but its author at once and is a
strike (`source: report`). The author is told, never who reported it:

- **Email** (`email::deliver`, [emails.md](emails.md)): the category, the link to
  the hidden post and what the strike means next. No content of the post.
- **Web push** to each subscribed browser: `{"v":1,"moderation":{"notice","post","kind"}}`, ids
  only; the service worker words it ("Your post was hidden") and opens the link.
- **In-app notice**: `GET /me/moderation` → `notices[]` (`{id, kind: post_hidden|comment_hidden,
  post_id, category, reason, created_at, seen, link}`, last 30 days, kept 90);
  `POST /me/moderation/notices/seen {ids}` (web-core op `moderation_notices_seen`).
- **The link** is `/profile/own/posts/<post>?notice=<id>#posts`: the author's own profile, Posts
  tab, with that post pinned at the top (only the author sees it), marked "Hidden: this post was
  reported and breaks the community guidelines: <category>", the next step and Appeal (the
  statement of reasons). Comments link to Settings → Account → Moderation status
  (`/?moderation=status`).

Each strike counts for 30 days (`strike_days`, rolling). **One post version gets at most one
strike**, however many people report it; an edited version is a new version.

| Active strikes | Consequence |
| --- | --- |
| 1 | Warning: the rule and what further strikes lead to. |
| 2 | No public posts for 7 days (`public_block_days`). |
| 3 | The account is suspended automatically: no posts or comments of any audience, no new connection requests; reading and chats continue. It stays suspended until a person has reviewed it (at least 30 days, `suspension_days`). The admin is emailed (`SOCIALHUB_ADMIN_EMAIL`, staging: Vault) and the suspension is first in the review queue. |

`next_step` in `GET /me/moderation` says this in plain words for the account's active strikes
(the email and the pinned hidden post use the same text).

### Freeze

Owner decision, 1 Jan 2027: a **verified** credible threat freezes the account at once, without
waiting for a third strike or for a person (`strikes.rs` `freeze`, table `account_freezes`).

- **Verified** means the server checked the content itself: a rejected attempt to publish a threat,
  or a reported public post or comment, or a private post whose disclosed key opens the signed post
  ([report-evidence.md](report-evidence.md)). Reports of chats, profiles and message requests are
  unverified: they go to a person and **never** freeze, strike or suspend anyone. A single word in
  an interest tag gives a strike, never a freeze.
- **Frozen** is what suspended means: no posts, comments, message requests or new connections;
  reading and existing chats go on. It has no end date: only a person lifts it. Removing other
  strikes, the strike's 30 days and the retention jobs leave it in place. A frozen account that is
  deleted leaves the usual hold on its email for at least 30 days.
- **The person is told** at once by email, push and a notice (`kind: account_frozen`), with the
  category and never who reported it. Settings → Moderation status shows it first.
- **"This is wrong"** asks for a human review, **once per freeze** (`POST /me/moderation/freeze/review
  {note}`, web-core op `moderation_freeze_review`). Asking again, also through the post's appeal,
  returns the same request. Upheld, the freeze and its strikes go and the post comes back; rejected,
  the account stays frozen until a person lifts it. A later freeze has its own request.
- `GET /me/moderation` → `freeze: {id, category, created_at, review: null|open|rejected,
  can_request_review}` or `null`.
- **The admin** is emailed with ids only (no content, no name). `moderation lift <account>` ends the
  freeze and removes its strikes.

Nothing deletes an account for moderation, not even a third strike. Only a person decides, after
the review; the inactive-guest cleanup skips any account that is suspended, waiting for review or
has an active strike. Known CSAM still suspends at once, as before.

**Strikes are private and discreet** (people may show their screen to others). The apps show no
strike information in the composer, on posts or on the profile. Strike status lives in Settings →
Account → **Moderation status** (active strikes with where they came from and when each stops
counting, appeal buttons, statements of reasons, restrictions, recent notices), in the notices
themselves and on the author's own pinned hidden post. The only exception is the composer while a
posting restriction is active: "You can post again on <date>" (public posting paused, or the
account suspended pending review).

**Statement of reasons.** Every decision tells the affected person what was decided, why
(category, reason and the guideline, `/legal/guidelines#<category>`), that it was automatic, and
how to appeal. The apps show it from `moderation.statement` on the author's view of the post, the
`statement` of a rejected publish or edit, and `strikes[].statement` and `restrictions[]` in
`GET /me/moderation` (which also has `suspended`, `review_pending`, `next_step`, `notices` and,
per strike, `source` and `attempts_counted`).

**Appeals.** The author taps Appeal on a removed post or a strike (`POST /posts/{id}/appeal`). A
person decides it in the queue: upheld, the strike is removed and the post comes back; rejected,
nothing changes. The author sees the appeal state on the post (`appeal`) and the strike.

Admin commands:

```sh
socialhub-server moderation queue                          # pending suspensions first, then appeals, posts, reports
socialhub-server moderation decide <appeal|report|post id> allow|remove|dismiss [--note "…"]
socialhub-server moderation suspended                      # suspended or paused accounts
socialhub-server moderation account <id|username>          # strikes, restrictions, rejected posts and tags
socialhub-server moderation rejected-media <post id> <dir> # decrypt a rejected post's media for review
socialhub-server moderation strike-remove <strike id> --note "…"   # false positive; recomputes restrictions
socialhub-server moderation lift <account> | extend <account> --days N   # both end the review
socialhub-server moderation reevaluate-attempt-strikes [--dry-run]       # re-apply the attempt rule
```

`reevaluate-attempt-strikes` (once, after deploying the attempt rule) re-applies it to active
strikes that came from rejected attempts under the old rule (one strike per rejected post,
comment, edit or tag; the migration recorded one attempt for each). Per account in time order,
exactly like the live rule: a threat keeps its strike; three attempts within 7 days keep one
strike (the third's) and count towards it; every other such strike is revoked (`revoked_note`
"re-evaluated under the attempt rule, 30 Nov 2026") and its attempt counts again for new attempts
within 7 days. Report strikes and strikes made under the new rule are left alone; restrictions
are recomputed (fewer than three strikes lift a suspension). Running it again changes nothing.
It prints one line per strike and a summary:

```text
revoke  @alice                sexual          2026-11-28  strike 5f0c…  (a single rejected attempt no longer gives a strike)
revoke  @bob                  spam            2026-11-24  strike 9a1e…  (counts towards a later strike (3 attempts within 7 days))
keep    @bob                  hate            2026-11-28  strike c33d…  (3 rejected attempts within 7 days: one strike)
2 revoked, 1 kept, 2 accounts (dry run: nothing changed)
```

## Public posting after one meeting

Owner decision, 1 Jan 2027 (`public_access.rs`): besides the plan, public posts, events and projects
(also a post changed to public) need **one connection made in person by a scanned code**. The other
person must have, or have had, a plan (a gift month counts), so a second free account of one's own
does not open it. "We've met" in a chat does not count. Once earned it stays
(`accounts.public_unlocked_at`), also after disconnecting; accounts that had published publicly
before keep it (migration 0139). Public comments, Met and Close friends posts need no meeting.
Refusal: `403 public_needs_meeting`; `GET /me/quota` has `needs_meeting`, so the composer says up front
what is missing and how to get it.

## Reports

`reports.rs`. Every post and comment has a menu with **Report** (others) or **Delete** (own).
The reporter picks what is wrong: harassment, hate, violence, sexual, spam (ads and spam) or
other. That category is stored with the report (the DSA reason). Older clients may send a finer
`reason` (threat, toxic, …); it is mapped to a category.

- Public post: the server uses its stored plaintext.
- Met or close-friends post or comment: the reporter's client discloses that **one post's content
  key**. The server checks it against the author's signed key commitment, then opens the stored,
  author-signed ciphertext with it, so the evidence is verified and no audience key leaves a
  device. The media manifests inside the body let the server decrypt that post's photos for the
  check. A post report carries nothing else: text or pictures with it are refused.
- Profile, chat message or message request: the reporter's plaintext and pictures (unverified,
  so never a strike, removal or suspension; a known-CSAM match in them goes to a person with the
  reporter named first). Chat franking is planned.

See [report-evidence.md](report-evidence.md) for the rule and the key commitment.

Reports apply every community guideline. The category the reporter picks provides context.
Private reported media, material that cannot be checked, and unresolved questions about consent
or legality go to a person.

| `result` | What happens |
| --- | --- |
| `removed` | It breaks the guidelines. It is hidden for everyone but its author, who gets a strike and a statement of reasons. |
| `allowed` | It does not break the guidelines. It stays up. |
| `review` | Unclear: a person decides. It stays up meanwhile. |
| `unavailable` | The check could not run: a person decides. |

`POST /reports` takes `{id, target_kind, target_id, category, note?, evidence, hide?, post_revision?}`.
The receipt includes the outcome and the original `reported_at` timestamp. The report sheet sends
`hide: false`. It offers Hide and Block after the result. Hiding uses `PUT /posts/{id}/hide`.

There is one report per reporter and post revision. `GET /posts/{id}/report` returns the signed-in
reader’s receipt for the current revision, or null. It does not disclose a post key. Reopening the
sheet shows that receipt, and an edit opens a fresh report form. A retry of a filed report returns
the original ID and timestamp during the complaint window. After a post report expires, a
minimal receipt still shows the original date and outcome with Hide and Block. The receipt
contains no report ID, evidence, text, or reporter identity. Its keyed lookup is scoped to the
reporter and signed content hash of that post version. Editing or deleting the post clears it.
Repeat reports of the unchanged version return this receipt without another check.

`post_version_checks` keeps a reusable moderation result keyed by an HMAC of the post ID, revision,
and signed body digest. The row contains the result, category, generic reason and score. Reports
on the same inspected content reuse the result. A reviewer’s decision applies to the reported
revision.

**Human review.** A reporter who disagrees asks for a person (`POST /reports/{id}/human-review`,
the DSA notifier complaint). The report opens again and goes to the queue. Evidence is erased with
the report after the complaint window.

## Profile pins

Authors can pin or unpin any of their published root posts with `PUT /posts/{id}/profile-pin`.
Signed-in readers receive the pins in the first author page according to the same audience and
hide rules as the chronological posts. Signed-out readers see public pins. Profiles put pinned
cards first, newest pin first, and show each post once. The general feed stays chronological.

## Public polls and questionnaires

The composer’s More menu adds a poll. A poll has one question, and a questionnaire has up to
five. Each question offers two to six choices. The caption is optional, and the first question
identifies a captionless poll in the latest-post row. Select Everyone to publish. The normal
public moderation check includes all questions and choices. Profile pins work for polls.

A signed-in account submits one choice for each question in a single ballot. Submitting again
replaces that account’s answers. Signed-out readers see aggregate counts. No reader receives
another account’s answers. Once published, the questions and choices stay fixed so results keep
their meaning. The caption and location follow the normal edit rules.

The signed public post body carries `poll: {questions: [{prompt, options}]}`.
`GET /posts/{id}/poll` returns `{totals, answers}`. The server returns the current account’s
answers when it has voted. `PUT /posts/{id}/poll` accepts its complete ballot as
`{answers: [choiceIndex, ...]}` and returns updated counts. Both use the shared Rust client
through the web and Apple bindings.

## Editing

Authors can change the text or location of their posts. Comments are editable text.
A published edit keeps the post id, likes and comments. The core signs a new body and
increments the revision. The card shows the edit time.

- Met-only and public root posts can be edited for 12 hours from the post’s creation time. Editing closes
  permanently once a post has five likes or three published comments, including nested replies.
  The migration initializes the cutoff for existing posts from the engagement it can still count.
- Public edits keep the original intent and meaning. Jev compares the current and proposed
  text and location before publication. A material change is rejected. Public edit attachments
  stay unchanged. An unanswered comparison leaves the current post in place. The normal
  public safety check follows the meaning check, with the usual statement and appeal if blocked.
- Met and close-friends edits reuse the existing content key. Reports always judge the current
  revision. A private share link opens the latest version and earlier versions sealed for the
  same audience epoch and content key. Stopping sharing revokes existing links and rotates the key.
  A new link then opens versions created with the new key.

The post menu shows **Edit history** on edited posts. Versions saved since archiving began are
listed newest first, with their original text and place. A viewer must be able to read the
current post and each version's original audience. The client verifies the original signature
and decrypts an encrypted version with the existing audience key. Permanent deletion cascades
to history, and the account export includes the signed records.

`PUT /posts/{id}` takes the same signed body as `POST /posts` with the same id, audience,
parent and root, and the next revision. It answers `{id, status, applied, revision, moderation?}`.
The shared client core exposes `edit_post` and `post_edit_history`. Web and Apple use the matching
`post_edit` and `post_edit_history` operations.

### Follow-up research on writing hints

Apple’s `SystemLanguageModel` can return structured on-device suggestions when Apple
Intelligence is available. UIKit’s `UITextChecker` and macOS’s `NSSpellChecker` are candidates for
spelling hints without a generative model. Evaluate individual corrections against real short
posts in the supported languages, with names, slang, dates and negation in the test set. Offer
changes for explicit acceptance before saving. A web or small local model would need a separate
quality and latency evaluation. [Apple Foundation Models](https://developer.apple.com/documentation/FoundationModels/generating-content-and-performing-tasks-with-foundation-models)
[UIKit text checking](https://developer.apple.com/documentation/uikit/uitextchecker)
[AppKit spell checking](https://developer.apple.com/documentation/appkit/nsspellchecker)

## Comments

Comments (replies) inherit their post's audience:

- **Public post**: comments are public, text only, and checked automatically before they appear
  (context `public_comment`, with stricter spam rules: no self-promotion). A blocked comment never
  appears and is a strike.
- **Met or close-friends post**: comments are end-to-end encrypted for exactly the post's audience.
  The comment's content key is wrapped with the post's audience key (that version), which every
  reader of the post already holds; the server names its owner (`audience_owner`) so the reader's
  device can open it. Comments are not scanned; a report checks them with the same flow, answer
  and strikes as posts. (Before 30 Nov 2026 a reply used the replier's own audience; such replies
  stay readable to that audience only.)

The post's author can delete any comment under their post (`DELETE /posts/{post}/comments/{id}`,
web-core op `comment_delete {post, id}`); commenters delete their own. Comment views carry
`met_author`: whether the commenter has met the post's author, computed on the device. Links in
comments from people who have not are shown as plain text. A comment on a met or close-friends
post always comes from the author's audience (`true`); on a public post the device knows it only
for its own connections (the reader is the post's author, or it is the reader's own comment),
otherwise it says `false`.

## Paid partnership

Authors can mark a post as a paid partnership (or ad) and change that any time.

- **Public posts**: a label the server stores and shows to every reader (`paid_partnership` on the
  post). Set it when posting (`paid_partnership` in `POST /posts`) or later
  (`PUT /posts/{id}/paid-partnership`). The same check that moderates a public post also says
  whether it looks like paid promotion (`Verdict.paid_promotion`). If it does and the author has
  not said either way, the post waits (`status: needs_paid_promotion_answer`, shown to nobody
  else) until the author answers yes or no with `PUT /posts/{id}/paid-partnership`; then it is
  published with the outcome it already had, without a second check. This is a nudge, never a
  block or a strike.
- **Met and close friends**: the label lives inside the encrypted body (`paid_partnership: true`),
  so only people who can read the post see it and the server never does. Changing it is an edit.
  These posts are not checked for promotion.

Client core `set_paid_partnership(id, bool)` hides the difference; web-core op
`post_paid_partnership {id, paid_partnership}`, and `post` takes `paid_partnership`.

## Changing the audience

The author can change who sees a post at any time, in every direction (owner decision, 28 Nov
2026). The post keeps its id, so replies and likes stay; the core signs a new version of it
(`change_post_audience`, op `post_audience`, `PUT /posts/{id}/audience`):

- **To public**: the body goes in the clear through the full public check (text and every
  media variant, as for a new public post). Until the check passes nobody else sees the post.
  A blocked change brings the private version back and counts a strike; a held change waits
  for review; when the check cannot run, nothing changes (`503 moderation_unavailable`).
  Moving to public counts against the public quotas like a new public post.
- **Public to met or close friends**: the plaintext copy is replaced by a body sealed with a
  new content key, and every media file gets new keys (the core downloads, decrypts and uploads
  it again; the server knew the old keys, so it refuses reused objects with
  `media_must_be_rekeyed`). The old objects are purged at once.
- **Between met and close friends**: the body is sealed for the other audience's current key.
  The media keep their keys (they never left the encrypted body).

Comments cannot change audience on their own (`reply_audience_fixed`). The apps say before every change that
people who could see the post before may already have seen it or kept a copy.

## Share links

A single post can be shared by link (owner decision, 28 Nov 2026):

- **Public posts**: anyone can share `/p/<id>` (shown and encoded as a short `/s/<code>` link, see [short links](short-links.md)); no key is involved.
- **Met and close-friends posts**: only the author can. The server issues a random token and
  stores only its keyed hash (`post_share_links`); the link is `/s/<token>#k=<content key>`.
  The key is in the URL fragment, which browsers and apps never send to a server. The media
  keys are inside the encrypted body, so the content key opens the text and every file.
- **Viewing**: `GET /shared/{token}` returns the signed header, the ciphertext body and the
  author's username and signing key, never the audience or the key wrapper; media chunks come
  from the same route and only for objects the post references. The viewer's device checks the
  signature and decrypts. The page says only "Shared with you via link" and works without an
  account (read-only, with an invitation to join).
- **Stop sharing**: one button deletes every link of the post, then the author's device seals
  the post again for the same audience with a new content key and new media keys (the old
  objects are purged), so a key from an old link opens nothing. Audience members read it with
  the new key as before. Any audience change also ends the links.
- **The fragment never leaks**: the web app reads the key before anything else and replaces the
  address with `/s/<token>` (no key in the address bar, history or bookmarks), the page sets
  `no-referrer`, and nothing logs or reports the URL. The author sees "Shared by link" on the
  post and is warned once that anyone with the link can read it, including whoever it is
  forwarded to, until they stop sharing.

## Clients

- Shared core (`audience.rs`, `posting.rs`, `timeline.rs`): close-friends record, decoys, key
  check and chain, delete, report with the post key, author pages; the web/Apple op dispatcher
  adds `media_prepare`/`media_preview`/`media_keyframe`/`media_discard`, `post` with media
  handles, `post_delete`, `report`, `author_page`, and `post_media` bytes (manifests with keys
  stay in the core).
- Web real mode: photo/video posting, decrypted media in feed, profile and viewer, post
  options menu, report dialog (says that an encrypted post's content is sent), own-post status
  notes with the reason, and the Community Guidelines page (`/legal/guidelines`).
- Web moderation UI (30 Nov 2026): the report sheet for posts and comments (`ReportSheet`: six
  categories, picking one sends it, the answer within seconds, then Hide, Block the author and
  Request human review), Edit post (`PostEditDialog`: text and place; a public edit shows
  "Checking…", a blocked one keeps the old version with the statement of reasons, a held one
  waits for review) with an "edited" mark (tooltip: the edit time), comments with Delete for the
  post's author, "Checking…" for public comments and plain-text links from people who haven't
  met the author, statements of reasons with Appeal (`StatementOfReasons`) on removed posts, in
  the edit dialog, on stopped comments and in the composer for a rejected post; strikes v2 (30
  Nov 2026): flagged image tiles ("Remove this image") and flagged text in the composer with
  local hash blocking, "You can post again on <date>" only while restricted, Settings → Account
  and profile → Moderation status (`ModerationStatus`), the pinned hidden own post for
  `?notice=` deep links, "Moderation" banners and service-worker pushes for hidden posts; Mark as / Remove paid partnership
  label in the post menu, the "Paid partnership" label under the author row and the
  "Is this a paid partnership or ad?" question when publishing returns
  `needs_paid_promotion_answer` (also on the own post card while it waits). Blocking is a synced
  private setting for now (`lib/blocks.ts`): blocked people's posts and comments are left out on
  this account's devices; the server has no block of its own yet.
- The fixture demo has the same flows with a local stand-in for the check (`lib/demo-moderation.ts`:
  a few fixed phrases, answers per post version and strikes in this browser).
- The public fixture demo keeps its dummy posts; real builds show fixture posts only in the
  guest preview (labelled "Dummy"), never mixed into a signed-in feed.

- Post media that can't be loaded (12 Dec 2026): a failed thumb download or decrypt is tried
  again after 2 s and 8 s; after that the card says "Photo or video not available" with Try
  again, and grid tiles say "Not available". Media the server no longer has (404/410, expired,
  unknown, failed integrity) says so at once. A refreshed feed tries again. Never a silent
  placeholder. Apple also waits while the device is locked (decrypted media is written with
  complete file protection) and tries again after unlocking or coming to the foreground. Web:
  `demo-post-store.ts` (`mediaUnavailable`, `retryRemoteMedia`); Apple: `LiveMediaRetry`,
  `AppModel.liveMediaUnavailable`.

## Tests

- `crates/socialhub-server/tests/apple_post_images.rs`: photos posted the iOS way (preview,
  feed and full sizes) decrypt through the Apple core for the author, a connection and both
  after reopening from the journal; also run with build 0018's core against the staging server.
- `frontend/tests/unit/post-media-unavailable.spec.ts`, `frontend/tests/real/post-image-unavailable.spec.ts`:
  retries, "not available" and Try again (real backend with failing chunk downloads).
- `crates/socialhub-server/tests/posting.rs`: two and three users (met and close-friends
  audiences, server cannot see close friends, equal packet sizes, demotion, removal and
  rotation, newcomer after rotation, history chain for a promoted friend, author pages,
  deletion), public moderation of text and images with review, reports with verified post keys
  and forged-key rejection, post rate limit.
- `crates/socialhub-server/tests/post_sharing.rs`: audience changes in every direction (likes
  stay, re-keyed media, purge of the public objects, a blocked change stays private with a
  strike), share links (author only, the key never in a request, the token stored as a hash,
  viewing without an account with media, no audience in the response, stop sharing breaks old
  links while members keep access, public posts need no key).
- `crates/socialhub-server/tests/moderation_rules.rs`: a reported private post gets an answer,
  a strike and a statement of reasons; mass reports give one strike and the stored answer (no
  second model call); an edited version is checked fresh; a failing or held public edit keeps the
  old version; comments inherit the audience (public ones checked first, private ones reported to
  a strike); the post author deletes comments; comment and edit rate limits; human-review
  requests and appeals in the queue; a third strike suspends pending review and nothing deletes
  the account; paid partnership labels and the promotion nudge.
- `frontend/tests/flows/posts-sharing.spec.ts`: the dialogs, the one-time warning, the viewer
  page without audience or actions, the key stripped from the address, stop sharing.
- `frontend/tests/real/posting.spec.ts`: three browsers against the real server.
- `crates/socialhub-server/tests/post_drafts.rs`: two devices of one account through the Apple
  core: sealed draft records without plaintext, opening on the second device, exact media reuse
  without a new object, worker sweep and discard keep draft media, forks on a stale or deleted
  draft, posting copies shared or disclosed media, expired media dropped on save, another account
  sees nothing.
- `frontend/tests/real/post-drafts.spec.ts`: a phone and a laptop browser: a draft with a photo
  written on one opens on the other, a new draft shows up on both, posting one removes it
  everywhere; request bodies carry no plaintext.
- `frontend/tests/flows/post-drafts.spec.ts`, `frontend/tests/components/post-drafts.spec.ts`,
  Apple `PostDraftsTests` (Kit) and `PostComposerUITests.testDemoKeepsSeveralDraftsAndSwitchesBetweenThem`.
- `crates/socialhub-server/examples/moderation_eval.rs`: the moderation evaluation
  ([report](../reports/moderation-and-csam.md#evaluation)).
