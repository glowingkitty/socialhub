# SocialHub for iPhone, iPad (and later Mac)

SwiftUI app matching the web UI demo (`frontend/`). Rules for agents: [AGENTS.md](AGENTS.md).

## Try it
- **CI build**: every push touching `apple/` runs `.github/workflows/apple.yml`; the
  `ios-evidence` artifact holds the simulator screenshots, `screenshot-comparison` the
  native-vs-web side-by-sides.
- **On a Mac**: `brew install xcodegen && xcodegen generate --spec apple/project.yml`, open
  `apple/SocialHub.xcodeproj`, run scheme `SocialHub_iOS` on an iPhone 17 or iPad simulator.
  Set your team in `project.yml` (`DEVELOPMENT_TEAM`) for a device build.
- **TestFlight**: not set up yet (needs an App Store Connect app, bundle id and signing team).

## Verification status
| Area | Simulator (CI) | Real device |
| --- | --- | --- |
| Shell, navigation, palettes, dark mode | UI tests + screenshots | not yet |
