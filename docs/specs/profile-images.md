# Profile images

> **19 December 2026 (owner decision): no profile picture, public or private, background or group
> photo is ever sent to any outside service.** The public picture and the public background no
> longer go to Jev or Sightengine: no guideline model, no nudity or AI-generated detection, no AI
> label (migration 0132 cleared the stored labels and queued rechecks). What remains: the face and
> nudity check on the owner's device (private picture, private background, group photo), the
> known-CSAM check (public kinds: this server computes the PDQ fingerprints of the pictures it holds
> in plaintext anyway and only those go to Shield; private kinds: only client-computed SHA-256
> digests are registered) and the routine check by people who met the owner
> ([profile verification](profile-verification.md)). Sections below that still describe Jev or
> Sightengine for profile pictures are history.
>
> Since 11 December 2026 (pictures) and 12 December 2026 (backgrounds), private profile pictures
> and private backgrounds are checked **only on the owner's device** (owner decisions of 6, 11 and
> 12 Dec 2026). Their bytes reach SocialHub only as end-to-end encrypted media, so they never go to
> Jev, Sightengine, Arachnid or any other server-side model. Group photos follow the same rule
> since 12 Dec 2026 ([group chats](group-chats.md)). See "Private picture and background: checked
> on the device" below, [private photo confirmation](profile-verification.md) and the
> [SDK network audit](../reports/private-photo-sdk.md). The provider-outage notes below concern
> the public picture and the public background.

Status: implemented 28 Nov 2026 (server, shared core, web; Apple pending parity). Owner
decisions of 28 Nov 2026.

## Who and what

- Only signed-up accounts have profile images. Guests show the person icon.
- Two images, both optional (the signup flow offers them; Edit profile changes or removes them):
  - **Public image**: shown to everyone. Anything the [Community Guidelines](../legal/community-guidelines.md)
    allow (people, objects, architecture). No AI label and no outside check (19 Dec 2026).
  - **Private image**: shown only to people the account has met. It must show a face and no
    nudity, so people they met can recognise them later; the owner's device checks both (no AI
    detection runs on it, and it never carries the AI label). Web uploads stay "unverified" until
    people the owner met by QR confirm the picture looks like them (below).
- AI labels (owner, 5 Dec 2026) were removed for profile pictures and backgrounds on 19 Dec 2026
  (web and Apple): nothing outside the device looks at them, so nothing can label them.
- Both are cropped to a square on the device and only the crop is processed like post photos:
  orientation fixed, metadata (EXIF, GPS) stripped by re-encoding, in three JPEG sizes (see
  "Crop before upload" and "Sizes" below).

## Private picture and background: checked on the device

Owner decisions of 6, 11 and 12 Dec 2026. Nothing of a private picture or a private background
(no bytes, renditions, embeddings or scores) leaves the device except as end-to-end encrypted
media for the owner's devices and connections.

- **The check**: the private picture needs a face and no nudity; the private background only no
  nudity. Desert Ant Face Detector v1.0.0 (≈26 MB) and Moderator v1.1.0 (≈10 MB) run on the device:
  web in the isolated photo worker (`frontend/src/lib/private-photo/`, models downloaded from
  SocialHub's own static assets on first use, checksum-pinned), Apple through the SDK with the
  Core ML files from Hugging Face (checksum-pinned, `PrivatePhotoChecks.swift`). Refusals use the
  same codes and texts as before: `image_no_face`, `image_explicit`; a model that can't load
  gives `image_check_unavailable`.
- **What leaves the device for the models**: only Desert Ant's basic licence telemetry (random
  install id, model and SDK version, platform, app id, key or token), enforced in code by an
  allowlist of URL, headers and exact JSON fields (web `network.ts`, Apple
  `DesertAntPhotoNetwork.swift`); see the [audit](../reports/private-photo-sdk.md).
- **Registration**: `POST /images/private-check {kind, sha256s, evidence?}`, kind `private`
  (three digests: small, medium, large), `private_background` (two: card, header) or `group`
  (two: thumb, large; [group chats](group-chats.md)). The server
  stores the digests and `{"local_check": "attested" | "unverified"}`, nothing else.
