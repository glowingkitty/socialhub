# Handover: posting crash, People cards, event suggestions, iPad device check (4 Dec 2026)

Continues the Codex chat ed8bcdb7 (Apple fixes). Everything is on `main`.

## Posting crash (TestFlight 202612041029, iPhone 13 Pro, iOS 27.2.1)

- Cause: `PostingBackground.begin()` submitted a `BGContinuedProcessingTaskRequest` named
  `dev.socialhub.app.posting.<UUID>`, but the launch handler had been registered at launch for the
  Info.plist wildcard `dev.socialhub.app.posting.*`, which matches no submitted identifier.
  `BGTaskScheduler.submit` then raised an Objective-C assertion (`_handleSubmissionWithoutRegistration`)
  that `try?` cannot catch: SIGABRT on every post on iOS 26+, with or without media.
- Fix `9281d29`: register the exact identifier right before submitting, submit only if the
  registration succeeded.
- Audit of the other media entry points, fixed in `54342fc`:
  - chat composer full-size decodes (memory), now downsampled off the main thread with byte caps;
  - `NSPhotoLibraryAddUsageDescription` added (share sheet "Save Image");
  - AVAssetWriter cancel race in video preparation;
  - macOS camera capture without an active connection;
  - NaN/infinite video sizes;
  - negative free slots in event item media.
  Post composer picker, profile picture/background, contact photos, group photos and stickers
  were already safe.
- TestFlight feedback and crash logs: `xcrun swift apple/scripts/asc-feedback.swift --bundle-id
  dev.socialhub.app` on the Mac (ASC_* env from `apple-remote.env`).

## People cards and event suggestions (web + Apple)

- `b3d4e5f`: every People card shows the large picture or initials at rest; pointer hover reveals
  the background (shared resolver kept). Cause: `03f98fb`/`3208cb2` excluded saved contacts.
- `b6fe21a`: the place picker suggests events only from 2 h before start to 2 h after end
  (3 h assumed without an end), labels "Event · now / starts in … / ended … ago", "Space · <kind>".
- Live on staging: bundle `index-WUw3BseH.js` (docs/ui/vercel-setup.md).

## TestFlight

- Build `202612041746` (0.2.0) at `4951143`, iOS/iPadOS and macOS, in beta testing.
- The first attempt failed with 9.6 GiB free after cleanup: a never-used duplicate iOS 26.5
  runtime (23F73, 7.9 GB) was kept next to the used 23F77. Removed under the Xcode lock;
  `7fd74e2` lets `mac-free-space.sh` remove older duplicate images of a required runtime itself.

## Staging test accounts (owner rule, 4 Dec 2026)

- Free open-beta slots yourself when needed, but only from clearly dead synthetic test/check
  accounts, never real users: `scripts/staging.sh <staging.env> erase-test-account [--dry-run]
  EMAIL` (`92877ea`; refuses anything but `socialhub-check-…`, `…socialhub-smoke-…` and
  example.test/.org/.com addresses; runs the full account erasure). Erased on 4 Dec:
  `socialhub-check-9772320d…@euploading.com` (automated check of 3 Dec, never used again).
- Permanent device-check account on staging: `ipad-device-check@example.org` (username
  `ipaddevicecheck`, private name "iPad device check", authenticator enrolled). Its password and
  TOTP setup key live only in `~/.config/socialhub/device-test-account.env` (mode 600) on the dev
  server; never commit or print them. Don't erase it as a "dead" account.

## Real-device check

- `apple/SocialHubUITests/PhysicalDevicePostUITests.swift` (off unless
  `TEST_RUNNER_SH_DEVICE_POST_CHECK=1`): log in with the account above, post a photo generated
  on the device to Met, check it renders, delete it.
- Run on Marco's cabled iPad (KittyPad, iPadOS 27.0.1) under the Mac's Xcode lock with a
  development-signed build of the same commit; see the result below.

### Status (19:50 CET)

