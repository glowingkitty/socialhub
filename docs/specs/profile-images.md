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