- **App Attest** (`photo_app_attest.rs`): the official Apple apps add `evidence`: a one-time
  challenge (`POST /images/private-attestation-challenge {key_id}`), on first use the key's
  attestation (chain to Apple's App Attest root, production aaguid, RP ID = SHA-256 of
  `<team id>.dev.socialhub.app`, nonce extension, key id; on macOS the fixed ACL extension), and
  an assertion over `SHA-256("<purpose>\n<challenge>\n<digest>\n…")` with purpose
  `socialhub-private-photo-v1`, `socialhub-private-background-v1` or
  `socialhub-group-photo-v1`, a rising counter and the
  key bound to the account and device. The signature is ECDSA P-256/SHA-256 over
  `nonce = SHA-256(authenticatorData ‖ clientDataHash)` (12 Dec 2026 fix: it was verified over the
  bare concatenation, which no real device signs). Only then is the check `attested`.
- **Trust**: an `attested` private picture is trusted fully (status `verified`, nobody is asked).
  An `unverified` one (the web, or an Apple device without App Attest) is accepted and shown, and
  the first five people the owner met by QR are asked at a random time 12–72 h later whether it
  looks like them (routine and random, never triggered by reports or moderation; the question is
  written on the asked person's device, see [profile verification](profile-verification.md)
  "Routine questions"): 3 Yes confirm it, 2 No mark it "unverified, please update
  your photo"; it is never removed automatically ([profile verification](profile-verification.md)).
- **No server-side CSAM check** for private media: the server can't see it, and there is no
  client-side scanning. Abuse is handled through reports with verified evidence.
- **Old clients**: `POST /images/check` refuses kinds `private`, `private_background` and `group` with
  `503 image_check_paused` **before decoding anything**, and the shared core refuses to send them.
- The private background has no AI label any more (nothing server-side can look at it).

Test: `crates/socialhub-server/tests/private_media_providers.rs` points the real Jev,
Sightengine and Arachnid clients at a capture server and asserts that saving a private picture and
background, and every legacy plaintext attempt, makes no request to any of them, that the device
sends neither picture's bytes, and that only ciphertext is stored. Since 19 Dec 2026
`public_pictures_and_backgrounds_reach_only_the_hash_lookup_and_only_as_hashes` asserts the same
for the public picture and background: only the hash lookup is asked, with PDQ fingerprints only.

## Public picture: checked once, before anything is saved

`POST /images/check {kind, variants:[small, medium, large]}` (1–3 variants, smallest first;
older apps send `[thumb, large]`; accounts only, not while suspended) runs,
in order, and stores **only the outcome and the SHA-256 of each variant** (`image_checks`):

1. No variant larger than the devices make (`image_too_large`), and the variants must show the
   same picture (perceptual hash), else `image_variants_mismatch`.
2. Known CSAM (hash providers, see below): this server computes the PDQ fingerprints and only
   those go to Shield. A match: `image_not_allowed` plus the CSAM handling.
3. Nothing else (owner, 19 Dec 2026): no guideline model, no nudity or AI-generated detection,
   no AI label. `image_checks.result` is `{"ai":false,"ai_generated":null,"by":"none"}`; an
   `ai_provenance` an older client still sends is ignored. Kinds: `public`, `background`.

Until 19 Dec 2026 steps 3 and 4 were Jev (guidelines, `image_guidelines`) and Sightengine
(`image_explicit`, the AI label), with Jev's photo reading as the fallback; that history is kept
in the sections below.

### Provider outages (5 Dec 2026)

On staging Sightengine's plan reached its 30-day usage limit; every picture failed with "can't
be checked right now" and nobody noticed. Now (`provider_health.rs`):

- A failure is logged with the provider, the problem (`quota_exhausted`, `credentials_rejected`,
  `rate_limited`, `timeout`, `unreachable`, `bad_response`; Jev: its cause) and the provider's
  message, kept in `provider_status`, and emailed to `SOCIALHUB_ADMIN_EMAIL` when it starts
  (again every 6 h while it lasts or when the problem changes, and once when it recovers).
- The worker probes Sightengine (a generated grey picture, `genai` only) and Jev (a one-word group
  name) every 6 h unless real traffic checked them meanwhile.
- `GET /health/providers` (no provider messages; **admin only** since 6 Dec 2026: the session of
  the account whose email is `SOCIALHUB_ADMIN_EMAIL`, else 401/403 `admin_required`, because a
  public view told attackers when the Sightengine quota was used up) and
  `socialhub-server providers [--probe]` on the server.
