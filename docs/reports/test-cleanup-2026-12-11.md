# Test cleanup, round 2 (11 Dec 2026)

Follow-up to [test-cleanup-2026-12-06.md](test-cleanup-2026-12-06.md). Same rules: each failing test
was fixed in the app, updated to the intended behaviour (the spec commit names the commit that
changed it), or deleted with a reason. Nothing was weakened (no skips, retries, removed assertions
or loosened tolerances without a design reason). All runs in E2B.

Main moved by well over 100 commits during this round (localization, Communities labels, the 40C3
schedule, private photo checks, cross-posting, contact import…). Each wave broke tests again, so the
result below is a snapshot of `main` at **0c312fc4**, not "all green".

## Final run on main 0c312fc4

| Suite | Result | Notes |
|---|---|---|
| frontend | `E2B frontend passed 0c312fc476cb 2m07s` | |
| rust-lint | `E2B rust-lint passed 0c312fc476cb 2m34s` | was failing on main (fmt + clippy from today's commits) |
| cli | `E2B cli passed 0c312fc476cb 7m44s` | |
| shell-lint | `E2B shell-lint passed 0c312fc476cb 0m24s` | |
| rust-test | `E2B rust-test failed(101) 0c312fc476cb 48m10s` | 6 tests in 5 targets, all new today (below) |
| web-core | `E2B web-core failed(1) 0c312fc476cb 48m24s` | 90 passed, 15 failed (nightly cc7cc23d: 74/29) |
| playwright | 4 shards `failed(1)` (shard 1: `E2B playwright failed(1) 0c312fc476cb 12m07s`) | 53 failed, 22 flaky, 1951 passed (about 30 distinct tests, phone + laptop; below) |
| motion | `E2B motion failed(1) 0c312fc476cb 6m45s` | 60 passed, 1 failed + 1 flaky (viewer-fixes:84) |

For comparison, plain main a few commits earlier (b3be674e) had 125 playwright, 8 motion and 22
web-core failures.

## Fixed in the app

- **Text-only public posts could not be published** (`422 invalid_public_body`, "Couldn't share this
  post"): since d5b93ed4 the core's drawing seal/open indexed `body["media"]` mutably, adding
  `"media": null`. Now `get_mut`, with a unit test. Shared core, so Apple and WASM get it too.
- **Free accounts could not sign up to a stranger's public event** (403 before the PUT, "Something
  went wrong"): `event_signup` in client-core treated any pinned author as a connection and called
  the paid `/people/{id}`. Now `/peers` decides. New server test
  `free_accounts_sign_up_with_answers_to_a_stranger_s_event`. Shared core (Apple included).
- **Upheld appeal of a rejected attempt errored** ("post cannot be published…") since b481ed9d: the
  check now applies only to posts still live; the revision guard from 666f296c and the
  CSAM-unchecked / Jev-held guard are unchanged.
- **Late first render** since c9ec90fc: the product app was dynamically imported, so the first frame
  came ~1.3 s after the load event. `product-entry` is imported statically again (translations
  still load first); `/design` stays lazy. Web only (startup).
- **Fresh live guest saw "Sign up to sync"**: fixture people counted as guest data; now only `acct:`
  people do. Apple already did this (`livePeople`).
- **WebKit tab lost its device to a second tab**: the liveness ping limit (800 ms) was below
  WebKit's measured idle answer time (~316 ms + load); now 2.5 s. Web only (Apple has no tabs).
- **Watch-size Posts page scrolled sideways** (composer tools no longer wrapped since 06bce903): they
  wrap again at ≤ 260 px. Web only (no Apple layout at that size).
- **People overview jumped while a profile is open** (dev-preview page): stays 430 px.
- **AI disclosure missing on multi-photo tiles** (since 9d41556c): tiles are named "Open photo N of
  M, AI generated", translated (en, de). Apple has no multi-attachment grid yet (parity gap owned by
  the 9d41556c work, see below).
- **E2B web-core stack** limited guest device registrations to 20 an hour per address, so later
  specs in a full run got "Too many new devices"; the stack now lifts that one limit, as intended.
- **rust-lint on main**: rustfmt (edition-2024 import order) and clippy (type complexity, needless
  borrow, item after test module) from today's commits. 9a557d6d, 510a57bc.

## Tests updated (intended changes; each commit names the cause)

- web-core: guest-preview, community-catalog, demo-filler, tabs, onboarding-daily (QR now 60 s,
  daily limit across UTC midnight), events, group-invite-links (30-day default), guest-name (five
  signup steps), met-connection and private-name (People cards show first names; found by label),
  connected (encrypted chunk uploads, decoy grants, paid username search, comment race), chat-files
  and chat-stickers (wait for the account before the chooser), own-about (People pages of 24),
  profile-backgrounds (generated placeholder), posting (reported met photo goes to a person),
  media-metadata ("People I've met").
- playwright/motion: bars (hidden bars return only at the top, 0abee53e), detail-navigation,
  view-control-scroll, wide-shell-controls:68/103/192, scroll-edges, view-controls, chat-messaging
  (Draw opens the photo editor), circles, events-projects, empty-section-controls, own-profile-topbar,
  posts-actions, viewer-fixes:26, guest-identity, profile-image-picker, guest-name-signup,
  wireframe-geometry (contact import above People; one-line heading), typeface (font token),
  post-ai-label, posts-local-media, add-contact, contact-photo, home-address-map (current-city pins),
  bottom-nav, add-contact-desktop, floating-controls, section-layout, map-clusters (Communities
  label; ids stay `spaces`), compact-theme, post-composer-basics, plus round-1 motion specs.
- Rust: link_limits (mock moderation provider), fail_loudly (separate challenge/register limits;
  a second report of the same target is not counted), profile_backgrounds (CSAM matching covers
  public media only, f555dac1), moderation_attempts, chat_files (thumb needs a document preview),
  schema_upgrade (new columns excluded, defaults asserted), quotas (harness keeps its own limits;
  the intermittent 429 was a 4th signup in one wall-clock minute), own_private_media (current sizes
  and the checked private upload).

## Deleted

None.

## Known failures on 0c312fc4 (reason each)

Design decisions needed (real app issues, not test problems):
- **profile-unified:167** (phone, laptop): "Invite to SocialHub" on one line since 00738436 leaves the
  saved-contact header too narrow; Apple has the same layout. Needs a design decision.
- **wide-shell-controls:17** (6 laptop sizes): with a detail pane open the nav is 232 px inside; the
  longer "Communities" label (9d41556c, flex-grow 1.85 in d6e61394) squeezes the other four tabs to
  39.7 px, under the 44 px target. Options: shorter label, no labels there, or a wider nav.
- **post-composer:46**: 9d41556c's fifth 44 px tool ("Reference a project") needs 294 px in the
  one-row composer; at 320 px there are 246 px, so Post overflows by 11 px.
- **scroll-state:53**: the Events list is now short; Back restores 55 px off because the overview
  map shrinks while an event is open (AppShell list-scroll memory vs. bottom clamp).

New today, owned by the chats that made the change (not triaged in this round):
- **Composer file chooser no longer opens** in web-core ai-preview ×2, media-metadata ×3, posting,
  sharing, chat-files (download) and playwright posts-local-media:73, post-composer-focus:53,
  about-story:40: the specs time out waiting for the `filechooser` event; most likely the composer
  attachment/camera changes of today.
- **Communities / localization text**: section-search:87/153 and gathering-empty-states
  ("Search spaces" box), removal-request (page title now localized), signal-import ("Contact data
  recovery"), settings-menu, design-system:36, event-schedule:4 (40C3 days), interests:149/170,
  home-address-map:94, add-contact:19 (nearby places list), iphone-gathering-scroll (500 cards),
  media-sync:66, profile-artboards:8, project-updates:5, post-composer:4.
- **Flaky (pass on retry)**: scroll-state:20/84/93, viewer-fixes:26/114/159/170 and motion :84,
  section-search:14, author-tap:46, bars-offset:81/98. A test that passes only on retry is a defect.
- **rust-test**: `connect_timing`, `device_enrolment` (paired watch) and `met_connection` (share-link
  guest) call `profile_image_set` for a private picture, paused since e533d0a9
  (`503 image_check_paused`) — same update as own_private_media (checked private upload).
  `privacy::account_export…`: new table `profile_photo_questions` (513302d6) references accounts but
  account deletion does not handle it (real gap). `notifications::alerts_are_mutable…` expects
  localized alert text but gets "New message" (localization).
- **web-core** also: connected:224 (cold seeded feed), group-calls:78, met-connection:33,
  own-private-media:61, security-settings:8, about-story:116, account-contacts:5 (strict-mode
  locator, contact form list).

Found but not fixed (app, needs a decision):
- The private picture backfill (`profile_image_backfill.rs:158`) still uses the paused plaintext
  path, so pre-1024 px private pictures retry forever.
- Private backgrounds still upload plaintext to `/images/check`; e533d0a9 paused only private
  pictures. Possible privacy gap.
- AccountGate remounts every screen when the core finishes opening, so a sheet or chooser opened in
  that moment is lost (worked around in the chat specs; needs its own task).
- Apple has no multi-attachment tile grid (web since 9d41556c).
