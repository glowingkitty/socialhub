# Private pictures on every own device (7 Dec 2026)

Bug (Marco): same account on iPhone and iPad; the iPad showed the right private name but the
PUBLIC picture and background. Spec: docs/specs/profile-images.md "Own devices".

## Root cause
- An own device took the private picture/background keys from the owner's encrypted record only
  once per app start (`heal_device`) or when it had none (`profile_image_status`). A running
  device kept replaced keys. Replaced private background blobs are purged at once, a replaced
  picture's expire a day later; the download then failed and web (`real.ts`) and Apple
  (`LiveProfileImages.swift`) silently showed the public picture.
- A stale own device could also send connections the replaced keys in its next peer card.
- The own-profile chat (f3d3d2fe) made it more likely: its silent size backfill
  (`profile_image_backfill.rs`, 24e8f72b/97170be0) re-uploads a legacy private picture with new
  keys, a replacement other own devices never heard of.

## Fix (branch `private-images-sync`, worktree ~/projects/socialhub-privimg)
- Server: `/people/{id}/profile-image/meta` names `private_check` / `private_background_check` to
  the owner and active connections.
- Core: `sync_own_private_media` (profile_image.rs) in the own statuses, at start (with record
  repair) and before cards (`check_own_media_before_cards`); `pending` + `private_key` in the
  status; card heal generation 2.
- Web: loading avatar/background (`lib/private-media-loading.ts`), backoff retries, own re-check
  every 3 min and on focus, peers pending too. Preview variants ProfileHeader
  `ownPrivateLoading` / `connectedPrivateLoading`.
- Apple: same in SocialHubKit (`OwnMediaSync`, `ProfileAvatar.loading`, `ProfileBackground.loading`,
  `PrivateMediaLoading`), `PrivateMediaLoadingFill`, Watch, `-SHProfileHeaderPreview`, UI test,
  README + TESTFLIGHT_NOTES (block kept at 3997 chars, limit 4000).

## Verified
- `E2B shell passed 1a880ffdce0b 6m55s`: new `tests/own_private_media.rs` (2) + profile_images,
  profile_backgrounds, peer_cards, private_profile, profile_verification, profile_image_backfill.
- `E2B playwright passed 5b0b3aa3afe3 2m27s` (profile-image-picker.spec.ts incl. loading header).
- `E2B proof passed f83b85a5e779` (private-media-loading proof, phone + laptop).
- Kit + kit tests compile on Linux (`swift build --build-tests`); Linux runner crashes listing
  tests (pre-existing), so kit tests unrun. App Swift files syntax-checked only.
- `tests/real/profile-backgrounds.spec.ts:89` fails at line 239 on main too
  (`E2B web-core failed(1) d96a98a12914`): pre-existing, not this change.

## Open / next steps
1. `tests/real/own-private-media.spec.ts` (two-device web flow): last run on `14f90c1b` (see the
   done push or rerun `scripts/e2b.sh --revision <sha> web-core tests/real/own-private-media.spec.ts`).
2. If it passes: `git push origin private-images-sync:main` from the worktree (rebase on
   origin/main first), then `scripts/testflight-batch.sh request --commit <sha>` and the Discord
   done push with the proof in `frontend/test-results/discord-proof/private-media-loading/`.
3. Not verified on a device: iPad in the simulator after the TestFlight build.

## Resolved (11 Dec 2026)

The two-device spec failed only in its own check: on the wide layout the own profile stays open
beside the list, so the "Your profile" header button isn't there; the spec now reads the profile
header's portrait. `E2B web-core passed b28ceea33983 13m19s`. Merged to main (f6774567) and queued
for the batched TestFlight build. Pre-existing, unrelated: `profile_backgrounds`
`known_csam_as_a_background_is_blocked_and_reported` also fails on main (89b0d85a).
