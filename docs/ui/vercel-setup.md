# Separate Vercel UI testing project

## Current staging deployment, 5 December 2026 (profile verification: smaller models, picture change)

Browser bundle `index-DZG6-0fV.js` (`dpl_FQ5F7hCACeJBsRhFsRaDypTp1oMV`) and the Rust API at `73dad15c`
(migration `0046_previous_private_image`). Built from the group-links revision `8ec4891f` plus only
the verification commits (`6de0746f` … `00ce726e`; worktree `.local/staging/wt-verify`, script
`.local/staging/deploy-verify.sh`, rollback images `socialhub-staging-{server,web}:before-verify`).
Face check: YuNet + packed SFace in Rust/WASM (MediaPipe removed); over the wire 9.26 MB (WASM
2.85 MB, SFace 6.21 MB, YuNet 0.20 MB, brotli). The [fixture demo](https://socialhub-ui-demo.vercel.app/#people)
serves the same web source (`index-DWgnlZKq.js`, built with `VITE_BACKEND_MODE=off`,
`VITE_SOCIALHUB_MEDIA=full`, `--prebuilt --prod`). See [profile verification](../specs/profile-verification.md).
`E2B web-core passed 38a8d4eee9a9 13m40s`, `E2B playwright passed 38a8d4eee9a9 2m30s`,
`E2B rust-test passed 91987d80f76a 30m08s`, `E2B frontend passed eacfed3a2d24 1m39s`,
`E2B rust-lint passed eacfed3a2d24 1m49s`.

## Earlier staging deployment, 5 December 2026 (voice messages: hold to record)

Browser bundle `index-ChFm8bb5.js` (`dpl_45kGL9oSefZJUMjwVDmtndsMpxBv`), web only; the Rust API stays
at `4b48877`. Built from `821ae88`: the deployed revision `8a97ae2` plus only the voice web files of
`5f993ac` (`chat-files.ts`, `voice-hold.ts`, `voice-session.ts`, `MessageComposer.*`, `ChatFiles.*`),
so other chats' undeployed server and web changes stay out (worktree `.local/staging/wt-voice`,
script `.local/staging/deploy-voice-hold.sh`, rollback image `socialhub-staging-web:before-voice-hold`).
Hold the microphone to record, release sends, slide left cancels, slide up locks; a tap shows "Hold
to record"; 5-minute soft limit; the waveform fits the bubble; a failed send shows its reason and
code ([chat-files.md](../specs/chat-files.md)). `E2B frontend passed da53e82ff818 1m41s`,
`E2B playwright passed da53e82ff818 1m38s` (the same seven web files).

## Earlier staging deployment, 4 December 2026 (profile and message request corrections)

Browser bundle `index-DVxbt7DW.js` (`dpl_DZBoqg3rMdc64jVLiPXjYCYn4ANu`) and the Rust API at
`4b48877` (migration `0039_synthetic_accounts`) apply the owner's corrections to
[public profiles and message requests](../specs/message-requests.md):
- Public profiles open the regular profile screen.
- Message requests are sent from the regular chat.
- Test and check accounts are hidden from discovery: 99 are flagged, and the live directory
  lists only real profiles.

- `E2B shell passed c543943320fe 3m12s` covered the synthetic accounts and the legacy upgrade test.
- `E2B frontend passed f1c9cbd10258 1m36s`.
- `E2B web-core failed(1) 4b488771df09 6m05s`: the request chat flow (two accounts, before and
  after acceptance) and privacy passed. The two guest-preview failures (signup button, pinch)
  fail the same way on `e98b624`.

## Earlier staging deployment, 4 December 2026 (People cards and event suggestions)

Browser bundle `index-WUw3BseH.js` (`dpl_8zLgwtrDnDYompnHqtwXBShUock3`, web source `4951143`; the
Rust API stays at `58e062771a93`). People cards show the large profile picture or initials at rest
and reveal the background only on pointer hover (contacts, public profiles and dummies alike); the
place picker suggests events only from 2 h before their start to 2 h after their end, labelled
"Event · now", "Event · starts in 40 min" or "Event · ended 1 h ago", and spaces as "Space · <kind>".
`E2B frontend passed 5beb969e492f 1m31s`, `E2B playwright passed 5beb969e492f 2m17s`
(profile-card-modes, gathering-suggestions), `E2B rust-lint passed 5beb969e492f 2m22s`. Proof:
`frontend/scripts/proof-steps/people-card-hover.mjs` against the live alias.

## Earlier staging deployment, 4 December 2026

Browser bundle `index-C70D5BVR.js` (`dpl_FcvC8L54vzRQVycWJjuDZCyBL758`) and the Rust API at
`58e062771a93` (migration `0038_directory_message_requests`) serve
[public profiles in People and message requests](../specs/message-requests.md). Signed out, People
lists the real public profiles before the dummy profiles. `/public/people` returns only the public
fields.

- `E2B shell passed e98b624fab5e 3m23s` covered the account deletion inventory. The rest of the
  server suite (`message_requests`, `invite_links`) passed at `afd6fd19f38a`.
- `E2B frontend passed ffd8eddf03b7 1m45s`.
- `E2B web-core passed 5911243ef4ac 10m01s` covered the message request flow, sign-out and account
  contacts in Chromium, Firefox and WebKit. The full Playwright and web-core suites fail the same
  way on `e98b624`, before this change (see the handover).

## Earlier staging deployment, 4 December 2026

Browser bundle `index-TuJDVQ6v.js` (`dpl_CvvX2U6xZ6qdbFQ9Smv1EfWYE76Z`) and the Rust API at
`7746e2dfdbc0` serve the [German community catalog](../reports/community-catalog-december-2026.md).
The 19 spaces and 12 events show source links and map pins. Their records have no creator.
Guest visitors can open each listing's detail from the catalog.

- `E2B shell passed 7746e2dfdbc0 1m50s` covered creator-free records and transactional reimports.
- `E2B playwright passed 7746e2dfdbc0 1m59s` covered the cards and source links.
- `E2B web-core passed a30172fb95ac 6m17s` covered signed-out detail navigation on phone and desktop.