- The development-signed build of `e5363ee` (app sources identical to TestFlight `202612041746`;
  `e5363ee` only adds generated Info.plists for the UI test bundles) builds and installs its test
  runner on the iPad. The first run stopped with "Timed out while enabling automation mode": the
  iPad needs Settings > Developer > Enable UI Automation (Marco was asked once). The Mac
  checkout is at `e5363ee` with the xcodegen-generated entitlements; the run script is a one-off
  over SSH under the Xcode lock (`xcodebuild test -only-testing:SocialHubUITests/PhysicalDevicePostUITests`
  with `TEST_RUNNER_SH_DEVICE_*` from the private env file).

### Status (20:00 CET): UI automation blocked by a stale runner

- Three runs (18:48, 18:51, 18:58 UTC) failed with "Timed out while enabling automation mode";
  the other project's runs failed the same way since 17:35 UTC, after its last good run
  (17:15–17:34 UTC). Device state is fine: paired, wired, tunnel connected, DDI services
  available, Developer Mode on, unlocked. Its `OpenMatesUITests-Runner` (Runner.app, pid 25722)
  is still running on the iPad and most likely holds the automation session. Terminating it with
  `xcrun devicectl device process terminate` was refused by this chat's permission check (another
  project's process), so it needs the owner's go or a swipe-up in the iPad's app switcher.
- To rerun: the one-off script under the Xcode lock (`xcodebuild test -only-testing:
  SocialHubUITests/PhysicalDevicePostUITests` at `e5363ee`, `TEST_RUNNER_SH_DEVICE_*` from
  `~/.config/socialhub/device-test-account.env`).

### Status (21:00 CET): the iPad's test daemon is stuck

- After Marco's go, killed on the iPad (standing rule: stale test processes): `OpenMatesUITests-Runner`
  25722 and Runner 25852; the old SocialHub instance 25413, Runners 26156/26157; the wedged
  `testmanagerd` 26052 and Runners 26177/26180.
- Every run since still cycles: about five "Timed out while enabling automation mode" attempts, then
  "The test runner hung before establishing connection" (xcodebuild cannot open a control session
  with the device's test daemon). The automation/authentication sheet (`LocalAuthenticationUIService`)
  has been up since 17:35 UTC. Pairing, tunnel, DDI services, Developer Mode, screen and signing
  are fine. A restart of the iPad (`xcrun devicectl device reboot`) was refused by this chat's
  permission check; it needs the owner's go or a restart on the iPad, then the same run script.
- Failed result bundles on the Mac (their session logs hold the test account's env) are deleted.

### Status (5 Dec, 01:15 CET): real-device check dropped, Simulator check passed

- Marco (5 Dec): the iPad was not hung; another run was most likely using it at the same time.
  Two new standing rules, now in `AGENTS.md` ("Apple builds on Marco's Mac") and `CLAUDE.md`:
  1. Apple checks run in the iOS/iPadOS **Simulator on the build Mac**, always first and for now
     only there; no real-device checks until Marco asks for one.
  2. A busy or locked device, simulator, Xcode lock or queue is not broken: check the queue and the
     lock, back off and retry later; never restart or reset it for that.
- The real-iPad check is dropped. The same check ran in the iPad Air 11-inch (M3) Simulator
  (iOS 26.5) on the build Mac under the Xcode lock, with the app at `e5363ee` (TestFlight
  `202612041746` sources) and staging (`SOCIALHUB_API_URL=https://socialhub-api.glowingkitty.com/api`):
  log in with the device-check account, post a generated photo to Met, the post and its photo
  render ("Post shared.", no crash), delete it, "Post deleted." and it is gone.
  `PhysicalDevicePostUITests` passed (2 tests, 0 failures, 57 s). `afd05e6` fixes the test
  itself: in the Simulator the `post-text-input` identifier also matched the field's zero-size
  container, so it now types into the text field.
- Run: one-off script over SSH under the lock (`xcodebuild build-for-testing` +
  `test-without-building` against the simulator UDID, `TEST_RUNNER_SH_DEVICE_*` from the private
  env file, `simctl io recordVideo`). Result bundles on the Mac are deleted (they hold the
  account env). Proof (screenshots and recording) went to Discord only.
