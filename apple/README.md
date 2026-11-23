# SocialHub for iPhone, iPad and Mac

SwiftUI app matching the web UI demo (`frontend/`, deployed at the Vercel demo) screen for
screen, with native-only extras. Rules for agents: [AGENTS.md](AGENTS.md).

## Try it
- **Simulator (any Mac with Xcode 26)**: `brew install xcodegen && xcodegen generate --spec apple/project.yml`,
  open `apple/SocialHub.xcodeproj`, run scheme `SocialHub_iOS` on an iPhone 17 or iPad simulator,
  or `SocialHub_macOS` for the Mac app.
- **CI evidence**: every push touching `apple/` runs `.github/workflows/apple.yml`. Artifacts:
  `ios-evidence` (named simulator screenshots, UI-test screen recordings, build logs),
  `screenshot-comparison` (web | native | difference images and `summary.md`), `web-reference`.
- **TestFlight** (on the Mac, signed in to the Apple account in Xcode, App ID `dev.socialhub.app`
  with NFC Tag Reading enabled): `DEVELOPMENT_TEAM=<team id> apple/scripts/testflight.sh` pulls
  main, generates the project, archives with automatic signing (regenerating the profile),
  checks that the signed app and its profile carry the NFC entitlement, and uploads. Use
  `--no-upload` to check only. Real NFC reads an NDEF tag (sticker/card); iPhones cannot act
  as an NDEF tag for each other, so phone-to-phone exchange uses the QR code.

## What is in it
Shell (top bar, bottom bar, floating map/filter/add buttons, demo menu with appearance,
palettes, population and card style), People (grouped grid, portrait reveal cards, clustered
photo-pin map with house badges, filter panel), Posts (cards, like pop/burst + haptics,
comments, media viewer, composer, posts map), Events and Spaces (mini map, clustering,
map/list toggle, detail pages, add dialog), Chats (list, chat page, emoji/sticker panel,
animated send), unified profiles (Message, Follow/Invite, Met/Close menu, tabs, QR share
page, edit profile), add contact (scan screen, contact form, where-you-met picker, saved
contact page). Wide screens (iPad landscape, Mac) use the list + rounded detail pane layout.
Data: local fixtures exported from the web app through the `SocialRepository` seam
(`SocialHubKit`); the shared Rust core plugs in there later.

Native-only: QR scanning (VisionKit DataScanner, AVFoundation fallback, QR from a photo),
Core NFC tag reading (needs entitlement), MapKit maps, haptics, file-protected local storage.

## Verification status (2026-11-23)
| Area | Simulator (CI, iPhone 17 + iPad Air 11") | Mac | Real device |
| --- | --- | --- | --- |
| Shell, navigation, palettes, dark mode | UI tests + screenshots | builds | not yet |
| People, Posts, Events, Spaces, Chats, Profiles | UI tests + screenshots | builds | not yet |
| Add contact (search/link parsing, form, save) | UI tests; camera shows the no-camera state | builds | not yet |
| QR camera scanning, NFC, haptics | not testable on the simulator | n/a | **not yet verified** |
| Visual parity with web | report-only comparison: chats/profile 2–6%, people/posts 3–13%; maps differ (Apple Maps vs OSM tiles) | — | — |

## Pending web changes
Web UI changes not yet in the Apple app (AGENTS.md "Web and Apple parity"). Remove an entry when
the Apple change lands; a chat that hands work to an Apple chat adds it here.

- `75959ee` web connected to the shared Rust core via WASM: `frontend/src/lib/backend/`
  (AccountGate sign-in/sign-up screens, core worker, contact map). The Apple side needs the
  same core through UniFFI plus the matching account screens; owned by the backend/core chat.