- Nothing is saved unchecked. When neither Sightengine nor Jev's photo reading can decide:
  `503 image_check_paused` if the owner has to act (used-up plan, refused key, nothing
  configured): "Photo checks are paused on our side, so this picture wasn't saved. We've been
  alerted and are fixing it; you don't need to keep trying." (no Try again); otherwise
  `503 image_check_unavailable` (Try again).

### When Sightengine is down (owner request, 6 Dec 2026)

Users must never notice a Sightengine outage (used-up plan, refused key, 5xx, timeout). Since
6 Dec 2026 (`ai_recheck.rs`, migration 0053):

- **Nobody waits for it twice.** After a failure Sightengine is skipped for 10 min (used-up plan,
  refused key) or 1 min (timeout, rate limit, 5xx); callers go straight to the fallback. The call
  timeout is 8 s.
- **Safety checks stay synchronous.** Public posts: nudity and AI generation are asked in one
  request per picture (`nudity-2.1,genai`); when Sightengine can't answer, Jev reads the same
  pictures with the photo questions (`public_media`) and blocks explicit nudity as before. When
  Jev can't read them either, nudity is **unknown, never "not explicit"** (owner, 6 Dec 2026): the
  post is held (`moderation.nudity_unchecked`, `explicit_check: "pending"`, no review email) and
  queued as `post_nudity` in `ai_recheck_queue`; once Sightengine answers, a clean post is
  published by itself and an explicit one is rejected like a check up front (admin-only record,
  a rejected attempt). Profile pictures, backgrounds and group photos don't depend on either
  provider (19 Dec 2026).
- **AI detection is checked later.** Items the server can read again (public post media; no
  profile pictures since 19 Dec 2026) go to `ai_recheck_queue` (ids and a fingerprint only, never
  content). The worker retries with back-off (1, 2, 4 … min, at most 1 h; given up after 30 days)
  and then applies the same rules as up front: the post's `labels` (feed icon, full-screen marker;
  a `post.updated` event refreshes readers) or the picture's `ai`. Edited, deleted or replaced items
  are dropped as stale. (Private pictures, private backgrounds and group photos never reach
  these providers; see above.)
- **CSAM hash matching never depends on Sightengine** and fails closed on its own (posts stay
  pending, pictures `image_check_unavailable`). An empty or broken `SOCIALHUB_CSAM` provider list
  counts as unavailable, never as "no match" (owner, 6 Dec 2026): public posts with pictures stay
  pending (retried every 10 min at most, never handed to a person, who couldn't legally look
  either), profile pictures are refused, and the admin gets the deduplicated `URGENT` provider
  email (`csam`, `not_configured`; also from the worker's probe on a production server before
  anyone posts). Authors only see a longer pending state.
- **Admin emails**: one `URGENT` email when it starts (deduplicated: again only after 6 h or for a
  new problem), and one recovery email once the queue is worked off (or after 1 h) with how many
  queued items were checked, labelled AI, dropped and still waiting.

## Sizes

Owner request of 5 Dec 2026 (the full-screen picture was blurry: only ≈480/≈1280 px existed).
Every profile picture, private and public, is prepared **on the device** in three sizes, each
checked, stored and (private) encrypted with its own key:

| Size | Edge | Where |
| --- | --- | --- |
| small | ≈160 px, short edge | post authors, People and chat list rows, chat headers, the own top-bar avatar |
| medium | ≈1024 px, short edge | People cards (grid tiles up to ≈420 pt/CSS px at 2× on iPad, Mac and wide browsers), the large circle on a profile page, the photo pickers' circles |
| large | ≈2048 px, long edge | the full-screen view when the picture is tapped |

- Small and medium are sized by the short edge (an avatar shows the centred square; a very wide
  picture stays within 4× the edge), large by the long edge; nothing is upscaled. Byte ceilings
  256 KiB / 1 MiB / 3.5 MB (JPEG quality steps down; the server accepts ≤ 4 MiB per variant).
  Web `lib/profile-picture-sizes.ts` (`profilePictureSize`, `avatarSizeFor`), Apple
  `ProfileImageLimits.pictureSize` and `ProfileImageSize.forAvatar` (kit).
