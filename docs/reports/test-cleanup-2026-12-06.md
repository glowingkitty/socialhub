# Test cleanup, 6–7 Dec 2026 (paused for the weekly usage reserve)

Goal: every long-failing test is either fixed in the app, updated to the intended behaviour, or
deleted with a reason, so the nightly E2B run (`scripts/nightly-tests.sh`, `.local/test-status.md`)
means something. Nothing was weakened: no skips, retries, removed assertions or loosened tolerances
without a design reason.

## Baseline (origin/main 97ae6c6f, E2B)

- frontend passed, rust-lint passed
- playwright: 65 failed (38 distinct tests, phone + laptop), 4 shards
- web-core: 23 failed, 72 passed
- rust-test: 4 failed (account_free, device_enrolment, report_evidence ×2); the suite stopped at the
  first failing binary, so more could hide
- motion (nightly baseline a2498f4e): 9 failed, 3 flaky

## After (on main)

- `E2B playwright` at e3f0d919: 3 shards passed, 1 failed + 1 failed = the one known failure below;
  the one flaky test (wireframe-geometry people phone) fixed in f9074550
  (`E2B playwright passed f9074550ed5d`, 5 repeats, no retries)
- `E2B frontend passed e3f0d919478e`, `E2B rust-lint passed e3f0d919478e`
- rust-test: account_free and device_enrolment pass (`E2B rust-test passed 09e2f91eb934` for
  device_enrolment); report_evidence fixed by its owner in cbc36e2f. A full rust-test on the final
  main was started and stopped for the usage pause: **not re-verified as a whole**.

## Fixed in the app

- Place picker listed a space twice when it is also a map venue (since b6fe21a): merged into one
  row, web + Apple (+ kit test). e9475981
- Pinch navigation ignored pinches that began on a control or map pin inside a card/pane/map
  (web only; Apple already attaches to the whole surface). 094d6ea1
- Modals reserved a scrollbar gutter on pages without a scrollbar, so sheets sat 7.5 px off centre
  (web only). f6f049e2 (cherry-picked)
- Group invite link URL used a monospace font; now Lexend Deca, web + Apple. 95494157 (cherry-picked)
- Own profile in public view (`?view=public`) showed the author-only audience icons (web only;
  Apple has no own public posts view). a930a3fc, 7982e574 (cherry-picked)

## Tests updated (intended UI changes; commit that changed the behaviour in each spec commit)

Contacts/places: add-contact (3), add-contact-previews (3), posts-place (2), map-detail-corrections
(2), contact-photo (2). Posts/media: post-demo-media, view-controls, wireframe-geometry posts,
media-artboards (2), posts-local-media, post-views, section-search (2), post-sheet (2). Profiles:
circles components (2) + flow, navigation-filters, profile-feed (tighter: 180 ms token),
connect-flow, view-control-scroll, scroll-state (now 10 px instead of 120 px). Navigation:
floating-controls, artboard-responsive (3), group-invite-links (race fixed). Rust: account_free
(paid gate checked with a well-formed request), device_enrolment (chats picked by created id, not
list order). Flaky fix: wireframe-geometry people phone (reload raced the stored decline).

## Deleted

None.

## Test tooling

- `scripts/e2b.sh rust-test` runs with `--no-fail-fast` (99699ea3) and accepts one target:
  `scripts/e2b.sh rust-test -p socialhub-server --test calls [filter]` (8dc7f455).

## Known failures (left on purpose)

- `frontend/tests/flows/profile-unified.spec.ts:167` saved-contact widths [phone, laptop]: a real
  layout defect, not an outdated test. Since 00738436 "Invite to SocialHub" is one line (~139 px),
  the action row needs 373 px inside a 360 px box and Message (the wide primary) shrinks to 136 px.
  Same layout on Apple (`ContactDetailScreen.swift`, maxWidth 360). Needs Marco's design choice
  (wrap the label, compact side buttons or a wider row), web and Apple together.

## Open (paused, not verified, not on main)

Work kept in local worktrees under `.local/` (branches not pushed; nothing merged unverified):

1. web-core guest/catalog/tabs/onboarding/events — `.local/wt-testfix-e`, branch `test-cleanup-e`,
   6 commits (one app fix: a fresh live guest sees "Sign up", not "Sign up to sync"; spec updates for
   community-catalog, demo-filler, events, onboarding-daily, pinch zoom). No final E2B run yet.
2. web-core connected/chat-files/chat-media/chat-stickers/own-about/profile-backgrounds —
   `.local/wt-testfix-f`, uncommitted spec edits only.
3. motion (shell-motion 3, add-contact-desktop, map-detail-corrections slide, posts-motion like +
   location, flaky guest-social banners and viewer comments drawer) — `.local/wt-testfix-g`,
   uncommitted spec edits only.

Next step, in order: in each worktree commit, then `scripts/e2b.sh --revision <sha> web-core
<its specs>` (or `motion`); cherry-pick verified commits onto main; then one full run of every
suite on main (`frontend`, 4 playwright shards, `motion`, `web-core`, `rust-test`, `rust-lint`) and
compare with `.local/test-status.md`. Failure lists: baseline logs were in the chat's scratchpad;
the nightly logs in `.local/nightly/latest/` have the same failures.
