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

Use `BottomSheet` for direct creation flows and `OverlayBackdrop` for other app-owned overlays.
Give action rows an explicit glyph, including every option in long-press and other options menus.
Use the design-system icon set. Add a chooser only when the owner requests one.

Settings and option lists (owner, 23 Dec 2026): `SettingsSection`, `SettingsRow`,
`SettingsSwitchRow`, `SettingsChoiceRows`, `SettingsValueRow`, `SettingsSheetRow` and
`SettingsNotice` from `Sources/Design/SettingsRow.swift`, icons from `SettingsGlyph` (SocialHubKit,
the web's path strings). No checkbox-style rows, no paragraph under every switch, details on tap.
Rule and limits: `docs/specs/settings-design.md`. Look at your own screenshots before sending them.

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

## Builds and tests

Use `scripts/testflight-batch.sh request` for TestFlight releases. The build Mac also handles
expressly requested physical-device checks. Apple builds, unit tests and simulator/UI checks run
on GitHub through Tier 1 and the shared Tier 2 run. See
[CI pipeline](../docs/runbooks/ci-pipeline.md). Keep XCTest/XCUITest coverage alongside native
changes and record which exact revision and device were verified. Run web and Rust checks in E2B.