- Retina aware: a place picks the size from its drawn size times the screen scale (≤ 160 device
  px small, ≤ 1024 medium, else large). A 40 pt avatar on a 3× screen is still small. A place
  that draws the picture scaled (the People card's portrait style rests at ×2.04) decodes it
  at its drawn size, not its layout size (Apple `ProfileImageFill(sharpness:)`).
- Medium was ≈640 px until 7 Dec 2026 (owner report: People grid pictures blocky on the iPad's
  three columns). Those pictures get the 1024 medium silently, like the two-size backfill below:
  public ones on the server, which records the medium's edge (`profile_images.medium_edge`,
  migration 0072; NULL = to backfill), the private one on the owner's device, which records
  `medium_edge` in the own record (missing = to backfill). A medium is current when its short
  edge is ≥ min(1024, the large one's short edge); a picture whose large one is no bigger only
  gets the edge recorded (the private one: a device-state note, no new check).
- Loading: the small size is what every person carries (`Person.avatar` / `picture`); medium and
  large are loaded once on demand and cached (web `useAvatarSrc` with
  `profileImages.sized`, Apple `LiveSession.profileImagePath`). The small one shows meanwhile, so
  nothing waits or shifts. After an upload the device keeps its own three sizes (no download).
- API: `GET /people/{id}/profile-image?size=small|medium|large` (`thumb` = small for older apps;
  no size = large); `meta.public.sizes` is 3 or 2. Core `profile_image(person, kind, size)` takes
  the same names; `profile_image_status` adds `sizes: {public, private}` (3, 2 or null) and
  `legacy` (any own/shown picture with two sizes). `set_profile_image_sizes(kind, small, medium,
  large)`; web-core op `profile_image_set {kind, small, medium}` + the large bytes (older apps:
  `{kind, thumb}` + large).
- Private manifests keep the field names older apps read: `{check_id, thumb, medium, large}`,
  where `thumb` is the small size. A card or record without `medium` is a legacy picture and still
  valid. The QR photo is cut from medium (a legacy picture: its thumb). Verification still compares
  against the `large` variant's hash.
- **Backfill (owner decision of 5 Dec 2026, revised the same day): silent, no prompt.** A picture
  saved before the three sizes has two variants and maps small → thumb (≈480), medium → large
  (≈1280), large → large until it is backfilled. Small (160) and medium (640, short edge) are
  derived from its ≈1280 picture, which stays the large one (never upscaled); no "upload again"
  line anywhere.
  - Public: the server's worker (`profile_image_backfill.rs`, 20 per tick, idempotent, safe to
    interrupt) writes them in the upload layout, keeps the check (same picture, same outcome) with
    the new variant hashes and bumps the version. No new provider check.
  - Private (end-to-end encrypted): the owner's device, in the shared core
    (`client-core/src/profile_image_backfill.rs`), when the own `profile_image_status` sees two
    sizes: it decrypts the own large variant, derives the sizes and registers them through the
    normal private upload (a new check). The status call never fails because of it; a failure
    (checks paused, no network) is retried after 15 min, doubling up to 24 h; a picture the check
    now refuses (422) keeps its two sizes and is not tried again. Web (WASM worker) and Apple get
    it with no UI code.
  - The profile verification stays: a new private check whose large hash equals the verified one
    moves the verification to it (`verification_follows_picture`); any other new picture still
    ends it.
- Group photos keep their two sizes (`[thumb, large]`); the server accepts 1–3 variants for every
  kind.

## Upload limits

Owner request of 7 Dec 2026: no huge originals on the server. Profile pictures, backgrounds and
group photos never leave the device as the original: only the re-encoded sizes above (long edge
≤ 2048 px; small and medium within 4× their short edge, so ≤ 4096 px), each ≤ 4 MiB. The check
(`POST /images/check`) reads every variant's size from its header first and refuses one over
4096 px on the long edge (`422: image_too_large`) before decoding anything. Every picture the
server decodes (checks, moderation renditions, known-CSAM hashing, AI detection, backfills) goes
through `image_limits::decode` (≤ 8192 px per edge, ≤ 256 MiB per decode), so a small file that
claims a huge size is refused. Post and chat photos are re-encoded on the device (full size
≤ 2560 px). Re-encoding drops all metadata (EXIF, GPS). Tests: `tests/image_limits.rs`.

## Opening full screen

