# Profile images

Status: implemented 28 Nov 2026 (server, shared core, web; Apple pending parity). Owner
decisions of 28 Nov 2026.

## Who and what

- Only signed-up accounts have profile images. Guests show the person icon.
- Two images, both optional (the signup flow offers them; Edit profile changes or removes them):
  - **Public image**: shown to everyone. Anything the [Community Guidelines](../legal/community-guidelines.md)
    allow (people, objects, architecture). Likely AI-generated images get the "AI generated" label.
  - **Private image**: shown only to people the account has met. It must be a clear photo of the
    person's face, so people they met can recognise them later. AI-generated pictures are refused.
- Both are processed on the device like post photos: orientation fixed, metadata (EXIF, GPS)
  stripped by re-encoding, a ≈480 px thumb and a ≈1280 px large JPEG.

## Checked once, before anything is saved

`POST /images/check {kind, variants:[thumb, large]}` (accounts only, not while suspended) runs,
in order, and stores **only the outcome and the SHA-256 of each variant** (`image_checks`):

1. The variants must show the same picture (perceptual hash), else `image_variants_mismatch`.
2. Known CSAM (hash providers, see below). A match: `image_not_allowed` plus the CSAM handling.
3. The community guidelines (Jev). Refusal: `image_guidelines`. No checker configured: `503`.
4. Sightengine on the large variant: explicit nudity or sexual content (`image_explicit`; the
   Instagram-like standard: swimwear, bikinis and swimming shorts are fine; sexual activity,
   sexual display and erotica are not, at probability ≥ 0.5), AI generation (private:
   `image_ai_generated` at the AI threshold, default 0.8; public: label), and for the private
   image a clear face (`image_no_face` unless the largest detected face is at least 15 % of the
   image width with probability ≥ 0.8).

The private image is sent to this endpoint once over TLS **before** it is encrypted. The server
keeps no copy, not even after a CSAM match (only hashes and report metadata).

## Storage and sharing

- Public: `PUT /me/profile-image/public {check_id, variants}`; the hashes must match a passed,
  fresh (one hour) check. Stored as plaintext objects. `GET /people/{id}/profile-image?size=` and
  `GET /people/{id}/profile-image/meta` (version, AI label).
- Private: the client encrypts each variant with its own key (media purpose `profile`), uploads
  the ciphertext and calls `PUT /me/profile-image/private {check_id, object_ids}`. The keys
  (manifests) go into the owner's encrypted `private_profile` record (other devices) and into
  the peer cards of **active connections** only. A connection decrypts the image and verifies
  that its SHA-256 is one the server checked (`GET /images/checks/{id}`, owner and connections
  only). Unreferenced profile media expire after a day.

## Known CSAM (owner decision: hash matching)

`csam.rs`. Microsoft PhotoDNA and Arachnid Shield (C3P) hash matching on every image the server
sees in plaintext: public post images and video posters/keyframes, reported content, and both
profile images (the private one at the check). Google's Content Safety classifier only orders
human review and never blocks. On a match (owner decision 28 Nov 2026): the content is blocked
and **never stored, not even encrypted**: uploaded media are deleted at once (a reported post
and its media too). Only the image hashes and minimal report metadata are kept in a
`csam_reports` record (`to_report`), the account is suspended, and the admin is emailed with ids
only.
`socialhub-server moderation csam-reports` lists them; `csam-reported <id> --reference <ref>`
records the filed report. Provider access and the reporting runbook:
[CSAM applications](../reports/csam-applications.md). Until approved, providers run as `mock` in
tests only; production has no CSAM provider configured (stated in the done report).

## Tests

`crates/socialhub-server/tests/profile_images.rs`: guests can't upload; public and private
images are checked, stored, shared and verified; the private image is ciphertext on the server
and was checked first; AI-generated private images and images without a face are refused while
an AI-generated public image is allowed and labelled; explicit images are refused and swimwear
is allowed; known CSAM (generated test pattern) is blocked, nothing of it is stored (uploaded
media are deleted at once), the report keeps only hashes, the account is suspended and the admin
emailed. All images are generated markers; nothing explicit or
abusive is ever created.

## Backgrounds

Status: implemented 30 Nov 2026 (server, shared core, web; Apple in the same task). Owner request
of 30 Nov 2026.

- Signed-up accounts may add a **public** and, separately, a **private** profile background:
  optional signup step after the profile photos ("Add a background", skippable), Edit profile,
  and on the own profile by tapping the background (a sheet with both slots: Replace,
  Reposition, Remove, or Add). Tapping the own picture opens the same kind of sheet for the
  two profile pictures. Guests have none.
- Prepared on the device like the photos (orientation fixed, EXIF/GPS dropped by re-encoding):
  the whole picture at ≈640 px (People cards) and ≈1600 px (profile header). The visible areas
  are chosen afterwards for both shapes, the profile header (wide, cut by its circle) and the
  square People card: `crop = {header:{x,y,zoom}, card:{x,y,zoom}}`, focus point in permille
  of the picture and zoom in percent (100–400) over "cover" (integers: records and peer cards
  are canonical JSON). Rendering: cover, the focus point at the same relative place in the box,
  then the zoom around it (web `cropStyle`, Apple `BackgroundCrop.frame`). Repositioning
  changes only the crops; there is no new check.
- **Same check as the profile images** (`POST /images/check`, kinds `background` and
  `private_background`): variants must match, known CSAM (context
  `public_profile_background` / `private_profile_background`), the community guidelines (Jev)
  and Sightengine nudity. **No face rule.** AI-generated backgrounds are **allowed with the "AI
  generated" label, the private one too**: the private photo refuses AI because people must
  recognise the person; a background is not there for that (decision of 30 Nov 2026). A refused
  attempt is no strike, as for posts.
- Public: `PUT /me/profile-background/public {check_id, variants, crop}` (plaintext objects),
  `PUT /me/profile-background/public/crop {crop}`, `DELETE /me/profile-background/public`,
  `GET /people/{id}/profile-background?size=card|header`; version, AI label and crops in
  `GET /people/{id}/profile-image/meta` (`background`).
- Private: sent once over TLS to the check, then encrypted on the device (media purpose
  `profile`), `PUT /me/profile-background/private {check_id, object_ids}`; manifests, crops and
  check id travel in the owner's encrypted `private_profile` record (`background`) and in the
  peer cards of active connections only. Viewers verify the decrypted bytes against the check;
  the AI label comes from the check record, not the card. Replacing or removing it deletes the
  encrypted blobs at once (`media::purge`), not after the unreferenced-media day.
- Who sees which: connections see the private background (decrypted on their device), falling
  back to the public one; everyone else sees the public one; none: the default style (the
  accent circle, the card's surface). Demo people show their fixture cover the same way.
- Rendering: the header background fills the visible part of the big circle (measured from the
  circle as laid out, so every breakpoint and page layout matches) with the AI label small in
  the header's left corner; People cards show it behind the card with the existing shade. The
  accent colour (header) or surface (card) shows while it loads; nothing shifts.

Tests: `crates/socialhub-server/tests/profile_backgrounds.rs` (guests refused; public checked,
stored, AI-labelled, repositioned without a new check, removed with its objects; private checked
once, only ciphertext stored, shared with connections only, AI allowed and labelled, crops in the
card, restored on a new device, blobs deleted on replace and remove; explicit, guidelines and
mismatched variants refused without a strike; CSAM blocked and reported),
`frontend/tests/components/profile-background-picker.spec.ts`,
`frontend/tests/real/profile-backgrounds.spec.ts` (three accounts: owner, a connection and a
stranger).
