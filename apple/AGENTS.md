# SocialHub Apple app — working rules

Adapted from OpenMates `apple/AGENTS.md` and `apple/CLAUDE.md` (read 2026-11-22).

## What this is
Native SwiftUI app for iOS, iPadOS and macOS (target `SocialHub_macOS`, same sources) that
matches the web app in `frontend/` screen for screen and talks to the same API as the live web
build. The latest web deploy is the visual reference; only the allowed differences in root
`AGENTS.md` (camera QR, NFC, MapKit, haptics, …) may differ.

## Layout
- `project.yml` — XcodeGen spec (the `.xcodeproj` is generated, not committed).
- `SocialHubKit/` — Foundation-only Swift package: models, fixtures, grouping, contact-link
  parsing, the `SocialRepository` seam. Compiles on Linux too.
- `SocialHub/Sources/{App,Design,Shell,Features/<Feature>}` — SwiftUI app.
- `SocialHub/Resources/` — fonts (Lexend Deca, OFL), `Fixtures/demo.json`, asset catalog and
  media generated from the web app by `node frontend/scripts/export-apple-fixtures.mjs`
  (`mac-check.sh` fails when they are stale; `--check` also runs locally). Never edit generated files by hand.
- `SocialHubUITests/` — XCUITest flows and named screenshots.

## macOS
The macOS target shares every source and resource. Guard iOS-only APIs (UIKit, VisionKit,
Core NFC, `fullScreenCover`, `keyboardType`, `textInputAutocapitalization`, iOS text content
types) with `#if os(iOS)` / `#if canImport(UIKit)` and use the seams in
`Sources/Design/Platform.swift` (`coverPresentation`, `Pasteboard`, `PlatformImage`).

## Product UI rule
Custom SocialHub UI, not stock iOS controls. Avoid `List`, `Form`, `NavigationStack` chrome,
`.toolbar`, `.navigationTitle`, default `Menu`/`Picker`/`Toggle`, default button styling and
app-owned `.sheet`/`.alert`/`.contextMenu`. Use the primitives in `Sources/Design`
(`PressableStyle`, `UtilityCircle`, `IconView`, `GroupHeadingView`, `Breadcrumb`, theme tokens,
`Font.lexend`, `Motion`). OS UI is fine for OS-owned flows: camera/scanner, photo picker,
share sheet, permissions.

Before porting or changing a screen, inspect the rendered web state, not only the CSS:
`node frontend/scripts/apple-reference.mjs --base https://socialhub-ui-demo.vercel.app/`
writes screenshots and computed geometry/styles (add states to `STATES` as needed).

Every Swift product UI file lists its web counterpart files in its header comment.

## Data and core logic
Views read and write through `AppModel`, which uses a `SocialRepository`. Today that is
`LocalFixtureRepository` (web demo fixtures, local JSON). Sync, E2EE, auth, storage policy
and recovery belong in the shared Rust client core and arrive later through UniFFI as another
`SocialRepository`; never implement them in Swift.

## Motion and accessibility
Page transitions use `Motion.page` (ease-in-out 360 ms), section switches `Motion.section`
(300 ms, 28pt slide + fade). Respect `@Environment(\.reducedMotion)` (system Reduce Motion or
the `-SHReduceMotion` test argument): crossfade instead of moving. Every control has an
accessibility label; tests address controls by `accessibilityIdentifier`.

## Builds and tests (owner rule, 23 Nov 2026; tightened 28 Nov 2026)
Web/Apple parity is a hard rule (root `AGENTS.md` "Web and Apple parity: HARD RULE"): a web change
is not done until it is implemented here for iPhone, iPad and Mac and the remaining differences
are listed. Apple tests are not run on the Mac (owner rule, 28 Nov 2026); the Mac only builds,
archives and uploads to TestFlight, and nobody asks Marco about running or skipping tests.

No Apple build or test may run, or be attempted, on GitHub (macOS runners), E2B or any other cloud
service. Apple builds run only on Marco's Mac, for TestFlight, driven over SSH (Tailscale):

```sh
scripts/apple-remote-release.sh       # archive, sign, upload iOS + macOS, wait for processing (no tests)
```
(root `AGENTS.md` "Apple builds on Marco's Mac", `README.md` "TestFlight release"). The Mac side is
`scripts/apple-testflight.sh`, with the disk-space pre-flight cleanup and the Mac's Xcode lock.
The release agent handles all disk recovery over Tailscale. Never ask Marco to free space.
`--with-tests` / `--tests-only` (mac-check) are refused unless `SOCIALHUB_APPLE_MAC_TESTS=1`, which
is only for when Marco asks for a Mac test run in that chat.

A chat on the dev server therefore:
- writes the Apple code and its tests (XCTest/XCUITest, named screenshots matching the web states);
- compiles the Foundation-only kit locally while editing,
  `PATH=.tools/swift/usr/bin:$PATH swift build --package-path apple/SocialHubKit --build-path .local/swiftkit-build`;
- commits and pushes; lists new tests in `README.md` "Written but unrun" (they are not run on the
  Mac); makes a TestFlight build when Marco asks or the task calls for one;
- never claims an Apple test passed without a run, and never asks Marco whether to run tests;
- never dispatches Apple CI (`.github/workflows-disabled/apple.yml` is parked).

Physical-device checks (camera scanning, NFC, haptics) and TestFlight need the Mac with the
project's signing team; record what was verified on simulator vs device in `README.md`.