Tapping the profile circle or the header background opens it full screen (others' profiles: the
viewer with zoom; the own profile: the picture sheet). A pinch-out on either does exactly the
same, and the viewer carries the pinch on as zoom (owner request of 7 Dec 2026): web
`data-pinch-open` on both header buttons (touch, Safari gesture and Ctrl/trackpad wheel,
`lib/pinch-navigation.ts`), Apple `onPinchOpen` (iPhone/iPad pinch, Mac trackpad magnify).
Test: `tests/flows/pinch-navigation.spec.ts` "pinching the profile circle or the background".

## Crop before upload

Owner request of 5 Dec 2026 (privacy: what is outside the crop never leaves the device).
Choosing or replacing a profile picture or a background, private and public alike, opens the
crop editor (web `ProfileCropEditor`, Apple `ProfileCropEditor` in ProfileCropViews.swift); the
math is shared by both (web `lib/profile-crop.ts`, Apple kit `ProfileCrop`):

- **Picture**: a square frame with the avatar's circle inside it (the square is stored, the circle
  is what avatars show). **Background**: a wide frame at the phone header's aspect (390 × 247)
  with its curved bottom edge (the header's ellipse, `ellipse(75.3% 118.8% at 50% -18.8%)`) and
  the dashed portrait hint. The whole picture shows; everything outside the frame is dimmed, and
  inside it the corners outside the circle or below the curve are dimmed lighter, so both are
  visible. Drag (or the arrow keys) to move, pinch, the wheel, the slider or + and − to zoom
  (100–400 %).
- A crop is `{x, y, zoom}`: the largest rectangle of the frame's aspect, divided by the zoom, at
  `x`, `y` (0–1) of the remaining room (`cropRect`).
- **Only the cropped pixels are prepared**, from the decoded picture (orientation applied), and
  re-encoded as JPEG through a canvas (web) or CGImage (Apple), so EXIF and GPS are gone:
  pictures as three squares (small 160, medium 640, large up to 2048 px), backgrounds as header
  (long edge up to 2048 px) and card (≈1024 px high; ≈640 before 7 Dec 2026) of the header crop. Never upscaled. Each size
  goes through the check and, private, is encrypted exactly as before. The original stays on the
  device and is discarded.
- New backgrounds are saved with both stored crops centred (`{x:500,y:500,zoom:100}`): the
  header shows the picture as it is (cover; wider headers on desktop and iPad show its middle
  band), People cards its middle as a square. Older backgrounds, stored whole with crops, render
  exactly as before.
- **Full screen shows the same crop** in high resolution: the large square of a picture and the
  header size of a background. Older uploads (stored whole) are cut on the device to the crop
  the header (`crop.header` at the header aspect) or the circle (the centred square) shows
  (web `useCroppedImage`, Apple `ProfileCrop.displayRect`). This fixed the full-screen
  background showing a different part of the picture than the header: the viewer used the whole
  stored picture and ignored `crop.header` (its focus point and zoom).
- **Replace** opens the editor on the new picture; **Reposition** opens it on the kept
  high-resolution crop (large picture, header background), starting from the whole crop, or for
  an older background on the whole stored picture at its current crop. Saving a reposition
  prepares the new crop and checks and uploads it like a new picture (the old blobs are replaced).

## Storage and sharing

- Public: `PUT /me/profile-image/public {check_id, variants}`; the hashes must match a passed,
  fresh (one hour) check. Stored as plaintext objects. `GET /people/{id}/profile-image?size=` and
  `GET /people/{id}/profile-image/meta` (version; `ai` stays false for older clients).
- Private: the client encrypts each variant with its own key (media purpose `profile`), uploads
  the ciphertext and calls `PUT /me/profile-image/private {check_id, object_ids}`. The keys
  (manifests) go into the owner's encrypted `private_profile` record (other devices) and into
  the peer cards of **active connections** only. A connection decrypts the image and verifies
  that its SHA-256 is one the server checked (`GET /images/checks/{id}`, owner and connections
  only). Unreferenced profile media expire after a day.

### Own devices (bug fix, 7 Dec 2026)

Marco's iPad showed his public picture and background while his iPhone showed the new private
ones. An own device took the private keys from the owner's record only once per app start or
when it had none at all, so a device that was already running kept the replaced keys. The
replaced private background's blobs are deleted at once and a replaced picture's a day later,
and the apps then quietly showed the public picture. The stale device could also send the
replaced keys to connections in its next peer card.

- `GET /people/{id}/profile-image/meta` names the current private checks (`private_check`,
  `private_background_check`; null for none). Only the owner and active connections get them.
- The core compares what the device holds with them in the own `profile_image_status` and
  `profile_background_status`, once per start (healing the owner's record if it lags behind
  this device), and before peer cards go out (once per card version). On a mismatch it takes the
  keys from the owner's encrypted record and bumps the card version, so connections get the
  current keys. Card heal generation 2 sends every connection one fresh card.
- If the newer keys are not in the record yet (the uploading device saves the record right after
  the server), or a connection's card still carries replaced keys, the status says
  `pending: true` (`private: false`). Web and Apple then show a **loading** picture and
  background, never the public ones, and ask again with backoff (5 s doubling to 1 min) until
  they arrive. A private picture that fails to download is treated the same way.
- Web and Apple re-check the own status every few minutes and when the app comes back to the
  foreground; `private_key` (private picture) and `private.key` (background) say whether the
  shown picture changed, so nothing is downloaded otherwise.

## Known CSAM (owner decision: hash matching)

`csam.rs`. Microsoft PhotoDNA and Arachnid Shield (C3P) hash matching on every image the server
sees in plaintext: public post images and video posters/keyframes, reported content, and the
public profile picture and background. Private pictures and backgrounds are end-to-end encrypted
and never scanned (no client-side scanning either). Google's Content Safety classifier only orders
human review and never blocks. On a match (owner decision 28 Nov 2026): the content is blocked
and **never stored, not even encrypted**: uploaded media are deleted at once (a reported post
and its media too). Only the image hashes and minimal report metadata are kept in a
`csam_reports` record (`to_report`), the account is suspended, and the admin is emailed with ids
only.
`socialhub-server moderation csam-reports` lists them; `csam-reported <id> --reference <ref>`
records the filed report. Provider access and the reporting runbook:
[CSAM applications](../reports/csam-applications.md). Until approved, providers run as `mock` in
tests only; a server without a provider holds public pictures and refuses profile pictures (see
"When Sightengine is down" above) until Marco connects one.

## Tests

`crates/socialhub-server/tests/profile_images.rs`: guests can't upload; public images are
checked, stored and shared; the private image is registered as digests only and is ciphertext on
the server; the legacy plaintext private check is refused before decoding; a public image the AI
mock would flag is saved without a label and nothing but the size, variant and known-CSAM checks
runs on it (`public_images_are_checked_only_for_size_variants_and_known_csam`,
`profile_pictures_never_depend_on_sightengine_or_jev`); known CSAM (generated test pattern) is blocked, nothing of it is stored (uploaded
media are deleted at once), the report keeps only hashes, the account is suspended and the admin
emailed. All images are generated markers; nothing explicit or
abusive is ever created. Sizes: `pictures_are_stored_in_three_sizes_and_legacy_pictures_keep_working` (each size
returns its bytes, `thumb` = small, legacy two-size public and private pictures map medium/large
to their large variant, three private sizes are ciphertext with their own keys, four variants
are refused), core unit tests in `profile_image.rs`, `frontend/tests/unit/profile-picture-sizes.spec.ts`,
`frontend/tests/real/profile-images.spec.ts` ("three sizes": decoded widths of the own avatar,
People card and full screen) and the Apple kit's `ProfileImagesTests`.

## Backgrounds

Status: implemented 30 Nov 2026 (server, shared core, web; Apple in the same task). Owner request
of 30 Nov 2026.

- Signed-up accounts may add a **public** and, separately, a **private** profile background:
  optional signup step after the profile photos ("Add a background", skippable), Edit profile,
  and on the own profile by tapping the background (a sheet with both slots: Replace,
  Reposition, Remove, or Add). Tapping the own picture opens the same kind of sheet for the
  two profile pictures. Guests have none.
- Cropped on the device to the header shape and prepared like the photos (see "Crop before
  upload"): the crop at ≈1024 px high (People cards; ≈640 before 7 Dec 2026) and up to 2048 px wide (profile header and
  the full-screen background view). Until 5 Dec 2026 the whole picture was uploaded (≈640 and
  ≈1600/2048 px) and the visible areas were chosen afterwards for both shapes:
  `crop = {header:{x,y,zoom}, card:{x,y,zoom}}`, focus point in permille of the picture and zoom
  in percent (100–400) over "cover" (integers: records and peer cards are canonical JSON). Those
  older backgrounds still render with their crops: cover, the focus point at the same relative
  place in the box, then the zoom around it (web `cropStyle`, Apple `BackgroundCrop.frame`).
  New ones store both crops centred. The crop-only API (`PUT …/crop`, core
  `set_profile_background_crop`) stays for older apps; the apps reposition by uploading a new crop.
- **Public**: the same check as the public picture (`POST /images/check`, kind `background`):
  variants must match, known CSAM (context `public_profile_background`), the community
  guidelines (Jev) and Sightengine nudity. **No face rule.** AI-generated backgrounds are
  **allowed with the "AI generated" label** (decision of 30 Nov 2026). A refused attempt is no
  strike, as for posts.
- **Private** (since 12 Dec 2026): checked for nudity on the owner's device only and registered
  as two digests (`POST /images/private-check {kind:"private_background"}`, App Attest proof from
  the Apple apps), see "Private picture and background: checked on the device". It carries no AI
  label. Core `set_private_profile_background_checked`, op
  `private_profile_background_set_checked {card, crop, evidence?}` + header bytes; the old
  `profile_background_set` with kind `private` is refused (`image_check_paused`).
- Public: `PUT /me/profile-background/public {check_id, variants, crop}` (plaintext objects),
  `PUT /me/profile-background/public/crop {crop}`, `DELETE /me/profile-background/public`,
  `GET /people/{id}/profile-background?size=card|header`; version, AI label and crops in
  `GET /people/{id}/profile-image/meta` (`background`).
- Private: encrypted on the device (media purpose `profile`),
  `PUT /me/profile-background/private {check_id, object_ids}`; manifests, crops and check id
  travel in the owner's encrypted `private_profile` record (`background`) and in the peer cards of
  active connections only. Viewers verify the decrypted bytes against the check's digests. Replacing or removing it deletes the
  encrypted blobs at once (`media::purge`), not after the unreferenced-media day.
- Who sees which: connections see the private background (decrypted on their device), falling
  back to the public one; everyone else sees the public one; none: the default style (the
  accent circle, the card's surface). Demo people show their fixture cover the same way.
- Rendering: the header background fills the visible part of the big circle (measured from the
  circle as laid out, so every breakpoint and page layout matches) with the AI label small at
  the header's top centre; People cards show it behind the card with the existing shade. The
  accent colour (header) or surface (card) shows while it loads; nothing shifts.

Tests: `crates/socialhub-server/tests/profile_backgrounds.rs` (guests refused; public checked,
stored, AI-labelled, repositioned without a new check, removed with its objects; private
registered as digests, only ciphertext stored, shared with connections only, no AI label, crops in
the card, restored on a new device, blobs deleted on replace and remove; public explicit,
guidelines and mismatched variants refused without a strike, the private one refused by the
server check before decoding; CSAM blocked and reported), `tests/private_media_providers.rs`,
`frontend/tests/components/profile-background-picker.spec.ts`,
`frontend/tests/real/profile-backgrounds.spec.ts` (three accounts: owner, a connection and a
stranger; the header and full screen show the uploaded crop, reposition uploads a new crop; the
private rejection comes from a stand-in photo worker), `frontend/tests/components/private-photo-worker.spec.ts`
(the real pinned models in the browser, licence telemetry only) and the Apple kit's
`ProfileBackgroundsTests` (the private one needs the app's check, never takes the server-check op).

Crop before upload tests: `frontend/tests/unit/profile-crop.spec.ts` (crop math),
`frontend/tests/components/profile-crop-editor.spec.ts` (square + circle and wide + curve
overlays, drag, wheel, keys, slider), `profile-image-picker.spec.ts` and
`profile-background-picker.spec.ts` (editor in the pickers, Reposition),
`frontend/tests/flows/profile-crop.spec.ts` (fixture app with the test upload stand-in: only the
cropped sizes are uploaded, without EXIF; circle, header and full screen show that crop; older
whole backgrounds open full screen at their header crop), `frontend/tests/real/profile-images.spec.ts`
("crop before upload": the request bodies to the server carry only the three squares of the crop,
no EXIF and none of the original's bytes), and the Apple kit's `ProfileCropTests`.