## Earlier staging deployment, 4 December 2026

Browser bundle `index-BDEtJoe1.js` and the Rust API at `4f43fbb8359e` serve public
author avatars, locations, and byte-range video. Chromium and WebKit played the December 1
embroidery post as a signed-out visitor. The feed also uses live Events and Spaces, and an
authenticated browser can approve a device at `/?link`.

- `E2B playwright passed a437de46fdeb 2m24s` covered posts, contact methods, call history and events.
- `E2B shell passed a437de46fdeb 2m12s` covered public range requests and private or deleted media.
- `E2B web-core passed a8fd3f844e9a 7m03s` covered device pairing across two sessions.
- `E2B shell passed 38cf4cac6013 2m19s` covered the catalog and private attendance.
- `E2B playwright passed 4e02b49b9636 1m48s` covered the signed-in author's private name on a public post.
- `E2B web-core passed 788b914bd458 8m26s` covered short-code and QR pairing, encrypted contact sync, and event and project creation.

## Earlier staging deployment, 4 December 2026

Browser bundle `index-DPNxBxoB.js` serves chat link cards. Sending a URL alone creates a
clickable domain card. Add link preview fetches metadata on the sender's device and the encrypted
message carries the title and thumbnail to the recipient. Browser CORS can limit metadata
availability. The API server stays on the existing deployment and the web bundle, API health,
passkey association, and phone and desktop smoke checks passed.

- `E2B playwright passed 76ffe7f8494c 1m59s` covered the cards and preview composer.
- `E2B web-core passed c6253274a189 6m53s` verified local fetching and encrypted delivery.
- `E2B shell passed 116e9d18328c 1m03s` checked metadata extraction and thumbnail bounds.
- `E2B web-core passed 0d62f5ae98bd 6m38s` verified direct voice and video with the API blocked after setup.

## Earlier staging deployment, 3 December 2026

Browser bundle `index-De8PL68q.js` serves the group chat presentation and the profile-first
QR flow. Group conversations show sender photos and distinct names, edit times, reactions,
cycling pins, a return-to-latest button, inline links, and a focused message above its actions.
After QR consent, a scan opens the person's saved About me profile in People with the shared
contact methods above the bio. Message opens the SocialHub conversation. A fresh code can update
the same saved contact. The deployed bundle matched the local artifact and the API,
app association, Posts and People smoke checks passed.

- `E2B playwright passed bf198b7066a4 1m33s` covered the chat presentation on phone and desktop.
- `E2B web-core passed 2d890689d747 8m04s` covered edits, reactions, pins, and encrypted media.
- `E2B web-core passed c134c7f491c7 7m43s` covered QR scans, the fresh rescan, and messaging.

## Earlier staging deployment, 3 December 2026

The staging alias serves the recovered composer, post and message menus, profile picture and
fullscreen post viewers, guest author posts, passkey recovery, and social profile contact QR
changes. The deployed browser bundle `index-CW1Tr-p_.js` matched the local staging artifact byte
for byte. The API health check, Apple passkey association, and guest Posts and People browser
smoke checks passed on phone and desktop.
The deployed scanner recognized synthetic LinkedIn, TikTok, Bluesky and Mastodon profile
codes on the 390 px phone and 1440 px desktop viewports.

`E2B playwright passed d5963f8b2f08 2m51s` covered 62 phone and desktop checks.
`E2B web-core passed 52b56fe336d6 8m57s` covered real-backend passkey recovery and author posts.

The moderation worker recorded Jev HTTP 400 for a queued video and escalated it to human review.
A synthetic 480 × 270 preview reproduced the response. Jev accepted the same preview size with
its shorter edge padded to 280 px. After promoting the server fix (`777d68c`) and requeueing
the video for the standard check, staging recorded `published` with an automatic `allow`
verdict. `E2B shell passed 777d68cebd72 1m29s` covered the provider adapter tests.

## Earlier deployment — share screen, invite links and request cards, 2026-11-30

Staging server, worker, web container and the live real build (socialhub.glowingkitty.com, Vercel
project `socialhub-staging`, prebuilt from the web image's `/srv`) serve `12fb54a`, migrations at
0031 (0029 invite links, 0030 profile backgrounds, 0031 strike rules). Live check: a signed-out
visitor on an invite link gets the sign-up sheet; the guest share screen has no username and no
invite pill and fits 390×664 and 1440×900; AASA lists `/i/*`. `E2B web-core passed 12fb54adf297`,
`E2B rust-test passed 897a9bb2806d`. Handover: `docs/handovers/ae6c6a39.md`.

## Earlier deployment — chat fixes and where you met, 2026-11-30

The live real build (socialhub.glowingkitty.com) and the staging web container serve web source
`a08ce42` (web only, image `socialhub-staging-web:a08ce42`, uploaded prebuilt; server stays at
`a7e7047`). Marco's chat fixes: the guest attach hint is a 3 s / hover tooltip, no second circle on
the locked attach button, the chat header on one left-aligned line; where you met in the chat list,
the header and search; the recording pill's pane offset on wide screens. Live check: the served
bundle carries all of them. `E2B playwright passed 717da0d45706` (4× repeats),
`E2B playwright passed b4fdf7116977`, `E2B frontend passed e1db37409e0d`,
`E2B web-core passed 26d55c29e3ef` (guest specs).

## Earlier deployment — one tab at a time with "Use here", 2026-11-30

The live real build (socialhub.glowingkitty.com, Vercel project `socialhub-staging`) and the staging
web container serve web source `24aff17` (with `038e777`, voice recording across the app), built
with `scripts/staging.sh … build --build-arg SOCIALHUB_APPLE_APP_IDS=… web` and uploaded prebuilt.
No server change. Marco: the "Close the other SocialHub tab and reload" dead end is gone. A second
tab browses and opens the sign-up/log-in sheets; the first step that opens the device asks "Use
here", the other tab commits and goes passive (full-screen, with its own Use here); a holder that
doesn't answer (frozen or gone) is taken over without asking; an IndexedDB epoch fences writes.
Live check at 390×844: no lock text while browsing or in the sheet, Use here both ways, a stale
lock taken over silently. `E2B web-core passed 24aff17703eb` (tabs on Chromium, Firefox, WebKit).

## Previous deployment: one-to-one voice calls, 2026-11-30

Staging server, worker and the live real build (socialhub.glowingkitty.com, Vercel project
`socialhub-staging`) serve `a205aee` (then `9765dab` by the next deploy), migrations at 0027
(`calls`, `call_signals`, `voip_tokens`), and the new `turn` service (coturn 4.19, compose
profile `calls`). Live check with two fresh accounts connected remotely: ringing 2.4 s after the
tap, the same security code on both sides, only relay candidates, about 345 audio packets each
way, the "Voice call" line in both chats, 54 request bodies without SDP or candidates. The host
firewall (ufw) still blocks UDP/TCP 3478 and the relay ports from outside: browsers on the host
relay, devices elsewhere cannot until the ports are opened (docs/specs/staging-deploy.md "Calls
relay"). `E2B rust-test passed 947856206b93`, `E2B rust-lint passed 947856206b93`,
`E2B frontend passed e85698f0419e`, `E2B web-core passed b0ccb6dbdb9a` (calls, chat media, group
chats).

## Current deployment — no scroll-hide in open chats, 2026-11-29 (late)

The live real build (socialhub.glowingkitty.com, Vercel project `socialhub-staging`) serves web
source `b603731`, built with `scripts/staging.sh … build --build-arg SOCIALHUB_APPLE_APP_IDS=… web`
and uploaded prebuilt from that image's `/srv`; the staging web container runs the same image. No
server change. Marco's follow-up: an open chat hides nothing while scrolling (header, message field
and tab bar stay); composer thumbnails, no global top bar in an open phone chat and no hint stay.
A live check with two fresh accounts (laptop and phone) passed: stickers one-to-one and in a group
for sender and recipient, composer tiles and remove, scrolling the phone chat history kept the
header at the same position with the field and tab bar in view, and 62 request bodies held no
sticker id or message text in the clear. `E2B playwright failed(1) bb0cde2c6c10` (only the
pre-existing `map-detail-corrections:87 [phone]`), `E2B frontend passed bb0cde2c6c10`.

## Previous deployment — one verified check mark, 2026-11-29

Both sites serve web source `a3874fe`. The live real build (socialhub.glowingkitty.com, Vercel
project `socialhub-staging`) was built with `scripts/staging.sh … build --build-arg
SOCIALHUB_APPLE_APP_IDS=… web` and uploaded prebuilt from that image's `/srv`; the staging web
container runs the same image. The fixture demo was built with `VITE_BACKEND_MODE=off` and
`VITE_SOCIALHUB_MEDIA=full` and uploaded with `--prebuilt --prod`. Verified profiles show one
check mark, the seal next to the name; the ✓ circle on the profile picture is gone (profile
header and share card). A browser check against both sites (phone and laptop) found no portrait
check and, on a demo-verified own profile, one badge in the name. The playwright suite at
`a3874fe` had the same 24 failures as its parent `ceff506` (pre-existing, unrelated):
`E2B playwright failed(1) a3874fe2aad5 13m23s`, `E2B playwright failed(1) ceff50623806 6m30s`.

## Previous deployment — GDPR: imprint, data export and account deletion, 2026-11-28

The [production fixture demo](https://socialhub-ui-demo.vercel.app/#people) serves web source
`c70aec5` from `dpl_HQC63SR4UwG2NqdGK8H42tRyy4By` (built with `VITE_BACKEND_MODE=off` and
`VITE_SOCIALHUB_MEDIA=full`, uploaded with `--prebuilt --prod`). The settings menu links the
Imprint, Terms, Privacy Policy and Community Guidelines and offers "Export my data" and
"Delete account". `tests/flows/privacy.spec.ts` (legal links, imprint data) passed against
production on phone and desktop: `E2B shell passed c70aec558fa7 0m42s`. The proof recording ran
export and delete against production.

The staging API and the live real build were **not** redeployed. The staging Vault token is
invalid (`scripts/staging-vault.sh status`), so `scripts/staging.sh` cannot read the secrets.
Staging still runs migrations up to 0010, without export/deletion endpoints. After the token
is reissued: `scripts/staging.sh <env> build server`, `migrate` (applies 0011-0016), `deploy`,
then rebuild the real web build.

## Previous deployment — one-axis viewer and "Around the world", 2026-11-27 (late)

Both sites serve web source `8de0501`. The fixtures demo is `dpl_2ETSR7WsApX6Z7J8ySkd4igXwPrz`; the
live real build was built as described in the entry below. Groups without a known location are titled
"Around the world". The fullscreen viewer moves between items up and down only, keeps hidden
controls hidden across items until a tap, and shows subtle translucent chevrons.
`tests/flows/viewer-one-axis.spec.ts` (8) passed against the fixtures demo on phone and desktop. On
the live real build, a sideways swipe kept the item, and the chevrons rendered with no border
and a blurred 0.28 disc.

## Previous deployment — widening circles, private messengers, idle bars, 2026-11-27

The [production fixture demo](https://socialhub-ui-demo.vercel.app/#people) serves web source
`b2f05df` from `dpl_4SWzBdQDcUoP2Yc7749oVbM3Q3pY`. It was built locally with
`VITE_BACKEND_MODE=off` and `VITE_SOCIALHUB_MEDIA=full` and uploaded with `--prebuilt --prod`.
The live real build (socialhub.glowingkitty.com, Vercel project `socialhub-staging`) serves the
same source. It was built from `infra/staging/Dockerfile` target `web` with
`SOCIALHUB_PUBLIC_API_URL=https://socialhub-api.glowingkitty.com/api`.

The staging Vault token was rejected (403), so `scripts/staging.sh` could not run. The API server
was not rebuilt: it still allows 4 KiB peer cards (the new build allows 8 KiB), which fits the
mutual-connection hints for up to roughly 150 connections. Rebuild the server once the token is
renewed.

Against production, `tests/flows/widening-circles.spec.ts` (14) and `tests/flows/bars-idle.spec.ts`
(5, 1 skipped) passed on phone and desktop. The live guest view shows the sample profiles only
under "Other people", and the bars return 2.5 s after scrolling stops.

## Previous deployment — Post actions, sharing and relative time, 2026-11-25

The [production fixture demo](https://socialhub-ui-demo.vercel.app/#posts)
serves web source `051c08d` from deployment `dpl_A2ieUha7RH8138Efk4X8wpPhSCmT`.
The static package was built with `VITE_BACKEND_MODE=off` and
`VITE_SOCIALHUB_MEDIA=full` and uploaded with `--prebuilt --prod`.
Vercel reported Ready status, zero remote builds and Basic fixed resources.
All 93 checked files matched production byte for byte.

Playwright passed eight post-action checks against production on phone and
desktop, including QR decoding, clipboard, fixture chat delivery, panel
centering and scroll limits, grid placement, and live timestamps on cards and
map pins. Four additional live checks covered photo publishing and the existing
own-post notification link. The E2B runner stopped before starting a sandbox.
Its configured provider returned no key.
`E2B playwright failed(1) b96836fba100 0m04s`

Phone and desktop screenshots, recordings and WebVTT captions are in
`frontend/test-results/discord-proof/posts-actions-release/`. The SwiftUI
parity states are listed in [Written but unrun](../../apple/README.md#written-but-unrun).

## Previous deployment — latest post and local attachments, 2026-11-25

The production fixtures demo serves web revision `8ac95629e460` through
`dpl_GWp8ricLwyAk2YEUmXv64GEpPeLt`. The static package was built with
`VITE_BACKEND_MODE=off` and `VITE_SOCIALHUB_MEDIA=full`, then uploaded with
`--prebuilt --prod`. Vercel reports Ready status, zero remote builds and
Basic fixed resources. All 91 checked files matched production byte for byte.

Posts shows one latest own card above discovery. Each composer leaves the user
on its screen after publishing. The own-profile list shows the full history,
its grid shows media thumbnails, and the fixture notification opens the original
post with comments visible. Photos are oriented, scaled and re-encoded without
EXIF or GPS. Videos retain their playable files and get a poster and duration.
New posts and their attachments are stored locally, and Reset demo data clears them.

- `E2B playwright passed 8ac95629e460 2m16s` covers 92 regression checks.
- `E2B playwright passed 8ac95629e460 1m22s` covers 16 media-off checks.
- `E2B motion passed 415efe550c4b 1m52s` covers 10 motion checks on the shipped web source.
- `E2B shell passed 8ac95629e460 1m00s` covers 14 Playwright checks against
  production. The two no-history cases run in the local E2B fixture suite.

The production smoke test checked routing, noindex headers, robots exclusion,
and seven sections at four viewport sizes. Phone and desktop screenshots,
recordings and captions are in `frontend/test-results/discord-proof/posts-composer-live-final/`.
The [handover note](posts-composer-handover.md) records the retained baseline.

## Previous deployment — Posts discovery and grid-only People, 2026-11-25

The [production fixture demo](https://socialhub-ui-demo.vercel.app/#posts)
served the web source at `6227e23110bf` from deployment `dpl_ATnqVvpQCTpVwjMiR67qoijukXTv`.
It was built with `VITE_BACKEND_MODE=off` and `VITE_SOCIALHUB_MEDIA=full` and
uploaded with `--prebuilt --prod`. Vercel reports Ready status, zero remote
builds and Basic fixed resources. All 91 checked static files matched the
package and returned the noindex header.

On production, publishing from Posts or the own profile opened the new post
in the profile at 390, 1440 and 1920 px. Reload, Back, the fixture comment
notification, reduced motion and the composer width were verified. The People
grid matched Posts tile geometry at nine widths from 390 to 2560 px, and the
map, search and accent-insensitive highlights passed on phone and desktop.
All 24 live map states passed across 1366, 1920 and 2560 px in both themes.
Routing and all seven screens passed the deployed smoke check from compact to
desktop. The recordings and screenshots are under
`frontend/test-results/discord-proof/posts-discovery-live/` and `people-grid-live/`.

- `E2B playwright passed 7f411a0a9f94 2m23s` covers 149 browser checks.
- `E2B playwright passed a666093aff9b 1m45s` covers 49 layout and map checks.
- `E2B playwright passed a666093aff9b 1m26s` covers 19 media-off checks.
- `E2B motion passed a666093aff9b 1m01s` covers five motion checks.
- `E2B playwright passed 6227e23110bf 1m17s` covers the four final phone discovery checks.

The wider regression checks preceded the final phone scroll clearance change.
See the [Apple parity review](../../apple/README.md#posts-and-people-parity-review)
for source comparisons and the native checks awaiting Marco’s Mac.

## Previous deployment — Posts reading column and gathering rows, 2026-11-24

The [production fixture demo](https://socialhub-ui-demo.vercel.app/#posts)
serves revision `9855c85b7c4c` from deployment `dpl_28UzifRsvkMEqow3zBodJe98RuvJ`.
It was built with `VITE_BACKEND_MODE=off` and `VITE_SOCIALHUB_MEDIA=full` and
uploaded with `--prebuilt --prod`. Vercel reports Ready status, zero remote
builds and Basic fixed resources. All 90 checked files matched the package and
returned the noindex header.

The main and profile Posts lists cap at 720 px. The grids and gathering cards
share the 1280 px cap. Events and Spaces return to two columns at 900 px, with
12 px between cards and between rows. Each top-level map spans the viewport.

Production Chromium verified the widths, equal card dimensions, the position
of an unpaired card and the corner controls at nine viewport sizes from 390 to
2560 px, including both sides of the 900 px breakpoint and iPad landscape.
The 220 ms width transition was checked in both directions at 900, 1200, 1512,
1920 and 2560 px, including the reduced-motion setting. All 24 wide-map checks
passed. Screenshots and phone and desktop recordings with captions are in
`frontend/test-results/discord-proof/feed-and-gatherings-full-hd/` and
`frontend/test-results/discord-proof/feed-and-gatherings-live/`.

- `E2B playwright passed 7fb05f675dce 1m35s` covers 65 layout and regression checks.
- `E2B playwright passed 7fb05f675dce 1m24s` covers 23 media-off checks.
- `E2B motion passed 9855c85b7c4c 0m59s` covers the list/grid transition on the main feed and the profile tab.

The revision after `7fb05f675dce` types the motion test listener. The app source
is identical across those two revisions. The [native UI tests and screenshot
comparisons](../../apple/README.md#written-but-unrun) await Marco's Mac.

## Previous deployment — Shared collection layout and wide maps, 2026-11-24

The [production fixture demo](https://socialhub-ui-demo.vercel.app/#posts)
serves revision `512c816496ad` from deployment `dpl_Awf8vToevhFDwKHjxnRB3Yv53rQs`.
It was built with `VITE_BACKEND_MODE=off` and `VITE_SOCIALHUB_MEDIA=full` and
uploaded with `--prebuilt --prod`. Vercel reports Ready status, zero remote
builds and Basic fixed resources. All 90 checked files, including the HTML and
robots file, matched the static package and returned the noindex header.

Posts, People, Events and Spaces use the same 1280 px content cap and 12 px
spacing. Posts and People share their grid geometry. Events and Spaces retain
horizontal cards and full-width maps. The maps apply the selected theme per
tile and remeasure when their container changes size.

Production Chromium verified collection geometry from 390 to 2560 px,
including the 1180 × 820 iPad landscape viewport. All four maps were checked
at 1366, 1920 and 2560 px in both themes, with the map open during theme changes
and resizing. Loaded tiles covered the left, center and right samples in each
theme. The 24 captures were visually reviewed. Map screenshots and phone and
desktop recordings with captions are in `frontend/test-results/discord-proof/`
under `shared-wide-maps-live/` and `shared-collections-live/`.

- `E2B playwright passed 512c816496ad 3m03s` covers 99 layout and regression checks.
- `E2B playwright passed 512c816496ad 1m20s` covers all four maps in both themes.
- `E2B playwright passed 512c816496ad 1m22s` covers 36 media-off checks.

The [native UI tests and screenshot comparisons](../../apple/README.md#written-but-unrun)
await Marco's Mac.

## Previous deployment — View controls, viewer focus and gathering search, 2026-11-24

The [production fixture demo](https://socialhub-ui-demo.vercel.app/#posts)
serves revision `d4bed4561795` from deployment `dpl_GAyuM8v1zH5JJH3wNNE1DKHC8tYL`.
It was built with `VITE_BACKEND_MODE=off` and `VITE_SOCIALHUB_MEDIA=full` and
uploaded with `--prebuilt --prod`. Vercel reports Ready status, zero remote
builds and Basic fixed resources. The live HTML, robots file and 88 app
assets matched the package and returned the noindex header.

Production Chromium verified the active map control, keyboard focus on
the viewer controls and pointer dismissal without a border on the opener.
It also verified Events and Spaces search from the keyboard through the
filtered cards, map and highlighted details. The post highlight passed
contrast checks in light and dark across all three palettes.
The phone and desktop recordings and captions are in
`frontend/test-results/discord-proof/controls-search-live/`.

- `E2B playwright passed d4bed4561795 1m42s` covers 62 browser checks.
- `E2B playwright passed d4bed4561795 1m26s` covers 26 media-off checks.

The [native UI tests and screenshot comparisons](../../apple/README.md#written-but-unrun)
await Marco's Mac.

## Deployment — Signal and Telegram link matching, 2026-11-24

The fix first shipped on the [production fixture demo](https://socialhub-ui-demo.vercel.app/#people)
as revision `fb7e9997514d` in deployment `dpl_BycFq24xog2D1kBfuz7XWtBJMVWG`.
The build used `VITE_BACKEND_MODE=off` and `VITE_SOCIALHUB_MEDIA=full` and was
uploaded with `--prebuilt --prod`. The production alias was Ready with zero
remote builds and Basic fixed resources. The 90 checked files matched the
prebuilt package and returned the noindex header.

Both import orders kept one contact with both messenger accounts. Re-importing
either file left the contact unchanged. Both profile icons appeared and the
Message button dispatched the Signal link.

Live phone and desktop verification started with 40 synthetic Signal contacts
in the local contact store and six valid photo blobs seeded in IndexedDB.
The offline Telegram import created eight contacts and added links to 16
existing contacts. The People grid showed a Telegram-only contact, and a
matched contact kept its photo and displayed both messenger icons. Separate
live checks verified Signal Unicode import and recovery of malformed saved
text and an unreadable photo. Recordings and captions are in
`frontend/test-results/discord-proof/mixed-import-current-live/` and
`frontend/test-results/discord-proof/mixed-signal-recovery-current-live/`.
Both-order and seeded verification also passed on the subsequent prebuilt
deployment, revision `b114642e8477`, deployment `dpl_4n9dqZr18Yf3Wt1TCk34mVX3tYDN`.

`E2B shell passed fb7e9997514d 1m28s` covers the Rust importer and 50 browser
checks. The Apple UI tests and comparisons await Marco's Mac.

## Previous deployment — demo shell, view controls, viewer and search, 2026-11-24

The [production fixture demo](https://socialhub-ui-demo.vercel.app/#posts)
serves revision `5c6f68ebb70a` from deployment `dpl_ErcZiQenVjeKut7t7ujXAr9ihjHq`.
The static package was built with `VITE_BACKEND_MODE=off` and
`VITE_SOCIALHUB_MEDIA=full` and uploaded with `--prebuilt --prod`.
Vercel reports Ready status, zero remote builds and Basic fixed resources.
The live HTML, robots file and 88 app assets matched the prebuilt package and
returned the noindex header.

Live Chromium checks covered corner positions at 900, 1180, 1200, 1366, 1512
and 2560 px, mouse edge reveal across hidden-state resizes to and from 390 px,
transparent edge backgrounds, view toggles, scoped search, matching map pins and
the borderless media viewer. The deployed smoke check passed at compact, phone,
tablet and desktop sizes. Signal and Telegram entry points remain available.
Phone and desktop recordings with captions are in
`frontend/test-results/discord-proof/demo-corrections-live/`.

- `E2B playwright passed 5c6f68ebb70a 2m18s` covers 89 browser checks.
- `E2B playwright passed 5c6f68ebb70a 1m09s` covers 24 media-off checks.
- `E2B motion passed 5c6f68ebb70a 1m41s` covers 10 motion checks.

See [Written but unrun](../../apple/README.md#written-but-unrun) for the Apple
test and screenshot comparison checklist.

## Previous deployment — Posts media grids and map recovery, 2026-11-24

The [production fixture demo](https://socialhub-ui-demo.vercel.app/#posts)
serves revision `b23b4e427777` from deployment `dpl_ECzK1MHipCH1S7MTxJhguu4vnzje`.
The local build used `VITE_BACKEND_MODE=off` and `VITE_SOCIALHUB_MEDIA=full`
and was uploaded with `--prebuilt --prod`. Vercel reports Ready status, the
production alias, zero remote builds, and Basic fixed resources. The live HTML,
robots file, and 88 app assets matched the prebuilt package and returned
the noindex header.

Live verification checked 2, 2, 3, and 3 columns at 390, 768, 1200, and 1512 px.
The 2560 px check kept three columns within the centered 1,100 px container.
The profile grid sized itself to its pane. Phone and desktop checks repeatedly
switched through the Posts grid, map and list and loaded OpenStreetMap tiles
and post markers on every visit. Recordings and captions are in
`frontend/test-results/discord-proof/media-grid-live/`.

`E2B playwright passed b23b4e427777 1m25s` covers 43 browser checks.
`E2B playwright passed b23b4e427777 0m59s` covers 15 media-off checks.
The iPhone, iPad and Mac comparisons and native UI tests are listed in
[Written but unrun](../../apple/README.md#written-but-unrun).

## Previous deployment — Offline Telegram contact import, 2026-11-24

The [production fixture demo](https://socialhub-ui-demo.vercel.app/#people)
serves revision `0dfe165ff274` from deployment `dpl_2hM6C7KM3W1noFh3hgNAAj46J6xu`.
The build used `VITE_BACKEND_MODE=off` and `VITE_SOCIALHUB_MEDIA=full` and was
uploaded with `--prebuilt --prod`. Vercel verified the Ready production alias,
zero remote builds and Basic fixed resources. All 97 checked HTML, robots and
app assets matched the prebuilt package and returned the noindex header.

Live phone and desktop Chromium checks imported synthetic Telegram and Signal
contacts while offline and observed zero HTTP requests during the import. A
Telegram link attached to an existing Signal contact, and a synthetic legacy
case with two saved contacts sharing a number recognized the existing
Telegram link. A separate live check imported an emoji name from a synthetic
Signal file and verified that People recovered malformed localStorage text
and an unreadable IndexedDB photo entry. Recordings and captions are in
`frontend/test-results/discord-proof/telegram-import-production/` and
`frontend/test-results/discord-proof/telegram-signal-recovery-production/`.

`E2B playwright passed 0dfe165ff274 1m31s` covers 16 browser checks.
`E2B shell passed 87d9c3b5e98c 1m10s` covers the Rust importer and CLI.
The Apple UI tests and screenshot comparisons await Marco's Mac.

## Previous deployment — Unicode contact recovery, 2026-11-24

The [production fixture demo](https://socialhub-ui-demo.vercel.app/#people)
serves revision `2f9839877034` from deployment `dpl_FJZGFxZ3WRTrhaE9eQ3CvEYmMcv2`.
The local fixture build used `VITE_BACKEND_MODE=off` and was uploaded with
`--prebuilt --prod`. The production alias was Ready with zero remote builds
and Basic fixed resources. The 73 checked HTML, robots, JavaScript, CSS and
WASM files matched the local package and returned the noindex header.

The previous build crashed when an avatar split a valid emoji into UTF-16
code units and passed a lone surrogate to URI encoding. The recovery build
uses grapheme-aware initials and repairs malformed saved contact text when
loading. Live phone and desktop Chromium checks seeded a synthetic invalid
contact name in localStorage and an invalid photo entry in IndexedDB. People
opened with the repaired contact and removed the corrupt photo entry. The
recordings and captions are in
`frontend/test-results/discord-proof/contact-unicode-recovery-live/`.

`E2B shell passed 2f9839877034 1m04s` (six Rust and ten browser checks, including
the large synthetic stream). The native recovery UI test and comparisons
await Marco's Mac.

## Previous deployment — Offline Signal contact import, 2026-11-24

The [production fixture demo](https://socialhub-ui-demo.vercel.app/#people)
serves revision `19736e3800b0` from deployment `dpl_4aazhPebNZw67ceRxac15kkAWSy7`.
The local build used `VITE_BACKEND_MODE=off` and `VITE_SOCIALHUB_MEDIA=full`,
then uploaded static output with `--prebuilt --prod`. Vercel reports Ready status,
the production alias, zero remote builds, and Basic fixed resources. The 72
published HTML, robots, JavaScript, CSS and standalone WASM files checked
against the local package were byte-identical and returned the noindex header.

Phone and desktop Chromium proof exercises the synthetic sample while the
browser is offline and verifies zero HTTP requests during import. Live desktop
smoke also imports a synthetic export folder via Settings and verifies that
reloading shows the contacts as already added. Evidence is in
`frontend/test-results/discord-proof/signal-import-live/` and
`.local/signal-import-review/`.

`E2B shell passed 19736e3800b0 1m36s` (five Rust tests and six browser checks).
The Apple UI tests and screenshot comparisons are written for Marco's Mac.

## Previous deployment — Full-width feeds and scroll controls, 2026-11-24

The [production fixture demo](https://socialhub-ui-demo.vercel.app/#posts) serves
`main` at `b5fd81df1fcc` from deployment `dpl_HAytDs3ZMnwXeFDqRxitaKGSK32V`.
The build used `VITE_BACKEND_MODE=off` and `VITE_SOCIALHUB_MEDIA=full`, and was
uploaded with `--prebuilt --prod`. The Vercel API confirmed Ready status, the
stable alias, zero remote builds, Basic/fixed resources and disabled elastic
concurrency. All 663 published files matched the local output byte for byte
and returned the noindex header. The alias root also matched local `index.html`.

Live Playwright smoke at 390×844 and 1440×900 verified full-width Posts cards,
the zero-comment footer, collapsing controls, restoring both bars, and the
profile grid controls. Desktop split panes keep shared navigation visible
while each pane's controls fold independently. At 820×1180, touch smoke
verified hide and restore in People, Posts, Events and Spaces, and tapped the
breadcrumb at the top of an Events detail while the bars were hidden.
Evidence is in `.local/vercel-setup/floating-options/` and
`frontend/test-results/discord-proof/floating-options-live/`.

`E2B playwright passed b5fd81df1fcc 1m12s` (34 passed, 6 skipped).

## Previous deployment — Posts, profiles, projects and media, 2026-11-24

[socialhub-ui-demo.vercel.app](https://socialhub-ui-demo.vercel.app/#posts) serves
the static fixture demo built from `main` at `b12bb700b3be`. Deployment
`dpl_5zkAA4DiGMKjxys8wPnAxdT5Bvby` is Ready in production and owns the stable alias.
The build used `VITE_BACKEND_MODE=off` and `VITE_SOCIALHUB_MEDIA=full`. The
account-free changes already in that revision are in Rust and documentation.
At build time, local `main` and `origin/main` both pointed to the UI batch commit.

The local Build Output API package was uploaded with `--prebuilt --prod`. The Vercel
API reports an empty remote build list, Basic/fixed resources and elastic concurrency
disabled. All 663 published files matched the local package byte for byte and returned
the noindex header. The stable alias root also matched the local `index.html`.

Live Playwright smoke at 390×844 and 1440×900 covered the Posts grid toggle, profile
Posts default grid, profile maps and Events, the full-screen image and video viewer,
and the project detail page and Follow action. The default feed showed 84 visible posts.
A browser-local fixture setup that grants visibility to all authors loaded and scrolled
through all 100 posts at both sizes without backend or shared-core requests. Evidence is
in `.local/vercel-setup/ui-batch/` and `frontend/test-results/discord-proof/live-ui-batch/`.

## Previous deployment — Add-contact flow, 2026-11-21

[socialhub-ui-demo.vercel.app](https://socialhub-ui-demo.vercel.app/#people) serves the
add-contact flow from Marco's wireframes: People → **+** opens the scanner (side by side
on larger viewports), with SocialHub search, platform-link detection, the contact form
(photo, linked platforms, name, place picker, home cities, phone) and the saved contact
view; saved contacts appear in the People city grids. Details, services and device
status are in the [add-contact report](../reports/add-contact-flow.md).

Deployment `dpl_J18UNyfAgL8hRFHXzXWcerSPGWCw` (promoted from a CI-green preview, commit 4418374) is `READY`, targets production and
owns the stable alias (prebuilt; no Vercel build VM). It adds the navigation rule (top bar
and sticky breadcrumb on details; full-screen Close/Back task mode for add contact),
the taller tab bar with a flush active pill, real OSM maps for Events/Spaces with a
full-screen expand, close-friend home addresses on the People map, shared always-mounted floating buttons (also in Chats), post
like/comment animations, post location precision and a Posts map. Smoke passed, 593/593
files byte-identical, 72/72 live Playwright checks passed. The previous deployment
`dpl_HLqRPWWVhxywNHWyFzyxZVYxQiBP` added the optional home address
on contacts and the People grid/map toggle (Leaflet, OSM tiles, clustered photo pins).
The previous deployment `dpl_5BR6aTR6ogrhRYWkreyRgLXW7mQM` added the transitions Marco asked for (profiles and the
add-contact flow slide in from the right with a 360 ms ease-in-out, the sheet follows the
finger, Save crossfades, the plus button fades/scales; reduced motion fades) on top of
the scan-screen fix from his iPhone test (camera fills the coloured top area; the screen
fits the viewport with `100dvh` and never scrolls). It was uploaded with `--prebuilt --prod` from the local build; `vercel
inspect` lists only the prebuilt output (no remote build). `deployment-smoke.mjs`
passed (routing, noindex headers, robots, all seven screens at 162/390/768/1512px).
49 deployed app files (HTML, JS, CSS, the QR decoder `.wasm` served as
`application/wasm`, robots.txt) are byte-identical to the local build. The motion, viewport-fit,
add-contact, camera, component-preview and community Playwright checks passed against
the live site (66/66). The app calls public OpenStreetMap services (Overpass, Photon,
OSM tiles) from the browser only after a user action; production needs self-hosted
equivalents.

Earlier the same day: `dpl_7deKL8TJURj5XN16XuXgyc9LGmhH` (scan-screen fix),
`dpl_3Un6iYFVL31xqvj6wR26XrpA6F7g` (first add-contact version, tested by Marco on iPhone) and the quick-add prototype (`dpl_8mnwqWDE6JeeGQ8LAyuzK6cUrX1e`,
also tested by Marco) preceded this one; both are superseded.

## Previous deployment: compact navigation and filters, 2026-10-24

[socialhub-ui-demo.vercel.app](https://socialhub-ui-demo.vercel.app/#people) serves
the verified React UI dummy with the 49px bottom navigation and bottom-left
filter overlay. People filters combine connections, interests and search, retain
selections when closed, and support reset and Escape. Other sections retain their
existing filtering options inside the overlay.

Deployment `dpl_4x5VmVQYKAi17sPj2dZWZ2cw3XXt` is `READY`, targets production and
owns the stable alias. The published frontend source SHA-256 is
`025eee0d91c853622f3272772d5d42d45e708d35e3de324a06ce7ddf4c548536`.
The deployed app, all JavaScript/CSS, robots file, proof metadata and four videos
with captions match the local build byte for byte (51 files).

All 10 deployed navigation/filter checks passed on phone and laptop. Additional
live People flows verified the 49px bar, overlay geometry, combined connection /
interest / name filtering, retained selections, reset and Escape at 390×844 and
1440×900, with no page errors or horizontal overflow. Phone/laptop screenshots
were visually reviewed. The [published recordings and captions](https://socialhub-ui-demo.vercel.app/proof/index.html)
retain their reviewed source fingerprint.

Deployment uploaded local static output with `--prebuilt --prod`. The Vercel API
confirms `builds: []`, Basic/fixed resources and disabled elastic concurrency.
No remote build or additional build resource was used. Sanitized API evidence is
in `.local/vercel-setup/filter-navigation-deployment.json`; combined
[live verification](../../frontend/test-results/filter-deployment/verification.json)
links the exact asset hashes, interactions and screenshots. The app remains a
browser-local UI dummy; production Rust integration is separate work.

The preceding React migration deployment's verification remains in
`frontend/test-results/react-deployment/verification.json`.

## Historical setup

The 2026-10-19/20 checks below describe the previous Svelte build. They remain
setup history; the current React verification is recorded above.


Created and deployed 2026-10-19 at
[socialhub-ui-demo.vercel.app](https://socialhub-ui-demo.vercel.app). This project
is separate from the existing apps. No existing project or team setting was
changed. Deployment uploads locally built static output; it does not use a
remote build VM, upgrade a plan, or purchase additional build resources.

Updated 2026-10-20 with the hash-based app, shared People/Posts circles, persistent
detail panes, appearance controls and three reviewed interaction recordings.
The deployed check passed all seven sections at 162, 390, 768 and 1512px widths,
including dark mode, noindex headers and robots exclusion. The stable alias's
proof manifest matches the verified local source. Vercel independently reports
`builds: []`, Basic/fixed resources and elastic concurrency disabled. Current
evidence is in `.local/vercel-setup/deployment.json` and
`frontend/test-results/deployment-smoke.json`.

| Setting | Verified value |
| --- | --- |
| Project | `socialhub-ui-demo` |
| Project ID | `prj_0yWfmvQLvqnaWMvT2E22d4FJraN8` |
| Scope slug | `marcos-projects-e740a395` |
| Scope ID | `team_yATqE2bYTE2vD5Oa9RD5e7c5` |
| Existing scope plan | Pro |
| Framework preset | None (`null`), static prebuilt output |
| `resourceConfig.buildMachineType` | `basic` |
| `resourceConfig.buildMachineSelection` | `fixed` |
| `resourceConfig.elasticConcurrencyEnabled` | `false` |
| Git integration | None (`link: null`) |
| Directory listing | `false` |
| Deployment method | Local build, static Build Output API, `--prebuilt --prod` |
| Remote deployment builds | Empty (`builds: []`), independently checked through API |

The authenticated user's legacy user record reports Hobby, but the available
team list exposes only the existing Pro scope. An explicit user-ID scope was
rejected with `403`; unscoped requests resolve to Pro. No separate usable Hobby
scope was available. The new project therefore uses the existing Pro scope.

The project was created with explicit Basic/fixed settings and on-demand
concurrency disabled, then patched and independently read back through
`GET /v9/projects/<id>?teamId=<scope-id>`. Sanitized preparation evidence is local
in `.local/vercel-setup/verified-project.json`; CLI linkage is local in
`frontend/.vercel/project.json`. Neither file contains credentials.

## Deployment method

Build locally and upload only static prebuilt output. Do not invoke a remote
build, source deployment, automatic Git deployment, Turbo machine, elastic build
selection, or on-demand build. Fixed Basic on Pro is **not a promise of free
remote builds**: the cost constraint is met by avoiding remote build compute.
Ordinary hosting uses the existing plan's allowance and limits.

From the repository root, after the static packaging script has generated
`frontend/.vercel/output/config.json` (Build Output API version 3) and
`frontend/.vercel/output/static/`:

```bash
VITE_BACKEND_MODE=off VITE_SOCIALHUB_MEDIA=full pnpm --dir frontend build
node frontend/scripts/package-vercel.mjs
vercel deploy --cwd frontend --prebuilt --prod --scope marcos-projects-e740a395 --yes
```

The project ID in the linkage file must still match the ID above. Keep the
explicit scope; do not relink to a similarly named or existing project. The
command updates this testing project's stable alias. It retains the noindex
configuration and prebuilt-only approach.
The installed CLI at preparation was `48.7.1`; REST API settings were used because
newer build-machine CLI flags are unavailable in that version.

## Indexing protection

Every static deployment includes `X-Robots-Tag: noindex, nofollow, noarchive`
across all routes in its Build Output API `config.json`, before filesystem
routing:

```json
{
  "version": 3,
  "routes": [
    {
      "src": "/(.*)",
      "headers": { "X-Robots-Tag": "noindex, nofollow, noarchive" },
      "continue": true
    },
    { "handle": "filesystem" }
  ]
}
```

Preserve the static Vite app fallback to `index.html` for nested routes. Also retain the
app's robots meta directive and `robots.txt` as defense in depth. Preview URLs
receive Vercel's own `noindex` header, but the explicit project output rule is
needed for any production alias. After deployment, `frontend/scripts/deployment-smoke.mjs`
checks live headers, robots exclusion and direct nested-route navigation; the
Vercel API is checked separately for an empty build list and Basic/fixed resource
settings. Sanitized API evidence is retained in `.local/vercel-setup/deployment.json`;
browser and HTTP evidence is in `frontend/test-results/deployment-smoke.json`.
Indexing directives are not access control.

## Official references

- [Create project API](https://vercel.com/docs/rest-api/projects/create-a-new-project) and [update project API](https://vercel.com/docs/rest-api/projects/update-an-existing-project): `resourceConfig` overrides; the current API schema supports `basic`, `fixed`, and disabled elastic concurrency.
- [Basic build machines announcement](https://vercel.com/changelog/basic-build-machines): Basic is available on Pro but remote build usage can be billed; this setup avoids remote builds entirely.
- [Prebuilt CLI deployment](https://vercel.com/docs/cli/deploy#prebuilt): upload `.vercel/output` without a Vercel build.
- [Build Output API configuration](https://vercel.com/docs/build-output-api/configuration): static output and route/header configuration.
- [Preview indexing behavior](https://vercel.com/kb/guide/are-vercel-preview-deployment-indexed-by-search-engines): Vercel's preview `X-Robots-Tag` behavior.
