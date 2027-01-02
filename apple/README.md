# SocialHub for iPhone, iPad and Mac

SwiftUI app matching the web UI demo (`frontend/`, deployed at the Vercel demo) screen for
screen, with native-only extras. Rules for agents: [AGENTS.md](AGENTS.md).

## Protect people from threats (1 Jan 2027)

Web and Apple have the same states: Moderation status while frozen (`AccountFreezeView`, web
`AccountFreeze.tsx`; `moderation-status-frozen`), "This is wrong" with one review request, the
upgrade sheet for message requests
and "Threat of violence" in the report sheet. Legal versions `2027-01-01-draft`: everyone accepts
again once. No differences besides the local notification instead of the web push.
## Home (behind `-SHHome on`, off until web and Apple go live together)

Spec: `docs/specs/home.md`. Kit: `SocialHubKit/Home` (input, picks, words, switch); app: `Features/Home`; the
choosing is the shared `socialhub-home` crate through `sh_home`. Tests: `HomeTests`, `HomeUITests` (screenshots
`home`, `home-more`, `home-start`, `home-start-filtered`).

Differences from the web: the first visit opens with today's Apple introduction (`GuestIntro`) in place of the
web's new header, and "What stays private" opens the privacy policy, until Apple has the "Learn more" page
(defect, follow-up with that page). Allowed: a card's menu is the system's long-press menu, and the event
pictures show Apple's own map image credit in the same place.

## Learn more page: Apple pending (24 Dec 2026)

Owner (23 Dec 2026): the Learn more explainer (docs/specs/learn-more.md) ships on production web
first and on Apple with the next TestFlight build that fits. Pending web change: an Apple
`LearnMoreView` with the same sections and privacy sheets from
`frontend/src/lib/learn-more-topics.json` and the generated `L10n.LearnMore` / `L10n.FeaturePrivacy`
strings, opened from an info button in the top bar, the guest intro and Settings → About, and a
privacy sheet per section. Until then the Apple guest intro keeps its inline "Or learn more" text.

## Signed-out profile sheet

The top-right profile button opens the name and consent sheet. Continue creates a local
profile. The secondary Log in button opens the existing account dialog on its Log in tab.
Back keeps the name and consent draft. Both overlays blur the underlying view. Web uses a
dialog backdrop filter and Apple uses SwiftUI material, with the usual native safe-area
and keyboard behavior. Compare `guest-profile-choice` and `guest-profile-login` in the
web reference and the matching iPhone, iPad and Mac screenshots.

## Build and verification

Request TestFlight with `scripts/testflight-batch.sh request`. The build Mac signs,
archives and uploads iPhone, iPad and macOS builds. Use it for an explicitly needed
check on a connected device. Simulator and macOS app checks use the shared GitHub
queue once the repository is public:

    python3 ~/projects/openmates-dev-mcp/apple_ci_queue.py request socialhub

While private, continue with web/E2B tests. The hosted Apple workflow has build,
unit and full UI lanes. One runner covers iPhone, iPad, Watch and macOS. Report
verification against the source SHA and run link returned by the queue.

## TestFlight release (iOS + macOS)
Version 0.3.0 talks to the live API (`SocialHubAPIURL` in Info.plist, from build setting
`SOCIALHUB_API_URL`, default `https://socialhub-api.glowingkitty.com/api`; override with
`SOCIALHUB_API_URL=… scripts/apple-testflight.sh`). Both apps share bundle id `dev.socialhub.app`
and one App Store Connect app record. Build number = a plain count per marketing version (1, 2, 3 ...), restarting at 1 when
`MARKETING_VERSION` gets a new minor version (0.3.0 -> 0.4.0 for each bigger feature drop; iOS, Mac and
Watch share it). Builds up to 0.2.0 used the UTC timestamp (`yyyymmddHHMM`). The release script counts
on the dev host (`node scripts/testflight-notes.mjs next-build <version>`; state in
`~/.local/state/socialhub/testflight-notes/`), and a failed upload never reuses a number.

On 4 December 2026, App Store Connect made iOS and iPadOS build `202612040342` and macOS build
`202612040304` available to the internal Team group. Their archive sources are `9d5c668ebd91`
and `ee58343717fe`, respectively. The iOS archive includes the independent watchOS 26 app with
both `arm64` and `arm64_32`. App Store Connect recorded `usesNonExemptEncryption: false` on both
builds, and the TestFlight notes were set. The earlier macOS build `202612040002` omitted the
classification and still shows Missing Compliance.

**Normal way: from the dev server** (nobody needs to be at the Mac, it only has to be awake):
```sh
scripts/apple-remote-release.sh                  # iOS + macOS: archive, verify, upload, wait (no tests)
scripts/apple-remote-release.sh --no-upload      # everything up to the verified signed archives
scripts/apple-remote-release.sh --ios-only       # or --macos-only
scripts/apple-remote-release.sh --no-wait        # don't poll App Store Connect afterwards
```
Tests are skipped by default (owner rule, 28 Nov 2026; `--skip-tests` is accepted and changes
nothing). `--with-tests` and `--tests-only [--only-testing …]` are always refused: the build Mac runs no tests
or simulator checks (shared rule "Where things run", 23 Dec 2026); Apple tests run through the
GitHub queue. New Apple tests are listed in "Written but unrun" below.
It reads `~/.config/socialhub/apple-remote.env` on the dev server (mode 600, never committed, values
never printed; `--config FILE` or `SOCIALHUB_APPLE_REMOTE_ENV` for another file):
`SSH_TARGET`, `MAC_REPO` (checkout on the Mac), `DEVELOPMENT_TEAM`, `ASC_KEY_ID`, `ASC_ISSUER_ID`,
`ASC_KEY_PATH` (the `.p8` on the Mac), `SOCIALHUB_BUILD_KEYCHAIN`, `SOCIALHUB_BUILD_KEYCHAIN_PASSWORD_FILE`
(a file on the Mac), `SOCIALHUB_MAC_XCODE_LOCK` (the Mac's shared Xcode lock); optional
`DEVELOPER_DIR`, `SOCIALHUB_API_URL`, `DESERT_ANT_API_KEY` (optional and not required, Marco 5 Dec 2026:
Voz runs without it; when set it is baked into Info.plist and redacted from the logs). Then it:
1. refuses unless local `HEAD` is on `origin/main` (push first), and checks the Mac answers over
   SSH ("offline or asleep": wake the Mac, check Tailscale);
2. moves the Mac checkout to exactly that commit (`git checkout --detach`); local Mac commits or
   changes are first saved on a branch `backup/<UTC time>`;
3. runs `scripts/apple-testflight.sh` on the Mac and tees everything into
   `.local/apple-release/<build>.log` on the dev server;
4. polls App Store Connect every 60 s (up to 45 min, `--wait-minutes N`) until the builds are
   `VALID` or `INVALID`, sets "What to Test" from `apple/TESTFLIGHT_NOTES.md` and prints version,
   build and state (and whether export compliance still needs an answer).

**On the Mac** (`scripts/apple-testflight.sh`, also the manual fallback in a Terminal on the Mac):
```sh
DEVELOPMENT_TEAM=<team> ASC_KEY_ID=<id> ASC_ISSUER_ID=<issuer> ASC_KEY_PATH=~/<key>.p8 \
  scripts/apple-testflight.sh [--ios-only|--macos-only] [--no-upload] [--with-tests]
```
Without the `ASC_*` variables it uses the account signed in to Xcode (GUI session only). It takes the
Mac's Xcode lock first (`SOCIALHUB_MAC_XCODE_LOCK`, default `/tmp/apple-xcode.lock`; flock via
`lockf`, "waiting for the Xcode lock" while another Xcode job runs; the Mac has 8 GB, so never two at
once), then each step stops the release on failure and prints `FAILED in step: …`, the log path and
a plain-language hint:
1. prerequisites: macOS, Xcode (`DEVELOPER_DIR`, default `/Applications/Xcode.app`, because
   `xcode-select` may point at the CommandLineTools), Xcode license and first-launch state,
   xcodegen (pinned 2.46.0, downloaded with checksum into `~/.local` when missing), rustup/cargo,
   `DEVELOPMENT_TEAM`, API key file readable, clean tree;
2. `git pull --ff-only` (skipped for the detached checkout of a remote release), version from
   `MARKETING_VERSION`;
3. Rust XCFrameworks (`apple/scripts/build-core.sh`, `apple/scripts/build-signal-import.sh`) and
   `xcodegen generate`;
4. `apple/scripts/mac-check.sh --skip-rust` (kit tests, fixtures, web reference, iPhone + iPad UI
   tests, walkthrough, macOS build and UI tests, screenshot comparison) only with `--with-tests`;
5. unlocks `SOCIALHUB_BUILD_KEYCHAIN` with the password file (`set-keychain-settings -lut 21600`,
   `set-key-partition-list` for `apple-tool:,apple:,codesign:`), required over SSH;
6. archives `SocialHub_iOS` and `SocialHub_macOS` (Release, automatic signing,
   `-allowProvisioningUpdates`, `CURRENT_PROJECT_VERSION=<build>`);
7. verifies the signed apps. iOS: NFC `TAG` entitlement in the app and its provisioning profile;
   Info.plist has NFC, camera, photo library and location usage strings, `SocialHubAPIURL` (https),
   the expected version/build and `ITSAppUsesNonExemptEncryption`. macOS: sandbox,
   `network.client`, `device.camera`, user-selected files entitlements, camera/photos/location
   strings, `SocialHubAPIURL`;
8. exports with method `app-store-connect`, destination `upload` (API key or Xcode account), and
   prints what was uploaded (version, build, commit).

Logs: `apple/build/testflight-<build>/` on the Mac (`rust-core.log`, `mac-check.log`,
`archive-SocialHub-iOS.log`, `export-SocialHub-macOS.log`, …, redacted), and the dev-server copy in
`.local/apple-release/<build>.log`. Hints cover: Xcode license/first launch, locked keychain or wrong
password, missing certificate, provisioning/capability (App ID not registered, NFC not enabled),
rejected API key or account, missing App Store Connect app record, reused build number.

Build status by hand (on the Mac, API key in the environment):
`xcrun swift apple/scripts/asc-build-status.swift --bundle-id dev.socialhub.app --build <build> [--whats-new apple/TESTFLIGHT_NOTES.md]`
prints one JSON line per platform (`processingState`, `betaState`).

**One-time setup** (the Mac has the tools, keychain and key since Nov 2026; check the portal and App Store Connect items before the first 0.2.0 upload):
- Xcode 26 in `/Applications`, opened once (license + components); rustup with targets `aarch64-apple-ios aarch64-apple-ios-sim x86_64-apple-ios
  aarch64-apple-darwin x86_64-apple-darwin` (the build scripts add them); Node 24 for `mac-check.sh`.
- A build keychain with the signing identities, in the user search list, and its password in a file
  readable only by the Mac user.
- App Store Connect API key (Users and Access > Integrations > Team Keys), role **Admin** (automatic
  signing with `-allowProvisioningUpdates` creates certificates and profiles, which needs Admin or
  access to Certificates, Identifiers & Profiles), `.p8` stored on the Mac only.
- Developer portal: App ID `dev.socialhub.app` with NFC Tag Reading; it serves iOS and macOS.
- App Store Connect: the app record for `dev.socialhub.app` with **both** the iOS and the macOS
  platform (Apps > SocialHub > "+" next to the platforms, add macOS), or the macOS upload is
  rejected for lack of an app record.

**After the upload** (App Store Connect > Apps > SocialHub > TestFlight):
- Builds show up after processing (10-30 min). If a build says **Missing Compliance**, answer the
  export compliance questions (see below).
- Add the build to a testers group (internal testers right away; external groups need a short
  Beta App Review for the first build of a version) and invite testers.
- "What to Test": set by the remote script with the API key; otherwise paste the text between the
  markers in `apple/TESTFLIGHT_NOTES.md` (max 4000 characters). The text is generated by
  `scripts/testflight-notes.mjs` from `apple/TESTFLIGHT_PENDING.md` (one short sentence per user-visible
  change, added by the chat that makes it): "New in this build" lists only what changed since the
  previous uploaded build, grouped New / Fixed, and "Worth testing" lists up to 5 features from the last
  14 days. Entries are consumed once App Store Connect has the text; nothing user-facing gives "Small
  fixes and improvements". Tests: `scripts/tests/testflight-notes.test.mjs`.
- Mac testers install the TestFlight app from the Mac App Store and get the macOS build there.

### Export compliance
The app implements standard, published encryption algorithms in its bundled Rust core (HPKE with
X25519, ChaCha20-Poly1305, Ed25519, MLS) for end-to-end encrypted user data, in addition to Apple's
HTTPS. Apple's guidance (developer.apple.com "Complying with encryption export regulations" and App
Store Connect Help "Export compliance documentation for encryption", read 27 Nov 2026): set
`ITSAppUsesNonExemptEncryption` to NO only when the app uses no encryption or only encryption exempt
from documentation (typically the OS's own, e.g. HTTPS via URLSession); an app that "uses an industry
standard algorithm, not provided within the Apple operating system" must upload a French encryption
declaration when it is distributed on the App Store in France. Nothing is proprietary, so no CCATS is
needed (US: mass-market encryption, Category 5 Part 2, 5D992.c).

The iOS/iPadOS, macOS and watchOS plists share the TestFlight export declaration in
`apple/project.yml`. It is `NO` for the current classification of published standard
algorithms with France excluded. The release verifies the key in all three signed apps.
App Store Connect manages the distribution territories. For French App Store distribution,
upload the requested declaration and record the approved `ITSEncryptionExportComplianceCode`.

## Share Extension

The iPhone, iPad and Mac share sheet accepts web pages, text and files. It previews PDFs
and photos, shows file sizes, and sends independently to the selected chats. A file suppresses
the sharing app's URL. The sheet offers a compact post composer and, for web pages, an event
form with MapKit place search. The system extension omits the microphone.

The extension seals the queued share in the App Group and stages encrypted background uploads
when file preparation fits in the extension. The app finishes delivery through the shared Rust
core. Its chat journal remains the only writer of MLS state. See the [share extension
specification](../docs/specs/share-extension.md) for transfer, retry and sign-out behavior.

The browser uses the same recipient selection and PDF preview. Browser CORS limits cross-site event
and link previews. Apple uses MapKit and OS date controls, and iOS offers direct-share suggestions.
The browser's microphone is available when supported. The Apple system extension suppresses it
because recording could not start reliably there.

## Widgets (14 Dec 2026)

Recent chats, Posts from people you've met and Your next events (`SocialHubWidgets`,
`SocialHubWidgets_macOS`; docs/specs/widgets.md) in small, medium and large, plus Lock Screen
accessories on iPhone and iPad (unread count; next event). StandBy shows the small ones.

- Data: the app seals a small record (names, pictures, unread counts, post excerpts and thumbnails,
  event times) into the App Group with the widget key from the shared Keychain group
  (`AppModel+Widgets.swift`, `Core/WidgetKeychain.swift`, kit `Widgets.swift`). iOS reuses
  `group.dev.socialhub.app.notifications`; macOS the team-prefixed `<TEAM>.dev.socialhub.share`.
  New App ID `dev.socialhub.app.widgets` (automatic signing).
- Message previews are off by default (Settings → Privacy → "Show message previews in widgets").
  Personal content is `privacySensitive`, so the locked Lock Screen and StandBy redact it. App lock
  on: nothing personal. Sign-out removes the record and key.
- Call is `WidgetCallIntent` (opens the app, `ContactActions` → the normal call, CallKit on iPhone
  and iPad); Message and taps are `socialhub://widget/…` links.
- Refresh: on change from the app (only changed kinds), from the Notification Service Extension on a
  new message (iOS), hourly, and for events at each lead, start and end with Smart Stack relevance.
- Tests: kit `WidgetsTests`; UI `WidgetLinksUITests`. The widgets themselves: Simulator Home Screen
  and Lock Screen screenshots, and a device check on the build Mac.
- Parity: native-only (no web widgets); the preview setting exists only in the Apple apps.

## Check-ins (19 Dec 2026)

"I'm here" at events and saved spaces (docs/specs/check-ins.md; web `PeopleCheckins.tsx`).
Kit `Checkins.swift` mirrors `frontend/src/lib/checkins.ts`; `LiveCheckins.swift` calls the core ops
(`event_checkin`, `event_checkout`, `event_checkin_own`, `event_checkins`, `space_checkin`,
`space_checkout`, `space_checkin_own`, `checkin_settings`, `checkin_settings_set`, `checkins_end_all`)
and reads `space_checkins` from the peer card sync into `LiveSession.peerSpaceCheckins`. App code:
`Features/Checkins/` (state and actions, People banner, check-in sheet, "At 40C3 now", Settings →
Privacy → Check-ins, Live Activity, geofences, check-in notifications).

- People, very top (above the location line): the banner (event on now, or near a saved space) with
  Not now (hidden for today) and Check in; the sheet with venue/time, who sees it and "I'm here"; the
  first space check-in asks who to tell (Nobody preselected) with an off-by-default notification.
  "At <event> now": own row ("You're checked in until 14:00", I left), people met first then by shared
  interests, "Nobody else…", "N more people without a public profile". "At <space> now": own space
  check-in and people you've met checked in at spaces you saved. Refreshes every 60 s.
- iPhone Live Activity (`CheckinAttributes`, `CheckInIntent`/`NotNowCheckinIntent`/`LeftCheckinIntent`,
  `OpenURLIntent`, `CheckinActivity`; updated 20 Dec 2026) for a joined or Interested event, from
  2 hours before the start (`Checkins.liveActivityLead`) until the event's end. It shows the title,
  the space (`Checkins.livePlace`: the reminder rules, public events with a visible address only),
  "14:00–18:00", "Starts at 14:00" and a countdown to the start; from start − 15 min (what the server
  accepts) it turns into "on now" with **I'm here** by its stale date. **Navigate**
  (`Checkins.liveNavigate`, `Button(intent: OpenURLIntent(url))`) opens the default maps app
  (Settings → Appearance; Google Maps app when `canOpenURL(comgooglemaps://)`, else Google's web
  directions; Apple Maps `maps://?daddr=`); **Not now** is a small xmark (accessibility label "Not
  now"). Tapping it (Lock Screen and Dynamic Island) opens the event (`WidgetLink.event`, handled in
  `SocialHubApp.onOpenURL`). Compact Dynamic Island: pin plus countdown / "I'm here" / checkmark.
  No title, place or Navigate with app lock on; a changed title or place replaces the activity
  (foreground). Started only in the foreground (app launch, becoming active, the 30 s reminder tick
  and the People refresh): opened at any time from 2 h before until the end, it starts at once.
  ActivityKit keeps one at most 8 h, so for a longer event a fresh one replaces it 10 min before
  its planned end while the app is in the foreground, and the next opening after it expired starts
  a fresh one (`Checkins.startedKey`, `mayStartLiveActivity`, `needsRenewal`); a swiped away one
  doesn't return before its planned end, Not now hides it for the day. Ends at the event's end, on
  I left / Not now, sign-out and account switch. Space activities are unchanged (no Navigate).
  **Remaining limit:** no push-to-start, so an app that isn't opened gets no activity; the 1-hour
  reminder notification is the fallback.
- Event reminders (`EventReminders`, kit `Joined.reminders`, 20 Dec 2026): title "In 1 hour · xHain"
  / "Today 14:00 · xHain", body "Dream network · 14:00–18:00" / "Dream network" (interested: "If you
  want to go: …"), and a picture (UNNotificationAttachment, JPEG at most 300 px, a fresh protected
  temp file `event-reminder-*` per request, which the system moves): the event's cover (post media
  store), demo asset or live picture, else its or its space's first photo (public download), else
  the space's picture. None with app lock on or in media-off mode; cached in memory per event id
  and rescheduled only when the plan or the picture changes. Watch shows the mirrored iPhone
  notification (the Watch schedules no event reminders of its own).
- Default maps app (Settings → Appearance, `MapsAppSettingView`, kit `MapsApp`, sealed private
  settings key `socialhub-maps-app` like the web): Google Maps (default) or Apple Maps with their
  icons and the hint. The Navigate sheet lists the default first, with the map icons; the Live
  Activity's Navigate opens it directly.
- Geofences (`CheckinRegions`): only with "Suggest check-ins near saved spaces" on (asks for Always
  location then), the 20 saved spaces nearest the last position, 150 m; entry in the foreground: the
  banner and a space Live Activity; in the background: a local notification with I'm here / Not now;
  exit ends a space check-in there. The position never leaves the device.
- Space check-in notifications: background push `space_checkin` with a sealed preview, opened with
  this device's notification key; a local notification only if that space is saved here, not muted,
  check-ins on and not expired (`CheckinNotices`).
- Account switch: `AppModel.endCheckinsForAccountSwitch()` ends both check-ins with the outgoing
  account, its Live Activities and geofences; the multi-account work registers it in its leave hook
  (not wired yet: there is no Apple account-switch hook).
- Parity (allowed native-only): Live Activity, geofence region monitoring, local notifications for
  space check-ins (web shows space check-ins only in People, no push). Web compares the position only
  when the page opens with location already allowed.
- Kit tests `CheckinsTests` (11) pass on Linux (Swift 6.2, in E2B). Written but unrun: none of the app
  views or controllers have UI tests yet; the app target was not compiled in this task.

## Where did you meet? default (20 Dec 2026)

Smart default and SocialHub-first picker (docs/specs/met-default.md; web `met-default.ts`,
`met-context.ts`). Nothing in this section was compiled or run: there is no Swift toolchain on the
dev host and Apple tests do not run on the Mac (owner rule, 28 Nov 2026).

- Kit `MetDefault.swift` mirrors `frontend/src/lib/met-default.ts` 1:1: `defaultPlace` (checked in,
  then joined event on now, then the scanned code's event or space, then a saved space within 150 m,
  else nil), `eventPlace`/`spacePlace`, `encodeHint`/`parseHint` (`e.<id>` / `s.<id>`),
  `hintForOwnCode` (public events and any space only; the position never decides it), `link`
  (an OSM place that is a listed space by name within 30 m gets its `spaceId`), `target`,
  `rankEntries` (SocialHub entries for the picker) and `dropMapDuplicates`. Reuses `Checkins`,
  `Gatherings`, `PrivateProfile.gatheringLabel/samePlace`. No `dummy` flag exists in the Swift
  models, so the web's dummy checks have no counterpart.
- `MeetingPlace` has `eventId` next to `spaceId`; `LiveContactMap` writes and reads `space_id` /
  `event_id` of the core `met` place. `ConnectionQR.Code.met` carries the `m` fragment field; the QR
  text builders take `met:` and `picked:` (`p=1`). `LiveSession.connectionMet` (set by the share screen
  from `AppModel.ownCodeMet`) puts the hint into your own code each time it rotates.
- "You're meeting here" on the code screen is a button (`ShareLook.meeting`, `MetSheet(own:)`): the choice
  is a sealed `MetDefault.OwnPick` (`OwnMeeting`). `LiveSession.sharePickedPlaces` sends it to people who
  scanned in that time. Parity: the small card shows the catalogue's map or photo with its credit as a
  third line; the web card shows the drawing of the type there, without a credit.
- App: `Features/Common/AppModel+MetDefault.swift` (default place, link, target, open event/space).
  Picker (`PlacePicker.socialHub`): section "On SocialHub" (icon heading, kit ranking, local filter as
  you type) above "Other places" (map results without the listed spaces). New contact form and the
  after-scan "Where did you meet?" sheet pre-fill the default (location only if already allowed,
  never prompted, never sent); it can be changed or removed. Saving links the place
  (`saveContact`, `savePlace`). "Met at X" in the profile header, "We met here" and the chat start
  card open the event or space page when it resolves.
- Strings: `places.onSocialHub`, `places.otherPlaces`, `places.metOpen` come from the web messages
  through `frontend/scripts/i18n.mjs` (generated files).
- Parity: no differences besides the platform-owned ones. The old nearest-event/space suggestion in
  the contact form's picker is replaced by the SocialHub section (the post picker keeps it). Without a
  position the picker lists SocialHub entries only after you type; with a position it lists the ones
  within 2 km first.

## Written but unrun

- Space page tabs and the one share sheet (20 Dec 2026): kit `ShortLinksTests` (code rules 3 to 15
  characters of `a-z 0-9 -`, `/s/<code>` building and parsing, long private-post tokens are not codes,
  create/resolve answers, deterministic demo codes, profile short-link ids, fixture backend, and the
  on-device "People met here" filter: only this space or its events, met people and saved contacts,
  newest first). UI tests `SpaceShareUITests` (tab order About, Events, Communities, People met here;
  Request removal last in About; Create event here opens the composer with the space chosen;
  explainers; space and event share sheets with the short link, QR and chats) plus the changed
  `CatalogRemovalUITests`, `PostSharingUITests` and `ChatInfoUITests`. Screenshots (web states of the
  same names to be added to `frontend/scripts/apple-reference.mjs`): `space-about-removal-link`,
  `space-events-explainer`, `space-communities-explainer`, `space-people-met`,
  `space-people-met-empty`, `share-sheet-space`, `share-sheet-event`, `share-sheet-profile` (in `ChatInfoUITests.testProfileShareGivesThePublicLinkAndQRCode`). Not run.
  Files: `Features/Common/ShareSheet.swift` (the one sheet; replaces the per-type panels in
  `PostShare.swift` and `ProfileShareSheet.swift`, Repost/Quote stay for posts), `SpaceDetailScreen.swift`,
  kit `ShortLinks.swift`, `PeopleMetHere.swift`; strings are the generated `L10n.Spaces.*` / `L10n.Sharing.*`.
  Needs from the core: operation `short_link_create {kind, id}` -> `{code}` (POST /short-links);
  the public lookup (GET /short-links/{code}) is a plain request from the app. Watch: `WatchShareView`
  shows the short link and QR for public posts, events and spaces (long link when it cannot be made).
  Parity: no differences except the platform ones (system share sheet via `ShareLink`); the sheet title
  carries its glyph as on the web; four tabs use `fitTabs` like the web (they fit when the labels
  fit, otherwise the bar scrolls to the selected tab).

- Where did you meet? default (20 Dec 2026): kit `MetDefaultTests` (default order, hint and code
  fragment, public-only hint, linking, target, core `met` ids, picker ranking and search, map
  duplicates). Not run. The picker section, form/sheet pre-fill and the open-event/space links are
  uncompiled and untested; no UI test or screenshot yet (`place-socialhub`, `profile-meeting-open`).
- Fresh faces on People and the one-time filter tip (19 Dec 2026, docs/specs/people-location.md
  "Fresh faces"): `PeopleDiscoveryTests` (9 cases, run on Linux with the kit: mix, sinking, stable
  visit, bounded log, tip trigger). App side (`PeopleDiscoveryStore`, `PeopleFilterTipView`, the
  filter button's tip overlay) only syntax-checked here, built by the TestFlight build. Parity: no
  differences except the platform-owned ones (the tip sits beside the filter button on both; the sealed
  file replaces IndexedDB). Not covered: a UI test of the tip (needs three visits).
- Routine photo questions (19 Dec 2026): `PhotoQuestionsTests` (quiet hours 21:00–08:00, the shared
  catch-up cap, daytime slot, words, offered list, notification actions) and the `sheet` and
  three-answer cases in `PhotoConfirmationUITests` (screenshot `photo-question-sheet`, web
  `/dev/preview/PhotoQuestionSheet`). Parity: Apple books a local notification (no photo in it:
  the system would keep a clear copy; the sheet shows it) and Yes / No / Not sure actions; the web shows the same question as a card in Chats
  (allowed difference 3, local notifications).
- Check-ins (19 Dec 2026, docs/specs/check-ins.md): `CheckinsTests` (window, parent, banner, defaults,
  decoding, saved-space filter, here ordering, Live Activity timing, regions, push notice) pass on
  Linux; the app views, Live Activity, geofences and push handling are uncompiled and untested.
- Event Live Activity, reminder layout and picture, default maps app (20 Dec 2026): kit
  `CheckinsTests` (2-hour lead boundaries, "I'm here" from 15 min before, Interested, a fresh
  activity after the 8-hour limit but not after Not now, `needsRenewal`, place/Navigate rules),
  `JoinedTests` (title "In 1 hour · Hall" / "Today 18:00 · Hall", body "a · 18:00–21:00" / "a",
  interested "If you want to go: a", no place "In 1 hour", app lock), `MapsAppTests` (default,
  stored key, order, Live Activity link per app), `WidgetsTests` (event link round trip). Not run.
  Uncompiled and untested: the widget views, `CheckinActivity` renewal, the reminder attachment and
  `MapsAppSettingView`; no UI test or screenshot yet (`settings-maps-app`, `navigate-sheet`). Parity:
  the Live Activity and its Navigate are iPhone-only (native-only Live Activity); the Default maps
  app setting shows on every Apple device (web: only on Apple browsers); the reminder picture is a
  notification attachment (web: the notification icon/image).

- Sync fixes (18 Dec 2026, docs/specs/sync-architecture.md): `PublicDirectoryTests` (in-place refresh
  merge, other city keeps the old list, split cache files, remembered own city), `LiveSessionTests`
  (`poll` retries a chat whose read failed), `OfflineCacheTests` (an unreadable cached page throws, never
  an empty page). Not tested: the opening scroll retry and reply-clears-unread in `ChatScreen`.
- Birthdays (18 Dec 2026, docs/specs/birthdays.md): `BirthdaysTests` (rules, horizon, 29 Feb → 28 Feb, reminder ids, lease, catch-up occasions), `OwnBirthdayUITests` (About me Birthday group, reminders switch; screenshots `own-birthday`, `birthday-reminders-setting`). Differences from the web: local notifications and the Contacts-card birthday read are native-only; web has no reminder. Not built yet: the optional “Birthday today” hint in People and Chats.
- Interested and who sees it (19 Dec 2026, docs/specs/events-projects.md): `EventMarksTests`
  (ordering, softer reminder, tentative/free calendar file, people met). Allowed differences from the
  web: the system calendar editor with *free/busy* and entry update by identifier (web: `.ics`, one
  UID, higher sequence), local notifications. The "Options" button is gone on both: a quiet "Request
  removal" link opens the form.
- Join and Leave, reminders and saved-space pins (16 Dec 2026): `JoinedTests` (ordering, pinning,
  reminder plan, known names), updated `EventsUITests`, `EventsProjectsUITests` and
  `DemoFillerUITests`. Allowed differences from the web: the system calendar editor (web downloads
  the `.ics`) and local notifications that fire with the app closed (web: only while open).
- Voice processing status. `VoicePlaybackUITests` checks the temporary “Removing pauses…”
  composer status and one-step send from a tap or hold-and-release. `TranscriptionUITests`
  checks a received voice message carrying the legacy marker. Reference states match
  `chat-voice-processing`, `chat-voice-shortened`, and `chat-voice-transcript-label`.

- Private summary regression. `VoiceSummaryTests` covers long transcripts, repeated reduction,
  late corrections, output-cap retries and the grounding guard. `TranscriptionUITests` and
  `WideShellControlsUITests` cover loading, generation, cancellation and specific error copy.
  Native and web share the phase, progress and error layout. Apple retains the GGUF runtime
  and reports device memory, Metal and model-file failures. The browser reports failures from
  its installed summariser. Reference states: `chat-summary-loading`,
  `chat-summary-generating` and `chat-summary-failed`.

- Sketch viewport and angle snapping (15 Dec 2026). `DrawingTests` covers fitted paper bounds,
  gesture anchoring, and snapping on either side of the angle tolerance. `DrawingUITests` adds
  drawing above the fitted paper when enlarged, percentage fade and both fit controls. Named
  states match `sketch-zoom-pen-width` and `sketch-zoom-reset` in `apple-reference.mjs`.

- Long chat history on iPhone, iPad and Mac. The native and web opening window is 40
  messages. Native uses stable SwiftUI row IDs and a lazy stack. Both clients fetch
  earlier pages near the top and preserve the visible message while prepending. Apple
  local reads run through its independent Rust journal reader. The named web and
  native reference states are `long-chat-bottom` and `long-chat-unread`. The older-unread
  test checks that the divider and its first message both fit in the viewport. The mixed-media
  benchmark uses synthetic in-memory data, records time to visibility and process physical footprint, and
  checks a 200 ms opening budget. The iOS scroll test checks the visible message's
  frame to within one point. The hosted `CoreSmoke/ChatPageBenchmarkTests` separately
  times the real offline SQLite and Rust FFI path using a sealed 10,000-message
  journal. It records process footprint before and after each query and compares an
  uncapped projection with opening 40 rows after account restore, in fresh processes.
  Native XCUITest measurements, recordings, and the
  rendered side-by-side comparison are pending an Apple run on the integrated revision.

- Launch gift and Billing redesign (15 Dec 2026). `BillingTests` checks the locale-aware
  offline App Store prices. `UpgradeSheetUITests` covers both gift actions and
  `PlansUITests` and `BillingMacUITests` cover usage, yearly billing, plan navigation, and
  the retry notice. Light and dark snapshots use `plan-welcome`, `settings-billing`, and
  `settings-billing-yearly` in the web reference. The App Store supplies native prices
  and StoreKit purchase and restore controls. The web uses the Stripe catalog and checkout.
  EUR reference prices are labeled when the native gift cannot load both StoreKit prices.

- Space event links and catalog removal requests (15 Dec 2026). `CatalogVenueTests` checks the
  shared event view and the image request without contact email. `CatalogRemovalUITests` covers
  the event card on a space page and the removal menu, with reference states
  `space-linked-events` and `space-removal-request`. The Foundation kit and its test targets
  compiled. iPhone, iPad and Mac screenshots and runtime checks are pending.

- Contact invites use the shared Rust core and the same API as web. `InviteLinksTests`,
  `LiveSessionTests`, `InviteLinksUITests`, and `ContactInviteUITests` cover fragment links, channel addresses, separate
  inspection and redemption, the About messenger taps, and the consent and connected screens.
  Named references are `contact-invite-messengers`, `contact-invite-consent`, and
  `contact-invite-connected`. The Apple app uses the system pasteboard and opens the chat through the OS.
  The web app uses the browser clipboard API and external links.

### Password recovery and security settings

- Web and Apple share the Rust reset grants and key wrapping. Apple uses
  AuthenticationServices for the passkey prompt and the native pasteboard for the copy action.
  The recommendation appears inside a chat and uses the same server-side claim as the web.
- `AccountProtectionTests`, `ProtectAccountUITests` and `SecuritySettingsUITests` cover recovery
  and factor management. The matching web reference states are defined in
  `frontend/scripts/apple-reference.mjs`. Physical-device PRF compatibility and live email
  delivery require running the same flow against staging.

- Voice messages and read-aloud keep playing app-wide (Marco, 15 Dec 2026): `ChatScreen` no longer
  stops `VoicePlaybackModel.shared` or `ReadAloudPlayer.shared` when it disappears (tab switch,
  another chat, chat info). `VoiceMiniPlayer` sits above `BottomNav` outside the playing chat
  (picture, name, play/pause, stop, progress; a tap opens the chat at the message; floating buttons
  move up). Pause from the mini-player or the lock screen keeps it to resume. A video started with
  sound or a tapped post audio pauses it; muted feed videos (ambient) and automatic post audio never
  do. `AppVoicePlayerUITests` (web: `frontend/tests/flows/chat-voice-app-wide.spec.ts`). Parity: the
  same on web (one audio element at the app root, `VoiceMiniPlayer.tsx`); web read-aloud uses the
  browser's voice and reads one message (Apple reads the run with Supertonic voices, as before).
- Discovery details, community creation and same-place clusters have updated XCUITests.
  Named web references cover event and space headers, RSVP, community search and the event
  cluster. The tests exercise icon actions, the scrollable picker with the keyboard open,
  dismissal, and date order and opening an event from its cluster.
- Rough last seen for people met in person (Marco, 14 Dec 2026; docs/specs/last-seen.md): "Active
  today" / "Active this week" / "Active over a week ago" under the name in a one-to-one chat header
  (the button's accessibility value; the name stays its label) and on the person's profile
  (`profile-last-seen`, under the handle); never in groups, communities or message requests, never on
  your own profile or for demo filler. Settings → Privacy → Last active ("Show when I was last
  active", on by default, mutual) sits right after Read receipts (`LastSeenSettingsView`). Live: kit
  `LastSeen.swift` calls the core's `last_seen` (after reading a one-to-one chat), `last_seen_set`
  and `last_seen_activity` (from the poll, at most every 5 minutes, signed in only) with the
  device's time-zone offset; demo: the fixtures' values and a switch in UserDefaults
  (`socialhub-last-seen-v1`). Kit tests `LastSeenTests` (labels and rules, the demo fixtures and
  switch, decoding `last_seen`, the session after a 1:1 chat, the switch hiding it, the 5-minute
  gate); UI test `LastSeenUITests` (Christopher's chat header and profile, a group shows nothing,
  the Privacy switch hides it; screenshots `chat-last-seen`, `settings-last-seen`). Watch: not
  shown (its chat screen has no name header). Parity: same rules, texts, places and setting;
  no differences beyond platform conventions.
- Paid plans in the app (14 Dec 2026; docs/specs/subscriptions.md "Owner decisions, 14 Dec 2026",
  sections 5 and 7): StoreKit 2 In-App Purchase of Plus, Pro and Max, monthly and yearly, in one
  subscription group (`Features/Plans/Store.swift` `PlanStore`). A purchase passes the signed-in
  account id (`CoreStatus.accountId`, a UUID) as `appAccountToken`; every verified transaction's JWS
  goes to `billing_apple_transaction`, then is finished (409 `subscription_of_another_account` is
  finished too; other failures stay unfinished and come back through `Transaction.updates`, which
  runs from launch). Restore purchases = `AppStore.sync()` plus every current entitlement. Settings →
  Billing (`PlansView`): plan and status, the promo reminder, usage this month, monthly/yearly, the
  tiers with StoreKit `displayPrice` and limits (storage, events horizon, communities), who each
  paid tier is for and "Recommended" on Plus while the account pays for nothing, Choose/Switch,
  Manage subscription (`manageSubscriptionsSheet`; Mac: apps.apple.com/account/subscriptions) and
  Restore purchases; paid on the web only the text "Manage on the web". The upgrade sheet
  (`UpgradeSheet.swift`, bottom sheet) opens instead of Post, Create event (Events and profile),
  Create project (profile) and Create community (Chats chooser, space page) while `publishes` is
  false, and when a create call answers 402 `plan_required` / `plan_horizon`. Publishing needs any
  subscription (owner correction, 14 Dec 2026), so the sheet says so ("Posting needs a
  subscription", "Every plan: …") and lets the user choose: monthly/yearly, then a plan picker
  (Plus pre-selected and "Recommended", Pro and Max for higher usage; each with its glyph, who it's
  for, posts/photos/videos a month and the events horizon from the catalog, and the StoreKit price);
  "Continue with <plan>" buys the selected plan and interval (`PlanPick` in SocialHubKit, product id
  `PlanPick.productId`). The horizon variant offers only Pro (pre-selected) and Max. The launch
  promo's welcome note once (`billing_welcome_seen`). The demo is on Plus
  through the launch promo like the web (`-SHPlanFree`, `-SHPlanPromoEnding`, `-SHPlanSource
  stripe|apple`, `-SHUpgradeSheet <reason>[,yearly][,<plan>]`, `-SHBillingWelcome` for tests). StoreKit
  testing: `SocialHub/Resources/SocialHub.storekit` (EUR, levels Max 1, Pro 2, Plus 3) on the iOS
  and macOS schemes' Run action. Kit tests `BillingTests` (new status fields, paid-on-web and
  paid-in-app rules, product ids, the plan picker (Plus pre-selected, Pro then Continue buys the Pro
  product, the horizon offers Pro and Max) and its catalog copy, the demo states, plan errors, `post_quota`'s publishes, storage,
  event days and profile checks). UI tests `PlansUITests` (screenshot `settings-plan`, promo
  reminder, the "for" lines and Recommended on Plus, paid on the web shows no purchase, paid in
  the app offers Manage and no Recommended) and
  `UpgradeSheetUITests` (Free create event and post open the sheet and keep the draft, the demo on
  Plus creates directly, Plus pre-selected and recommended, picking Pro makes Continue read
  "Continue with Pro", screenshots `upgrade-sheet`, `upgrade-sheet-yearly`, `upgrade-sheet-pro`,
  `billing-welcome`, the horizon (Pro and Max only) and paid-on-the-web variants). Not written: a UI test of a completed sandbox purchase
  (needs a signed-in live account and the StoreKit configuration on the test action).
  Parity, allowed exceptions: prices come from the App Store (€2.99 / €29.99 where the web shows
  €3 / €30); "Manage on the web" is text only, with no link or price (App Review 3.1.3); Restore
  purchases is app-only; Manage subscription opens Apple's subscription sheet (Mac: the App Store's
  subscriptions page) instead of the Stripe portal. Until StoreKit answers, prices are left out
  (the welcome note shows "…"). Plan picker: same plans, order, glyphs (pencil, video, people),
  texts, pre-selection and badge as the web, with "Continue with <plan>" pinned in the sheet footer. The key limits pass numbers
  formatted by `L10nFormat.number` ("1,000 posts"), like the web's `formatNumber`.

- AI summaries shared with the chat (Marco, 14 Dec 2026; docs/specs/voice-transcription.md
  "Summaries"): one paragraph of 1–2 complete sentences, checked by
  the shared rules (`VoiceSummary.accept`, vectors `frontend/tests/unit/message-summary.vectors.json`)
  and retried once, else no summary. Automatic only for voice messages above the threshold (and calls
  on the transcribing device); "Summarize" / "Summarize again" in the message menu (sparkles, after
  Select text) for text, voice, PDFs and call cards, only with an installed and selected local summary model. Progress with
  Cancel (`SummaryProgressView`); PDFs read on device with PDFKit (whole up to 30 pages, else outline
  and section starts). A summary made here is sent end-to-end encrypted as `message_summary_record`
  (calls: `call_summary_record` with `again`) so every device of every participant shows it; offline
  it stays sealed on this device (`MessageSummaryStore`) and goes out on the next view. Kit tests
  `MessageSummariesTests` (record parsing, first wins unless made again, not a timeline entry or the
  chat list excerpt, a call summary made again replaces the first), `VoiceSummaryTests` (shared
  vectors, prompt). UI test
  `TranscriptionUITests.testLongTextIsSummarisedOnRequestFromTheMessageMenu` (screenshots
  `chat-text-summary`, `chat-text-summary-full`); `CallTranscriptionUITests` checks the paragraph.
  Not written: a UI test for the PDF summary progress (needs a PDF fixture in the demo chat).
  Parity: same rules, prompt wording, menu order, sharing and notes; the web uses the browser's
  installed built-in model. Apple offers pinned downloadable GGUF models through Settings → AI.
  The native model picker differs from the browser’s provider controls. See the [model report](../docs/reports/local-summary-models.md) for hardware verification status.

- Message long-press menu reactions and dismissal (Marco, 13 Dec 2026): `LiveReactionTests`
  (kit: a pending reaction shows before the encrypted sync and rolls back if it fails) and
  `ChatMessageMenuUITests` (iPhone, iPad and Mac: heart adds and removes at once, the menu closes on
  a reaction, outside tap, swipe down and Escape, repeated open/close, every action including
  Select text and Select messages). They run in the GitHub Apple UI lane, not on the Mac. Web twin:
  `frontend/tests/components/chat-messaging.spec.ts` and the encrypted three-account check in
  `frontend/tests/real/chat-media.spec.ts`. Parity: same menu, icons, reactions and dismissal;
  haptics on reactions are native-only.

- Message menu fits the screen (Marco, 14 Dec 2026): `MessageMenuLayoutTests` (kit: short, very long,
  near the tab bar, too-tall menu, media beside on wide screens) and
  `ChatMessageMenuUITests.testLongMessageMenuFitsAndEveryItemIsReachable` (a long message's menu stays
  above the tab bar, scrolls when needed and every action works; long-press shows no system edit
  menu). Web twin: `frontend/tests/unit/message-menu-layout.spec.ts` (same cases and numbers) and
  `frontend/tests/flows/chat-message-menu-fit.spec.ts` (phone, laptop and a 320×568 phone). Parity:
  same layout rule (`MessageMenuLayout` / `placeMessageMenu`), lifted preview capped at 40% with a
  fade, scrolling menu with edge fades.
- Contacts in Spotlight and Siri: `SpotlightEntryTests`, `ContactShortcutsTests` and
  `ContactReachTests` cover result metadata, app-scoped calls, the first available messenger,
  and account-scoped index updates. On iPhone and iPad, `ContactShortcutsUITests` checks the
  profile and chat deep links and captures `spotlight-contacts`. The Mac counterpart is
  `SocialHubMacUITests/SpotlightSettingsUITests`. Core Spotlight, Siri and Shortcuts are
  native-only system surfaces. The device verification matrix lives in
  [the Spotlight spec](../docs/specs/spotlight-contacts.md#verification).

- One call card per call (Marco, 13 Dec 2026): `CallCardsTests` (shared vectors with the web:
  grouping, Summarising…, preview, details, header), `CallTranscriptionUITests` (one card with the
  summary, the full transcript on demand, Download only when open; screenshots
  `call-card-summary-*`, `call-card-expanded-*`), `CallsUITests` and `GroupCallsUITests` (the card
  header instead of the started line). Parity differences, all allowed: the Mac saves the
  transcript with the save panel, iPhone and iPad with the share sheet; the web shares on phones
  and downloads on computers. The Apple card re-checks "Summarising…" once a minute, the web at
  the exact two-minute mark.

- Space and Event creation uses the same Rust operations as the web. Space owners can edit
  the Space from its detail page. The create forms start with a blank location and a compact
  interest picker. `LiveSessionTests.testSpaceWritesUseLiveCoreAndReturnOwnedRecord` checks the
  shared request and response shape. `EventsUITests.testAddSpaceLocationAndInterestsStartEmptyAndCompact`
  and `LiveCatalogUITests.testGuestIsPromptedBeforeCreatingSpaceOrEvent` cover the composer and
  signed-out gate. Compare `space-composer`, `space-composer-expanded`, and
  `event-composer-location-interests` in the web reference. Allowed platform differences are
  the native date and time controls and keyboard behaviour. Native runtime screenshots for this
  change still require an eligible Apple test run.

- Community creation covers the open default and selection from Chats and Spaces in
  `CommunityCreationUITests`, with matching web reference states. Native uses the
  system photo picker. Simulator results come from the shared Apple CI queue.


- Call transcript as one list and call transcription quality (Marco, 12 Dec 2026):
  `CallTranscriptFileTests` (shared vectors with the web: one continuous list, times, the exported
  text file and its name), `CallSpeechTapeTests` (pieces are lossless, cut at pauses, timed by
  samples; a gap or a new sample rate starts a new piece; the same fixture audio as a voice
  message file and as a call gives the model the same audio and the same words at the same
  times), `CallTranscriptionUITests` (collapsed list with picture, name and time; expanding shows
  Download; screenshots `call-transcript-collapsed-*`, `call-transcript-*`). Parity with the web
  `CallTranscript` (web reference `call-transcript`, `call-transcript-expanded`): same layout,
  three collapsed lines, Download only when expanded. Allowed differences: the Mac saves through
  the save panel and iPhone/iPad through the share sheet (system pickers); the web shares on
  phones and downloads on computers. The real-model comparison runs on the web (Whistle, E2B);
  on Apple the model isn't in the test environment, so the kit test checks that calls hand the
  voice messages' model the same audio.

- `ModerationUITests.testExpiredReportShowsDateAndOutcomeWithoutReview` and the Kit’s report
  sheet test cover the original date, outcome, Hide and Block after the complaint window. The
  screenshot state is `post-report-sheet-expiredReceipt`. Both surfaces use the same receipt
  response. Apple uses its standard sheet presentation and system safe areas.

- Two-device calls (owner, 12 Dec 2026): `LiveCallPairUITests` (iOS and Mac UI test targets), run
  by `apple/scripts/device-call-pair.sh --caller <udid|mac> --callee <udid|mac>` on the build Mac
  with the staging pair `call-device-a/b@example.org`: video call, the caller's picture on the other
  side, camera on mid-call on the answering side, hang up, both screens close by themselves. Kit:
  `CallNetworkTests.testAHangUpClosesTheScreenWithoutWaitingForTheHistoryLine`.
  `--answer lockscreen` (13 Dec 2026): the callee locks, answers through CallKit on the lock
  screen, and both sides check audio both ways (`call-audio-flow`, live test builds only).
  Blocked on the build Mac (13 Dec 2026): its xcodebuild guard refuses test runs outside the shared
  typed physical-device transport, which does not take this app or two devices yet.
- iPhone and iPad communication notifications: `NotificationAvatarCacheTests` exercises the
  encrypted cache, missing images, replacement, per-sender authentication and the read limit.
  `ContentNotificationsTests.testCommunicationPresentationRequiresAnOpenedMessageAndOpaqueIDs`
  covers the inputs to the system presentation. The Apple-specific difference is the OS-owned
  communication banner, with the sender's on-device photo or initials. For device proof, send
  actual APNs messages to a signed-in test iPhone while SocialHub is backgrounded. Capture a
  direct message from a sender with a cached photo, a group message, and a message from a sender
  without a photo. Tap one banner to verify routing. Keep captures private.

### Unified chat and post composers

- `ChatComposerToolbarUITests.testChatActionsSwapInPlaceAndSendReplacesCameraAndMic` and
  `PostComposerUITests.testSharedPostControlsAndScheduleSheet` cover the single Add toggle,
  the draft field and CTA states, and the schedule sheet. Native named screenshots match
  the web `chat-composer-tools` and `posts-composer-more` references.
- Both apps use a rotating Add button, 44-point round controls, horizontal option scrolling,
  immediate recording, and the same platform logo assets. Apple retains OS
  camera and media pickers and MapKit. Chat poll drafts are sent with numbered options in the
  existing encrypted message format. Voting uses replies.
- The Apple UI tests are written and await a permitted runtime verification. `ChatScreen`'s
  keyboard safe-area calculation remains independent of the shared composer controls.
- The Posts feed’s Create post button opens a blurred bottom sheet on both clients. The sheet
  and inline composer share draft text, attachments and upload progress. On Apple both
  presentations read the same `PostComposerModel`. The UI test
  `testCreatePostSheetSharesTheInlineDraftAndAttachment` uses the `post-create-sheet` web
  reference. The system media pickers and keyboard behavior are the platform exceptions.
- Chat and post fields use the palette's raised surface and focus ring in light and dark mode.
  The composer is centered and limited to the 720-point Posts column on wide screens.
  `ComposerSurfaceUITests` captures the resting and focused states on iPhone, iPad and Mac,
  with corresponding `chats-composer-surface` and `posts-composer-surface` web references.
- Composer location, polls, projects, schedules, audience and drafts use the shared bottom sheet
  with a blurred backdrop, a close button and two heights. The chat location sheet sends the
  selected place while preserving any draft.
- Chat and post composers have one attachment circle. Web opens a single file input for
  photos, videos and files. Apple uses its native menu with Photo Library and Choose File
  and opens the corresponding system picker. The native menu and picker are the platform
  exceptions. `ComposerSurfaceUITests` captures the iPhone and iPad menus in chats and posts.
- The scheduling tip wraps above the composer controls and becomes ineligible after
  dismissal or successful scheduling. Web and Apple keep Send interactive while it shows.
  The Apple regression captures the `schedule-hold-hint` reference state.

- A post can carry a photo or video together with text and a recorded clip. The mic remains
  available beside Post. The preview and published card use the chat waveform above the
  body. Apple uses its native recording and audio session. Browser and Apple post composers
  restore the last audience from encrypted account preferences, with a device fallback;
  Buffer destinations use their existing encrypted account settings.
- Public post audio (13 Dec 2026). The first post for Everyone with a clip opens the same
  bottom sheet on both clients: the notice, Post with audio, Post transcript only and Cancel.
  The answer is kept per account in the encrypted preferences (`public_post_audio`) with a
  device copy, and Settings → Privacy shows it with Ask me again. People I've met and Close
  friends never ask. `PostComposerUITests.testPublicClipAsksOnceBeforePosting` and
  `testClipForPeopleMetPostsWithoutThePublicNotice` match the web component and real-backend
  checks. An open composer follows a reset made in Settings (web: an event; Apple: the device
  copy is read again when Post is pressed). No remaining differences beyond the native
  recorder and keyboard. The server's own transcript check is shared by both clients.


- Active-tab reset uses the same navigation on web, iPhone, iPad and Mac. Reselecting a tab
  closes its visible detail stack, or scrolls its root to the top and collapses any full-screen map.
  The wide layout leaves a borrowed detail available from its original tab. The named
  `active-tab-chats-root` and `active-tab-posts-top` screenshots match web reference states.
  SwiftUI uses native scroll animation and safe-area insets, and the maps use Apple Maps tiles.
  Coverage is in `ChatsUITests` and `DetailNavigationUITests`.
- Tab detail restoration. `TabPaneSelectionTests` checks narrow switching and which tab owns a
  borrowed wide pane. `ChatsUITests.testTabSwitchRestoresOpenChatScrollAndDraft` checks
  the draft, older-message position, and explicit close, with the named `chat-tab-returned`
  web reference. Both shells retain details per tab and show the existing detail alongside an
  empty tab on wide screens. Apple uses its native text field and keyboard behavior. Runtime
  screenshot comparison awaits an Apple UI test run.

### Profile section paging

- `ProfilePagingTests` checks axis and edge rejection, travel, release thresholds and label centring. `ProfileSectionsUITests` checks vertical scroll, swiping in both directions and scrubbing, with `profile-section-switched` and `profile-section-scrubbed` as the matching web reference states. `DetailNavigationUITests` covers the profile edge-back gesture. The private repository skips hosted Apple checks.
- Web and SwiftUI use the same section order, centre the nearest label, track the touch across neighbouring sections and release to the selected section. Apple uses the left screen edge for native back and the existing selection haptic. On macOS, the labels accept click and drag. Native rendering and gesture competition await device verification.
### Post details cross-post destinations

- `CrosspostTests` checks new and legacy account labels, permalink validation and published rows without a delivery state. `CrosspostUITests` adds `own-crosspost-details`, matching the web reference for iPhone, iPad and Mac. Native tests and screenshots await Apple verification.
- The web reference and SwiftUI source use the same SVG shapes, platform colors, account text, private note, row states and Open/Retry actions. Allowed platform difference is external navigation through the browser on web and the system URL handler on Apple.

### Cached chat and profile photo on cold launch

- Startup timing event 18 records the stage number, elapsed milliseconds for the stage, and
  milliseconds since the live session was created. Stages are journal open (1), cached chat
  publication (2), cached own photo publication (3), and downloaded own photo (4). The events
  contain no account, chat, picture or message data.
- The Apple-only delay came from the live FFI queue and the relay acknowledgement after a local
  read. An independent reader opens the durable journal with the existing key and returns the
  shared core's local projection. SwiftUI receives the messages before the live read runs
  maintenance, catch-up, and receipts. The chat list's sealed snapshot is opened off the main
  actor too.
- Own thumbnails now survive a relaunch in an account-bound sealed file excluded from backups.
  The first launch after upgrading fills the file when the photo is downloaded or saved. The
  browser uses its existing IndexedDB sealed-store convention for the same thumbnail. Browser
  storage can be evicted independently of the Apple Keychain and protected file.
- `OfflineCacheTests.testColdLaunchPublishesThumbnailAndFullChatWithinOneSecondWhileSyncWaits`
  asserts a one-second publication budget for the full cached history and the own thumbnail
  while background network calls are held open. The test uses synthetic data and fake bridges.
  It is a regression test for ordering and publication latency. Physical iPhone measurements
  are recorded separately.

### iOS audio and chat keyboard

- Muted video starts in the mixable ambient category. Merely launching the app, preparing
  a call tone, or opening the chat composer does not activate a playback or recording session.
  Audible video follows the active play and sound controls. CallKit continues to own call audio.
- `ChatsUITests.testComposerDocksToTheSoftwareKeyboard` measures the distance from the composer
  to the docked keyboard and captures `chat-keyboard-docked`. The chat stops reserving tab-bar
  height during keyboard input, equivalent to the web visual viewport layout. The OS keyboard is
  platform-owned. A floating iPad keyboard keeps the regular chat layout.
- Physical verification needs the TestFlight revision with the changes. Check the keyboard without
  sending a message. Use synthetic chat and picture data for any recording and a separate audible
  app to check uninterrupted audio across launch and muted scroll playback.

### Chat timestamps and playback progress

- Text bubbles keep their timestamp and use the message menu for read-aloud. The unread divider offers a centered accent pill with a play icon. The mini-player provides transport inside and outside the chat.


- Read-aloud and voice transcripts keep the normal bubble and row styling. The spoken words fade from muted grey to theme ink, with an immediate color update under Reduce Motion. The existing Apple playback tests capture progress and completion and now check the read-aloud layout in both appearances. Web uses local browser voices when available and native read-aloud uses its existing on-device model. Availability and timing events depend on the browser's system voice, an OS speech capability. The build remains pending for native visual confirmation.


- `ChatMessageControlsTests` checks the elapsed 24-hour boundary, a German locale and legacy timestamp labels. `ChatFilesLogicTests` checks word boundaries, gaps and seeks. `ReadAloudUITests` and `TranscriptionUITests` add the matching `chat-older-*`, `chat-read-aloud-*` and `chat-voice-*` screenshots. These tests are written and unrun under the no-simulator rule.
- The web screenshots and the SwiftUI implementation use the same sent date rules and grey-to-white progression, including pause and completion. Browser Intl and Apple Foundation format in the device locale. Both platforms use measured transcript timings when available and estimate word boundaries from clip playback when timings are absent. The native UI awaits the TestFlight build for visual confirmation.

### Sketch zoom and pen width

- `DrawingTests` checks canvas coordinates after zoom, pan and resize, plus width preservation through shape correction and vector encoding. `DrawingUITests.testSketchPinchFitAndPenWidthPersistence` covers pinch, fit, undo and reopening with the last pen width. The matching web reference is `sketch-zoom-pen-width`. No Apple simulator run for the private repository.
- Both apps use a 1–5× bounded viewport, a 44-point fit control, and thin, medium and thick pen widths with colour previews. Web remembers the choice in browser storage and Apple uses app preferences. The fit icon uses SF Symbols on Apple and a matching line icon on web. Apple draws from native touch samples, including Pencil coalesced samples. The browser uses Pointer Events.

- Opening Posts (12 Dec 2026, iPad TestFlight 202612121139, `81fe4282`). The crash's main
  thread hit its stack guard in Swift generic metadata resolution. The matching arm64 dSYM
  places the first app caller in `PostComposer.toolbar(wide:)` at its `HStack` initializer.
  Erasing the More and Post buttons' nested modifier types before assembling the row keeps
  both toolbar layouts and their actions intact on iPhone, iPad and Mac. The regression
  `PostComposerUITests.testOpeningPostsFromChatsRendersTheComposerToolbar` covers the section
  switch and menu and uses the existing web `posts` screenshot state. The repository is private,
  so the hosted simulator check is skipped.

- Several encrypted post drafts (12 Dec 2026). `PostDraftsTests` (Kit) covers the web-shaped
  record (handles and `ui` strings), lenient `ui` decoding, exact media reuse
  (`media_begin` → `reused`), opening a synced draft through a scripted core (files written,
  uploads adopted with the AI marker, audio clip), forks with dropped media, and the demo's drafts
  on this device with their files kept at launch. The Kit and tests compile on Linux. Running them
  hits the existing Linux crash in test discovery for `@MainActor` test classes, which also
  affects `AccountProtectionTests`.
  `PostComposerUITests.testDemoKeepsSeveralDraftsAndSwitchesBetweenThem` takes `post-drafts`,
  matching the web reference state of the same name.

- Public media provenance (12 Dec 2026). iPhone, iPad and Mac use the same local Rust reader and
  positive declaration as the web. `PostComposerTests.testDeclaredAiNeedsNeitherAProviderCheckNorAnExportMarker`
  covers the upload arguments, direct label and audience changes.
  `PostComposerUITests.testDeclaredAiShowsTheExistingLabelWithoutACheckingState` takes
  `post-composer-aiDeclared`, matching the web reference. The existing AI badge and composer hint
  are shared with the detector path. Source comparison covers the original-file pickers, manifest,
  and public versus private draft states.

- Post photos that can't be loaded (12 Dec 2026, iPhone build 202612120018: every post photo,
  own posts included, stayed a grey box). Cause: decrypted post media is written with complete
  file protection; a call or push that started the app while the iPhone was locked made every
  write fail, and the failure was remembered for the whole session. Now nothing is decrypted
  while protected data is unavailable, unlocking/foreground/feed refresh try again, two retries
  (2 s, 8 s), then "Photo or video not available" with Try again; gone media says so at once.
  New: kit `LiveMediaRetryTests` (same rules as the web unit spec), UI
  `PostMediaUnavailableUITests` (`-SHPostsPreview mediaUnavailable`, screenshot
  `<device>-<appearance>-post-media-unavailable`, web reference `post-media-unavailable`). Kit
  compiled on Linux (`swift build --build-tests`); app and UI test files `swiftc -parse` only.
  Parity: same states, texts, retry delays and gone rules on web and Apple. Allowed differences:
  the locked-device check and retry on unlock are Apple-only (platform convention; the web has no
  file protection); the Try again tap has a haptic on Apple (haptics). The latest-own row marks an
  unavailable thumb with a warning sign on both.
- On-device model downloads (12 Dec 2026). `OnDeviceModelPolicyTests` checks the inclusive 30 MB cutoff and classifies both native transcription models. `TranscriptionUITests.testLargeTranscriberAsksBeforeDownloading` checks the size and cancellation, and `testWhileTheModelDownloadsTheBubbleShowsProgress` captures the progress ring. Web consent and progress references use the larger read-aloud model. Whistle’s web progress screenshot shows the small-model “Transcribing…” state. Storage uses the same per-model name, size and Delete action. Web uses Cache Storage/OPFS. Apple uses Application Support, with a different speech engine and corresponding consent because the Apple download exceeds the threshold.
- Private background checked on the device (12 Dec 2026, docs/specs/profile-images.md "Private
  picture and background: checked on the device"). `LiveSession.setBackground(.private, …)` now
  runs the app's `privateBackgroundEvidence` hook (`PrivatePhotoChecks.isSensitive` on the header
  size, then `PrivatePhotoAttest.evidence(for: PreparedBackground)` with purpose
  `socialhub-private-background-v1`) and calls `private_profile_background_set_checked` (digests
  and ciphertext only); without the hook it refuses. `ProfileBackgroundsTests.testSetSendsTheCardAsBase64TheHeaderAsBytesAndTheCropOnTheWire`
  checks the hook runs, the evidence is passed, the plaintext server-check op is never used and
  there is no AI label. Server fix in the same task: App Attest assertions are now verified the way
  devices sign them (ECDSA over SHA-256(authData ‖ clientDataHash)); the first attested upload
  from a TestFlight build on a real device is the open proof. Kit compiled on Linux
  (`swift build --build-tests`); app files `swiftc -parse` only. Parity: web and Apple run the same
  Desert Ant Moderator check before the same op; allowed difference: only the Apple apps can add
  App Attest proof (web uploads are "unverified"). Group photos the same way (12 Dec 2026):
  `createGroup`/`setGroupPhoto` need the app's `groupPhotoEvidence` hook (nudity check on the
  large size, App Attest purpose `socialhub-group-photo-v1`) and send `evidence` with the op;
  `LiveSessionTests.testAccountCreatesAGroupThroughTheCoreWithAccountIdsAndAPhoto` covers it.
- Swipe back and chat list order (12 Dec 2026). `InteractivePopTests` (kit) checks the commit
  threshold, flick and parallax numbers shared with the web; `ChatActionsTests.testListOrderIsNewestActivityFirstPinnedOnTop`
  the order (same cases as the web unit spec). `DetailNavigationUITests.testEdgeSwipeBackFromAChat`
  and `testEdgeSwipeBackFromAProfileToItsSection` drive the edge swipe on iPhone. Kit compiled on
  Linux (`swift build --build-tests`); app and UI test files `swiftc -parse` only. Parity: web and
  Apple share the order rule, the threshold and the parallax; allowed differences: the edge swipe
  itself is platform convention (Apple: system screen-edge recognizer, live page behind; web: touch
  handler in the phone layout, a still copy of a previous page behind; Mac: drag from the window edge).
- Shared posts, events, spaces and projects in chats (12 Dec 2026, docs/specs/chat-shared-items.md).
  New: kit `SharedItemsTests` (public snapshot with excerpt and media, no content for met and
  close-friends posts on send and read, malformed references dropped, details decoding, gathering
  snapshots, bare-link fallback, bubble choice, demo audience rule and deleted vs unavailable, core
  `shared_post` answers, card content, "Show more" after 4 lines); UI `ChatSharedItemsUITests`
  (share a public post to Lena, the card in the chat, "Show more", tap opens the post; a link to a
  post that isn't here shows the neutral card, which opens nothing; screenshot
  `<device>-light-chat-shared-post` against the web state `chat-shared-post`). Kit and kit tests
  compiled on Linux (`swift build --build-tests`; Linux XCTest can't list the kit's `@MainActor`
  tests, so none ran). The simulator run of `ChatSharedItemsUITests` and `ChatMentionsUITests` was
  tried on 761ce274 and refused (Mac simulator jobs now go through the hosted queue, which skips
  private repos), so app, Watch and UI tests stay unrun until the batched TestFlight build compiles them.
- People default order and "Shown around …" (12 Dec 2026, docs/specs/people-location.md). Kit:
  `PeopleOrderTests` (in town now / new people / met here / elsewhere, visiting, coarse location,
  names-only wire), updated `PeopleTests` and `CircleOrderTests` ("New people" kickers); compiled
  on Linux (the Linux test runner crashes at start on an unrelated existing test). UI:
  `PeopleLocationUITests` (tap reveals the area map, pick Hamburg, back home, use my location with
  the test spot, pull hint twice, pull down reveals the panel; screenshot `people-location`
  matches the web reference), updated `PeopleUITests`, `WideningCirclesUITests`. Parity: Apple
  Maps circle instead of OSM tiles (allowed), MapKit/CLGeocoder instead of Photon for search and
  reverse lookup (system services), reduced-accuracy Core Location instead of browser geolocation.
- Posts feed scroll fix (12 Dec 2026): `PostsFeedScrollUITests` scrolls the feed past several posts
  and checks each post appears once, "Around you" stays in place and the feed does not jump back
  to the top (cause: nested per-group lazy stacks with chunked row ids; now one flat lazy list from
  `PostPaging.rows`). The simulator run of this and `PeopleLocationUITests` did not happen: build
  Mac simulator jobs now go only through the shared GitHub macOS queue, which private projects skip.

- `PostPollTests` checks poll drafting and results projection. `PostComposerUITests.testQuestionnaireDraftAndBallot`
  exercises completing a questionnaire and saving the first ballot. Its named references are
  `post-composer-questionnaire` and `post-poll-voted` for iPhone, iPad and Mac.

### Background read-aloud

- Web and Apple offer **Speak message** in the message menu and **Speak new messages** below the unread divider. Both play mixed speech and original voice recordings. The unread queue includes only incoming messages in the opening snapshot. The mini-player stays available across screens, and the active text changes color while it plays.
- Apple uses downloaded Supertonic voices selected by sender. The web uses installed local browser voices and their word boundaries. Voice availability, timing and the model download UI differ because the browser uses the OS speech capability. iPhone and iPad also provide system playback controls at lock. See [Background read-aloud](../docs/specs/read-aloud.md).
- `ReadAloudTests` checks mixed queue order, the unread cutoff across pages, voice selection and interruptions. `ReadAloudUITests` checks the message menu, unread pill, transport, download and background continuation, with matching web reference states `chat-speak-message-menu`, `chat-speak-new-messages` and `chat-read-aloud-progress`.
- `DetailNavigationUITests` checks equal tab sizes and keeps the existing event/profile
  screenshots. The full-width and split tab bars use five equal tabs on web and Apple.
  The web People header links to TestFlight as an installation entry point.

### 12 December TestFlight feedback

- `DrawingTests.testStrokeTraceAccuracy` replays the web's 34 hand-authored,
  device-like traces. The Foundation kit builds. The Swift XCTest remains written
  but unrun; the focused simulator check exercises the normal sketch editor.
- `ReadAloudUITests` covers consent for the native speech model, download progress, details and cancellation.
- The web and Apple views use the same English and German place labels, shape fit
  thresholds and download details. Allowed differences are browser-private
  model storage versus Apple application support and platform sheet presentation.
  The browser can suspend a transfer on cellular only when it exposes the network
  type. Apple disallows cellular transfers in its URL session.

- `PeopleFiltersTests` checks reciprocity, private birth years and independent Public and Private
  values. `PeopleUITests.testFilterSheetAndProfileSetupScroll` covers the filter header and footer,
  scrolls to the languages prompt, and captures `people-filter` and `people-filter-setup` against
  the two web reference states. Native differences include keyboard behavior and the available
  safe area. Watch uses a compact picker and search for the same curated interests.

- Unread chat positioning and continuous playback. `ReadAloudTests` checks the unread boundary,
  the mixed queue and original voice selection. `VoicePlaybackTests` checks sender boundaries,
  intervening messages and pause. `ReadAloudUITests` and `VoicePlaybackUITests` cover
  `chat-first-unread` and `chat-playing-voice` against the matching web reference.
  Both platforms have mixed read-aloud and unread playback. Speech model management remains native.

- Post audio clips. `PostAudioTests` checks the canonical PCM bytes, the restored draft and
  the core media descriptor. `PostComposerUITests.testAudioClipDraft` and
  `testRecordPostAudioAndPlayFromTheFeed`, and Mac `PostAudioUITests` name the `post-composer-audioClip` and
  `post-audio-recorder` and `post-audio-playback` screenshots for the web reference. The Foundation kit and test
  targets compile. App and simulator verification await the TestFlight and simulator runs.
- One request stack on People (11 Dec 2026, docs/specs/message-requests.md "One request stack"; web
  `PeopleRequests.tsx`, `RequestCards.tsx`): message requests and "says you've met" share one stack,
  one card at a time with the others peeking behind it and "1 of N" under it, each card labelled
  "Wants to message you" (+ first message) or "Says you've met" (+ "Met at <place> · <when>"), swipe
  right accepts / left declines with ✓/✕ kept, a "…" menu (Report, Block) instead of the visible
  Report/Block links, and a Block/Report follow-up right after a decline. App: `PeopleRequestsView.swift`
  (was `MessageRequestCardsView.swift`), `RequestCardsView.swift` (per-card copy, pile, menu,
  follow-up), `PeopleScreen.swift`. Kit: `PeopleRequestStack.swift`, `PendingRequest.place/sentAt`,
  demo `DemoRequests.met`; `RequestCopy.more` and `MessageRequestCopy.more` removed. Kit tests:
  `PeopleRequestStackTests` (`testMessageRequestsFirstThenMeet`, `testPositionOnlyWithMoreThanOne`,
  `testEachCardNamesItsKind`, `testWhereAndWhen`, `testFollowUpAfterDecline`,
  `testDemoMeetRequestsSayWhere`), `InviteLinksTests.testRequestWording` and
  `MessageRequestsTests.testWording` updated; compiled on Linux (`swift build --build-tests`). UI:
  `MessageRequestsUITests` (`testMessageRequestCardIsFirstInTheOneStackWithItsMessageAndCount`,
  `testTheOptionsMenuHasReportAndBlock`, `testDeclineOffersBlockAndReportThenUndoInSettings`,
  `testBlockFromTheMenuAsksFirstThenRemovesTheRequest`, `testBlockFromTheFollowUpAfterDeclining`,
  `testReportFromTheMenuOpensTheReportDialogForTheMessage`), `InviteLinksUITests` (decline the demo
  message request first, "Request 1 of 3", the follow-up after a reject;
  `testRejectIsSilentOffersBlockAndReportAndUndoInSettings`), `GuestSocialUITests.testRequestCardsAndBadgeForIncomingRequests`
  (position and follow-up); app and UI test files `swiftc -parse` only. Screenshot states (web
  `frontend/scripts/apple-reference.mjs`): `people-message-request-card`, `people-requests-menu`,
  `people-requests-follow-up`, `people-requests-says-met` (web only so far: the UI tests reach it
  inside `people-requests-follow-up`), `people-request-cards`. Parity pass (web vs Apple code):
  same order, labels, count, menu items, follow-up copy and identifiers. Differences: allowed —
  haptics on accept/decline (native-only 2); the "…" menu opens in place under the button on Apple
  without the web FocusMenu's blurred, dimmed backdrop (defect, follow-up in "Pending web changes":
  move it to the shell's `AnchoredActionsMenu` layer); VoiceOver hears "Request 1 of N" as an
  announcement when the next card arrives, the web through a polite live region (platform
  convention).


- Group-call kit coverage checks that a hello received before the SDP answer preserves the in-flight offer.
- Scanner reveal kit coverage checks that an early frame preserves the starting position. Both tests remain unrun.

- Calls that can't connect (12 Dec 2026, docs/specs/calls.md "When a call can't connect"). Kit:
  `CallNetworkTests` (20-second connect timeout, no relay route ends as `networkServer`, the other
  side's `reason: "network"` hang up shows `networkPeer`, a person hanging up stays "cancelled", a
  connected call is not ended); compiled on Linux, unrun there (the `@MainActor` test-class crash
  at discovery, also when the binary is run with a class name). UI: `CallNetworkFailureUITests`
  (`-SHCallAnswer unreachable`; screenshot `call-network-peer`, web preview
  `CallScreen?variant=networkPeer|networkServer`). The app reports the end of candidate gathering
  (`CallMediaEvent.gathered`). No parity differences.

- Call feedback and video messages (15 Dec 2026). `CallTonesTests` covers ringback through
  connection and the local video confirmation. `CallsTests` checks that CallKit receives the
  outgoing call before WebRTC setup. `CallLeaveMessageUITests` sends a synthetic video through
  the normal chat media composer. Physical sound, haptics and built-in camera switching need
  device verification. Allowed differences: iPhone and iPad use CallKit audio routing and the
  system camera with its own timer, Retake and Use Video controls. Apple reopens the microphone
  and camera after ending the call. Web can reuse the existing tracks.
- Leave a message and call sounds (12 Dec 2026, docs/specs/calls.md "Leave a message", "Call
  sounds"). Kit: `CallTonesTests` (the tones, which sound for which call change, the 5-second
  offer, unreached ends, group calls only while nobody joined); compiled on Linux (the Linux test
  runner stops on the `@MainActor` test classes before running any test, same as before). UI:
  `CallLeaveMessageUITests` (`-SHCallAnswer never|decline|busy`; screenshots
  `call-leave-message-voice|declined|video`, web previews `CallScreen?variant=leaveVoice|leaveDeclined|leaveVideo`).
  Parity differences (allowed): iPhone and iPad record the video message in the system camera
  (front, Video mode, 60 s; you start it there); the recorder and the Mac camera open their own
  microphone and camera right after the call's (WebRTC's can't be handed over); iPhone and iPad
  ring incoming calls with the CallKit ringtone instead of the in-app chords.
- CallKit, Recents and Picture in Picture (11 Dec 2026, docs/specs/calls.md "The system call
  screen"). Kit: `CallsTests.testVideoCallCameraScreenAndTheOtherSidesMedia` (PiP keeps the camera
  in the background, pauses it when PiP ends), `testTheSystemCallScreenHearsAboutInAppMute`,
  `ContentNotificationsTests.testPayloadsAndThreads` (the server-sealed `"r"` routing); compiled on
  Linux (`swift build --build-tests`). UI: `CallsUITests.testCallsInRecentsSetting` (off by
  default, iCloud note, toggles; not on the Mac; screenshot `<device>-light-settings-calls-in-recents`).
  The system screen, lock-screen answer, AirPods/CarPlay/Watch, hold and swap with a phone call,
  Recents call-back and Picture in Picture (camera kept, tap to return) need a real iPhone or iPad
  (the Simulator covers only part of CallKit and no VoIP pushes); Marco checks them on his device. Parity:
  web unchanged; the system call screen, the Recents setting and PiP are iPhone/iPad-only
  (CallKit/AVKit, allowed: OS-owned flows and platform conventions); the Mac keeps its in-app call
  window. No new web state, so no `apple-reference.mjs` entry.

- The diagnostics wipe regression in `DiagnosticLogTests` checks the retention preference,
  pending events and saved log. `PrivacyUITests` adds the `privacy-delete-done` reference.
  Native clears its file and user defaults. Web closes its IndexedDB connection before deletion.

- **Problem reports and diagnostics (11 Dec 2026).** `DiagnosticLogTests` covers the numeric
  filter, retention, disk persistence and deletion. `DiagnosticsUITests` adds report, review,
  receipt and privacy screenshots matching the named web references on iPhone, iPad and Mac.
  The Apple settings pages use the same flow and copy. Platform differences are the Photos picker,
  Core ML and device cache counters, iPhone/iPad shake and screenshot cues, and the optional
  consent for MetricKit crash summaries. MetricKit's real delivery requires a physical device.
  On 12 Dec the iPhone and iPad simulators passed both diagnostics UI cases at `cce94d96e35f`.
  The screenshots showed a separate button for each retention option. The current Apple
  implementation uses a single selector matching the web, with a named screenshot assertion
  for its default value. The updated selector is awaiting its simulator check.

- `DetailNavigationUITests.testEventSpacePersonAndChatKeepTheTabBar` checks all five tab targets
  on detail screens and uses the existing `detail-event-tabbar` and `detail-profile-tabbar`
  screenshots. The split layout uses the same center, width and relative tab widths as the web.

- Notification stack coverage in `GuestSocialUITests.testBannersDismissSwipeAutoDismissAndOpen`
  and the kit's `LocalProfileTests` and `LiveSessionTests`. The shared-core QR acceptance
  regression in `device_enrolment.rs` exercises two paired devices and a fresh bridge restored
  from its pre-notice journal.
- Notification stack parity review: iPhone, iPad and Mac share the SwiftUI stack. Its layout
  follows the web `guest-banner-stack` reference with 8-point insets and 6-point vertical
  steps, a front-only countdown and the same count. Native haptics and safe area positioning
  are allowed differences. Simulator screenshots are pending execution of the named UI test.

- Scheduled messages and posts. `ScheduleTests` covers the 30-day window, late/waiting status and
  scheduled post outcomes. `ScheduleUITests` covers hold-to-schedule, schedule list, edit and
  cancel for chats and posts, with named `message-schedule-date`, `message-schedule-list` and
  `post-schedule-date` screenshots. The iPhone and iPad and Mac share the schedule view.

- User-testing follow-up. DrawingTests.testNearClosedCircleAfterRectangle,
  DrawingUITests.testMultipleSketchesOnOnePost, AddContactUITests,
  LatestOwnPostUITests.testTextRowHeadingAndOpenInPlace, and PostSharingUITests
  cover the repeated shape snap, compact toolbar, People menu, feed continuation,
  and fullscreen QR. The Foundation-only kit builds on Linux. Simulator and
  TestFlight verification are pending.
- Saved-contact discovery. The kit tests account consent on signup and the settings call.
  `ContactDiscoveryUITests` covers the default-off toggle and a synthetic match with a retriable
  Connect error. Screenshot states match `contact-discovery-consent-off`,
  `contact-discovery-consent-on`, and `contact-discovery-match` in the web reference script.

- Community chat navigation uses the same community ID, grouped channel order, unread total, and
  search on web and Apple. `ChatsTests.testCommunityRowsKeepChannelsTogetherInListOrder` and
  `GroupChatsUITests.testCommunityChannels` are written but unrun. The two screenshot names match
  `frontend/scripts/apple-reference.mjs`. Native simulator captures and app compilation remain pending.

- Localization: `LocalizationTests` checks supported-language selection and fallback.
  `LocalizationUITests` checks manual German selection, the matching
  `settings-language-german` web reference state, and persistence after relaunch.
- Post edit cutoffs and history. Kit `ModerationTests` checks the three rejection messages and
  dates and fields in the history response. `ModerationUITests` drives all three rejection states
  and opens two versions as a reader, with names matching the web reference screenshots.
  `PostSharingTests` checks the prior versions returned for private links. The
  `post-edit-history-shared` XCUITest shows Edit history as the only menu action.

- Image protection. `ProfileCropTests.testNormalizedFaceBoundsDetermineTheSquareCrop` covers the
  shared face geometry. `ProfileImagesUITests` includes the `faceCrop` picker state.
  `SettingsMenuUITests.testStrangerPhotoProtectionIsOnByDefault` covers the local privacy setting.


- Private profile photos. `ProfilePhotoConfirmationTests` checks the native licence allowlist and
  keeps peer status independent of Apple attestation. The browser references are
  `profile-photo-question`, `profile-photo-owner-not-confirmed` and `profile-photo-owner-attested`.
  `PhotoConfirmationUITests` exercises the question and captures these three states.
  A signed supported build is required to exercise Apple's App Attest grant. Simulator and older
  macOS builds show an unverified local check.
- Buffer, managed Discord/Telegram channels and Spotlight (11 Dec 2026). Added the Buffer account decoder and Spotlight route tests to the kit. Added the iOS settings and Buffer audience XCUITests, with named states `buffer-multi-account`, `buffer-multi-audience`, `crosspost-direct-settings`, `crosspost-direct-audience` and `spotlight-off`. Buffer reference images were captured from the matching web previews for iPhone, iPad and Mac sizes. The Foundation kit compiled on Linux. Simulator screenshots and Spotlight discovery, open and removal remain unverified.

- Native read aloud. `ReadAloudTests` covers the unread boundary, expired text and long messages.
  `ReadAloudUITests.testSpeakMessagePromptsForTheOptionalModel` covers the consent screen.
  The native-only speaker and model storage controls have no web counterpart by owner decision.

- Voice and long-text message summaries. `VoiceSummaryTests` covers the default, expansion,
  playback and unavailable-model states along with eligibility, Unicode chunking and bullet limits.
  `TranscriptionUITests` adds summary → full message → summary coverage and the no-model state
  for both voice and text. Native screenshots use the matching `chat-voice-*` and `chat-text-*`
  IDs in `frontend/scripts/apple-reference.mjs`.

- Device-owned chat history (11 Dec 2026, docs/specs/chat-history.md). Kit `HistoryLogicTests.swift`:
  `HistoryCopyTests` (web wording, platform names, errors, key confirmation, lines, the core's
  JSON, the `socialhub-history-setup` prompt and `newDeviceOps`), `DemoHistoryTests` (backup key
  once, file, wrong/right key, cloud on/off, approving the iPad, own transfer approved on the
  second look), `LiveHistoryTests` (ops and arguments, the prompt after a log in, no
  `history_requests`/`history_export`), `HistoryCommitOrderTests` (import → commit → complete →
  commit → ack → commit; nothing to ack; a failed ack stays pending; the backup file's time is
  committed first), `HistoryBackupMediaTests` (newest first until the cap, one per item, the
  item limit, status and demo) and `MediaCacheCapTests` (large byte totals and localized cap labels,
  including the 50 GB choice). UI: `ChatHistoryUITests` (settings with key, cloud
  and the iPad; bringing history by code; the chat list banner with `-SHHistorySetupDue`; the
  media cap chips). Compiled on Linux (`swift build --build-tests`); the Linux runner still crashes
  in test discovery, so not run.

- `CongressScheduleTests` checks the Hamburg time conversion, unscheduled room handling and legacy place identity.
- `CongressScheduleUITests` searches the schedule, opens a session and saves the named `congress-schedule` and `congress-session` screenshots.

- Public and private post documents. `PostComposerUITests.testDocumentPostShowsPreviewAndDownload`
  covers selecting the synthetic PDF, publishing it, and reaching its preview and download.
  `ChatFilesLogicTests.testDocumentLimitAndPublicFormatPolicy` covers the 10 MiB limit and
  destination format policy. The corresponding web state is `post-document-viewer`.

- Profile pins. `ProfileUITests.testPinAndUnpinOwnPost` checks the owner’s menu and the pinned
  profile section. Its `profile-post-pinned` screenshot has a matching web reference.

- Report receipts. `ModerationTests` checks the stable report ID and timestamp, and
  `PostActionsUITests.testReportPostSendsAndHidesThePost` reopens the report before hiding its post.
  The named `post-report-sheet-receipt` reference shows the date, result and follow-up actions.

- Video playback. `ChatMediaUITests.testChatVideoStartsMutedAndResetsBetweenItems` exercises
  a newly sent video, the sound control and the mute reset after browsing to another item and
  back. The `chat-video-loop` screenshots match the corresponding web reference state.


- Spoken words during playback. `ChatFilesLogicTests.testSpokenWordRangesPreserveSpacingAndRejectDifferentText`
  covers alignment against the displayed text. `TranscriptionUITests.testTimedTranscriptFollowsVoicePlayback`
  and `PostMediaViewerUITests.testVideoOffersOnDeviceSubtitles` capture the chat and post playback controls.

- **Combined People and map layers (11 December).** `PeopleTests` checks private ordering, one card per
  met contact, current-city eligibility, and layer migration. The iPhone/iPad and Mac collection UI
  tests name the combined grid, full map, and current-city-off states to match the web references.
  The source parity pass covers the section title and order, pin badges, and layer switches.
  Apple Maps tiles are the allowed platform difference from OpenStreetMap. Simulator screenshots
  and macOS UI execution are pending.
- Contact import. `SignalImportUITests` covers the People entry, the synthetic Contacts review,
  duplicate detection, and the profile screenshot chooser. `ProfileScreenshotTests` covers
  suggestion parsing and the relationship state before and after a meeting. Named captures include
  `contact-import-people`, `device-contacts-review` and `profile-screenshot-import`.

- Design system. `DesignTokensTests` checks palette fallback, appearance values and aliases.
  `DesignCatalogUITests` covers both appearances on iPhone, iPad and Mac and the report error on
  iPhone and iPad. Reference states use `design-foundations`, `design-sheet` and `design-sheet-error`.

- Document attachments. `SVGAttachmentTests` checks the static SVG allowlist, canvas limits and
  thumbnail storage acknowledgements. `ChatFilesUITests.testDocumentPreviewsAndRasterizedSVG`
  covers PDF, DOCX, XLSX and SVG through the synthetic file-picker seam. Reference states match
  `chat-document-card`, `chat-document-pdf-page-one`, `chat-document-pdf-page-two`,
  `chat-document-word`, `chat-document-sheet` and `chat-document-svg`.
- Parity review from the web reference and native views. The Apple viewer uses the native share
  sheet and macOS presentation conventions (allowed). Office snapshot layout varies by platform
  because the web paints a text/cell extract while Apple uses Quick Look Thumbnailing. iPhone,
  iPad and Mac rendering and thumbnail availability still need simulator/build evidence.

- User-testing fixes. `MeetingDateTests` and `ScrollTopTests` cover partial dates and menu
  restoration. `PeopleUITests` captures the compact grid, `WideningCirclesUITests` captures the
  restored controls, `GroupProfilesUITests` captures safety actions in About me, and
  `ContactPhotoUITests` and `ContactProfileUITests` capture crop and date precision.
  Apple reference state names match the web runner.

- December 11 user testing: `PeopleTests.testMapCameraSpanStaysWithinWorldBounds`,
  `PeopleUITests.testMapToggleShowsPeopleMap`,
  `ContactPhotoUITests.testSavedContactPhotoShowsOnTheGridCardAndTheMapPin` (reopens the map
  with a saved contact portrait),
  `LandscapeUITests.testWideTabSwitchKeepsOpenChat`,
  `PostComposerUITests.testScrollingPastThePostInputDismissesTheKeyboardAndKeepsDraft`,
  `AccountProtectionTests.testPasswordLoginWithEmailCodeSignsInWhenChatRefreshFails`, and
  `OfflineCacheTests.testTheFeedRestoresSmallAuthorThumbnailsOnlyForItsAccount`.
  The kit and its tests compile. The build Mac was unreachable for Simulator checks.
  The web references show the same chat alongside Posts and the feed after scrolling past the
  input. Allowed differences are MapKit tiles, the native keyboard, and device-local cache storage.

- Sharing and public posts (11 Dec 2026). Kit regression cases in `ProfileTests` and
  `PublicPreviewTests` cover whole-chat mutual eligibility, hosted and accepted events,
  and public cross-post permalinks. `PostSharingUITests` covers the fullscreen share and
  report actions, the eligible mutual chat list, event/project/space share panels, and the guest public heading, grid and
  map pin. Named screenshots have matching states in `frontend/scripts/apple-reference.mjs`.
  Code review compared the compact QR/link row, fullscreen drawer and reporting dialog,
  audience and platform links, and the public list and map with the web reference. Allowed
  differences are MapKit tiles, the native share sheet, and platform navigation and sizing.
  Simulator screenshots and the TestFlight app build remain pending.

- Drawing. `DrawingTests` covers the local shape recognizer and vector serialization.
  `DrawingUITests` covers two post sketches, chat sketch entry, public photo and background
  annotation, contact and gathering photo editors, and the crop-only private profile photo. `ChatMediaUITests` exercises the shared
  Draw tab. Named screenshots are `post-sketch-editor`, `chat-sketch-editor`,
  `chat-media-drawing`, `public-profile-drawing`, `profile-background-drawing`, `contact-crop-drawing`,
  and `event-cover-drawing`.
  These match the states registered in `frontend/scripts/apple-reference.mjs`.

- Events and Spaces card images: `EventsTests.testCatalogImagesUseOnlyPublicListingIDs`.
  The two catalog UI tests ran in the iPhone and iPad simulators on 11 Dec 2026.

- Offline chat history, feed cache and banner (8 Dec 2026). Kit: `OfflineCacheTests` (offline the
  whole saved history shows, not only deleted lines; back online the server history replaces it,
  the journal is read once per chat; the banner wording; the feed keeps only the newest 10 posts
  with their card media; a cached feed is only this account's and never replaces a loaded one).
  Simulator check (airplane mode / Network Link Conditioner, offline launch, offline chat open,
  back online) not run yet: no Apple test runs on the Mac. Launch argument `-SHOffline` starts
  with the offline banner for screenshots.

- Login with a passkey or a password, account protection (7 Dec 2026). Kit:
  `AccountProtectionTests` (card policy incl. the 7-day reminder and UserDefaults per account,
  recovery-key PDF lines/xref and last 4, copy and error sentences, `password_login` with and
  without a second step, `recover`, `account_protection`, `second_factor_set`,
  `authenticator_start/confirm`) and `PasskeysTests.testPasskeyLoginIsDiscoverableWithTwoAssertions`.
  UI: `LoginFormUITests` (passkey first, Email and Password always shown, "Forgot your password?"
  → recovery form; `testPasswordThenSecondStep` live only with `SH_LIVE_UI_TESTS=1`,
  `SH_LIVE_LOGIN_EMAIL`, `SH_LIVE_LOGIN_PASSWORD`), `SecuritySettingsUITests`
  (`testRecoveryKeyIsShownOnceAndSavedWithTheLastFourCharacters`,
  `testSecondFactorAuthenticatorThenPasswordOnlyAfterTheWarning`, new headings in
  `testSectionsAndSampleDevices`), `ProtectAccountUITests` (card off in tests unless
  `-SHProtectCard`, "Not now", dialog with the passkey first, recovery key saved). Named shots:
  `account-recover`, `security-recovery-save`, `security-authenticator-setup`,
  `security-second-factor-off`, `protect-card`, `protect-dialog`.

- Privacy policy for public-media hash matching (7 Dec 2026). The web and Apple resources match
  the canonical policy byte for byte. `LocalProfileTests.testPrivacyPolicyKeepsTheShieldDisclosureTogether`
  checks the disclosure's Markdown blocks. The iPhone, iPad and Mac settings tests check the
  bundled copy and capture `legal-privacy-csam`, matching the web reference. The bundled copy
  introduces no platform-specific wording or behavior. The native screenshots remain unrun.

- Compact post composer (7 Dec 2026). `CrosspostTests` covers the default global delivery timing.
  `CrosspostUITests.testCompactComposerKeepsActionsAndAttachmentsInOneRow` exercises the scroll
  row, the toolbar and the audience overlay. Reference states are `post-composer-composerCompact`
  and `post-composer-composerCompactSheet`. Allowed differences are the system photo picker,
  safe areas, and the macOS window overlay.

- Post audience and photo location (7 Dec 2026). `CrosspostTests` checks attachment-specific
  restrictions and shared text validation. `CrosspostUITests` covers the Everyone toggles, private
  audiences, and the photo-centered search. Named captures match the web composer references.
  Allowed parity exceptions are MapKit map tiles, the system photo picker, and native safe areas.

- Chat message states (7 Dec 2026). `ChatListCacheTests.testEncryptedListSnapshotKeepsMediaKindAndDeletedFlag`
  checks previews after a cache reload. `LiveSessionTests.testCancelledEnrollmentSendIsNeverRetried`
  checks that cancelling also removes a device-enrollment retry. The simulator results are recorded below.

- Account security and app lock (7 Dec 2026, docs/specs/account-security.md, mirrors web
  `security-settings.spec.ts`). New Settings group **Security** after "Privacy and security":
  Devices (this device first, "Signed in … · Active …", Sign out with a confirmation, Sign out of
  all other devices), Password and passkeys (Change password, Add a passkey), Recovery key
  (create/replace shown once in monospace with Copy and Done, remove), Security alerts (note), App
  lock (switch, Lock after Immediately/1/5/15 min/1 h, off by default). Changes answering
  `reauthentication_required` open "Confirm it’s you" (passkey, authenticator app or emailed code)
  and run again after it. A device signed out elsewhere (`device_signed_out`,
  `device_verification_required`) is wiped like a deleted account, with its own notice. Each app
  sends its platform once at start (`device_platform`: iphone, ipad, mac, watch). A tapped
  `kind: "security"` alert opens Settings → Security. Fixture demo: two sample devices ("This
  device", "iPhone") acting locally; guests see App lock and "Devices, password and recovery key
  are for accounts." New kit `SecurityTests` (device parsing and wording, sign-out ops, re-auth then
  retry, recovery key, password rules, remote sign-out wipe through `onDeviceSignedOut`, platform,
  app-lock timing, labels, storage and wipe) and `SettingsGroupsTests` updated; UI
  `SecuritySettingsUITests` (sections and sample devices, sign-out confirmation, password mismatch,
  recovery key once, app lock on and locking at the next launch via `-SHKeepAppLock`), screenshots
  `<device>-light-security-settings`, `-security-signout-confirm` and `-app-lock-settings` (web
  reference states of the same names); `SettingsMenuUITests` counts the new group. Kit and kit
  tests compiled on Linux (`swift build --build-tests`; `swift test` crashes in test discovery on
  this toolchain), app and UI test files syntax-checked (`swiftc -parse`) only. No Apple tests on
  the Mac. Parity: same copy, sections, ops and re-auth flow. Allowed differences: the app lock
  unlocks with Face ID, Touch ID or the device passcode (LocalAuthentication
  `.deviceOwnerAuthentication`, note "Unlock with Face ID, Touch ID or your device passcode.")
  where the web uses a PIN (platform/system flow); "this device" wording; passkey re-auth uses the
  OS passkey sheet. Both fixture demos ask "Confirm it’s you" once (any 6-digit code), then not for
  10 minutes; success messages are toasts on both. Remaining defect to check on the next Mac
  build: none known; the app target itself is first type-checked there.
- Media sync (6 Dec 2026, docs/specs/media-sync.md, mirrors web `media-sync.spec.ts` and
  `settings-menu.spec.ts`). New: kit `MediaSyncLogicTests` (paths, needed/read/refill order,
  known senders, gone errors, settings defaults and storage, usage, copy), `LiveMediaSyncTests`
  (core op arguments and results through a stubbed bridge: policy, items, ack, request, requests,
  refill, history, transfer), `MediaSyncDemoTests` (the web's demo seeds and stand-in server);
  changed `SettingsGroupsTests` (Storage & data before Data). UI `MediaSyncUITests` (not available
  → request → requested → photo; unknown sender tap; Storage & data defaults, notes, usage, delete
  file and chat with confirmation; transfer banner), screenshots
  `<device>-<appearance>-chat-media-not-available`, `-chat-media-requested`,
  `-chat-media-unknown-sender`, `-settings-storage`, `-chats-media-transfer` (web reference states
  in `frontend/scripts/apple-reference.mjs`, run with `?media-demo`); changed `ChatMediaUITests` ("Kept in the
  chat"), `SettingsMenuUITests`, `ShellUITests` (storage group). Kit and kit tests compiled on
  Linux (`swift build --build-tests`; `swift test` crashes at test discovery on Linux, existing),
  app and UI test files syntax-checked (`swiftc -parse`) only. No Apple tests on the Mac.
- People map: where-we-met pins, legend, own home address visibility (7 Dec 2026, Marco;
  docs/specs/people-map.md, web `people-map-met.spec.ts`). `PeopleUITests.testWhereWeMetPinsCardAndLegend`
  (handshake pin `map-pin-lena#met`, the tap card `met-card` with "You met at Neighbourhood Garden",
  View profile, legend `map-layer-home`/`map-layer-met` remembered across a relaunch with
  `-SHKeepMapLayers`; screenshots `people-map-met`, `people-map-met-card`). Kit `PeopleTests`
  (`testProfileAddressVisibility`, `testWhereYouMetPinsAndLayers`, `testMixedClusterKnowsBothKinds`)
  compiled on Linux (`swift build --build-tests`); app, Watch and UI test files syntax-checked only.

- Minimum age 16 and appeal dates (7 Dec 2026, Marco's legal kit): kit
  `LocalProfileTests.testConsentCheckboxConfirmsTheMinimumAge` (consent label `ConsentCopy.label`,
  the stored record keeps only the time and versions, versions `2026-12-07-draft`),
  `ModerationTests` (appeal state with the decision date, `appeal_decided_at` parsed); UI test
  `GuestSocialUITests.acceptConsent` checks the checkbox label. Web: `guest-name-signup.spec.ts`,
  `moderation-ui.spec.ts` (`StatementOfReasons` preview `appealDecided`).

- Private pictures on every own device (7 Dec 2026, Marco: the iPad showed the public picture and
  background after the iPhone replaced the private ones; docs/specs/profile-images.md "Own
  devices"). The core keeps own devices on the server's current private picture and background
  and reports `pending`; the app shows a loading fill (never the public one) and asks again with
  backoff; own media are re-checked every 3 minutes and when the app becomes active. New: kit
  `ProfileImagesTests.testAPendingPrivatePictureShowsNothingYetNeverThePublicOne`,
  `testThePendingOwnAvatarIsLoading`, `testPendingRetriesBackOffFromFiveSecondsToAMinute`,
  `testAPictureReplacedOnAnotherOwnDeviceShowsLoadingThenTheNewOneNeverThePublicOne`,
  `testAConnectionsNewerPrivatePictureOnItsWayShowsLoading`; UI
  `ProfileImagesUITests.testPrivatePictureAndBackgroundOnTheirWayShowLoading` (web reference states
  `profile-header-ownPrivateLoading`, `profile-header-connectedPrivateLoading`). Kit and kit tests
  compiled on Linux; the Linux test runner still crashes while listing the tests (as on main), so
  they did not run. No Apple tests on the Mac.
- Voice message transcript shows two lines in the bubble (7 Dec 2026, Marco), "Show more" only
  when longer (app `VoiceMessageView`, Watch `WatchVoiceTranscript`; web `chat-voice-playback.spec.ts`).
  `TranscriptionUITests.testReceivedVoiceMessageWithoutTranscriptIsTranscribedAutomatically` now
  also checks that a short transcript has no Show more. Files syntax-checked only.
- Event address and sign-ups (7 Dec 2026, misuse fix 6; docs/specs/events-projects.md "Address
  and sign-ups"; mirrors web `tests/real/events.spec.ts` "a house party"). New: kit
  `ItemsTests.testHiddenAddressesMapToTheAreaCircle`, `testSignupsWaitForTheHostAndCheckTheForm`,
  `ItemsLiveTests.testLiveSignupSendsAnswersAndTheHostDecides`; UI
  `EventsProjectsUITests.testAddressChoiceApprovalAndQuestionsAreSavedAndKept`. Kit and its tests
  compiled on Linux (the Linux kit test runner crashes while listing tests, as before). The
  SwiftUI app was not compiled (no Xcode on the dev server).
- Profile picture likes, replies and history (7 Dec 2026, docs/specs/profile-picture-history.md).
  New: kit `ProfilePicturesTests` (list/likes/reply parsing, `picture_reply` in chat bubbles and
  message requests, the exact copy, the carousel model, and the live ops against the fake core:
  `profile_pictures`, bytes by `picture:<id>`, like, likes, visibility, delete, `chat_send` and
  `message_request_send` with `picture_reply`, Reposition's `same_picture`); UI
  `ProfilePictureHistoryUITests` (demo: Christopher's 1 of 3, like 4 → 5, reply → chat with the
  quote, send, × drops it; your own past picture: Only me → Everyone, "Liked by", Delete →
  "Deleted."; screenshots `<device>-light-profile-picture-viewer`,
  `<device>-light-picture-reply-composer`, `<device>-light-own-past-picture`).
  Kit compiled on Linux (tests built, not run: the Linux kit test runner crashes while listing
  `CallTranscribeTests`, on main before this change); the parsing, copy and carousel cases were
  checked through a scratch program against the same kit (all matched). No Apple tests on the Mac.
- Voice message previews in the chat list (7 Dec 2026, Marco; docs/specs/voice-transcription.md
  "Previews", mirrors web `chat-list-voice-preview.spec.ts` and `voice-preview.spec.ts`). Rows
  (iPhone, iPad, Mac, Watch) show "🎤 0:07 · <transcript>" for sent and received voice messages,
  else "Voice message · 0:07", updating once the fallback or saved transcript exists; the
  encrypted chat-list cache keeps it; notifications carry it (core `voice_preview`). New: kit
  `ChatFilesLogicTests.testVoicePreviewShowsTheTranscriptElseTheLength`,
  `ChatListCacheTests.testCachedVoicePreviewKeepsItsTranscript`; UI
  `TranscriptionUITests.testChatListShowsTheVoiceMessagesTranscript` (web reference state
  `chats-voice-preview`). Kit compiled on Linux; the Linux kit test runner crashes while listing
  `CallsTests` (on main before this change), so the new kit cases were checked through a scratch
  program against the same kit (all matched). No Apple tests on the Mac.
- Notification permission in context (6 Dec 2026, docs/specs/notification-permission.md). New: kit
  `NotificationAskTests` (every case of `frontend/tests/unit/notification-ask.vectors.json` for
  `decide` and `banner`, wording, stored state incl. the web's JSON shape; run on Linux in a
  scratch package with only `NotificationAsk.swift`, 4/4 passed, because the full kit test binary
  aborts at discovery on Linux on the mixed-`@MainActor` classes `CallTranscribeTests` and
  `ChatClearTests`); UI `NotificationAskUITests` (nothing at launch; explanation card when a chat
  with someone else's message opens, Not now → banner, no second card, × closes the banner;
  reminder card with "Turn on in Settings" when denied; granted shows nothing; screenshots
  `<device>-light-notification-ask-explain`, `-remind` and `-banner`). Kit compiled on Linux, app
  and UI test files syntax-checked (`swiftc -parse`) only. No Apple tests on the Mac.
- Priority reports, removal requests, nude image blurring (7 Dec 2026,
  docs/specs/removal-requests.md, mirrors web `removal-request.spec.ts`). New: kit
  `RemovalRequestsTests` (reasons and words, readiness and op args, receipt and failures, the demo
  never dismisses priority reports, the blur policy); updated `LivePostsTests`
  (`testReportReasonsDisclosureAndToasts`), `ModerationTests` (`testReportSheetWording`),
  `SettingsGroupsTests`. UI: `RemovalRequestUITests` (Settings form to the receipt, screenshots
  `settings-removal` and `settings-removal-received`; the Privacy note), updated
  `PostActionsUITests` (sheet categories), `SettingsMenuUITests` (groups), `StickerPacksUITests`
  (priority reasons in a message report). The blur itself needs a device or simulator with
  Sensitive Content Warning on (Apple's test image); not automated.
- Calls only between people marked as met (6 Dec 2026, docs/specs/calls.md "Who can call whom";
  mirrors web `chat-call-locked.spec.ts` and `calls-met-only.spec.ts`). The server sends `met` per
  direct chat and refuses other calls with `403 not_met`; kit `Conversation.met` / `LiveChat.met`
  (also in the chat-list cache), `CallMet.lockedReason` with the web wording, `not_met` ends as
  "Calls are for people you’ve met in person."; app `LockedChatCallButton` (CallViews.swift): dimmed,
  "Not available", the explanation under the button for about 3 s after a tap and while a pointer
  hovers; an accepted demo message request is not met. New kit `CallMetTests`, UI
  `ChatCallLockedUITests` (screenshot `<device>-light-call-locked`, web state `call-locked` in
  `frontend/scripts/apple-reference.mjs`). Kit and kit tests compiled on Linux; app and UI test
  files not compiled. The Watch has no call buttons. Parity: same rule, wording and states on web
  and Apple; differences allowed (haptics none here; the web hint is a CSS tooltip, Apple an overlay).
- Chat files lose their metadata (6 Dec 2026, docs/specs/chat-files.md "Metadata"): no Swift
  change, since Apple sends files through the same core `media_begin` (`file: true`) as the web.
- Group calls, peer-to-peer mesh (7 Dec 2026, docs/specs/calls.md "Group calls", mirrors web
  `group-calls.spec.ts` (flows and real backend) and `group-call-levels.spec.ts`). New: kit
  `GroupCallsTests` (texts, levels 360p→120p from uplink/CPU/heat/battery, lines, notifications;
  start announces `join`, offers to larger ids and says hello to smaller ones, relay for members
  not met, same code from sorted fingerprints, "started" and last-out "completed" lines, leave;
  the incoming sheet with video full joins audio only, the camera needs a video seat; `call_full`;
  the one-to-one engine never answers busy for a group call; the demo); UI `GroupCallsUITests`
  (members join, verify, mute on your tile, minimise, leave and the two lines; three video seats;
  the incoming sheet with Join with camera off, Decline and the header's Join button; screenshots
  `group-call-active`, `-video`, `-incoming`, `-join` in light and dark matching the web states
  `group-call-*` in `frontend/scripts/apple-reference.mjs`). Kit and kit tests compiled on Linux
  (`swift build --build-tests`); app files (`WebRTCGroupMedia.swift`, `GroupCallViews.swift`, the
  call, chat and CallKit changes) and the UI test syntax-checked (`swiftc -parse`) only: the app
  compiles first on the Mac at the next batched TestFlight build. No Apple tests on the Mac.
  Parity: same states, texts, seats, signals and frame keys as the web (Apple and web devices meet
  in one mesh); allowed differences only (docs/specs/calls.md "Web and Apple differences": device
  signals for the video level, CallKit's incoming screen on iOS, SF Symbols, demo video drawn in
  SwiftUI). The Watch has no group calls (it starts one-to-one calls on the phone only).

- Disappearing messages for whole chats (6 Dec 2026, docs/specs/disappearing-messages.md, mirrors
  web `disappearing.spec.ts`). New: kit `DisappearingTests` (options and labels, top line, system
  lines, "Disappears in …", who may change it, demo change/stamp/prune, refused values and
  non-admins, live `expires_at`); UI `DisappearingMessagesUITests` (top line and chat info set the
  timer with a system line each, light and dark, screenshots `<device>-<appearance>-chat-disappearing-picker`
  and `-chat-disappearing-on` matching the web states of the same names in
  `frontend/scripts/apple-reference.mjs`; a 30 s message shows the timer and vanishes, older ones
  stay, still gone after a relaunch; a group admin sets 1 week). Kit and kit tests compiled on
  Linux (`swift build --build-tests`), app and UI test files syntax-checked (`swiftc -parse`) only.
  No Apple tests on the Mac.
- QR met connection heal (6 Dec 2026, docs/specs/private-profile.md "QR connect and self-heal",
  "Where we met"). The fixes live in the shared Rust core (vault refresh, picture keys, card heal,
  met-key grants, last-edit-wins "where we met", QR key kept at preview), tested against a real
  server in `crates/socialhub-server/tests/met_connection.rs`. Apple: `refreshPeerInterests`
  retries a failed read after 30 s (web parity), `syncNames` reloads contacts on
  `contacts_changed`, an online guest loads a connection's posts through the core
  (`LiveSession.authorPosts`, `AppModel.loadAuthorPosts`; web `real.ts authorPosts`), and the scan
  sheet shows who was scanned (QR photo, private name, "Connecting…") while the connection is made
  (web `ConnectionScanSheet.tsx .connection-scan-person`, identifier `connection-scan-person`).
  The private picture and background keys come with the QR record (core). New kit test
  `InterestsTests.testAFailedPrivateProfileReadIsRetriedAfterThirtySeconds`; compiled on Linux,
  not run (the kit test binary crashes at start on Linux). Parity: same core ops and texts on web
  and Apple; the Watch runs its own `LiveSession` on the same core (own device and vault), so it
  gets the vault refresh, card heal and agreed place (`WatchPeopleViews` "Where you met") with no
  Watch code.

- Post author picture opens the Posts tab (6 Dec 2026, mirrors web `posts-avatar.spec.ts`). New UI
  `PostAvatarTapUITests` (feed picture after About me was chosen → Posts tab, screenshot
  `<device>-light-post-avatar-profile-posts`; "Your latest post" picture → own profile Posts tab,
  `<device>-light-latest-own-avatar-profile`; the rest of the row opens the post) and Watch
  `WatchNavigationTests.testPostPicturesOpenProfilesAndTheRowOpensThePost`. No Apple tests on the Mac.
- Space and event mentions in chats (6 Dec 2026, docs/specs/chat-mentions.md). New: kit
  `ChatMentionsTests` (query detection, insertion, yours-first ranking with past events last,
  filtering order, mentions kept only while named, text runs, wire round trip and date labels);
  UI `ChatMentionsUITests` (picker yours first, filtering, pick and send, card opens the event,
  e-mail addresses and no-match text, "not available" through `-SHOpenEvent`; screenshots
  `<device>-<appearance>-chat-mention-picker`, `-chat-mention-received`, web states of the same
  names in `frontend/scripts/apple-reference.mjs`). Kit and kit tests compiled on Linux
  (`swift build --build-tests`); app, Watch and UI test files not compiled here. No Apple tests on
  the Mac.
- Profile links (6 Dec 2026, mirrors web, docs/specs/profile-links.md). New: kit
  `ProfileLinksTests` (format and old `/i/` links, owner matching for `acct:`/`public-preview:`,
  inspect request with the code in the body only, problems and copy) and `LiveProfileLinksTests`
  (own link stable and reset, a guest registers the device then starts a chat with no connection,
  the chat reopens with `existing`, "We've met in person" sends `profile_link_met`); UI `ProfileLinksUITests` (screenshots
  `<device>-light-guest-opens-link`, `-name-sheet`, `-guest-info-card`, `-owner-met-button`,
  `-settings-profile-link`; web proof states of the same names in
  `frontend/tests/real/profile-links.spec.ts`), updated `InviteLinksUITests` (profile link pill and
  copy, contact invites only), `MessageRequestsUITests` (no email toggle: requests are quiet),
  `GuestSocialUITests`, `ProfileUITests`, `LiveGuestUITests`. Kit and kit tests compiled on Linux
  (`swift build --build-tests`); app, Watch and UI test files `swiftc -parse` only. No Apple tests
  on the Mac.
- Ways to reach me, every form saves (6 Dec 2026, Marco: a Signal username link said "Couldn’t
  save. Try again."). Cause: `PrivateProfile.coreAccount` stored the local `id`, which the core's
  `contact_model::validate_account` refuses (`invalid_account`), so no account messenger could be
  saved with a live account (the demo skips the core). New kit tests
  `PrivateMessengersTests.testEverySignalFormSavesAsSignal` and
  `testStoredAccountsHoldOnlyTheKeysTheCoreAccepts`, updated `ContactLinksTests` (signal.me
  without a scheme, `http://`, `sgnl://`). Web: `tests/real/own-about.spec.ts` "every messenger
  form saves". Parity: none.
- Content notifications (6 Dec 2026, docs/specs/push-notifications.md "Content notifications").
  New: kit `ContentNotificationsTests` (the texts for opened and unopened previews, payload and
  thread parsing, the switches, the ops' arguments `notification_key_register`,
  `notification_settings{,_set}`, `chat_mute`, `muted_until` from the chat list, an HPKE round
  trip, and the shared vectors `frontend/tests/unit/notification-seal.vectors.json`, skipped while
  that file is missing, and on Linux) and `NotificationTypeSettingsUITests.testSwitchesDefaultOnAndToggle`
  (screenshot `<device>-light-settings-notification-types`; web reference: the
  `NotificationTypeSettings` component preview, `demo` variant). Kit and kit tests compiled on Linux (`swift build
  --build-tests`); app, extension and UI test files `swiftc -parse` only. No Apple tests on the
  Mac. Real delivery needs two signed-in devices on a TestFlight build and the server's sealing.
- Profiles from a group (6 Dec 2026, mirrors web `b47fa766`, docs/specs/group-chats.md "Profiles
  from a group"). New: kit `GroupProfilesTests` (copy, the guest direct-chat rule, the core's
  `anonymous` → `Person.guest`, the demo guest Anna asking first and saying hello) and
  `GroupProfilesUITests` (name and photo open the profile with Block and Report, Anna's guest card
  and one-to-one chat, Block asks then Unblock; screenshots `<device>-<appearance>-group-member-profile`,
  `<device>-<appearance>-group-guest-profile`, web reference states of the same names). Kit and kit
  tests compiled on Linux (`swift build --build-tests`); app, Watch and UI test files `swiftc -parse`
  only. No Apple tests on the Mac.
- Push notifications (6 Dec 2026, mirrors web, docs/specs/push-notifications.md). New: kit
  `PushTestTests` (the shared vectors `frontend/tests/unit/push-test.vectors.json`, the `push_test`
  op carries this device's token) and `PushTestUITests.testSendTestNotificationListsThisDevice`
  (screenshot `<device>-light-settings-push-test`; web reference: the `ReminderSettings` preview
  `tested`). Kit and kit tests compiled on Linux (`swift build --build-tests`); app and UI test files
  `swiftc -parse` only. No Apple tests on the Mac. Real APNs delivery needs the server key and a
  TestFlight build.
- Chat list instantly from an encrypted cache (6 Dec 2026, mirrors web, docs/specs/chat-list.md).
  New: kit `ChatListCacheTests` (one `chat_overview` request, the per-chat fallback for an older
  server, loading never claims "no chats" before a sync, previews in the background, snapshot
  round trip with row state, another account's list refused, nothing saved before a sync) and
  `LiveGuestUITests.testChatsNeverClaimEmptyBeforeTheFirstSync` (screenshot
  `<device>-light-live-chats-loading`; web reference: the `ChatListSkeleton` component preview and
  `frontend/tests/real/chat-list-cache.spec.ts`). Kit and kit tests compiled on Linux (`swift build
  --build-tests`); app, Watch and UI test files `swiftc -parse` only. No Apple tests on the Mac.
- Delivered and Read receipts (6 Dec 2026, mirrors web, docs/specs/chat-receipts.md). New: kit
  `ChatReceiptsTests` (Sent/Delivered/Read labels, "Read by 1 of 3" in groups, never Read while off,
  the reciprocal notes, receipts fetched after each read, read marked only while the chat is open
  and the app active, the default through the core, mirrored into the app state). Web reference:
  `MessageStatus` previews (`delivered`, `readBy`, `read`) and `frontend/tests/real/chat-receipts.spec.ts`.
  Kit and kit tests compiled on Linux; app and Watch files `swiftc -parse` only. No Apple tests on the Mac.
- Sent messages at once (6 Dec 2026, mirrors web, docs/specs/chat-sending.md). New: kit
  `LiveSendingTests` (the bubble is in the chat before the core answers, the core sends it under
  the bubble's id and the server's copy replaces it in place; failure, "Not sent · Retry" and retry
  with the same id; a lost answer never shows twice; quick sends stay in order; stickers; the
  mirror keeps only the app's uploading media bubbles). Web reference: the `MessageStatus`
  component preview and `frontend/tests/real/chat-sending.spec.ts`. Kit and kit tests compiled on
  Linux; app and Watch files `swiftc -parse` only. No Apple tests on the Mac.
- Post-quantum state in the UI (6 Dec 2026, mirrors web `b833e43b`, docs/reports/post-quantum.md
  §8). New: `EncryptionStateUITests` (incoming call in both states with screenshots
  `call-incoming-pq` / `call-incoming-classical`, the running call and Verify encryption; the
  `-SHPostQuantumCall` demo flag stands in for the core's `call_keys` answer), kit tests
  `EncryptionLabelTests` and `CallsTests.testTheEncryptionLabelFollowsTheCoresAnswer`. Kit and
  kit tests compiled locally.
- Deleting a chat sticks (5 Dec 2026, mirrors web `bd0936b6`, docs/specs/chat-reminders.md
  "Deleting a chat"; Marco: deleted chats came back with "Chat with … is waiting for your reply"
  because `LiveMirror` rebuilt the list from the server's `/chats`, which knew nothing of the
  deletion). `LiveSession.deleteChat` (core op `chat_delete`: server deletion marker, manual
  reminder and messages dropped), a 15 s guard against a chat list fetched before the deletion,
  `AppModel.deleteChat` for live chats (notifications withdrawn at once), dialog copy "removed
  from all your devices" for live chats. New kit test:
  `LiveRemindersTests.testADeletedChatStaysGoneWithoutRemindersUntilSomeoneWritesAgain`. Kit and
  kit tests compiled on Linux (`swift build --build-tests`), not run; app files syntax-checked
  (`swiftc -parse`). No Apple tests on the Mac (owner rule).
- **Clear chat for everyone** (6 Dec 2026, docs/specs/chat-clear.md): kit `ChatClearTests` (live
  clear through the core op `chat_clear`, the clear line text and decoding, the demo clear) and
  `ChatInfoUITests.testClearChatAsksFirstClearsForEveryoneAndLeavesALine` (new copy, "You cleared
  the chat"); `ChatMediaUITests` copy updated. Kit and kit tests compiled on Linux
  (`swift build --build-tests`).

- Profile verification, picture change and smaller models (5 Dec 2026, owner request): kit
  `PictureReplacedTests` (4; compiled with `swift build --build-tests`) and UI test
  `VerificationUITests.testTheCardAfterAReplacedPictureOffersVerifyAgainAndRestore` (screenshot
  `verify-card-replaced`, the web reference state of the same id; launch flag
  `-SHVerifyCardReplaced`). The picture comparison itself (`FaceMatch.comparePhotos` →
  `sh_face_compare_photos`) is the shared Rust code tested on Linux and through the web; the
  `-SHFakePhotoMatch same|different|unsure` flag stands in for it in UI tests.
- Chat info, Block, Blocked people, profile Share, chat viewer (5 Dec 2026, owner; web
  `7447b757`): kit `ChatInfoLogicTests` (tabs and empty copy, `linksIn` with `www.` → `https://`,
  trailing punctuation and a kept closing bracket, links newest first and once per message,
  deleted / view-once or timed / call / group lines left out, media/files/voice split newest
  first) and `PublicProfileShareTests` (who can be shared, `/u/<account>` and `/u/~<id>` links
  with no `#`, `k=`, token or key, `/u/` paths back to a person id); compiled on Linux with
  `swift build --build-tests`, not run (the Linux runner crashes in test discovery at the existing
  `ChatMediaLogicTests`). UI tests `ChatInfoUITests` (8): info in place of the chat with tabs and
  empty states and Back (`chat-info` light/dark), Clear chat asks first and returns to the chat
  (`chat-info-clear-confirmation`), Block → confirmation (`chat-info-block-confirm`) → note, no
  call button, no composer (`chat-blocked`) → Settings → Blocked people → Unblock
  (`settings-blocked-people`), Unblock from the note, Media and Links tabs with the viewer and a
  swipe-right close (`chat-info-media`), the viewer moving up/down and closing past the end,
  profile Share with link and QR code (`profile-share` light/dark), no Share on your own profile.
  Updated: `ChatMediaUITests` (Clear chat via chat info; `swipeUp` to the next item) and
  `MessageRequestsUITests` (no `chat-info-open` in a request chat). Web reference states
  `chat-info`, `chat-info-block-confirm`, `chat-blocked`, `profile-share` in
  `frontend/scripts/apple-reference.mjs`. Not run on the Mac.
  Parity (web ↔ Apple, compared from the web code and reference states): same order, wording,
  empty states, confirmation text, blocked note, Blocked people copy and Share link. Allowed
  differences only: the system share sheet (ShareLink) instead of `navigator.share`; "Copy" uses
  the system pasteboard; the confirmation is the app's own `ProfileConfirmDialog`; arrow keys on
  the tab row are web-only (keyboard shortcuts); the Mac viewer's up/down arrow buttons stand in
  for the web's Previous/Next buttons. Universal links: `/u/<id>` opens the public profile in
  People when the OS hands the link to the app, or when tapped in a chat; the live build's
  `apple-app-site-association` (infra/staging/Dockerfile) now lists `/u/*` next to `/s/`, `/i/`
  and `/g/` (takes effect with the next staging deploy). No parity defects known.
- Call transcription by one elected device, with an AI summary (12 Dec 2026, Marco;
  docs/specs/voice-transcription.md "Which device transcribes", "Summaries"): every device sends
  a `cap` signal (level 3 with a selected summary model, 2 speech model only, 1 browser on a computer, 0
  none; power 2 Mac or charging, 1 battery, 0 low battery or Low Power Mode) and all elect the
  same transcriber (level, power, id); a failed start sends level 0 and the next one takes over.
  It hears its microphone plus every other participant's stream (`VozCallTranscriber`, one Voz
  session per stream; group calls through `WebRTCGroupMedia.remoteAudioTracks`), and at the end
  `LocalCallSummarizer` (the selected model and shared quality guard) writes the summary,
  sent end-to-end encrypted as `call_summary_record`. A chat opened on a capable device writes
  missing summaries (`CallSummaryWriter.catchUp`). Group calls transcribe too (`GroupCalls.swift`,
  toggle and prompt on the group call screen). Views: `CallSummaryView` (sparkle, bullets, model
  note), rough and pending notes in `CallTranscriptView`. Kit tests `CallTranscribeTests` (+5:
  caps in the shared vectors with transcriber and action, election order and handover, stream
  speakers, summary record and missing calls, summary posted at the end, handover when the
  elected device can't start; the demo posts a summary) compiled with `swift build
  --build-tests`, not run (the Linux XCTest runner aborts at discovery on `@MainActor` classes).
  UI tests `CallTranscriptionUITests` (5, new screenshot `call-summary-*` matching web
  `call-summary`; `call-transcript-rough` is the web reference for the rough/pending notes, no
  Apple demo state yet). App files not compiled locally; first full compile is the next
  TestFlight build. Parity differences: none in behaviour; Apple can make summaries (web
  browsers cannot, so web shows only the pending note); the browser transcriber (level 1) is
  web-only by design.
- Call transcription (5 Dec 2026, owner requirement; docs/specs/voice-transcription.md "D.
  Calls"): kit `CallTranscribeTests` (6: the shared consent vectors
  `frontend/tests/unit/call-transcribe.vectors.json` read by both the web spec and the kit, texts
  and toggle, merging both streams into speaker lines, the received transcript's speakers, the
  live engine with a fake transcriber — ask, allow, stop keeps the section, ask again, mute, the
  sections sent at the end — and declining the other side's request; the demo) compiled on Linux
  with `swift build --build-tests`, not run. UI tests `CallTranscriptionUITests` (3; screenshots
  `call-transcribe-unavailable-light`, `call-transcribe-active-*`, `call-transcribe-stopped-*`, `call-transcribe-asked-light`,
  `call-transcript-*`, matching the web states `call-transcribe-*` in
  `frontend/scripts/apple-reference.mjs`). The app files were only `swiftc -parse`d on Linux; the
  first full compile is the next TestFlight build. Riskiest points: `VozCallTranscriber` and the
  WebRTC factory with an audio processing module (`LKRTCPeerConnectionFactory(audioDeviceModuleType:
  bypassVoiceProcessing:encoderFactory:decoderFactory:audioProcessingModule:)`, the
  `LKRTCAudioCustomProcessingDelegate` microphone tap and the `LKRTCAudioRenderer` on the remote
  track, checked against the webrtc-sdk m150 headers). Real transcription in a call (two Voz live
  sessions on one model, the microphone tap with the ADM) is unverified until a device check.

- AI labels on profile media and the AI-generated private picture (5 Dec 2026, owner rule): kit
  `ProfileImagesTests.testAnAiGeneratedPrivatePictureIsRefusedWithoutTryAgain` (the
  `image_ai_generated` mapping, the new sentence, no Try again, `showsAiLabel(for:)` never for the
  private picture; compiled on Linux with `swift build --build-tests`, not run) and UI test
  `ProfileImagesUITests.testAiGeneratedPrivatePictureOffersOnlyChooseAnotherAndCancel` (new
  preview variant `privateDoneAi`, screenshot `profile-image-picker-privateDoneAi`). The new web
  reference states `profile-header-ai-*`, `profile-card-ai-*` and `fullscreen-profile-picture-ai`
  in `frontend/scripts/apple-reference.mjs` have no native screenshot yet (no Mac test runs).

- Cross-posting through Buffer (5 Dec 2026, owner request; web/server/core `8e6b1ee8`): kit
  `CrosspostTests` (5) and the updated `SettingsGroupsTests` (compiled on Linux with
  `swift build --build-tests`; the Linux test runner crashes in test discovery at the existing
  `ChatMetTests`, so not run) and UI tests `CrosspostUITests` (4; screenshots
  `post-composer-crosspostPicker` in light and dark, `post-composer-crosspostPublic`,
  `post-composer-crosspostPrivate`, `settings-connected-demo`, matching the web states of the
  same ids in `frontend/scripts/apple-reference.mjs`) plus `SettingsMenuUITests` with the new
  "Connected accounts" group.
- Picture checks paused and the own private picture kept (5 Dec 2026, owner bug; `c6a6768a`,
  `ac56be61`): `ProfileImagesTests` asserts `503: image_check_paused` → `.paused`, its text
  ("Photo checks are paused on our side, …") and that it is not retryable (no Try again). The
  restore of a lost private picture and the username-sync fix are in the shared core (Rust
  tests `profile_images.rs`, E2B passed), so the app gets them with the next core build.
  Parity: web `REJECTION_TEXT.paused` and `BACKGROUND_REJECTION_TEXT.paused` = Apple
  `ProfileImageRejection.paused.text` / `.backgroundText`; no difference.
- `SharedFormattersTests` (main-thread hangs from per-row date formatters): run alone on Linux
  (3 passed, 5 Dec 2026), not run on the Mac.
- Group invite links (5 Dec 2026): kit `GroupInvitesTests` (5; compiled on Linux with
  `swift build --build-tests`, not run) and UI tests `GroupInviteLinksUITests` (6; screenshots
  `group-invite-link`, `group-invite-link-off`, `group-join-sheet`, `group-join-guest` and the
  `-SHGroupJoinPreview` states `group-join-guest-preview`, `group-join-signed-in-preview`,
  `group-join-waiting-preview`, `group-join-expired-preview` in light and dark, matching the web
  states of the same ids in `frontend/scripts/apple-reference.mjs`). Not run on the Mac.
- Group corrections (5 Dec 2026, Marco; web `04479e04`): kit `GroupChatsTests` (group of one,
  20-member cap and texts, recent people ordering and fill, no relationship labels) and
  `GroupInvitesTests` (approval default and old saved links, waiting texts, demo
  accept/decline/open joining, a full link), compiled on Linux with `swift build --build-tests`;
  the Linux test runner crashes in test discovery (`ChatFilesLogicTests`), so not run. UI tests:
  `GroupChatsUITests` `testNewGroupIsDarkAndNothingOverlapsIt`, `testTheNameIsRequired`,
  `testInvitePeopleShowsTheFourMostRecentWithoutLabels`,
  `testSkipMakesAGroupOfOneWithInvitePeopleAtTheTop` (the new create flow in the existing tests)
  and `GroupInviteLinksUITests` `testApprovalByDefaultThenOpenJoining`, `testDeclineAddsNobody`,
  `testAFullGroupLinkSaysSo` plus the `-SHGroupJoinPreview` states `waitingRoom` and `full`.
  Screenshots `chat-new-group` (now the name step), `chat-new-group-invite`, `chat-new-group-dark`,
  `group-chat-invite`, `group-join-request`, `group-join-waiting-room-preview`,
  `group-join-full-preview`, matching the web states in `frontend/scripts/apple-reference.mjs`.
  Not run on the Mac.
- dSYMs of every TestFlight build are kept on the Mac in `~/SocialHub-dSYMs/<build>/`.
- Chat camera (6 Dec 2026, owner request; web `ChatCamera.tsx`, `chat-camera.spec.ts`): the composer
  gets a camera button between the emoji toggle and the microphone (Signal's layout; hidden while
  typing or recording, hidden without a camera). iPhone and iPad open the system camera (photo,
  video, front/back, flash; the OS-owned flow the post composer uses), the Mac an in-app camera
  (`ChatCamera.swift`: tap for a photo, hold or Video mode to record, switch cameras). The result
  goes into the media composer and the normal encrypted send path; camera or microphone refused:
  a clear message (a video without microphone is recorded silent, and says so). Tests:
  `ChatCameraUITests` (`-SHTestChatCamera`: the simulator has no camera). Parity differences, all
  allowed: system camera UI on iPhone/iPad (OS-owned flow, replaces the web's in-app view); no
  flash on a Mac (no torch hardware); permission prompts are the system's. Not compiled or run
  yet: Mac build via the release queue, then a simulator check.


- Community spaces and events, honest empty texts (5 Dec 2026, owner request; web `f2da476`,
  Apple `454be89`, `909c6bd`): Spaces load the 500 listings nearest to the current city
  (`SpaceViews.publicPath(near:)` / `LiveSession.catalogSpaces(near:)` = web `spaces?limit=500&lat&lon`);
  `CommunityListingSource` shows Website, the source link and the data credit
  (`ListingAttribution.text` = web `listingAttribution`, ids `community-listing-website`,
  `-source`, `-attribution`); `CommunityMap` no longer shows "No matching places"; Events,
  Spaces and profile tabs use `GatheringEmpty.text` (= web `gatheringEmptyText`: "No … match
  your search." only with a search, interest or Interested filter, else "There are no events/spaces
  yet." or the profile's own text). Kit tests: `GatheringEmptyTests` (compiled locally with
  `--build-tests`). UI tests: `LiveCatalogUITests` (`SH_LIVE_UI_TESTS=1`, guest and signed-in
  against staging: event and space cards, no map message, empty search text).
  Simulator run 5 Dec (build Mac, `3ed78d67`, iPhone 17 + iPad, iOS 26.5): guest Events/Spaces passed
  on iPhone (community events in Berlin with "Community listing", pins and clusters), signed-in passed
  on iPad; the two other device runs failed in test steps only (iPhone: the login sheet's e-mail field
  was not typed into yet; iPad: the shared filter panel's field is `filter-search`), both handled
  since. **Why Events were empty:** TestFlight builds up to 202612040342 (`21912ec`) predate the
  community events (server/core `7746e2d`, Apple `6962d5e`): the guest path read only `events` from
  `/public/events`, the core's `events` op returned no community listings, and the old empty text said
  "No events match your search." for every empty list. 202612041311 and later show them.
  Parity pass (web `f2da476` vs Apple `454be89`/`909c6bd`): same empty texts, attribution line,
  Website link, nearest-500 spaces and no map message. Allowed differences: Apple Maps tiles (native
  1.4) and "this device" wording; none other.
- Crop before upload (5 Dec 2026, owner request; web `2df6577`, docs/specs/profile-images.md
  "Crop before upload"): profile pictures and backgrounds, private and public, are cropped on the
  device and only the crop is prepared and uploaded. Kit: `ProfileCrop.swift` (= web
  `profile-crop.ts`: `rect`, `isWhole`, `croppedSize`, picture/background sizes, editor `layout`,
  `moved`, `frame`, `displayRect`, copy), picker models with a `cropping(preview, point, fresh)`
  state, `Prepare = (Data, CropPoint)`, `validate`, `reposition()` (pictures: the saved large size
  via `ProfileImageBackend.largeProfileImage`; backgrounds: the saved header at `crop.header`),
  backgrounds saved with both stored crops centred (no crop-only reposition any more). App:
  `ProfileCropViews.swift` (`ProfileCropEditor`: square + circle or header frame + curve + dashed
  portrait, dimming outside the frame and lighter in its corners, drag, pinch, slider, arrow/+/−
  keys, VoiceOver adjust and move actions; `CroppedProfileMedia` for full screen),
  `ProfileImageProcessing.preparePicture(_:crop:)` / `prepareBackground(_:crop:)` (CGImage crop of
  the oriented picture, decoded only as large as needed, re-encoded JPEG without metadata), the
  editor in `ProfileImagePickerView`, `ProfilePictureSlotView` (full window and slot) and
  `ProfileBackgroundPickerView` (replaces the two-frame `BackgroundCropEditor`), Reposition on
  picture pickers and sheet slots, full screen of backgrounds cut to `crop.header` for older
  uploads (own sheet and `ReadOnlyProfileMediaViewer` via `VisibleProfileMedia.crop`), profile
  pictures full screen as the circle's centred square (`ProfileImageFill`).
  Kit tests (compiled locally with `--build-tests`): `ProfileCropTests` (same cases as
  `tests/unit/profile-crop.spec.ts`), `ProfileImagesTests` (crop, only the crop prepared, original
  dropped, retry without a new cut, reposition from the large size, cancel, refused file),
  `ProfileBackgroundsTests` (crop, rejection, retry, reposition uploads a new crop with centred
  stored crops, older background starts at its header crop). XCUITests: `ProfileImagesUITests`
  (`cropping`, `repositioning`, Reposition on `done`, step `privateCropping`),
  `ProfileBackgroundsUITests` (`testCroppingShowsTheHeaderFrameAndSavesTheCrop` with pinch and
  drag, `repositioning`, sheet `pictureCropping`, `backgroundCropping`, Reposition in the picture
  sheet). Screenshots `profile-image-picker-cropping|repositioning`,
  `profile-photos-step-privateCropping`, `profile-background-picker-<variant>` and
  `profile-media-sheet-pictureCropping|backgroundCropping` = web states in
  `frontend/scripts/apple-reference.mjs`. Parity differences: the system photo picker (allowed:
  OS-owned flow); defects with follow-ups in "Pending web changes": no mouse-wheel zoom in the
  editor on the Mac (trackpad pinch, slider and +/− work), and the bare previews draw the existing
  landscape picture where the web uses its new 1600 × 1000 `widePicture` SVG. Not
  testable in UI tests without the live core: the uploaded sizes and missing EXIF (covered by the
  web's `tests/real/profile-images.spec.ts` / `profile-backgrounds.spec.ts` against the same core
  ops, and by the kit's prepare-call tests).

- On-device transcription with Voz (5 Dec 2026, docs/specs/voice-transcription.md Phase 2): the
  sender's device transcribes right after Stop and sends the transcript inside the message (waits
  at most 10 s after Stop, never for a model that isn't ready); received voice messages without one
  are transcribed automatically and saved encrypted; the model arrives by Background Assets
  (`SocialHubAssets` extension) or the app's own download, no prompt. Kit:
  `OnDeviceTranscriptionTests` (`VozAssetsTests`, `TranscriptionLanguageTests`,
  `SenderTranscriptRuleTests`, `TranscriptLookupTests`, `RoutedSpeechTests`); the kit compiled on
  Linux with `swift build --build-tests`, tests not run. UI: `TranscriptionUITests` (fake engine
  `-SHTestTranscriber`: hold-and-release sends with the transcript under the sent voice message;
  a seeded received voice message gets its transcript without a tap; `-SHTestTranscriberDownloading`
  shows `speech-model-progress`). On a device: the Background Assets download after a TestFlight
  install (Settings → the note shows the percentage), the first transcription after install
  (Neural Engine specialisation 10–30 s), German and English quality, a Mac build without the app
  group capability (falls back to the SDK download).
- Voice message playback (5 Dec 2026, Marco, like Telegram; web `351dc0c`): the bright played part
  of the waveform moves every frame (TimelineView reading the player), tap or drag seeks; one voice
  message plays at a time and the next voice message from the same sender starts by itself and
  scrolls into view (kit `VoicePlayback`, same rule as web `voice-playback.ts`); the transcript's
  first line with Show more (`voice-transcript-more`). Kit: `VoicePlaybackTests`. UI:
  `VoicePlaybackUITests` (autoplay of two consecutive own voice messages; starting one pauses the
  other; a text in between stops the chain). Parity: under a received message without a
  transcript the web offers "Transcribe here" (a rough one made in the browser by Whistle; Marco,
  7 Dec 2026, docs/specs/voice-transcription.md "Web"); Apple transcribes it on the device instead
  (allowed: the native app has the better on-device model).
- Rough web transcripts (11 Dec 2026): a transcript the web saved with `rough` shows "Rough
  transcript" under it (`voice-transcript-rough`, Watch `watch-voice-transcript-rough`; web
  `.cf-rough`, reference state `chat-voice-rough`), and `TranscriptLookup.needsFallback` treats it as
  missing, so this device transcribes the voice message again with Voz and replaces it. Kit:
  `OnDeviceTranscriptionTests` (rough needs a fallback), `testTranscriptsAreSavedThroughTheCoreAndListedPerChat`
  (`LiveSession.savedTranscripts` keeps `rough` and the language). Written but unrun (owner rule).
- About me story (5 Dec 2026, owner request; web `1945ae5`, server/core `d3599ad`): new
  `AboutStoryUITests` (`testPromptCardsAreAddedReorderedEditedAndDeleted`: add three prompt cards,
  Move up / Move down, drag the handle above the first card, edit with the n/250 count, delete,
  order kept when About me is opened again; screenshots `own-story-empty` and
  `own-story-prompt-form` = web `apple-reference.mjs` states; `testTheStoryHoldsAtMostTwelveItems`).
  Kit `AboutStoryTests` (compiled locally): the prompt catalog equals
  `frontend/src/lib/story-prompts.json`, split/merge with private `after` anchors, moves and drag
  drop positions, the public change and server/directory shapes, saves only the list that changed.
  Live public/private visibility, the linked project and photos for connections and strangers are
  covered by the web's `tests/real/about-story.spec.ts`.
- Landscape on iPhone and iPad (5 Dec 2026, owner request; web `frontend/src/lib/landscape.css`,
  `tests/flows/landscape.spec.ts`): iPhone now supports landscape left/right (`project.yml`).
  New `LandscapeUITests` rotate with `XCUIDevice.shared.orientation` and take
  `<device>-light-landscape-<state>` screenshots (devices `iphone-landscape`,
  `iphone-promax-landscape` from a ≥ 900pt-wide window, `ipad-landscape`) of People, Posts,
  Events, Spaces, Chats (and People turned the other way), the People map, Settings and Account,
  someone's profile with About me / Events / Projects, the own profile, Share, an event, a space, a
  chat, a call, the post and event composers, Add contact, the profile picture and background
  viewers, the post media viewer, the chat media composer and viewer, and guest signup. Checks:
  tab bar, + button, menu, profile photo, filter and chat controls on screen and ≥ 44pt from both
  edges on iPhone (notch / Dynamic Island), the profile name visible without scrolling (compact
  header), the share name visible, a ≥ 900pt screen keeps the list beside the profile, viewers
  cover the window after rotating back and forth. Kit test `LandscapeLayoutTests` (screen width
  with insets → side by side from 900pt like the web viewport, short landscape ≤ 500pt, share
  sizes and columns, 45% cover cap, compact header circle). Web reference states
  `landscape-*` in `frontend/scripts/apple-reference.mjs` (no web reference for the chat media
  and signup shots). Screenshot command: "Landscape screenshots" below.

- About me edited in place (5 Dec 2026, owner request; web `91ea5fe`, server `6d1d91a`): new
  `OwnAboutUITests` (`testNoEditProfileButtonAndTheNameEditsInPlace`: no Edit profile button,
  no camera badges in the fixtures demo, the header name opens About me editing the private name;
  `testAboutCityAndPublicNameAreSavedInPlaceAndKept`: the private text with its counter and ✓
  Save, Cancel restores, the home city from a suggestion, the public name saved on leaving the
  field, all kept after switching tabs, screenshot `own-about-edit`;
  `testAWayToReachYouOpensItsLinkAndCanBePublic`: "+" adds Telegram with "Show to everyone",
  the status line, the circle opens its link and carries the globe;
  `testEventsAndProjectsTabsSayWhatIsEmptyAndUseTheSharedPlus`: own Events "+" opens the event
  composer, someone else's Projects has no "+" and says "No projects yet.";
  `testOtherPeoplesAboutShowsOnlyACityAndNoBadges`). Kit tests `OwnAboutTests` and
  `OwnProfileStoreTests` (public link mapping and safe links, only the sent keys in
  `public_profile_set`, serialized merged private-profile saves, friendly errors, the public-link
  list after a messenger save, other people's text and From line, the demo copy). Updated for
  the change: `ProfileUITests`, `InterestsUITests` (interests edited in About me),
  `GuestSocialUITests` (the guest's name edited in place). Parity differences (allowed): the
  text field keeps native keyboard behaviour (on iPhone a tap outside a field doesn't end editing
  until the keyboard is dismissed or another field is tapped; Return saves single-line fields,
  Esc cancels with a hardware keyboard); "Show to everyone" is a custom check row instead of a
  browser checkbox. Not covered by a native test: the camera badges on an editable account
  (needs a signed-in live account; web `tests/real/own-about.spec.ts`).
  Superseded on 5 Dec 2026 by the audience switch below: `testAWayToReachYouOpensItsLinkAndCanBePublic`
  and the "Show to everyone" check row are gone.

- About me: one audience switch, circles always shown, no re-upload prompt (5 Dec 2026, owner
  corrections after TestFlight): own About me (accounts and the fixtures demo profile) has ONE
  switch at the top, "People you’ve met" / "Everyone" (`about-audience`, segments
  `about-audience-met` / `about-audience-public`, default met) with one muted note
  (`about-audience-note`); guests get no switch and the guest note. Below it each field shows only
  the chosen version (about-private/about-public, city-private/city-public,
  name-private/name-public; no per-field caption or hint; `AboutFieldView` keeps the count,
  Saved and errors). Ways to reach me: met = every entry (public ones with the globe), + adds a
  private one; Everyone = only public ones, + adds and publishes, the add form lists the private
  ones as "Or show one you already have" chips (`private-show-<type>`), × hides from everyone.
  Story: met = whole story (public cards with a globe), Everyone = public cards only; new cards
  get the tab's audience, the form's visibility segment is gone, reordering on Everyone moves only
  public cards. Interests: Everyone shows only public ones. `OwnSharedMessengersView` is now a
  VStack that always exists (the old `Group` had no children before the load, so its `.task`
  never ran and the circles never appeared); the + is disabled until the private profile has
  loaded. The legacy "Upload your picture again for a sharper full-screen view" line and its
  Replace are removed from the own profile and the picture sheet (`LegacyPicturePrompt` deleted;
  the kit's `ProfileImageCopy.legacyPrompt`/`legacyReplace` too: legacy pictures are backfilled
  silently by the server and the shared core, docs/specs/profile-images.md "Sizes"). New/updated
  `OwnAboutUITests`: `testOneAudienceSwitchShowsOneVersionOfEachField` (screenshots
  `own-about-met`, `own-about-everyone`), `testWaysToReachYouShowTheHeadingAndPlusWithNoEntries`
  (screenshot `own-about-messengers-empty`),
  `testAWayToReachYouIsPrivateOnTheMetTabAndCanBeShownToEveryone`,
  `testNoReUploadPromptOrStrayReplaceOnTheOwnProfile`, and
  `testAboutCityAndPublicNameAreSavedInPlaceAndKept` switching tabs. Kit `OwnAboutTests`
  (compiled locally with `swift build --build-tests`, not run): the switch copy and guest
  fallback, entries per audience, publishable chips, show/hide links, publish on save, story per
  audience and public-only reorder. Parity differences: allowed — the switch is a custom two-tab
  track (no stock Picker); native keyboard behaviour as before.

- Post audio drafts on iPhone, iPad and Mac use the same play, waveform, duration and close
  layout as the web composer. Recorded speech joins the regular post field, and removing the clip
  preserves that text. The inline composer hides the floating view and add buttons while expanded.
  Native haptic feedback on supported devices is an allowed difference. The Watch composer uses
  system text entry and has no audio attachments or feed controls to mirror.
- "Your latest post" as a compact row (5 Dec 2026, owner decision; web `LatestOwnPost.tsx`):
  new `LatestOwnPostUITests` on iPhone and iPad in light and dark
  (`testTextRowHeadingAndOpenInPlace`: heading in the city heading style, row at most avatar
  47 + 16 pt, no thumbnail for the text-only fixture post, no "Lena commented on your post", the
  row opens the post dialog with comments and closing keeps the row's frame;
  `testGridShowsOneRowOfOwnMediaAndNoOwnTilesBelow`: one own media tile per column on one line,
  none again in the others' grid, no tile for the text-only post;
  `testMediaRowShowsThumbnailAndOpensViewer`: a published photo shows `latest-own-thumb` and
  opens `media-viewer` with its like button). Screenshots `posts-latest-row`,
  `posts-latest-row-media`, `posts-latest-open`, `posts-latest-grid`. Shared helpers
  `latestRow(_:containing:)`, `openLatestOwnPost(_:)` and `assertOwnGridRow(_:)` (extension of
  `SocialHubUITestCase`). Updated for the row: `PostsDiscoveryUITests`, `PostPlaceUITests`,
  `AiMediaFilterUITests`, `PostsUITests.testMediaGridGeometryAndPostDetail` (no own tile in the
  others' grid), `PostActionsUITests` (delete and blocked note in the post dialog),
  `PostAuthorTapUITests` and `PostSharingUITests` (the own post's icons, share, options and
  name in the post dialog the row opens), and the Mac `PostsDiscoveryUITests`
  (`testWidePublishAndLatestOwnPost` replaces `testWidePublishAndCommentLinks`; own grid row;
  the media row's thumbnail and viewer; `testWidePostPlaceMapFocusAndOwnProfileMap` replaces
  `testWidePostPlaceMapFocusAndOlderOwnPosts`, the own profile map now reached by the own post
  link; `posts-older-own-link` dropped).

- Profile picture sizes (5 Dec 2026; web 1b3eff7, server/core 635f655): pictures are prepared in
  three sizes (`ProfileImageProcessing.preparePicture`; kit `ProfileImageSize`,
  `ProfileImageLimits.pictureSize`, `PreparedProfilePicture`) and sent as `profile_image_set
  {kind, small, medium}` + large bytes. Avatars keep the small size; People cards (`CardAvatar`)
  and the picker circles load medium, the own picture sheet's full screen loads large
  (`SizedProfileImageFill` → `LiveSession.profileImagePath`, cached; seeded after an upload). A
  picture saved before the three sizes (`ProfileImageStatus.legacy`, `OwnProfileImage.sizes`)
  shows the line "Upload your picture again for a sharper full-screen view." in the sheet;
  `LegacyPicturePrompt` is ready for the profile page. Background header size 1600 → 2048 px.
  Kit tests: `ProfileImagesTests` (sizes math, retina selection, status sizes/legacy, the set
  call, own and peer sizes loaded once, legacy own picture), `ProfileBackgroundsTests` (2048).
  Kit compiled on Linux (`swift build --build-tests`); app files not compiled here. Parity:
  same sizes, places and copy; pending wiring in ProfileHeaderView (circle: medium) and the
  read-only full-screen picture in ProfilePage (large), owned by the profile chat.

- Event duplicate check, "Is it one of these?" (5 Dec 2026; web `EventComposer.tsx`,
  `lib/similar-events.ts`, 8ff04a9; server `GET /events/similar`, e20e3a7): publishing an event
  for everyone looks once (title, start and place; at most two seconds, never while typing and
  never for another audience, 26 Dec; until the core's own two-second
  limit ships, `c4d286720`, a hanging search can still delay the request after it) and shows at most five public events of other people with cover, date, time and
  place; picking one closes the composer and opens that event (`AppModel.openSimilarEvent`, the
  live event joins the list first), "None of these, create mine" publishes. Live: core
  `events_similar` (`LiveSession.similarEvents`); signed out `/public/events/similar`; demo: kit
  `SimilarEvents.matches` (the server's rules). Kit: `SimilarEventsTests` (words, title/date/place
  rules, own/private/over excluded, at most five, online vs a chosen place, core args and the
  public URL with `+` escaped). UI: `EventsProjectsUITests.testSimilarEventsSuggestOpenAndCreateAnyway`
  and the named state `event-composer-similar` (`-SHEventComposer similar`, web reference state of
  the same name). Kit compiled on Linux (`swift build --build-tests`; `swift test` crashes in test
  discovery on this Linux toolchain, so not run); app files `swiftc -parse` only. Parity: same
  copy, rules, limits and flow; allowed difference: none. Possible small difference to check
  on a device: a live suggestion's cover appears once `loadLiveMedia` fetched it (a plain tile
  until then); the web registers the cover with the result.

- Projects by link (5 Dec 2026; web `ProjectDetail.tsx` `projects.get`, 3c03d0d): a project page
  opened from a link or a notice is fetched by id (`LiveSession.project(_:)` → core `item_get`,
  decrypted for met/close audiences; kept under `LiveSession.openedKey`; `AppModel.loadProject`);
  `ProjectDetailScreen` shows "Loading the project…" and, when it isn't shared with this account,
  "This project isn’t available. It may have been deleted, or it isn’t shared with you." Kit:
  `ItemsTests.testProjectsSaveReloadTheOwnListAndOpenByLink` (a met project saved with a photo
  reloads the own list with audience and AI label; open by id; not shared → nil). Bridge: the
  exact Apple op sequence (photo upload, `item_create`, `author_items` "me", a connection's tab
  and `item_get`, a stranger refused, the AI label on a public project) in
  `crates/socialhub-server/tests/apple_core.rs`
  `apple_projects_reach_the_own_tab_connections_and_not_strangers` (E2B). The + on the own
  Projects tab and the composer were already covered by
  `EventsProjectsUITests.testProjectCreateEditAndDelete`. Kit compiled on Linux
  (`swift build --build-tests`); app files `swiftc -parse` only.

- Voice messages, hold to record (5 Dec 2026; web `frontend/src/lib/voice-hold.ts`, 9fc7175):
  the microphone is a press-and-hold gesture (`MessageComposer.micButton`, `DragGesture` with
  `minimumDistance: 0`, kit `VoiceHold`: cancel 110 pt left, lock 80 pt up, tap < 0.4 s shows
  "Hold to record"); the hold strip with the timer and "‹ Slide to cancel" replaces the field
  while held (the microphone stays in the hierarchy so the gesture survives), the lock and an
  enlarged microphone float above; locked shows the existing strip and Send stops and sends.
  VoiceOver activation records hands-free. 5-minute soft limit with a countdown for the last 30 s
  and `VoiceSessionLogic.limitNote`. Waveform in the bubble resampled to fit
  (`ChatFilesLogic.fit`, Canvas; it was 64 capsules squeezed to ~0.3 pt, invisible). Audio session
  activation off the main thread (`AudioSessionGate`) for voice playback, the preview, recording
  start and resume (Marco's 971 ms hang, TestFlight 202612041029). "Not sent · Retry" shows the
  reason and code (also logged under `dev.socialhub.app`/`chat-send`). Kit: `VoiceHoldTests`
  (thresholds, timer text, limit note, `fit`). UI: `VoiceHoldUITests` (hold and release sends,
  slide left cancels, slide up locks then Send, a tap shows the hint; screenshot
  `<device>-light-voice-locked`; `testQuickTapHintIsWholeInDarkMode`: Marco's 7 Dec 2026 light
  strip after a mic tap was the hint clipped by the composer, now a whole hint in its own row on
  the right with the web's shadow, screenshot `<device>-dark-voice-hold-hint`). The recorder
  itself (permission read, create, prepare, record, pause, stop, delete) runs on the
  `AudioSessionGate` queue too, and a chat with the mic button prewarms the recording category
  (Marco's 588 ms hang on a mic tap; the synthetic UI-test recorder can't measure it); `VoiceBackgroundUITests` and `ChatFilesUITests` start
  recordings with `recordHandsFree` (press, slide up) instead of a tap. Bridge: the exact Apple
  op sequence for a 7 s voice message is tested end to end in
  `crates/socialhub-server/tests/apple_core.rs` (E2B). Kit compiled on Linux
  (`swift build --build-tests`; the Linux XCTest runner crashes in discovery, so unrun); app and
  UI test files `swiftc -parse` only. Allowed differences: haptics on start, lock and cancel
  (native-only 2); keyboard Enter on the web vs VoiceOver activation for hands-free.

- Viewer video autoplay with sound (Apple-only fix, 5 Dec 2026; the web already did this): opening
  a video post plays it at once with sound, moving to another video plays that one, closing hands
  the feed back its ambient, muted autoplay. `PostVideoPlayback` shows "playing" at once
  (optimistic), switches the session to `.video` off the main thread (`AudioSessionGate`) and calls
  `play()` once that is done and the item is ready; the chat media viewer plays only the page in
  view, with sound. UI: `PostMediaViewerUITests.testViewerAutoplaysOnOpenAndAfterSwipe` ("Pause
  video" right after opening, after swiping back and after swiping to the next video post; time
  advances). Web counterpart: `frontend/src/lib/components/PostMediaViewer.tsx`. App and UI test
  files `swiftc -parse` only. Allowed difference: the native viewer plays through the silent
  switch (playback category); the web has no silent switch.
- Media crash hardening (Apple-only, 4 Dec 2026; no web change): Kit:
  `PostComposerTests.testVideoDisplayPixelsRejectNonFiniteAndEmptyEdges` (a video track with a
  NaN, infinite or empty display size is reported unreadable instead of trapping).
- People card hover (4 Dec 2026, fixes the saved-contact regression from `3208cb2`): every People
  card (saved contacts included) shows the large profile picture at rest; pointer hover on iPad and
  Mac shrinks it into the corner and reveals the background from `ProfileBackgrounds.display`
  (`CardCover`), reduce motion swaps without animating, touch keeps the large picture. Mac UI:
  `PeopleCardHoverUITests.testHoverRevealsTheBackgroundAndRestoresTheLargePicture` (attachments
  `mac-light-people-card-rest`, `mac-light-people-card-hover`). The existing
  `ContactPhotoUITests` screenshot `people-contact-photo` now shows the large contact picture.
  Web counterpart: `frontend/tests/components/profile-card-modes.spec.ts`. Allowed difference:
  none beyond native pointer handling (`.onHover`; the web gates hover on `(hover: hover) and
  (pointer: fine)`).

- Time-aware event suggestions in the shared place picker (web and Apple together, 4 Dec 2026):
  events only from 2 h before the start until 2 h after the end (3 h assumed without an end time),
  spaces always, labelled "Event · now", "Event · starts in 40 min", "Event · ended 1 h ago",
  "Space · hackerspace". Logic in SocialHubKit `PrivateProfile.gatheringLabel` /
  `nearestGathering(to:in:now:)` (web `frontend/src/lib/gathering-geo.ts`). Kit:
  `GatheringSuggestionsTests` (all cases) and the updated
  `ConnectFlowTests.testAnEventOrSpaceWithin300MetresIsPreferred`; kit compiled locally
  (`--build-tests`). Parity differences: none (the web now also keeps the nearby event or space
  when map places fail to load, as Apple did).
- One row per place in the place picker (web and Apple together, 7 Dec 2026): a nearby space that
  is also a map place (same name within 30 m, e.g. xHain the space and xHain the hackerspace) is
  listed once, as the space, with the map venue's address, city and country filled in; an event
  at a venue still keeps the venue. Kit `PrivateProfile.samePlace` / `mergeGatheringVenue` (web
  `gathering-geo.ts` `samePlace` / `mergeGatheringVenue`), kit test
  `GatheringSuggestionsTests.testASpaceThatIsAlsoOnTheMapIsListedOnceWithTheMapCity` (compiled with
  `--build-tests`, unrun); `PlacePicker.swift` only `swiftc -parse`d. Parity differences: none.
- Message requests written in the regular chat (web `f1c9cbd`, ported 4 Dec 2026;
  docs/specs/message-requests.md): Message on a stranger's profile opens a normal chat
  (`request:<person id>`, built on the device from the sent requests in SocialHubKit
  `RequestChats`, never sent to the server as a chat id) with the hint above a text-only composer;
  the first message is the request, then "Request sent · waiting for <first name>" in the header and
  in place of the composer; the accepted request's real chat replaces it (an open one switches).
  `MessageRequestSheet.swift` is gone. Kit: `RequestChatsTests` (draft left out of the list until
  open, sending, waiting, hand-over once the real chat is here, a gone request, the live mirror
  keeps request chats, copy). UI: `MessageRequestsUITests.testMessageOnAStrangersProfileOpensARequestChat`
  (fixture person marked a public stranger with `-SHPublicStranger amina`); screenshot states
  `request-chat-draft`, `request-chat-waiting` (web `RequestComposer` preview default and
  `waiting`). Also from web `10609af`: a stranger's public profile opens Posts as a list.
  Allowed differences: haptics on send (native); stickers in the emoji panel say "Message
  requests are text only" when tapped (the web panel ignores the tap).
- Public profiles in People and message requests (web `9e169ed`, ported 4 Dec 2026;
  docs/specs/message-requests.md). Kit: `PublicDirectoryTests`, `LivePublicDirectoryTests`,
  `MessageRequestsTests` (incl. `testChatMessageCarriesTheRequestFlag`, `testReportKindAndBanner`),
  `LiveMessageRequestsTests` and the directory cases in `PeopleTests`. UI: `MessageRequestsUITests`
  (`testMessageRequestCardIsFirstInTheOneStackWithItsMessageAndCount`,
  `testAcceptOpensTheChatStartingWithTheRequest`, `testDeclineOffersBlockAndReportThenUndoInSettings`,
  `testBlockFromTheMenuAsksFirstThenRemovesTheRequest`, `testReportFromTheMenuOpensTheReportDialogForTheMessage`
  (renamed for the one request stack, 11 Dec 2026),
  `testMessageOnAStrangersProfileOpensARequestChat` (replaced the sheet test on 4 Dec 2026), `testSettingsTogglesSave`,
  `testEmailToggleForMessageRequests`). Screenshot states: `people-message-request-card`,
  `message-request-accepted-chat`, `message-request-block-confirm`, `request-chat-draft`,
  `request-chat-waiting`, `settings-message-requests`,
  `settings-email-message-requests`; `frontend/scripts/apple-reference.mjs` has the web
  states `people-message-request-card`, `message-request-sheet`, `message-request-sheet-refused` and
  `settings-message-requests` (the others are live-only). Allowed differences: the next directory page loads when the lazy
  list lays out the placeholder row (the web uses a 600 px IntersectionObserver margin); public
  pictures and backgrounds load with URLSession/AsyncImage (URL cache only); city suggestions
  come from MapKit (as the contact form's home cities); the fixture demo keeps a request sent
  from a profile for the session only (the fixture demo has no directory profiles to send to on
  either platform); haptics on accept, decline, block and send are native extras.

- Community catalog (4 Dec 2026). `ItemsTests.testCommunityListingsKeepSourceWithoutAHost` covers
  both mappings. `EventsProjectsUITests.testCommunityListingsHaveSourceWithoutHostActions` and
  `CollectionsUITests.testCommunityEventSourceHasNoHostControls` cover the native detail and the
  `community-listing-source` reference. Web and Apple use the same source name, link and listing
  label. MapKit tiles and the system handling of external links are platform differences. The Watch
  retains the source link with the cached catalog card. The Foundation kit compiled on Linux.

- TestFlight profile and viewer feedback (4 Dec 2026). `PublicPreviewTests` checks that the
  post and profile use the same public account ID. `PostMediaViewerUITests` covers the vertical
  photo-to-video transition, returning to the photo, and rightward dismissal. `PostsUITests`
  opens an author from the feed and checks the picture, background and posts controls. The
  screenshot references are `post-viewer-next` and `post-author-profile`.

- Apple passkeys (4 Dec 2026). Check the Log in action on iPhone, iPad in both orientations, and
  Mac. The passkey button uses the active window to present AuthenticationServices. An enrolled
  passkey with PRF still needs a device test on iPad and Mac.

### Apple Watch

Rebuilt on 5 Dec 2026 after Marco's Figma WATCH frames (`docs/design/watch-wireframes/01–12.png`,
`docs/handovers/apple-watch-wireframes.md`). The watchOS 26 app installs on its own, uses the Rust
core and a device-only Keychain, and mirrors the iOS data path through SocialHubKit (fixtures or
`LiveSession`, `PeopleDirectory`, `PostCircles`, `Gatherings`, `ChatList`, `VoiceHold`).

- Navigation: every main screen has the section pill (icon ▾) at the top left. The pill opens the
  switcher: ••• menu, Login or share plus your picture, filter / requests / +, and the carousel
  People, Posts, Events, Spaces, Chats, Search. Crown or swipe moves it; tap opens; the
  highlighted section opens by itself after 1.4 s (`WatchNavigation.autoOpenDelay`).
- People (01–05): square cards where the picture fills the card, add contact with the "Swipe up"
  panel, the contact form (name, home cities, where met with map and place chip, Signal,
  WhatsApp), the contact profile (messenger buttons, Lives in and Where you met maps), and the
  public profile (Verified, We have met, Follow, Message, Posts / About me).
- Share (06): the iOS share link (the rotating signed connection link when live), drawn by
  `QRCodeMatrix` as wide as the screen; a tap shows it edge to edge.
- Posts (07–08): place line, 4-line text, AI badge and line, like, commenters and comments
  (dictation, Scribble or keyboard). Full-screen media: tap for the text, press and hold for
  like/comment, swipe or Crown for the next post; feed videos are muted, viewer videos play sound.
- Events, Spaces (09–10): map header, cards, detail with Join event / Save space.
- Chats (11–12): list with 3-line previews; chat with keyboard, stickers and hold-to-record mic
  (release sends, slide left cancels, up locks; a short tap shows "Hold to record").
- Fixes after Marco's real-Watch test (6 Dec 2026):
  - full-screen viewer: every state can be left (back button in the system bar above every
    overlay, a tap hides the text or the buttons, swipe right closes). The caption sits over a
    gradient, darkest at the bottom, and starts top left below the back button: picture, name,
    time, then the text, scrolled with the Crown. Press and hold shows like and comment over the
    blurred picture; Like plays a heart and a wave of hearts, then the buttons close.
  - Posts: "Your latest post" as one compact row, then the circle headings ("Posts from other
    people nearby" · city); list or grid (two per row); the filter menu has iOS's options (view,
    sort, who, shared with, hide AI) and a back button. The author's name and picture open their
    profile, the place opens the in-app map, and your own posts show your private name and
    picture.
  - Lists tick while scrolling, like the switcher.
  - Switcher: larger buttons (a quarter of the width); your picture opens your own profile and
    Share opens the QR.
  - Events and Spaces: a 112 pt map card below the pill opens a full-screen map with every pin.
    Cards and detail show the real picture, else a map of the place. Live Spaces are only the real
    community catalog (the nearest 500 to your city, with source credits), never the samples.
  - Chats: call lines (voice or video, direction, duration, missed, cancelled, failed), photos and
    videos (tap for full screen, videos play), voice messages with waveform, duration and
    transcript. Hold-to-record keeps the mic in place while recording (the first press only asks
    for the microphone), and release sends. "+" lists New group first, then the people you're
    connected with, ordered as on web and iOS (`ChatCandidates`).
  - Share: shows the core's error with Try again instead of an endless spinner.
- Guests browse and chat without login (name and terms first, as on iOS); data stays on the watch
  (AES-GCM sealed cache) unless signed in. Login pairs with a signed-in device.

Simulator check: `scripts/apple-watch-check.sh` (build Mac, Xcode lock, 41 mm and 49 mm
simulators, named screenshots and a screen recording copied to `.local/apple-watch-check/<time>/`).
All 9 `WatchNavigationTests` passed at `50f135ac` on "SocialHub Watch 41mm" (Series 9 41 mm,
watchOS 26.5) and Apple Watch Ultra 3 (49 mm): switchers and lists, Crown + auto-open, frames
02–06, QR size, full-screen media and video, like and comment, event and space detail, guest
browsing and guest chat. QR size check (demo link, 37 modules at level L): 164 pt wide at 4 pt per
module on 41 mm, 205 pt at 5 pt on 49 mm (about 25 and 31 mm). A live connection link (about 57
modules) gets 2.5–3 pt modules. By the usual 10× rule that reads from about 25–30 cm, not 50 cm:
no watch screen is wide enough for 50 cm, so hold the watch closer or use the iPhone's code.

Differences to iOS (allowed: native platform limits; defects have follow-ups):
- No camera QR scanning on the watch (no camera; allowed 1). No screen-brightness API on watchOS:
  the QR can't raise brightness (allowed 6); it is black on white at full width instead.
- The contact form's fields are the watch's system text fields, a little taller than in frame 03.
- Dates in the sample data show their real dates ("Oct 23") where the frames show "2 min ago".
- The watch QR uses error correction L (iOS M) for bigger modules on the small screen; same link.
- No sending files or photos from the watch (no picker); received photos, videos and files show.
- Live guests can't send voice (accountRequired, as on iOS).
- Defect: events and spaces created on the watch stay on the watch (follow-up in "Pending web
  changes").
- The voice-call handoff opens on the iPhone: the LiveKit XCFramework has no watchOS slice.

- Public video and profile fixes (4 Dec 2026). `PublicPreviewTests.testPublicMediaAndClearProfilePhotoDecode`
  covers the full public preview response. `VoiceBackgroundUITests.testRecorderAndPreviewKeepControlsInsideTheScreen`
  checks the Stop and Send buttons fit while recording and previewing, with the named
  `chat-recording-controls` screenshot. The profile meeting map uses MapKit on Apple and OpenStreetMap
  in the browser. The contact date input uses the platform date picker. The SwiftUI viewer uses
  native zoom gestures and a macOS sheet.

- Chat link previews (4 Dec 2026). `ChatMessageControlsTests` checks the preview wire shape and its
  removal when a message is edited. `ChatMediaUITests.testStandaloneLinkCardAndOptInPreviewControl`
  and `WideShellControlsUITests.testStandaloneChatLinkCard` cover sending a URL, the preview button,
  and the `chat-link-preview` named iPhone, iPad and Mac screenshots.

- Group chat presentation (3 Dec 2026). `ChatMessageControlsTests` checks the edit time
  from the core and fixture, inline URL parsing and distinct sender color slots. `GroupChatsUITests.testGroupScreenshots`
  and `WideShellControlsUITests.testGroupChatPinnedHistoryAndMessageFocus` cover pin cycling,
  returning to the latest message and the named `chat-group-presentation` and
  `chat-group-jump-latest` screenshots. The iOS long-press and macOS right-click cases
  capture `chat-message-actions` with the selected message above Reply and Copy.

- Profile-first QR (3 Dec 2026). `LiveSessionTests.testRescanRefreshesMethodsOnTheExistingContactThroughTheCore`
  checks the shared contact operation. `ConnectFlowUITests.testScanDestinationOpensAboutAndMessageOpensSocialHubChat`
  checks the selected tab, contact methods before the bio, the Signal copy control and the Message
  button. Its screenshot matches `profile-contact-methods` in the web reference.

- Recovered staging feedback (3 Dec 2026). `PasskeysTests` checks missing enrollment data,
  `LivePostsTests` checks the author’s closed comments state, and `PostSharingTests` checks guest
  author routes. `ChatMessageControlsTests` and `ChatMediaUITests.testMessageActionsReplyPinAndScreenshot`
  cover reaction replacement and the long-press menu. `PostActionsUITests.testPostOptionsCloseAtTheSameButtonPositionAndOutside`
  covers both dismissal targets. `PostComposerUITests.testOutsideTapCollapsesComposerAndKeepsDraft`,
  `ContactPhotoUITests.testSavedPortraitOpensFullscreenAndReturnsToContact`, `PostViewerFlowTests`
  and `PostMediaViewerUITests` cover focus, the profile picture, the fullscreen heart and swipe
  dismissal. Matching web references include `post-composer-focused`, `post-composer-collapsed`,
  `chat-message-actions`, `post-options-menu`, `guest-public-profile-posts`,
  `fullscreen-profile-picture` and `viewer-liked`.

- Social profile QR codes (3 Dec 2026). `ContactLinksTests.testSocialProfileCodesPreserveRawTextAndRoundTripThroughTheCoreContactForm`
  covers LinkedIn, TikTok and Bluesky. `testMastodonScannerAndManualFederatedAccounts` covers an instance QR URL
  and typed Mastodon and Bluesky handles. The iOS/iPadOS and macOS `AddContactUITests` exercise the linked badges
  shown in the `contact-form-linkedin` and `contact-form-mastodon` web references.
  The web and SwiftUI states use the same platform labels, monograms, profile links and contact fields. Native camera controls,
  macOS window sizing and “this device” storage copy are allowed platform differences. Physical camera capture
  and Apple screenshots still need device verification.

- Messaging (3 Dec 2026). `ChatMessageControlsTests` and `ChatMediaUITests.testComposerToolsAndRetentionScreenshot`,
  `testMessageActionsReplyPinAndScreenshot`, and the updated media-grid/viewer flows. The named
  web states are `chat-media-composer`, `chat-media-timer`, `chat-media-drawing`,
  `chat-message-actions`, `chat-reply-draft`, `chat-message-pin`, `chat-forward-picker`,
  `chat-message-selection` and `chat-clear-confirmation` in `frontend/scripts/apple-reference.mjs`. The app uses the same Rust MLS projection and API
  operations as staging. Apple system pickers, the Share sheet and the macOS window-sized sheet
  are allowed platform differences. Both apps skip drawing on videos. The native screen and
  gesture checks await TestFlight verification on iPhone, iPad and Mac.


- Onboarding, 3 December 2026. `LiveSessionTests` checks the guest QR’s full URL, the preserved
  profile key and legacy raw codes. `InviteLinksTests` checks the targeted invite flag round trip.
  `PostComposerTests` checks that the AI marker is added only for labelled public media.
  The shared kit compiled. Apple tests were skipped and the TestFlight queue only builds and uploads.

- Profile backgrounds and own-profile tap-to-edit sheets (30 Nov 2026; mirrors web `c09ce9a`;
  docs/specs/profile-images.md "Backgrounds"). Core: `sh_core_profile_background` /
  `AppleCore::profile_background` (card ≈640 px, header ≈1600 px; the `profile_background_*` ops go
  through the shared web-core dispatch, which syncs peer cards after private set/crop/remove).
  Kit: `ProfileBackgrounds.swift` (`CropPoint.frame` = web `cropStyle`, wire form in permille/percent,
  `ProfileHeaderCircle`, `ProfileBackgroundStatus` private → public → none, `backgroundText`,
  copy, `BackgroundPickerState` + `ProfileBackgroundPickerModel` = `useBackgroundPicker`),
  `LiveProfileBackgrounds.swift` (own after sign-in, people after each connections refresh, header
  size on profile open, set/crop/remove, forgotten on sign out), `SignupStep.background` (account →
  private → public → background → interests: "Step 3 of 4"), `Person.background`. App:
  `ProfileBackgroundViews.swift` (`BackgroundFill`, picker, editors, `SignupBackgroundSheet`; since
  5 Dec 2026 the crop editor is `ProfileCropEditor` in `ProfileCropViews.swift`, see "Crop before
  upload" under "Written but unrun"),
  `ProfileMediaSheet.swift` ("Profile pictures" / "Backgrounds": private and public slots with
  Replace/Add, Reposition, Remove; bottom sheet on iPhone, centred card on iPad/Mac, Escape),
  `ProfileHeaderView` (background clipped by the big circle, compact AI label below the back button,
  camera badge on your picture and pencil badge on the background: "Change profile pictures" /
  "Change background"), People card and familiar faces with the card crop, Edit profile with both
  background pickers, `ProfileImageProcessing.prepareBackground`.
  Kit tests: `ProfileBackgroundsTests` (crop frame and zoom, drag/nudge/clean, wire format, header
  circle and editor geometry, sizes, status → shown kind, demo cover, copy and rejections, picker
  states, picker model incl. retry/reposition/remove failure/follow, live own/set/crop/remove, guests,
  people + header size + removal + sign out); updated `LocalProfileTests`, `PrivateNameTests`,
  `ProfileImagesTests`, `InterestsTests` (4 steps). XCUITests: `ProfileBackgroundsUITests` (bare
  previews `-SHProfileBackgroundPreview <variant>`, `-SHSignupBackgroundPreview empty|any`,
  `-SHProfileMediaSheetPreview picture|pictureCropping|pictureChecking|pictureRejected|background|backgroundCropping`,
  demo person header and card); `ProfileImagesUITests`/`PrivateNameUITests` step numbers. Named
  screenshots (light/dark): `profile-background-picker-<variant>` (default, publicEmpty, preparing,
  cropping, repositioning, checking, explicit, guidelines, unavailable, done, publicDoneAi,
  compactEmpty, compactDone), `profile-background-step-empty|any`,
  `profile-media-sheet-<variant>`, `person-header-background`, `people-card-background`. Matching web
  states: `profile-background-picker-<variant>` in `frontend/scripts/apple-reference.mjs`
  (`/dev/preview/ProfileBackgroundPicker?chrome=0&variant=<variant>`, added 5 Dec 2026), the signup dialog at
  "Add a background", the own-profile sheets after tapping the picture/background (real backend),
  a demo person's profile and People card. Not testable without the live core in UI tests: the own
  profile's tap targets and real people's backgrounds (covered by the kit live tests).

- Share screen, invite links and request cards (30 Nov 2026, Marco; mirrors web `5bf226a` and the
  server/core `0876b54`; docs/specs/invite-links.md). Kit: `InviteLinks.swift` (link build/parse
  `/i/<token>#f=<fingerprint>&n=<name>` like `invite-link.ts`, visitor errors and sheet copy,
  `RequestSwipe` 96 pt / 30 pt at 0.6 pt/ms flick / tilt 0.07°·pt clamped ±14° / stamp past 40 pt,
  `RequestCopy`, `DemoRequests` amina/sofia/ellie, `EmailSettings`, `ShareLayout` = the web's
  `--free`/`--qr`/`--portrait`), `LiveInvites.swift` (`invite_link`, `invite_link_inspect`,
  `invite_link_request`, `connection_reject`, `connection_restore`, `connection_requests
  {rejected}`, `email_settings(_set)`, `alert_token`), request rows decode `intro` (private name
  and photo) and `via` (`LiveSession.requestView`, `PendingRequest.photo/via`), the request banner
  reads "<name> says you’ve met · Tap to see the request in People". App: `ShareProfileScreen`
  (one column sized by the height, no username, private name and photo, "Share invite link" via
  `ShareLink` + "Reset invite link" with the custom "Reset your invite link?" dialog, bottom circle
  only while requests are pending; the old "Jonas says you have met" pill and dialog are gone),
  `RequestCardsView` (replaces `PendingRequestsView.swift`: one square card, X and green check
  outside it with "We’ve met", drag with tilt and stamps, ←/→ on the focused card, VoiceOver
  actions, "N more requests", haptics), `AppModel+Requests.swift` (accept → "where you met" via
  `AddContactLaunch.accepted`: the add-contact form prefilled with the private name, photo and
  profile link, back to People), `ConnectionSettingsView.swift` (Settings → Privacy and security →
  Rejected requests with Undo; Notifications and reminders → Email notifications → New connection
  requests), `InviteSheet.swift` (an opened `/i/…` link: sign up / log in for guests, Send
  connection request → Request sent for accounts, the web's error lines), `AlertPushes.swift`
  (APNs device token → `alert_token` for accounts, notification tap with `kind:
  connection_request` opens People; app delegate adaptors; macOS gets the
  `com.apple.developer.aps-environment` entitlement in `project.yml`). Tests: kit
  `InviteLinksTests` (round trip, parse rules, demo link, errors and sheet copy, swipe thresholds
  and tilt, wording, demo requesters, share sizes fit 520–1024 pt) and `LiveInvitesTests` (intro
  and via on rows, silent reject/restore/rejected list, link/reset/inspect/send, email setting,
  alert token, `invite_link_unavailable`); `FakeBridge` answers the new ops; `LocalProfileTests`
  and `LiveSessionTests` updated for the new banner and wording. UI tests `InviteLinksUITests`:
  `testShareScreenFitsAndOffersTheInviteLink`, `testResetAsksFirstAndPendingCircleOpensPeople`,
  `testCardsShowOneAtATimeWithButtonsOutside`, `testDragRightAcceptsAndOpensWhereYouMet`,
  `testShortDragSpringsBackAndLeaningShowsTheStamp`, `testRejectIsSilentAndUndoInSettings`,
  `testVoiceOverActionsAcceptAndReject`, `testEmailNotificationSetting`,
  `testInviteLinkOpensTheInviteSheetOverPeople`, `testInviteLinkAsksAGuestToSignUp`; changed
  `GuestSocialUITests.testRequestCardsAndBadgeForIncomingRequests` (was the requests row test),
  the guest share and banner assertions, `ProfileUITests.testShareProfileShowsQRCode`,
  `LiveGuestUITests` (no `share-connection-name`). Screenshots: `share-invite`,
  `share-invite-reset`, `people-request-cards`, `request-card-lean-accept`,
  `request-accepted-where-you-met`, `settings-rejected-requests`, `settings-email-notifications`,
  `invite-sheet-demo`, `invite-sheet-signed-out`, `guest-request-cards` (not yet in
  `frontend/scripts/apple-reference.mjs` STATES; `guest-requests-row`/`guest-requests-sheet` there
  are obsolete). Kit compiled (`swift build`); app, UI test and kit test files `swiftc -parse` only.
  Parity: matches the web in copy, order, sizes and behaviour. Allowed differences used: the
  system share sheet for "Share invite link" on iPhone, iPad and Mac (the web shares on phones and
  copies elsewhere; the share sheet has Copy), haptics on accept/reject, APNs alert pushes instead
  of web push, the demo's email note reads as a registered native app ("The SocialHub app on your
  iPhone, iPad or Mac notifies you…"). Open points: universal links for `/i/*` need the web
  build's apple-app-site-association to list `/i/*` (today only `/s/*`, infra/staging/Dockerfile),
  so on devices an invite link opens the web until then (the app handles it when opened via
  `onOpenURL`/`-SHOpenURL`); the request cards' drag runs alongside the People scroll (vertical
  drags scroll, horizontal ones move the card) instead of the web's `touch-action: pan-y`; the
  fixture guest's "Sign up" in the invite sheet shows Close (the fixture has no account sheet path
  for invites; live guests get Sign up / Log in); not yet seen on a device: APNs registration and
  the macOS push entitlement on a TestFlight build.

- Strikes v2 (30 Nov 2026, mirrors web `51c5aa5` and API `67ebac4`; docs/specs/posting.md
  "Strikes"). Kit: `ModerationStatus.swift` (new: `FlaggedMedia`/`FlaggedText`/`ComposerFlags`,
  `ContentHash` SHA-256 (CryptoKit, plain-Swift digest on Linux), `ModerationCopy` for Settings →
  Moderation status, the hidden-post line, the banner and the next step, `ModerationLink`,
  `HiddenPostPin`); `PostModeration.swift` (`moderation.flagged`, `attempt.strike`, strike `source`
  and `attempts_counted`, `ModerationNotice`, standing `next_step` and `notices`; the composer's
  restriction sentences say only when posting works again, `strikeMessage` removed); `Moderation.swift`
  (demo attempt rule: one stopped post no strike, three within 7 days one, a threat at once; reports
  give a strike and a notice; `threat` phrases); `LivePosts.swift` (`moderation_notices_seen`, a
  blocked post re-uploads only the items that were not flagged); `PostDraftStore.swift` (flagged
  hashes kept with the draft); `SocialNotices.swift` ("Moderation" banner and target). App:
  `PostComposer(Model).swift` (strike panel removed; flagged tile "Remove this image" with the
  reason, highlighted text with the reason, Post disabled while either is there, hashes of each
  attachment's prepared file and chosen original so a re-attached flagged picture is marked at once
  and never uploaded; previews `blockedText`, `flaggedImage`, `flagImageOnPost`, `flagTextOnPost`,
  `suspendedReview`), `ModerationStatusView.swift` (new) in `DemoMenu.swift` (Account and profile →
  Moderation status; `?moderation=status` opens it), `PostCard.swift` ("Hidden: this post was
  reported and breaks the community guidelines: <category>"), `ProfileTabContent.swift` (the notice
  link pins the hidden post on top with the next step and Appeal and marks the notice seen),
  `AppModel+Moderation.swift` (notices: an in-app banner once; a local notification when one is
  found as the app goes to the background, its tap opens the link), `InAppBanner.swift`,
  `OwnPostDestination.swift` (`notice`), `ModerationPreviewStates.swift` (`notice`, `status`,
  `statusPaused`). Legal consent versions `2026-11-30-draft` (`LocalProfile.swift`, synced legal
  texts). Kit tests: `ModerationStatusTests` (hashes, flag matching, flagged text, attempt rule,
  notices and links, Moderation status wording, never deletion), `PostComposerTests` (restriction
  sentences without strikes, blocked hint and flag notes, a flagged image not re-uploaded,
  `moderation_notices_seen`), `ModerationTests`, `LocalProfileTests` updated. UI tests:
  `PostComposerUITests` (`testBlockedTextIsHighlightedWithoutStrikeInformation`,
  `testFlaggedImageIsMarkedAndPostWaits`, `testFlagImageOnPostThenTheSameImageAgainIsMarked`,
  `testFlagTextOnPostUntilItChanges`, paused and suspended copy), `ModerationUITests`
  (`testStoppedAttemptsCountOnlyWhenRepeatedOrAThreat`, `testModerationStatusListsStrikesNextStepNoticesAndRules`,
  `testModerationStatusLink`, `testHiddenPostNoticeOpensThePinnedPost`, updated removed-post and
  composer states). Screenshots `<device>-<appearance>-post-composer-{blockedText,flaggedImage,
  suspended,suspendedReview,publicPaused}`, `<device>-light-post-composer-{flagImageOnPost,flagTextOnPost}`,
  `<device>-<appearance>-moderation-status`, `<device>-light-moderation-status-paused`,
  `<device>-light-moderation-banner`, `<device>-light-own-profile-hidden-post` (web reference states
  in `frontend/scripts/apple-reference.mjs` of the same names). Kit compiled (`swift build
  --build-tests`); app and UI test files `swiftc -parse`. Parity differences: see "Pending web
  changes" → Strikes v2.

- Scroll state (30 Nov 2026, web scroll-state.spec.ts): checked, no Apple change needed. Every
  route (profile, Edit profile, event, space, share) is a fresh `RouteView` keyed by its route
  (`.id(route)`) with its own scroll view, so it starts at its top; the list underneath keeps its
  offset and Back pops back to it; sheets are presented against the screen. The web bugs were a
  `position: relative` override on modal dialogs and Leaflet scrolling the page on focus.

- Generated default avatars (30 Nov 2026, Marco; mirrors web `generated-avatar.ts` / `media.ts`
  `avatarSrc`; docs/specs/generated-avatars.md). New: kit `GeneratedAvatar.swift` (byte-for-byte
  port of the Rust core `avatar`: SHA-256 of the domain-separated public signing key, palette
  colour, mirrored 5×5 grid, the web SVG; `IdentityKeys` registry filled from every core person
  view, post `author_key`, shared links, the public preview and the own status) with
  `GeneratedAvatarTests` (the shared vectors in docs/specs/generated-avatars.vectors.json, SHA-256
  digests, distinctness, key vs stand-in key, status key) and the app's `GeneratedAvatarView.swift`
  (`GeneratedAvatarFill`/`GeneratedAvatarView`, cover-fit like the web `<img>`). Changed:
  `PersonPhotoFill`/`PersonPhotoState` ("generated"), `Avatar`, `PersonPhotoOrGlyph`, `RequestAvatar`,
  `TopBar`, `ProfileHeaderView`, `ShareProfileScreen`, `InAppBanner` (banners now carry `personId`
  and show the photo or generated avatar like the web; group message banners keep the glyph where
  the web shows the group picture, an older difference), `ProfileAvatar` (`.generated` replaces
  `.initials`; `ProfileImagesTests` updated), `LiveSession` (`CoreStatus.signingPublicKey`),
  `LivePosts`, `LiveItems`, `PostSharing`, `PublicPreview`. UI test
  `LiveGuestUITests.testAGuestWithoutAPhotoShowsItsGeneratedAvatar` (screenshots
  `<device>-light-live-guest-generated-avatar`, `<device>-light-live-guest-share-generated-avatar`;
  web reference: tests/real/profile-images.spec.ts screenshots `own-generated-avatar.png`,
  `connection-sees-generated-avatar.png`). Kit compiled (`swift build --build-tests`) and the Swift
  port checked against all 20 shared vectors with a standalone Linux build (0 mismatches); app and
  UI test files syntax-checked (`swiftc -parse`). Parity differences: none (contacts keep their
  initials and the media-off photo stand-in keeps its gradient initials on both).

- Where you met, in Chats (30 Nov 2026, mirrors web `chat-met.ts`; docs/specs/chat-where-met.md):
  kit `ChatMet` (venue, else city; one-to-one only; private record first) with `ChatMetTests`;
  `ChatList.filter(met:)`. Since 16 Dec 2026 the list row shows no place (name and preview only).
  Kit compiled (`swift build --build-tests`); app files `swiftc -parse`.
- Chat header parity (13 Dec 2026): the avatar and name open the one-to-one profile, where the
  meeting place is shown. Call and info controls keep their existing behavior. Group and community
  titles sit on one line. `ChatsUITests.testChatHeaderIsOneLeftAlignedLine` and
  `WideShellControlsUITests.testChatHeaderOpensTheProfile` capture `chat-profile-header` and
  `chat-header-profile` against the web screenshot reference.
- Chat UI fixes (30 Nov 2026, mirrors web; Marco): the guest's locked attach hint is a tooltip (3 s
  after a tap, shown while a pointer hovers; `MessageComposer.swift`); the attach button dims only
  its icon (fading the whole label let the press style's shadow show through as a second circle);
  the chat header puts the avatar and name left-aligned next to "‹ Chats", all on one centred line
  (`ChatScreen.swift`). Tests: `GuestSocialUITests` (the hint disappears),
  `ChatsUITests.testChatHeaderIsOneLeftAlignedLine`. Files syntax-checked (`swiftc -parse`).
- Landing cleanup (30 Nov 2026, mirrors web GuestIntro): the guest notice is its own card with an
  icon and short text (`guest-sync-note`); the Apple landing never showed the legal links (they are
  in Settings → Legal). App file syntax-checked (`swiftc -parse`); no new Apple test.

- Guests enter only their private name (30 Nov 2026, mirrors web `cdb97a2`; docs/specs/product.md
  "Signup and entitlements", docs/specs/private-profile.md "Guests: private name only"). The guest
  sheet asks for "Your name" (`LocalNameField`, free text, `PrivateName.sheet*` copy) and the
  consent, no username; `guest_start {"name"}` stores it as the private name; a guest's QR has no
  `#u=`; the own profile shows the name with no handle; Edit profile for guests edits only the name
  (required, `ProfileNamesFormView` without a username row). Signup: the username starts empty
  (a legacy guest's old username prefills it), step 1 keeps the guest's name; steps ordered by kit
  `SignupSteps` (room for a later subscription step). Migration: `LocalProfileStore.migrate` and
  `LiveSession.syncProfileName` keep a username-only guest's username as the name. Changed kit:
  `LocalProfile.swift`, `LiveSession.swift`, `PrivateName.swift`, `ProfileImages.swift`,
  `LiveProfileImages.swift`, `DataExport.swift` (`local_name`), new `SignupSteps.swift`; app:
  `GuestSession.swift` (`-SHLegacyUsername`), `LocalProfileSheet.swift`, `PrivateNameViews.swift`,
  `ProfileImageViews.swift` (`privateFromGuest` preview), `AppModel.swift`, `AppModel+Privacy.swift`,
  `AppShell.swift`. Tests: kit `LocalProfileTests` (migration, step order), `LiveSessionTests`
  (guest_start with the name, rename via `profile_private_name_set`, migration, no `#u=` for guests),
  `PrivateNameTests`; UI `GuestSocialUITests` (name sheet, `testUsernameOnlyGuestKeepsItAsTheName`,
  screenshot `<device>-light-guest-legacy-name`), `LiveGuestUITests`, `PrivacyUITests`,
  `PrivateNameUITests` (`privateFromGuest`, guest form). Web reference states: `guest-consent-sheet`,
  `guest-own-profile`, `guest-share`, `profile-names-form-guest`, `profile-photos-step-privateFromGuest`
  (`frontend/scripts/apple-reference.mjs`). Kit compiled (`swift build --build-tests`), app and UI test
  files syntax-checked. Parity differences: none beyond allowed ones.
- Voice recording while you move around (30 Nov 2026, mirrors web `voice-session.ts`,
  `VoiceRecordingPill.tsx`; docs/specs/chat-files.md "Recording while you move around"). New:
  `VoiceSession.swift` (app-level recording owned by `AppModel.voice`: start/pause/resume/stop/cancel,
  one at a time, previews per chat, drafts in Application Support/VoiceDrafts restored as
  "Recovered", interruptions pause it, `callAllowed()` for starting or answering calls),
  `VoiceRecordingPill.swift` (the pill: red dot, time, name, Pause/Resume, Stop, Cancel; a top
  safe-area inset on phones, floating from 900 pt; the "Finish your voice message first" alert),
  kit `VoiceSessionLogic` with `VoiceSessionLogicTests`. Changed: `VoiceRecorder.swift` (CAF drafts,
  pause/resume, `.m4a` on Stop, `SyntheticVoiceSource` for `-SHTestVoice`), `MessageComposer.swift`
  (reads the session; pause button, "Paused", "Recovered"), `ChatScreen.swift`, `AppShell.swift`,
  `AppModel.swift`, `AppModel+Calls.swift`, `CallViews.swift`, `AppModel+Privacy.swift` (wipe).
  UI tests `VoiceBackgroundUITests` (screenshot `<device>-light-voice-pill`; web reference
  `frontend/scripts/proof-steps/voice-background.mjs`) and the updated `ChatFilesUITests` (the
  synthetic recording now needs Stop). Kit compiled (`swift build --build-tests`); app and UI test
  files syntax-checked (`swiftc -parse`). Parity differences: none beyond allowed ones (iOS keeps
  recording in the background with its system indicator; a CallKit answer from the lock screen
  pauses the recording through the system interruption instead of showing the alert).
- Moderation UI (30 Nov 2026, mirrors web `da3f1dd`, `6c27ef5`; docs/specs/posting.md "Strikes",
  "Reports", "Editing", "Comments", "Paid partnership"). New: `ReportSheet.swift` (six categories,
  picking one sends it, "Checking…", the three answers and the stored-answer note, then Hide this
  post/comment, Block <author> with its confirmation applied on close, Request human review, Done;
  bottom sheet on phones, centred card from 900 pt), `PostEditSheet.swift` (text and place with the
  shared `PlacePicker`; "Checking…" for public edits, a blocked edit's statement with Appeal, a held
  edit's note), `StatementOfReasons.swift` (decision, Why with "Read the guideline: …" opening the
  Community Guidelines at that section, highlighted; How it was decided; the appeal text or state;
  Appeal), `AppModel+Moderation.swift`, `ModerationPreviewStates.swift`
  (`-SHModerationPreview flows|removed|card`, `-SHKeepModeration`). Changed: `PostCard.swift`
  ("· edited" with the edit time as tooltip and VoiceOver value, "Paid partnership" under the
  author, a removed/held own post's statement, "Is this a paid partnership or ad?" on an own post
  waiting for it; comments with an options button and menu, Delete for the post's author and the
  commenter, Report for others, "Checking…"/held/stopped own comments with Dismiss, plain-text links
  from people who haven't met the author, blocked people left out), `PostActions.swift` (menu: Edit
  post, Mark as / Remove paid partnership label; comment menu; delete-comment dialog; the post report
  now opens the sheet), `PostComposer.swift`/`PostComposerModel.swift` (strikes panel with each
  statement and Appeal, suspended-pending-review notice with its statement, a rejected post's "What
  this means" statement, the paid question after Post; the demo loads its strikes),
  `LegalDocumentView.swift` (section anchors and highlight), `PostMediaViewer.swift` (hosts the post
  menus and dialogs for the comments drawer), feed/profile lists without blocked people. Kit:
  `Moderation.swift` (statements, report answers and copy, edit/reply results, `CommentLinks`,
  `EditedMark`, `BlockedPeople`, `GuidelineSections`, `DemoModeration` + `DemoModerationStore`, the
  web's demo-moderation.ts rules), `LiveModeration.swift` (ops `report {category, hide}`,
  `report_human_review`, `post_edit`, `comment_delete`, `post_appeal`, `post_paid_partnership`),
  `LivePosts.swift` (views' `revision`, `edited_at`, `paid_partnership`, `appeal`,
  `moderation.statement`, `awaiting_paid_answer`; replies' `author_id`, `met_author`, `edited_at`;
  a comment inherits the post's audience; `post` with `paid_partnership`;
  `needs_paid_promotion_answer`), `PostModeration.swift` (`/me/moderation` strikes with id, post,
  appeal and statement; `suspended`, `review_pending`, `restrictions`). Kit test
  `ModerationTests` (23). New XCUITests `ModerationUITests` (report sheet both ways and the stored
  answer, blocking Amina hides her posts and survives a relaunch, a blocked public edit then an
  edited mark and the strike in the composer, the edit dialog, comments delete/links/check, the
  own sardines post's comments, reporting a comment, a removed post's statement with the guideline
  section and Appeal plus the suspended notice, paid partnership toggle, the edited/paid card and
  the waiting post's question, the composer's paid question, strikes, suspended-review and paid
  question states); `PostActionsUITests` report tests now use the sheet. Screenshots match
  `apple-reference.mjs` `post-report-sheet-{encrypted,removed,allowed,stored}`, `post-edit-dialog`,
  `post-edit-dialog-blocked`, `post-card-edited-paid`, `post-card-own-removed`,
  `post-card-own-paid-question`, `post-comments-moderation`, `post-composer-{strikes,suspendedReview,paidQuestion}`.
  Kit compiled (`swift build --build-tests`); app and UI test files syntax-checked (`swiftc -parse`).
  No Apple tests run (owner rule). Parity differences:
  - Blocked people sync: like the web, the app sends `blocked_people` with `preference_set`, but the
    core's preference keys (`crates/socialhub-client-core/src/preferences.rs` `KEYS`) allow only
    `hide_ai_media` with a boolean, so the call fails quietly on both and the list stays on each
    device. Defect shared with the web (follow-up in the core: allow `blocked_people` as a string
    list), not an Apple difference.
  - Tooltips: the "· edited" time is a pointer tooltip (`.help`, Mac/iPad pointer) and the VoiceOver
    value; a comment's "· edited" has no tooltip on Apple (the web shows its edit time on hover).
    Defect, follow-up in "Pending web changes".
  - Haptic on picking a report category (allowed: haptics); comment links open in the default
    browser (allowed: platform conventions); the demo's answers, strikes and blocks live in
    UserDefaults ("this device"; allowed); the strikes panel is a disclosure button with a chevron
    instead of `<details>` (same behaviour and text; platform convention).
  - Reference screenshots: the Apple report sheet before an answer is taken on the fixture's
    `craft-night` post (Marco), the web preview names Rowan; the Apple edit-dialog states come from
    the seeded own post (fixture difference only).

- Author name and avatar always open the author's profile (30 Nov 2026, mirrors web `e788ea1`;
  `PostCard.swift`, `PostMediaViewer.swift`, `PostsScreen.swift` `PostsMapDialog`,
  `SharedVisitPost.swift`, `AppModel+Posts.swift`). The map's "posts here" dialog (feed and
  profile Posts tab) closes before the profile opens (`closePostContainer` environment, also from
  the card's full-screen viewer, which closes both); the shared-link post pinned on the author's
  profile is no longer disabled and opens that profile (`sharedAuthorId`); `openPostAuthor` does
  not push the profile already on top again (a profile's own Posts tab, the pinned shared post).
  Only the audience icon and the share-link icon keep their own actions; the place still opens the
  map; guest preview sample cards are unchanged. New XCUITests `PostAuthorTapUITests`: name and
  avatar in the feed (Marco, Lena), the map's post dialog, the viewer, a profile's Posts tab (list,
  viewer, map), the audience and link icons open their panels and not the profile, and a
  shared-link post's author. Kit compiled (`swift build --build-tests`, kit unchanged); app and UI
  test files syntax-checked (`swiftc -parse`). No Apple tests run (owner rule).
- Icon-based photo editor and plain post author row (30 Nov 2026, mirrors web `50be550`, `fd510bc`;
  `PhotoEditorView.swift`, `PostCard.swift`). Editor: top bar X (Cancel), `arrow.counterclockwise`
  (Reset, disabled and 45 % opacity when unchanged), `checkmark` (Done, white filled circle), all
  round 44 pt; editor buttons are dark (white 14 % fill, white icon, no shadow), Done and the
  selected tool tab and crop shape solid white with #101010 icons; the "Edit photo" title is VoiceOver-only (web visually hidden h2). Tool tabs as
  icon chips (min 52 × 44 pt: `crop`, `slider.horizontal.3`, `camera.filters`), crop shapes drawn at
  their aspect ratio (`AspectIcon`, the web `AspectIcon` boxes on a 22 pt square; Free dashed),
  Rotate 90° as `rotate.right`; slider rows with a leading 32 pt icon (`level`, `sun.max`,
  `circle.lefthalf.filled`, `drop`, `thermometer.medium`) and the value on the right; the filter
  strength slider keeps its text label and the swatches their names. Every control keeps its
  accessibility label and gets `.help` (pointer tooltip on Mac/iPad, the web `title` text: "Reset to
  the original", "Free crop", "Crop Square", …). Post cards: the author row uses
  `PlainAuthorRowStyle` (no surface, shadow, press scale or dimming), also when disabled on
  shared-link views and guest previews (web PostCard.css `.post-card .author`). New XCUITest
  `ComposerPhotoEditUITests.testTheIconControlsKeepTheirLabels` (labels of all icon controls and
  sliders, no visible bar text); the existing editor tests address controls by identifier and are
  unchanged. `apple-reference.mjs` `photo-editor-*` states also measure `.photo-editor-icon` and
  `.photo-editor-slider-icon`. Kit compiled (`swift build --build-tests`, kit unchanged); app and UI
  test files syntax-checked (`swiftc -parse`). No Apple tests run (owner rule). Parity: the icons
  are SF Symbols, the web draws matching original line icons (same meaning and placement, slightly
  different strokes; allowed as platform iconography like the rest of the app's SF Symbols), and
  the tooltips appear only with a pointer. No other differences known.

- Full-screen viewer fixes (30 Nov 2026, mirrors web `a59d08d`, `2eb4d53`, `b65c972`;
  `PostMediaViewer.swift`, `PostCard.swift`, `PostsMediaGrid.swift`, `PostsScreen.swift`,
  `ProfilePage.swift`, `Platform.swift` `coverPresentation(isPresented:onDismiss:)`). Kit:
  `PostViewerFlow.swift` (`PostViewerFlow.step`/`.landing`, `PostViewerExit`, `PostViewerLanding`,
  `PostViewerLayout`, `PostViewerCaption`, `PostPaging.breakEnd`); kit test `PostViewerFlowTests`
  (7), compiled with `swift build --build-tests`, not run. What changed: the comments drawer eases
  in and out (220 ms ease-in-out; from the bottom, from the right on windows ≥ 900 pt; a fade with
  Reduce Motion) and sits above like/comment; "show full text" only when the two-line preview is
  really cut (the full caption measured at the same width, again on every size change, kept per
  post) and never while the comments are open or still closing; like and comment on the right,
  stacked (56 × 44 pt, 8 pt gap) and vertically centred, the arrows 28 pt above and below them
  (centre ± 98 pt; ± 50 pt in draft mode), 44 pt targets, hidden with the controls on tap.
  Flicker: the viewer keeps the current item and both neighbours rendered in one strip keyed by
  attachment/post id, so the next item's image is loaded and decoded before it slides in and its
  view becomes the current one without a rebuild (before, the neighbour was only built once a
  drag began and the main poster was re-created by `.id` after each move, so `LocalPostImage` and
  `DraftViewerImage` could show a blank frame); neighbours' files are also prefetched; the
  caption, author row, like/comment, arrows and AI label fade out (120 ms) with the slide and in
  (160 ms) on the next item; a video keeps its poster until `isReadyForDisplay`, then crossfades
  (120 ms) instead of swapping. Past the last post (Next, the Down key, or a pull up that follows
  the finger and shrinks) the viewer closes eased and the feed scrolls to the "Around you" break
  after that batch (or "Show more posts"); closing otherwise lands on the post last viewed
  (centred, only when it differs from the one opened); profile Posts tab: on the post last viewed.
  The viewer's author name follows `DisplayName.postAuthor` (public posts: the username). The
  post's own audience/link icons use `.pressable` (the shared button shadow and press feedback,
  web `b65c972`). New UI tests `PostViewerFixesUITests` (7: actions geometry; caption button and
  comments; drawer with and without Reduce Motion; stepping through posts with the media, footer
  and like/comment always of the same post, the stand-in for the web frame test; landing on the
  last viewed post; past the end onto `around-you`; author name by audience; screenshots
  `post-viewer-actions`, `post-viewer-comments`, `post-viewer-end`; web states
  `post-viewer-actions`, `post-viewer-comments` in `apple-reference.mjs`). Changed:
  `PostMediaViewerUITests.testPhotoFocusCaptionZoomAndSwipe` and `testMediaViewerScreenshots` tap
  the expand button only when it exists (a wide iPad may fit the caption in two lines). Parity
  differences (defects to review, not allowed exceptions): under an expanded caption like/comment
  fade out on Apple (the web dims them under its caption shade), because Apple's collapse button
  sits at the expanded caption's top right; landing scrolls whenever the post last viewed differs
  from the one opened (the web scrolls only when it is not fully in view); the like/comment tiles
  keep Apple's dark fill (pre-existing). App files syntax-checked (`swiftc -parse`).

- Map fixes (29 Nov 2026, mirrors web PostSheet.tsx): tapping a post pin on the Posts map or a
  profile map opens a bottom sheet on iPhone (`Features/Posts/PostSheet.swift`: fully in view,
  grabber, Close top right, swipe down to close, the whole sheet scrolls only when the posts are
  taller than the screen); iPad and Mac keep the centred card (`PostsDialog`). The active map
  toggle already used the inverse colour on Apple (`UtilityCircle(selected:)`); the web bug was a
  stylesheet-order tie. App files syntax-checked (`swiftc -parse`); no kit change. New UI tests
  `PostSheetUITests` (2, screenshot `post-sheet`).

- Page zoom and pinch rules (29 Nov 2026, mirrors the web page-zoom fix: the browser's page zoom
  is never blocked, a zoomed page gets every pinch). Native has no page zoom (system Zoom is
  OS-owned and never blocked), so the shared rule is the viewer's: `ViewerZoom.afterPinch` closes
  only a pinch that started at fit; a zoomed photo pinched far in lands at fit and stays open
  (web `viewer-gestures.ts` `dismissZoom`). Kit test
  `ViewerZoomTests.testPinchOutcomesAndDoubleTap` (new cases `current: 3, magnification: 0.2` →
  `.zoom(1)`, `current: 1, magnification: 0.9` → `.zoom(1)`); compiled with `swift build
  --build-tests`, not run. No SwiftUI scroll view uses zoom scales, so nothing can stay zoomed.



- Composer place picker and photo editing (29 Nov 2026, mirrors web `695b88a`). Kit:
  `PhotoEdit` (aspect presets Free / Square / 4:5 / 16:9, `presetCrop`, `clampCrop`, `moveCrop`,
  `resizeCrop`, quarter turns, straighten ±45° with `coverScale`, `frameMatrix`, `geometry` with
  `ciMatrix` for Core Image's y-up space, `adjustmentAffine` / `filterAffine` colour matrices,
  `editPixel`, `isOriginal`), `PhotoEditOrigin` (the kept original and saved settings,
  `needsWork`), `PostPlacePick` (`PlacePickerCopy` per `PlacePurpose`, `venueLabel`,
  `exactLocation`, `cityLocation`, `countryLocation`, `pick`, `cityName`, `country`, `withCity`),
  `StoredPostDraft.location` / `place` (older drafts' `locationChoice` still restore,
  `restoredLocation`). App: `Common/PlacePicker.swift` (moved from AddContact; `purpose`,
  `startLocating`, "Find places near me", closed-picker guard, draggable pin),
  `PlaceServices.swift` (`-SHTestSpot` / `-SHTestPlaces` synthetic lookups), `PostComposer` /
  `PostComposerModel` (chip to change, × to remove, "Just the city · …", "Country · …", Done, the
  picker; tiles open the viewer; `editMedia` prepares the edited copy under a new id, discards the
  old upload, uploads the new one so the AI check runs on it; Post waits for edits),
  `PostMediaViewer` draft mode, `ComposerMediaPreview.swift`, `PhotoEditorView.swift`,
  `PhotoEditRenderer.swift` (Core Image, sRGB working space, PNG into `PostMediaProcessing.photo`).
  `PostCurrentSpot` removed. Kit tests: `PhotoEditTests` (10, the web unit spec's cases plus the
  composed colour matrices against the web's step-by-step numbers and the Core Image matrix),
  `PostPlacePickTests` (5). XCUITests: `PostPlaceUITests`
  (`testTheComposerUsesTheSharedPlacePickerANearbyVenueIsPostedWithItsNameAndCity`,
  `testWithoutANamedPlaceYourSpotIsTheNearestKnownCity`,
  `testComposerPlacePickAVenueChangeItToJustTheCityThenRemoveIt`,
  `testComposerPlaceStatesMatchTheWebPreviews`; the two old "Use my current location" tests
  replaced), `ComposerPhotoEditUITests` (square + Mono posted, re-edit / Reset / Cancel, editor
  states). Screenshots `post-composer-located`, `post-composer-cityOnly`, `place-picker-post`,
  `place-picker-postEmpty` (Apple: the picker inside the composer), `photo-editor-default`,
  `photo-editor-edited` (states added to `frontend/scripts/apple-reference.mjs`). Kit compiled on
  Linux; app files `swiftc -parse`d; nothing run.
- Share links open the author's profile with the post pinned (29 Nov 2026, mirrors web
  `8a85556`). Kit: `SharedVisit` (phases, per-visit counter so late answers are ignored,
  `pinned(for:)`, `listed(_:for:)`, `visitPerson`), `SharedVisitPost`, `SharedPostAuthor` (moved
  into the kit), `SharedPostView.authorCoreId`/`authorId` (`LiveSession.openSharedPost` maps
  `author_id` to "me" or `acct:<id>`), `PublicAuthorPosts` (URL, decode), copy ("Opening the
  shared post…", "Dismiss"; the old viewer's invitation copy removed). App:
  `SharedVisitPost.swift` (profile pin and feed note), `AppModel.sharedVisit`/`visitPeople`
  (also looked up by `person(_:)`), `AppModel+PostSharing` (open, finish → Posts tab as a list and
  `show(.person(author))`, media, Dismiss), `ProfileTabContent` (pin and de-duplication),
  `PostsScreen` (note), `loadAuthorPosts` for accounts-less viewers via
  `AppModel.publicAuthorPosts`, sign-out clears the visit. Kit tests: `SharedVisitTests` (4) and
  additions to `PostSharingTests` (author id signed out and for your own post, copy). XCUITests:
  `PostSharingUITests.testASharedLinkShowsThePostPlainlyAndAStoppedLinkSaysSo` (profile, pin,
  highlight ends, other posts below, not twice, back to Posts, stopped link note) and
  `testAnUnknownOrCutOffShareLinkSaysItNoLongerWorks` (feed note above the latest post, Dismiss),
  Mac `PostsDiscoveryUITests` updated. Screenshots `shared-post-view`, `shared-post-expired`
  (reference states updated in `frontend/scripts/apple-reference.mjs`). Kit compiled on Linux;
  app files `swiftc -parse`d; nothing run.
- Names by audience and one audience icon language (29 Nov 2026, mirrors web `1912495` items 2-4
  and its tests `7e892a4`). Kit: `AudienceKind` (globe / people / star, the web's SVG paths;
  from post, event and project audiences, Met / Close friend, the People and Posts filters),
  `PostOwnIcons` (author-only icons, the link icon only while a met or close-friends post has an
  active share link, the web's accessibility labels), `DisplayName` (`username`, `privateName`,
  `postAuthor`: met and close-friends posts the private name, public posts and share-link views
  the username; `ownHandleLine`), `LiveSession.ownPrivateName` (read with `profile` on sign-in,
  set by `setPrivateName`, forgotten on sign-out). Kit tests: `AudienceIconTests` (one glyph per
  audience everywhere, no heart, the composer value and the post audience map to the same paths,
  the paths parse inside the 18×18 box, author-only icons and labels, names by audience, the own
  profile name and handle), additions to `InterestsTests` (own private name after sign-in and
  after sign-out) and `LiveSessionTests` (the name changes with `setPrivateName`). XCUITests:
  `PostSharingUITests` (audience as an icon button with the web label and glyph, it opens the
  dialog; `testTheLinkIconOpensTheSharePanelWithStopSharing`;
  `testOthersNeverSeeAnAudienceAndTheAuthorsIconsMatchTheComposerPicker`, which compares the
  composer picker's glyph and the post icon's glyph per audience; `testPostsShowTheNameTheirAudienceSees`),
  `ProfileUITests` (`testOwnProfileShowsThePrivateNameWithTheUsernameBelow`,
  `testTheRelationMenuUsesTheAudienceIcons`), `PeopleUITests`
  (`testPeopleAndPostsFiltersUseTheAudienceIcons`), `EventsProjectsUITests` (composer audience
  glyphs). Glyphs are checked through a UI-test-only accessibility value `glyph:<name>`
  (`audienceGlyphHook`, only with `-SHUITest`; the web uses `data-audience-icon`). New named
  screenshots: `post-own-icons`, `post-own-icons-link`, `own-profile-name-handle`,
  `profile-relation-icons` (web reference states of the same names in
  `frontend/scripts/apple-reference.mjs`). Kit compiled on Linux (`swift build --build-tests`);
  app files only `swiftc -parse`d; nothing run.

- TestFlight 0.2.0 (202611300042, commit 9765dab, 30 Nov 2026): the iOS and macOS **archives succeed with
  the voice call code** (LiveKitWebRTC 150.7871.06, CallKit, PushKit: first compile). The iOS export
  fails as before plus the new capability: "Provisioning profile … doesn't include the Associated
  Domains capability", "… doesn't include the Push Notifications capability", "Cloud signing permission
  error". Needs Marco: enable Associated Domains and Push Notifications for the App ID
  dev.socialhub.app, give the API key cloud signing rights (or install a distribution certificate),
  rerun the release.
- Voice calls (29 Nov 2026, web `bb6a42f`..`caa4b9f`, docs/specs/calls.md). Kit: `Calls.swift`
  (`CallEngine` mirrors web `engine.ts` over the same core ops `call_start`, `call_signal`,
  `call_poll`, `call_keys`, `call_state`, `call_turn`, `call_record`, `voip_token`;
  `DemoCallEngine`; texts; `CallRecord` on `Message`/`LiveMessage`), tests `CallsTests.swift`
  (compiled on Linux; the Linux XCTest runner crashes in discovery on `@MainActor` test classes, so
  they are unrun). App: `Features/Calls/` (`WebRTCCallMedia` with LiveKitWebRTC 150.7871.06 and
  `RTCFrameCryptor`, `CallKitController` with CallKit + PushKit VoIP on iOS, `CallViews`,
  `AppModel+Calls`), header button in `ChatScreen`, history line, relay setting in Settings >
  Privacy and security, tab bar hidden under the call screen. UI test `CallsUITests.swift`
  (named screenshots call-active, call-incoming; the PiP tile was replaced on 30 Nov 2026). `project.yml`: the LiveKitWebRTC
  package, `voip` background mode, `aps-environment`, the macOS audio-input entitlement and
  microphone texts. **First compile of this code happens in the TestFlight archive.** Needs
  Marco for live incoming calls on iOS: enable Push Notifications for the App ID
  dev.socialhub.app and create an APNs auth key (.p8) for the server (`SOCIALHUB_APNS_KEY`,
  `_KEY_ID`, `_TEAM_ID` in Vault); until then iOS rings only while the app is open.
- Video calls, screen sharing, history events and running-call indicators (30 Nov 2026, web
  `9a6a570`, docs/specs/calls.md). Kit `Calls.swift`: `CallView` camera/facing/screen/remote
  fields and `videoAllowed`, `CallRecord.Outcome.started`, new lines ("Voice call started",
  "Call ended · 4 min 12 s"), `CallVideoLevels` (web `VIDEO_LEVELS`), `CallMedia` camera, flip,
  screen, encoder level and bitrate APIs, `media` signals, the started line on connect, bandwidth
  adaptation every 4 s, the camera paused in the background (iOS), `CallSurface.inChat` and
  `minimizedCall`; `DemoCallEngine` with video and `-SHIncomingVideo` / `-SHIncomingScreen`. Tests
  in `CallsTests.swift` (video, camera, flip, screen, background pause, lines, levels; compiled
  on Linux, unrun). App: `WebRTCCallMedia` with three transceivers (audio, camera, screen; VP8 only),
  frame cryptors on every sender and receiver, `RTCCameraVideoCapturer`, macOS ScreenCaptureKit
  (`SCContentSharingPicker` → `SCStream` → screencast source); `CallViews` video layout with
  `RTCMTLVideoView` (iOS and macOS), own mirrored preview, zoomable shared screen, sharing
  bar, incoming "Answer without video", the header's voice and video buttons and compact control,
  the top pill (`CallPillView`) and the chat list's `ChatRowCallIndicator`; CallKit `supportsVideo`,
  `hasVideo`, hold for interruptions. UI tests in `CallsUITests.swift` (named screenshots
  call-video, call-remote-screen, call-incoming-video, call-header-control, call-pill). Camera
  usage text mentions video calls. **Unverified until the TestFlight archive compiles it** (the
  LiveKitWebRTC calls were checked against the 150.7871.06 headers). iPhone/iPad screen sharing
  needs a ReplayKit broadcast extension with an App Group: Marco has to add the extension App ID
  and the App Group capability; until then iOS shows "Screen sharing works from a computer."
  Parity differences (allowed): system screen picker; iOS pauses the camera in the background;
  CallKit hold; SF Symbols; the Apple demo's video is drawn in SwiftUI instead of canvases.
- TestFlight 0.2.0 (202611301327, commit 4c8e855, 30 Nov 2026): the iOS and macOS archives succeed
  with the video calls code (first compile; two fixes on the way: `setCodecPreferences(_:error:)`
  and `LKRTCMTLVideoView` on macOS, whose slice has no `LKRTCMTLNSVideoView`). Export/upload still
  fails on the App ID capabilities (Associated Domains, Push Notifications, cloud signing): Marco.
- TestFlight 0.2.0 (202611301522, commit 0abc18b, 30 Nov 2026): the iOS and macOS archives succeed
  with the invite links and request cards code (share screen, RequestCardsView, InviteSheet,
  ConnectionSettingsView, AlertPushes, the new macOS `aps-environment` entitlement). Export/upload
  fails on the same App ID capabilities (Associated Domains, Push Notifications, cloud signing):
  Marco. Request pushes (APNs alerts) need Push Notifications on the App ID too.
- TestFlight 0.2.0 (202611301604, commit 6af661d, 30 Nov 2026): the iOS and macOS archives succeed
  with profile backgrounds and the own-profile picture/background sheets (first compile; one kit
  fix on the way: `ProfileBackgrounds.swift` imports CoreGraphics on Darwin, where `.zero` and
  `CGRect(x:y:width:height:)` live). Export/upload fails on the same App ID capabilities
  (Associated Domains, Push Notifications, cloud signing): Marco.
- New-chat chooser parity (6 Dec 2026; web `ChatsPage` chooser vs. `NewChatChooser`): both use the
  same rule (`chatCandidates` / `ChatCandidates.order`, same vectors in
  `tests/unit/chat-candidates.spec.ts` and `ChatCandidatesTests.swift`): real connections only, no
  filler, the newest not-yet-chatted first, regular chats last; `connectedAt` comes from the core's
  `connections` rows on both. The Watch picker uses the same kit function. No differences.
- Call transcription parity pass (5 Dec 2026; web `CallScreen` transcribe toggle, prompt, status
  and `CallTranscript` vs. Apple `CallTranscriptionViews.swift`): same states, wording and order
  (toggle before End call; prompt or status line above the controls; "Transcribing" tag on the
  pill; the transcript item with expandable sections and "You"/name speakers). Consent machine:
  TS `transcribe.ts` and kit `CallTranscribe.swift` run the same shared vectors. Differences, all
  allowed or by design: (1) the app transcribes on this device (Voz) and the web cannot — on the
  web, starting is disabled with "Open the app to transcribe calls", while the prompt, glow and
  stop work the same; (2) the toggle's icon is the SF Symbol `text.bubble` on Apple and an
  original SVG path on the web; (3) the glow is a SwiftUI blur animation vs. a CSS box-shadow
  animation (both off with reduced motion); (4) sections expand with a SwiftUI disclosure button
  on Apple and `<details>` on the web. No defects open.
- Calls corrections (Marco, 30 Nov 2026, web `b01bfdd`): the security code is hidden until the call

  screen's ••• menu (`Menu`, "Call options") → **Verify encryption**, with the line "Compare these
  with Lena: if you both see the same four, nobody else can listen in." and Done; the guest
  voice-only note is gone (connected guests and accounts video call like voice; the server
  change is shared). Kit text tests and `CallsUITests` (named screenshot call-verify) updated,
  written but unrun. Parity: the menu is the system `Menu` on Apple and a small popover on the
  web (same single item and wording).
- TestFlight 0.2.0 (202611292125, commit 6507d20, 29 Nov 2026): the iOS and macOS archives
  succeed with the sticker work (first compile of that SwiftUI code). The iOS export/upload fails:
  "Provisioning profile iOS Team Store … dev.socialhub.app doesn't include the Associated Domains
  capability" plus "Cloud signing permission error". The entitlement came with universal links
  (25e983f, 28 Nov); no upload has run since. Needs Marco: enable Associated Domains for the App ID
  dev.socialhub.app in the developer portal (and give the App Store Connect API key cloud signing
  rights, or install a distribution certificate on the Mac), then rerun the release.
- Own stickers in chats (29 Nov 2026, mirrors web `343a832` and core `2207c10`/`ce05f21`,
  docs/specs/stickers.md "Sending"). Core: `sh_core_chat_sticker(core, chat, message, part)`
  (`part` "media", "still" or "anim"; header, `CoreBridge`/`CoreClient.chatSticker`, `FFICore`,
  `LiveSession.chatSticker`, where StickerView's `main` is the message's `media`). Kit:
  `MessageSticker.own` (`OwnMessageSticker`: format, emoji, still, anim, shared pack, demo
  `libraryId`), `Stickers.messageSticker` (`own/<id>`, alt "<emoji> from <pack>" or "Sticker from
  <pack>", the pack link only when shared), `Stickers.receivedSticker` (the `chat_messages` own
  fields; the pack link kept only when it is exactly `https://t.me/addstickers/<name>`),
  `LiveMessage.ownSticker`, `ReportRequest.images` (at most four, sent as `images`),
  `Stickers.reportPart`. App: the composer passes `onOwnSticker` to the panel (same `chat_send`
  with `sticker {id, alt}`; the core attaches the artwork; the fixture demo appends the message
  with `libraryId`), `StickerMessageView` (144 pt `StickerView` from the message, or the library in
  the demo; received ones: "Add this pack" opens Manage packs on the Telegram import with the link,
  the ⋯ menu "More for this sticker" > "Report sticker" opens the report dialog (kind message, noun
  sticker, encrypted) and sends "Sticker: <alt>", the chat and the still frame (or a static main
  image) as base64; then "Reported", disabled), `AppModel.reportSticker`. Sticker rows keep their
  controls reachable (`.contain` instead of `.combine`). UI-test fixture `-SHStickerFixture`
  (`AppModel+StickerFixture.swift`: a pack with a generated square, a received sticker from
  Christopher). New kit test `StickersTests.testOwnStickerMessageAndReceivedDecode`; new UI tests
  `StickerPacksUITests.testSendingAnOwnSticker`, `testReceivedStickerAddPackAndReport`; screenshots
  `chat-sticker-own-sent`, `chat-sticker-received` (Apple only: the web reference demo has no
  received own sticker). Kit compiled on Linux (`swift build --build-tests`), cargo clippy clean;
  app and UI test files syntax-checked only. Parity differences: the report dialog and Manage
  packs are covers on iPhone/iPad and sheets on the Mac (allowed 6); the ⋯ control is a system menu
  (SwiftUI `Menu`, drops down like the web menu; same label, item and states); WebM stickers show their animated PNG or still (as on Safari; see the entry below).

- Post places open the map of the same list (29 Nov 2026, mirrors web `60e5dee`). Kit:
  `PostPlaces.swift` (`PostListScope` `.feed`/`.profile(id)`, `PostMapFocus.scope`/`post`,
  `init?(post:scope:after:)`, `forScope`, `mapPosts`: the tapped post always gets its pin). App:
  `AppModel.showPostOnMap(_:scope:)` (a profile's Posts tab switches to its own map and stays on the
  profile, leaving an own-post link; the feed and cards outside a list use the Posts map),
  `clearPostMapFocus(in:)`; `PostCard` takes the scope from the `postListScope` environment
  (`ProfilePage` sets `.profile(personId)` for the tab and its map dialog); `PostsMap` shows the
  tapped post's "Author: excerpt" tip above its highlighted pin (`focused-post-tip`); the feed and
  the profile tab bring the post back into view when the map closes; the feed map now also pins
  the tapped older own post. Kit tests `AiMediaFilterTests` (scope and pin cases). UI tests
  `PostPlaceUITests.testThePlaceOfAPostOnAProfileOpensThatProfilesMap`,
  `testAnOwnOlderPostsPlaceOpensTheOwnProfileMapAndTheListComesBack` (screenshot
  `post-place-profile-map`), `testAnOlderOwnPostGetsItsPinOnTheFeedMap`; Mac
  `testWidePostPlaceMapFocusAndOlderOwnPosts` extended (`mac-*-post-place-profile-map`).

- "Hide AI-generated media" (29 Nov 2026, mirrors web `0a7c4b2`). Kit: `AiMediaFilter.swift`
  (`split`, `hiddenText`, `collapsesPinned`, `synced`, the copy and keys) and `LiveSession`
  `loadPreferences`/`setPreference` (core ops `preferences` and `preference_set {key, value}` over
  `sh_core_call`; guests: no call). App: `AppModel.hideAiMedia` (UserDefaults
  `socialhub-hide-ai-media`), `AppModel+AiFilter.swift` (`setHideAiMedia` saves on the device and,
  signed in, in the account; `syncAiFilter` on sign-in from `AppShell`: the synced value wins;
  cleared by the device wipe), `AiMediaFilterViews.swift` (`AiMediaToggle` in `PostsFilterPanel`
  for the feed and every profile, "Reset filters" clears it; `AiHiddenNote` "N post(s) with AI
  media hidden · Show them"; `LatestOwnCollapsed`), `PostsScreen` (list, grid and map filtered, the
  pinned latest own post collapsed), `ProfileTabContent` (list, grid and map; an own-post link
  always shows its post), the filter button's active ring (and `isSelected`) while it is on,
  `-SHHideAiMedia` and `-SHPostsPreview aiFilterPinned` for tests. Kit tests `AiMediaFilterTests`,
  `LivePreferencesTests`. UI tests `AiMediaFilterUITests` (6, screenshot `posts-ai-filter-pinned`)
  and Mac `testWideAiMediaFilter` (`mac-*-posts-ai-filter-pinned`). Kit compiled on Linux
  (`swift build --build-tests`), app and UI test files syntax-checked (`swiftc -parse`).

- Floating buttons follow the bars (29 Nov 2026, mirrors web `bars-offset.css`): one shared offset
  `ScrollChrome.floatingBottom` (above the tab bar while it shows, 10 pt above the safe-area bottom
  while the bars are hidden, animated with `Motion.chrome`, the bars' timing) for the list's +,
  the own profile's Write a post button, the profile view buttons (another person's profile no
  longer puts them under the tab bar) and Show controls; `Breadcrumb` leaves and returns with
  the top bars on iPhone detail screens (reduced motion: fade only). App files syntax-checked
  (`swiftc -parse`); no kit change. New UI tests `FloatingButtonsUITests` (3, screenshot
  `floating-hidden-profile`).
- Sticker library: own packs and Telegram import (29 Nov 2026, mirrors web `69cbbb8`,
  docs/specs/stickers.md). Core: `sh_core_sticker_bytes` and `sh_core_telegram_sticker_file`
  (crate socialhub-apple-core, header `CoreHeaders/SocialHubCore/SocialHubCore.h`), `CoreBridge`/
  `CoreClient.stickerBytes`/`telegramStickerFile`, `FFICore`. Kit `Stickers.swift`: models
  (`OwnPack`, `OwnSticker`, `PickedSticker`, `TelegramSet`), `Stickers.errorText` (the web
  `ERRORS` table word for word), `telegramPackName`, `sniff`, `animatedGif`, gzip/Lottie checks,
  `RecentStickers` (per device, 24, keys `builtin:<pack/name>` / `own:<id>`), `StickerImport`
  (add images, Telegram import with "Importing n of N" and failed items), `LiveStickerStore` (the
  web worker's ops: `sticker_library`, `sticker_limits`, `sticker_pack_create/update/delete`,
  `sticker_packs_reorder`, `sticker_add/update/remove`, `telegram_sticker_set`) and
  `LocalStickerStore` (the fixture demo: files in Application Support, a temporary folder in UI
  tests; Telegram import answers "Telegram import works in the live app."). App
  `Features/Chats/Stickers/`: `StickerLibraryModel` (`AppModel.stickerLibrary`), `StickerImaging`
  (ImageIO/Core Graphics: contained in a transparent 512 × 512 square, PNG; animated GIF kept as is
  with a square first frame as still), `StickerView` (WebP/PNG via ImageIO, GIF/APNG frames via
  `CGAnimateImageDataWithBlock`, TGS via lottie-ios 4.5.2, WebM via its `anim` else still; Reduce
  Motion shows the first frame; pauses off screen), `StickerPacksSheet` (Manage packs). The
  picker's sticker tab (`EmojiPanel`): Recently used (🕘) when there are any, built-in packs, own
  packs, Manage sticker packs (⚙︎); refreshes the library when the tab opens; own stickers go to
  the new optional `onOwnSticker` callback (sent in chats since the entry above). New kit tests `StickersTests` (12:
  `testTelegramLinks`, `testSniff`, `testGzipPayloadAndLottieShape`, `testErrorTexts`,
  `testRecentList`, `testProgressText`, `testTelegramSetDecodes`,
  `testLocalStoreCreateRenameReorderDelete`, `testDemoTelegramImportIsUnavailable`,
  `testGuestsCannotEdit`, `testAddImagesListsFailuresAndKeepsTheRest`, `testTelegramImportFormats`).
  New UI tests `StickerPacksUITests`: `testPickerTabsAndRecentlyUsed`,
  `testManageCreateRenameReorderDelete`, `testTelegramImportErrors`,
  `testGuestsSeeTheNoticeAndBuiltInPacksOnly`; named screenshots `chat-stickers`, `sticker-packs`,
  `sticker-packs-new`, `sticker-packs-import` (web states in `frontend/scripts/apple-reference.mjs`)
  and `sticker-packs-guest` (Apple only; the web demo has no guest stickers state). Kit compiled on
  Linux (`swift build --build-tests`); the app files were never compiled for iOS/macOS here.
  Parity pass (web `StickerPacksDialog.tsx`, `EmojiPanel.tsx`, `StickerView.tsx`,
  `sticker-library.ts` against the Apple views and code): copy, states, order and errors match.
  Differences:
  - Add stickers: the system photo picker ("Add stickers") plus "From Files" (file importer);
    the web has one file input (allowed 5, system pickers).
  - Video (WebM) stickers: never played as video; the converted animated PNG (`anim`) when a
    browser made one, else the still frame. An import on Apple keeps Telegram's thumbnail as still
    and no `anim`; a capable browser adds it later (spec "Video stickers and Safari"). Same as the
    web on Safari; AVFoundation can't decode WebM (platform limit, not a defect).
  - Own stickers are stored as PNG (the web stores WebP where the browser can encode it);
    ImageIO can't write WebP. Both keep transparency at 512 px.
  - TGS validation before import: Apple checks the gzip/Lottie shape with Foundation's zlib and
    `JSONSerialization` (same rules as the web `readTgs`).
  - The fixture demo has no Telegram mock endpoint: Telegram import there always answers "Telegram
    import works in the live app." (the web demo's `/__demo/telegram` exists only under its test
    mock). Fixture guest mode (`-SHGuestPreview`) shows the guest notice; the web demo store always
    allows editing.
  - Manage packs is a full-screen cover on iPhone/iPad and a sheet on the Mac with the same dialog
    card (allowed 6).

- AI check at upload (29 Nov 2026, mirrors web `1ceeba5`, docs/specs/posting.md "AI labels"): kit
  `PostUploads.swift` (`MediaAiCheck`, `PostUploadQueue.checkAi`/`clearAi`/`syncAi`/`ai`/`aiChecks`:
  the core op `media_ai_check {handle}` over `sh_core_call`, only after the item's upload is
  complete, once per item and cached, a failure, `{ai: null}` or 30 s (`aiCheckTimeout`) → `.failed`
  which shows nothing, removal and leaving the public audience drop a pending answer, chat queues
  never check), `ComposerCopy.aiChecking`/`aiHint`. App: `PostComposerModel.ai`/`aiSyncKey`/
  `syncAiChecks` (public drafts check, Met/close-friends clear; shown only while public) and the
  preview states `aiChecking`, `aiLabelled`, `aiPrivate`, `aiFailed`; `PostComposer` tiles show the
  pulsing dot (`post-ai-checking`, "Checking whether it is AI generated", still with Reduce Motion)
  and the compact `AiLabel` (`post-ai-label`, hint and macOS tooltip "This looks AI-generated. It
  will be labelled as AI on your post.") top right next to the remove button. New kit tests in
  `PostComposerTests`: `testAiCheckStartsOnlyAfterTheUploadRunsOnceAndIsCached`,
  `testAPrivateDraftNeverChecksAndLeavingPublicDropsTheResult`,
  `testRemovingTheItemDropsItsPendingResult`, `testAFailedUnavailableOrSlowCheckShowsNothing`,
  `testChatMediaAreNeverChecked`. New UI tests in `PostComposerUITests`:
  `testAPublicDraftShowsTheCheckRunningThenTheAiLabelOnAiMediaOnly`,
  `testMetAndCloseFriendsDraftsNeverShowACheckOrLabel`, `testAFailedCheckShowsNothingAlarming`;
  named screenshots `post-composer-aiChecking`, `-aiLabelled`, `-aiPrivate`, `-aiFailed` (light and
  dark; web states in `frontend/scripts/apple-reference.mjs`). Kit compiled on Linux
  (`swift build --build-tests`), app and UI test files syntax-checked (`swiftc -parse`); never
  compiled for iOS/macOS here. Parity differences: none beyond the allowed ones (the hint is an
  accessibility hint plus `.help` tooltip where the web uses `title` and screen-reader text, the
  native accessibility of the same state).
- Photos and videos in chats (29 Nov 2026, mirrors web chat media, docs/specs/chat-media.md).
  Kit: `ChatMedia`/`MessageUpload` and `Message.media`/`upload` in `Models.swift`,
  `ChatMediaLogic.swift` (layout, summaries, labels, file names, demo storage `sendDemoMedia`),
  `PostUploadQueue` with a chat scope (no keyframes), `LiveSession.sendMedia`/`chatMedia`, media
  descriptors in `readChat`, `CoreBridge.chatMedia` → `sh_core_chat_media`, the live mirror keeps the
  sender's pending bubble, list previews "Photo"/"3 photos". App: the composer's "Photos and
  videos" (system photo picker, up to 10) and "File" choice, image/video files go the media way
  (`PostAttachSource.videoFile`), `AppModel+ChatMedia.swift` (prepare with the post pipeline,
  pending bubble, upload with progress, Retry, decrypted-size cache, export file),
  `ChatMediaViews.swift` (`ChatMediaGridView`, `ChatMediaTile`, `ChatMediaViewer` with pinch and
  double-tap zoom, paging, swipe down to close, video, share sheet). New kit tests
  `ChatMediaLogicTests` (5) and 3 chat media tests in `LiveSessionTests`; new UI tests
  `ChatMediaUITests` (2; `-SHTestChatMedia`; screenshots `chat-media-grid`, `chat-media-viewer`,
  compared with the web proof captures). Kit compiled on Linux (`swift build --build-tests`), app
  and UI test files syntax-checked (`swiftc -parse`); never compiled for iOS/macOS here. Parity
  differences: the photo picker and the share sheet are the system's (allowed 5); the viewer pages
  sideways on Apple (TabView) where the web moves up/down like the post viewer.
- Chat composer, layout and stickers (29 Nov 2026, Marco after testing on iPhone Safari; mirrors
  web `f6d46e3`): chosen photos and videos are square tiles above the field (thumbnail, a video's
  play icon and length, a progress ring while preparing, × to remove; no file names, no
  explanation), prepared as soon as they are chosen (`AppModel.prepareChatItem`,
  `ComposerMediaItem`); Send waits for tiles still preparing and the bubble has its real shapes at
  once. The "Enter to send" hint is gone. iPhone, an open chat: no global top bar
  (`ScrollChrome.chatOwnsTop`); the chat header is at the top. Nothing hides while scrolling a
  chat (Marco's follow-up the same evening replaced the scroll-hide): header, field and tab bar
  stay (`AppRoute.allowsScrollChrome` is false for chats); other screens keep the scroll-hide.
  Stickers were broken with accounts and guests: live chats sent only the text "Sticker: …"
  (the web sent nothing since `9e1b3d2`); now the sticker's id travels in the encrypted message
  (`LiveSession.sendSticker`, core `send_chat_sticker`) and received ids are drawn from this
  app's packs (`StickerCatalog`). New kit test `StickerCatalogTests` (1); new UI tests in
  `ChatMediaUITests` (`testComposerTilesRemoveAndNoHint`, `testOpenChatHasNoTopBarAndNothingHidesOnScroll`,
  `testStickerInGroupChat`). Kit compiled on Linux; app and UI test files syntax-checked only.
  Parity differences: the keyboard is the system's (allowed 5; the web follows the visual
  viewport on iOS Safari); the tiles' progress is a ring on both.
- Voice messages, any file type and on-device transcripts (29 Nov 2026, Marco; mirrors web,
  docs/specs/chat-files.md). Composer: a microphone right of the sticker button (`VoiceRecorder`:
  AAC `.m4a`, live level, Stop, Cancel, a preview to play, then Send; `-SHTestVoice` for UI tests);
  any other file from "File" becomes a tile (up to 100 MB, `ChatFilesLogic.check`;
  `-SHTestChatFile`). Photos, videos, voice messages and files go in one message
  (`AppModel.sendChatMedia(attachments:)` → `LiveSession.sendMedia(attachments:)`, which uploads
  `chat_file` objects in resumable chunks with progress). Bubbles (`ChatFileViews.swift`): the
  voice player (waveform from the sender's device, play/pause, drag to scrub, VoiceOver
  adjustable, time, 1×/1.5×/2×) and file rows (type icon, name, size, Download → share sheet;
  PDFs in Quick Look; apps, scripts and archives warn first). Received voice messages offer
  "Transcribe": the first time a confirmation offers the optional speech model download (Whisper
  small, 216 MB, `SpeechModelStore`, WhisperKit 0.9.4 pinned; Settings → Notifications shows it
  and "Remove speech model"); the transcript is saved end-to-end encrypted through the core
  (`LiveSession.saveTranscript`, `TranscriptStore`); never for your own messages. The macOS build
  gets `NSMicrophoneUsageDescription` and the sandbox `audio-input` entitlement; the iOS
  microphone text now mentions voice messages. Kit: `ChatMedia.Kind` `.audio`/`.file` with
  `waveform`/`size`, `ChatFilesLogic`, `ChatFileUpload`, `TranscriptionLogic` (+ `SpeechModel`),
  summaries ("Voice message · 0:12", since 7 Dec 2026 "🎤 0:12 · <transcript>"; "📎 Plan.pdf"), demo storage. New kit tests
  `ChatFilesLogicTests` (3), `TranscriptionTests` (1: mocked model, no network request),
  2 in `LiveSessionTests`; new UI tests `ChatFilesUITests` (2) and
  `GuestSocialUITests.testVoiceRecordingIsLockedForGuests`. Kit compiled on Linux; the app files
  (including the WhisperKit calls, written against its 0.9.4 API) are syntax-checked only, so
  the first Mac build is the first compile. Parity differences: the system share sheet and
  Quick Look on Apple (allowed 5) where the web downloads and shows PDFs in its viewer; the web
  has no transcription by design (it shows a note instead).
- Chat scrolling and pinch (29 Nov 2026, Marco; mirrors web): a new message keeps you at the newest
  only when you were there or sent it (`ChatMessageLog.nearBottom`), so reading older messages is
  never interrupted. Chat photos behave like post photos: tiles pinch-open the viewer
  (`onPinchOpen`), and a pinch hands its scale to the viewer it opens (`ViewerZoom.handOff`,
  `Platform.onPinchOpen`), so posts and chats open zoomed with the pinch carrying on. The zoom rules
  (max 4×, double-tap 2.5×, pinch below fit closes, bounded pan) live once in SocialHubKit
  `ViewerZoom` and are used by both `PostMediaViewer` and `ChatMediaViewer` (the post viewer's
  double tap goes to 2.5× like the web now, not 2×). New kit test `ViewerZoomTests` (2); new UI test
  `ChatMediaUITests.testPinchOnChatPhotoOpensZoomedViewer`. Kit compiled on Linux; app files
  syntax-checked only. The web's flicker came from its scroll edge fades switching on and off; the Apple
  message list has no such fades, so only the jump rule needed matching.
- Detail navigation (29 Nov 2026, mirrors web `c2170af`): every phone detail route (person, event,
  space, post, project, contact, own profile, chat) keeps the tab bar, usable (it was hidden, and
  on the own profile not tappable); only Edit profile, a form, and Share cover it. On iPhone the
  ••• menu gives way to the back button top left, level with Share (`ScrollChrome.backAtTop`,
  `TopBar.showsMenu`); iPad keeps the menu. Back is the route stack, and `breadcrumbTitle` now
  names the screen behind like the web (`screenLabel`): your profile "Profile", a person their
  name, otherwise Event, Space, Post, Chat, Contact, Projects; nothing behind, the section. App
  files syntax-checked (`swiftc -parse`); no kit change. New UI tests `DetailNavigationUITests` (3,
  screenshots `detail-event-tabbar`, `detail-profile-tabbar`, same web reference states).
  Parity: the web hides the bars while a detail screen scrolls through its own scroll watcher;
  Apple uses the existing ScrollChrome collapse of the route pages.
  A chat's back link names where it was opened from ("‹ Marco" after Message on a profile,
  "‹ Chats" from the list), like the web's `chatBackLabel`.

- Composer, limits and open beta (29 Nov 2026, mirrors web `884f7c6`, `docs/specs/subscriptions.md`).
  Kit: `PostTextLimit` in `PostMediaPolicy.swift` (2,200 characters counted as Unicode scalars
  like the web and the core, counter from 2,000 "2,000 / 2,200", the over-limit sentence);
  `PostQuota.swift`: the new `videos` quota (month/day, demo Free plan 2/1, the demo counts own
  posts with a video), `videoUnits` 0 (videos no longer take public photo units), a draft with
  videos costs `videos: <count>`, `quota_videos` and its limit message, and `QuotaCopy.note`
  (replaces the always-visible `line`; only at `noteAt` = 2 or fewer posts left for the audience:
  "2 public posts left today. More tomorrow.", "1 public post left today. More tomorrow.", "2 posts
  to Met and Close friends left this month. More on 1 December."); `CoreBridge.swift`
  `signup_full` → "The beta is full for now. Thank you for your interest! Please try again later."
  App: `PostComposer.swift` Post button (48 pt high, at least 96 pt wide, 24 pt padding, filled
  accent with inverse text, semibold, soft accent shadow; disabled: soft surface, muted text, no
  shadow), the field (one 50 pt line collapsed, 88 pt open, grows with the text, 24 pt lines,
  scrolls only past 168 pt: `scrollDisabled` until a hidden measure says the text is taller; no
  5,000-character cut any more), the counter (`post-text-count`, end-aligned) and the red
  over-limit alert (`post-text-over`, start-aligned, announced to VoiceOver, red field border) with
  Post held, the quota note (`post-quota`) without the promo line, the camera "Take a photo or
  video": iPhone/iPad open the system camera (`SystemPostCamera.swift`, UIImagePickerController,
  image + movie, recording capped at 3 minutes; a video goes through the same video preparation as
  a chosen one), macOS keeps the inline photo camera like the web's desktop camera;
  `project.yml` adds `NSMicrophoneUsageDescription` (sound of recorded videos) and says "photos
  and videos" in the iOS camera description. `PostComposerModel.swift`: `overText`,
  `PostAttachSource.video(URL)`, preview states `quota` (2 public posts left), `quotaPrivate`
  (2 private left), `quotaPlenty` (no note), `quotaVideo` (a video with a full day of photo units
  can be posted), `textLimit` (1,999 characters), as in the web's PostComposer.preview.ts.
  Kit tests: `PostQuotaTests` updated (videos cost and allowance, the note rules, the videos
  message, `quota_videos`, parsing `videos`), new `PostTextLimitTests` (2), `LiveSessionTests`
  `signup_full`. UI tests (`PostComposerUITests`, mirroring `post-composer-basics.spec.ts` and
  `post-composer-quota.spec.ts`): `testPlentyLeftShowsNoCounterAtAll`,
  `testNearTheLimitAGentleNoteForTheAudience` (replaces `testQuotaLineShowsWhatIsLeftForTheAudience`),
  `testUsedUpQuotaIsAClearNoteAndAnotherAudienceStillPosts`, `testTooManyPublicPhotosNameWhatIsLeft`
  (updated), `testAVideoHasItsOwnAllowance`, `testDemoComposerCountsTheFreePlanQuietly` (replaces
  `testDemoComposerCountsDownTheFreePlan`), `testPostIsTheClearMainAction`,
  `testTheFieldGrowsWithTheTextAndStopsAtItsMaximum`,
  `testTheCounterAppearsNearTheLimitAndPostIsBlockedAbove`, `testTheCameraOffersPhotoAndVideo`
  (button forced on with `-SHTestCameraAvailable`; simulators have no camera). Named screenshots
  (web states in `frontend/scripts/apple-reference.mjs`): `post-composer-quota`, `-quotaPrivate`,
  `-quotaPlenty`, `-quotaPromo`, `-quotaVideo`, `-quotaReached`, `-quotaMediaReached` (light and
  dark), `-quota-demo`, `-basics-disabled`, `-basics`, `-text-limit` (light). Kit compiled on Linux
  (`swift build --build-tests`), app and UI test files syntax-checked (`swiftc -parse`); never
  compiled for iOS/macOS here, the next TestFlight build checks it. Parity differences: the camera
  UI on iPhone/iPad is the system's (allowed 5, OS-owned flow; the web opens the same system camera
  through the file input); the over-limit alert is a VoiceOver announcement plus a red border,
  where the web uses `role="alert"` and `aria-invalid` (native accessibility of the same state).

- Group invite links (5 Dec 2026, mirrors web `956fdd78`, docs/specs/group-invite-links.md).
  Kit: `GroupInvites.swift` (`/g/<token>#k=<secret>` parse/build = web `parseGroupInvite` /
  `groupInviteUrl`, expiry and join-limit choices, `expiryText`, `metaLine`, `expiryChoice`,
  `problem` = web `inviteProblem` word for word, the copy, and the demo's link ops on `DemoState`
  = web `demoGroups`: links kept with the group, a link from elsewhere joins the sample group
  "Climbing crew"), `LiveGroupLinks.swift` (the web-core ops `group_link`, `group_link_create`
  with a ≤160 px / ≤48 KiB JPEG of the group photo, `group_link_settings`, `group_link_preview`,
  `group_link_revoke`, `group_link_inspect` (works signed out), `group_link_join` with 1.5 s
  polling of `group_link_request` until `member` (`refused`/`gone` throw), waiting for
  `live_state: ready`, `group_link_announce` once; `group_maintain` at most every 4 s for chat
  rows with `join_requests`), `GroupEvent.joined` (+ `via`) and "X joined via invite link" (the
  name the joiner gave when you aren't connected), and members' `group_name` as a display-name
  fallback. App: `GroupInviteLinkView.swift` (admins, "Invite via link" in group info: QR via
  CoreImage, the URL, Share link via `ShareLink`, Copy link, meta line, "Link works for" and
  "People who can join", Reset link / Turn off link with confirmation, privacy note),
  `GroupJoinSheet.swift` (the chat blurred behind the sheet: photo, name, "N members ·
  end-to-end encrypted", name + Terms/Privacy when the device has no profile, Join group, the
  waiting text, link problems; Not now/Cancel; then the chat opens), `/g/*` universal links and
  `-SHOpenURL` (`AppModel.openPostURL` → `groupInvite`), the preview hook `-SHGroupJoinPreview`,
  and the group photo refreshing the link preview. Kit compiled on Linux (`swift build
  --build-tests`); the app sources were never compiled for iOS/macOS here, the next TestFlight
  build checks them. Parity pass (web `GroupInviteLink.tsx`, `GroupJoinPanel.tsx`,
  `GroupJoinSheet.tsx` against the Swift views): same copy, steps, states and rules. Allowed
  differences: Share link opens the system share sheet (`ShareLink`; web `navigator.share`, else
  copy) (allowed 5); the QR code is drawn by CoreImage (web `qrcode`, both error correction M);
  on a Mac window and from 700 pt the sheet is centred like the web from 700 px (macOS sheet
  convention, allowed 6); links arrive as universal links instead of the web's URL capture
  (`captureGroupInvite`; URL routing details, web-only); the haptic on joining (allowed 2).
  The two choices ("Link works for", "People who can join") are chip rows on both (web radio
  chips in `GroupInviteLink.tsx` since 5 Dec 2026).

- Group corrections (5 Dec 2026, Marco; mirrors web `04479e04` and server/core `543d9be0`,
  `0ce2e2ef`). New group: the dialog is dark on the dark palettes (`Theme.scrim`: black at 62%
  instead of the light ink, which made the backdrop bright; also the chooser, chat action dialogs
  and sticker packs), and a section dialog now rises above the top bar, tab bar and floating +
  on phones too (`AppShell` zIndex; before, the + sat on the dialog's bottom right). The flow is
  the name first (required: "Give the group a name.") with an optional photo, then "Invite
  people": `GroupChats.recentCandidates` (newest chats first, one-to-one before groups, filled up
  from your people) = web `recentGroupCandidates`, a "Search for more people" search, no
  relationship labels (`pickerDetail`: private name · @handle), Skip (a group of one) or Create
  group; a refused name returns to the name step. Group chats: `GroupChatTop.swift` = web
  `GroupChatTop` (admins: "Invite people · N/20 members" at the top of the history opening the
  link view in a sheet titled "Invite people"; request cards "<name> wants to join via invite
  link" with Decline / Accept, the full note and Accept disabled at 20/20). Link view: "Who can
  join" chips (Approve each person who joins, default / Anyone with the link can join) and the
  full note. Join sheet: the approval note, the waiting text by reason (`waiting`: approval /
  room / device), declined and "Group is full (M/C). Ask an admin to make room." with Join
  disabled. Cap: `GroupChats.memberMax = 20` for every group (no guest-5 rule), `group_full` →
  "Group is full (20/20).", group info "N of 20 members". Live: `group_link_create` /
  `group_link_settings` with `approval`, `group_link_inspect` approval and capacity,
  `group_link_requests` (refreshed for admins with `join_requests`), `group_link_approve`,
  `group_link_decline`, `group_link_request.waiting`. Also fixed: `NewGroupView` set GroupInfo's
  `initialView` (would not have compiled). Parity pass against web `NewGroupDialog.tsx`,
  `GroupChatTop.tsx`, `GroupInviteLink.tsx`, `GroupJoinPanel.tsx`: same copy, steps, states and
  rules. Differences: "Invite people" from the chat top is a system sheet (web: a modal dialog;
  macOS/iOS sheet convention, allowed 6); the Accept / Decline haptic (allowed 2); Share link via
  the system share sheet (allowed 5). No defects.

- Group chats (29 Nov 2026, mirrors web group chats, docs/specs/group-chats.md). Kit:
  `GroupChats.swift` (`isGroup`, `systemText`, `preview`, `candidates`, the demo's group actions
  and name check), `GroupMeta`/`GroupEvent` and `Message.system`/`Conversation.group` in
  `Models.swift`, the Groups filter for two-person groups, the ", group" row label and the
  system-line excerpt; `LiveSession` group ops over the shared core (`group_create`,
  `group_info`, `group_add`, `group_remove`, `group_leave`, `group_rename`, `group_role`,
  `group_photo_set`, `group_maintain`), the photo thumb through `sh_core_group_photo`
  (`CoreBridge.groupPhoto`, `FFICore`), "You’re no longer in “…”" when removed, banners "Name in
  Group" and no banner for muted chats (`isChatMuted`). App: `AppModel+Groups.swift`,
  `GroupViews.swift` (`GroupAvatar`, `GroupMemberPicker`, `NewGroupView`, `GroupInfoView`), the
  chooser's "New group" entry (accounts and the demo; guests see the note), the group header
  opening group info, centred system lines, the "being added" note. New kit tests
  `GroupChatsTests` (7) and in `LiveSessionTests` 4 group tests; new UI tests `GroupChatsUITests`
  (3; screenshots `chat-new-group`, `chat-group`, `group-info` in light and dark, matching web
  states in `frontend/scripts/apple-reference.mjs`). Kit compiled on Linux (`swift build
  --build-tests`), app and UI test files syntax-checked (`swiftc -parse`); never compiled for
  iOS/macOS here, the next TestFlight build checks it. Parity differences: the photo is picked with
  the system photo picker (allowed 5); everything else (copy, steps, rules, lines, filters) matches.

- Post places, one-tap share links and "Show my older posts" (29 Nov 2026, mirrors web
  `2cf8f38`; "Show my older posts" and the "Lena commented on your post" link were removed on
  5 Dec 2026: the latest own post is now a compact row that opens the post in place, and older
  own posts are on the own profile, see "Your latest post" as a compact row above). Kit: `PostPlaces.swift` (`PlaceCandidate`, `PostPlaces.placeName` "Venue, City"
  when a named place is within 60 m else the city, `nearestKnownCity` within 40 km,
  `name(for:candidates:)` with the "Pinned spot" fallback, `placeText` so older "Exact spot"
  posts read "Near <city>", `showOnMapLabel`, the `knownCities` table of web `KNOWN_CITIES`,
  `PostMapFocus` with the web zoom-16 span, `PostCircles.ownPostsNewestFirst`/`olderOwnPost`);
  `PostLocations.location(exactName:)` stores the looked-up name and `PostLocations.text` uses
  `placeText` (cards, accessibility labels, search). `PostSharing.swift`: `ShareLinkCache` (links
  per post for the app session, in memory only), `ShareLinkPhase`, the new copy ("Got it", "Make
  a new link", "Making a link…", "Couldn’t make a link. Check your connection and try again.",
  "Try again"; the "Create share link"/"Create link"/intro copy is gone). App:
  `AppModel+PostPlaces.swift` (`showPostOnMap` from any section, `clearPostMapFocus`,
  `PostSpotNamer`: MapKit points of interest within 60 m and `CLGeocoder` reverse geocoding on the
  device, 6 s timeout, `-SHTestSpot lat,lon` and `-SHTestPlaces` for UI tests), the composer
  names the spot with "Naming the place…" and again for a restored draft, `PostCard` (the
  underlined place opens the map; a 1 pt "Show <place> on the map" button
  `post-location-<id>` for VoiceOver and keyboards, like the web's visually hidden button),
  `PostsMap` (centred close up on the focus, the focused pin with an accent ring, a 6 pt halo,
  15 % larger and drawn last, `isSelected` for tests), `PostsScreen` (focus cleared when the map
  closes, the map's post dialog closes on a place tap; since 5 Dec 2026 "Your latest post" is a
  compact row, `LatestOwnPost.swift`, with no older-posts link under it), `PostShare.swift` (the link and QR at once as Share opens,
  the cached link on the next open, the one-time warning with "Got it" beside the link, Stop
  sharing right there, "Make a new link" after stopping, failure line with "Try again"),
  `AppModel+PostSharing.swift` (caches every link; Stop sharing from the panel or the post menu,
  an audience change and the device wipe forget it). New kit tests `PostPlacesTests` (9) and
  `PostSharingTests.testOneTapShareWordingAndTheSessionLinkCache`. New UI tests
  `PostPlaceUITests` (6: named spot, offline city, place → map focus + clear on close, place on a
  profile, older own posts, link independent of search; screenshots `post-place-map-focus`,
  `posts-older-own-link`; the older-posts cases and screenshot were removed on 5 Dec 2026), updated `PostSharingUITests` (one tap in
  `testPostActionsShareAndMapTimeScreenshots`, `testOnlyTheAuthorSharesAnEncryptedPostByLinkAndStoppingEndsIt`
  now covers the warning beside the link, "Got it", "Make a new link" and the same link on
  reopening; screenshot `post-share-one-tap-warning` replaces `post-share-encrypted-warning`;
  `testASharedLinkShowsThePostPlainlyAndAStoppedLinkSaysSo` without the create tap), and the Mac
  `PostsDiscoveryUITests` (`testWidePostActionsShareAndMapTimes`, `testWideAudienceShareLinkAndViewer`
  updated, new `testWidePostPlaceMapFocusAndOlderOwnPosts`; Mac screenshots
  `post-share-one-tap-warning`, `post-place-map-focus`, `posts-older-own-link`). New web
  reference states in `frontend/scripts/apple-reference.mjs`: `post-place-map-focus`,
  `posts-older-own-link`, `post-share-one-tap-warning` (and the share steps now use one tap and
  "Got it"). Kit compiled on Linux (`swift build --build-tests`); app and UI test files
  syntax-checked (`swiftc -parse`). No Apple tests run (owner rule). Parity differences: see
  "Pending web changes".

- Private name (28 Nov 2026, mirrors web `59486a2`, docs/specs/private-profile.md "Private
  name"): how someone introduces themselves, `shared.name` in the end-to-end encrypted private
  profile. Kit: `PrivateName.swift` (copy, the 80-character field rule, the Edit profile change,
  `display` precedence), `LiveSession.setPrivateName`/`privateName` over the core op
  `profile_private_name_set`, people shown by `private_name` from `connections` rows and
  `peer_cards_sync` → `private_names` (falls back to the card username, then the account
  username); `ProfileImageCopy` step 1 is now "Introduce yourself". App:
  `PrivateNameViews.swift` (`PrivateNameField`, `ProfileNamesFormView`, `LiveProfileNamesForm`,
  `-SHProfileNamesPreview`), signup step 1 in `ProfileImageViews.swift` asks for the name
  (required; Continue saves it, the private photo stays optional, no skip), the account's Edit
  profile sheet and the live guest rename sheet (`LocalProfileSheet.swift`) show the username
  next to the private name. New kit tests `PrivateNameTests` (3) and in `LiveSessionTests`
  `testConnectionsAreShownByTheirPrivateName`, `testOwnPrivateNameIsSetAndClearedThroughTheCore`;
  updated `ProfileImagesTests` copy. New UI tests `PrivateNameUITests` (2; screenshots
  `profile-photos-step-{default,privateNamed,privateNameMissing,privateSaving}`,
  `profile-names-form-{default,noPrivateName,guest,failing}`), updated
  `ProfileImagesUITests.testSignupPhotoStepsPrivateThenPublic`. Kit compiled on Linux
  (`swift build --build-tests`), app and UI test files syntax-checked (`swiftc -parse`). Parity
  differences: the account username is shown as read-only text (web: a read-only text field);
  the fixtures build's guest rename sheet keeps the username only (the web's fixtures build has
  no rename sheet and no private profile).

- Settings menu (28 Nov 2026, mirrors web `e693909`): ••• opens Settings with the groups from the
  kit's `SettingsGroup` (Account and profile, Privacy and security, Notifications and reminders,
  Appearance, Data: export and import, Legal, About, Delete account), the same line icons as the
  web (`StrokeGlyph` with the web's paths), one "‹ Settings" back button and a close button per
  page (`DemoMenu.swift`). Log in (live guest) opens the account sheet on its Log in tab
  (`GuestSession.signupTab`). Import contacts, Contact data recovery and Reset demo data now show
  in the fixture build only, like the web. The Apple app never showed the username at the top, so
  that web fix has no Apple part. Kit compiled on Linux (`swift build --build-tests`); app and UI
  test files syntax-checked (`swiftc -parse`). New kit tests `SettingsGroupsTests` (3); new UI
  tests `SettingsMenuUITests` (4, screenshots `settings-legal`, `settings-appearance`; the web
  reference state `privacy-menu` is now the group list); `tapMenuItem` opens the item's group
  first (`SettingsGroupID`). Parity differences: the web keeps sync, passkeys, authenticator and
  devices in its account sheet (opened from Account and profile / Privacy and security), the Apple
  app has Add a passkey and Log out as rows (as before); the web opens a legal document over the
  menu, Apple closes the menu first.

- Who can see a post and share links (28 Nov 2026, mirrors web `dc309fe` and core `36f9ed4`,
  docs/specs/posting.md "Share links"). Kit: `PostSharing.swift` (exact copy, `ShareLinks`
  link building/parsing with the key only in the fragment, `ShareLinkTarget` that never prints
  its key, the one-time warning in UserDefaults `socialhub-share-link-warned`, the demo links,
  `LiveSession.changePostAudience` / `postShareLink` / `stopSharingPost` / `openSharedPost` over
  the core ops `post_audience`, `post_share_link`, `post_stop_sharing`, `shared_post_open`, media
  through `post_media`), `Post.sharedByLink` (from `CorePost.shared_by_link`), fixture backend
  `changeAudience` / `shareLink` / `stopSharing`. App: `PostAudienceDialog.swift` (audience and
  stop-sharing dialogs), `PostShare.swift` (create link, warning, link + QR, Stop sharing, "only
  the author"), `PostCard.swift` ("· Shared by link", shared mode), `PostActions.swift` (own-post
  menu: Change who can see this, Stop sharing link, Delete post), `AppModel+PostSharing.swift`,
  `SharedPostScreen.swift` (the link viewer; replaced on 29 Nov 2026 by the author's profile with
  the post pinned, `SharedVisitPost.swift`), universal and in-app links in `SocialHubApp.swift`, `AppModel.openPostURL`, `ChatScreen`.
  Kit tests `PostSharingTests` (7) plus share ops in `FakeBridge`; UI tests in
  `PostSharingUITests` (`testAuthorChangesWhoCanSeeAPostInBothDirections`,
  `testAudienceDialogCancelKeepsTheAudience`,
  `testOnlyTheAuthorSharesAnEncryptedPostByLinkAndStoppingEndsIt`,
  `testOthersNeverGetALinkForAnEncryptedPostButCanSharePublicPosts`,
  `testASharedLinkShowsThePostPlainlyAndAStoppedLinkSaysSo`,
  `testAnUnknownOrCutOffShareLinkSaysItNoLongerWorks`; `testPostActionsShareAndMapTimeScreenshots`
  now expects "Create share link" instead of a link for the own met post) and the Mac test
  `PostsDiscoveryUITests.testWideAudienceShareLinkAndViewer` (`testWidePostActionsShareAndMapTimes`
  updated the same way). Named screenshots, matching new web states in
  `frontend/scripts/apple-reference.mjs`: `post-options-own-menu`, `post-audience-dialog`,
  `post-share-encrypted-warning` (since 29 Nov 2026 `post-share-one-tap-warning`), `post-share-link-active`, `post-share-only-author`,
  `shared-post-view`, `shared-post-expired` (iPhone/iPad light and dark; Mac:
  `post-audience-dialog`, `post-share-encrypted-warning` (now `post-share-one-tap-warning`), `post-share-link-active`,
  `shared-post-view`). Kit and kit tests compiled on Linux (`swift build --build-tests`), not run
  (Linux XCTest can't list the `@MainActor` test classes); app files only syntax-checked
  (`swiftc -parse`). No Apple tests run on the Mac (owner rule).

- Demo filler after real data (28 Nov 2026, web `demo-filler.ts`, docs/specs/product.md "Demo
  filler"): guests and signed-in accounts see the "Dummy" sample people, posts, events and spaces
  after their real data, in trailing groups (kit `DemoFiller.trailing`/`fillerGroups`/`appended`,
  `PeopleDirectory.build`, `LiveMirror.apply(posts:)`/`apply(events:)` keep the samples after the
  account's items); actions on samples are off with a hint (`DemoFiller.Hint`, app
  `Features/Common/AppModel+DemoFiller.swift`: `isFiller`, `DummyHint`; PostCard comments and
  share, EventDetailScreen RSVP and actions, SpaceDetailScreen save, ProfilePage actions); likes on
  sample posts stay on the device. Kit tests `DemoFillerTests` (4) and the updated
  `LivePostsTests.testLiveMirrorSwapsSamplePostsAndNeverPersistsLivePosts`; UI tests
  `DemoFillerUITests` (4; named screenshots `dummy-event-detail`, `dummy-space-detail`,
  `dummy-profile`). Kit compiled on Linux (`swift build --build-tests`); app files not compiled
  (no Mac run).

- Chat reminders (28 Nov 2026, mirrors web `42062c2`, docs/specs/chat-reminders.md): kit
  `ReplyReminders.swift`, `LiveSession` reminders/reply delay over the core ops `chat_reminders`,
  `chat_reminder_set`, `reply_reminders`, `reply_reminders_set`; app `ChatReminders.swift`
  (local notifications, named by chat only), `ReminderSettingsView.swift`, the unanswered mark
  and filter in `ChatsScreen.swift`. Kit tests `ReplyRemindersTests` (6), `LiveRemindersTests` (2),
  `ReminderPlanTests` (3) ran on the Mac at `42c430e` and passed except
  `testPlannedNotificationsNameTheChatOnly`, whose expectation was fixed in `838d9ca` (unrun). UI
  tests `ChatRemindersUITests` (4; named screenshots `chats-unanswered`,
  `reply-reminders-settings`): `testSettingsOfferTheDelayAndOff` and
  `testManualReminderPresetsMatchTheWeb` passed on iPhone and iPad at `5e7867d`; the two that open
  the filter panel failed (see the open defect under "Pending web changes"). Kit compiled on Linux
  (`swift build --build-tests`), app files syntax-checked (`swiftc -parse`).

- Real events and projects (28 Nov 2026, Apple `e1e0e84`, web `756231e`, docs/specs/events-projects.md).
  Kit: `Items.swift` (wording, error sentences, dates, view mapping, on-device demo),
  `LiveItems.swift` (core ops), models in `Models.swift`; new kit tests `ItemsTests` (7:
  wording, errors, dates, links, validation, mapping, demo state) and `ItemsLiveTests` (2:
  events/RSVP/notices/calendar/report and invited-event save args against `FakeBridge`). App:
  `Features/Events` (EventComposer, ProjectComposer, ItemComposerParts, AppModel+Items,
  EventDetailScreen, EventsScreen notices and the Interested filter), Projects tab and project
  page. New UI tests: `EventsProjectsUITests` (testAddressIsRequiredAndOnlineNudgesToMeetInPerson,
  testExternalEventRsvpCalendarAndDelete, testInvitedAudienceListsConnectionsAndEditingKeepsIt,
  testProjectCreateEditAndDelete, and the screenshot tests for events-add, event-composer-online,
  -external, -invited, event-detail-rsvp, event-created-detail, project-composer,
  project-created); `EventsUITests.testAddEvent` and `testEventsScreenshots` now use the composer.
  Kit and kit tests compiled on Linux (`swift build --build-tests`), not run (Linux XCTest can't
  list the `@MainActor` test classes); app files only syntax-checked (`swiftc -parse`). No Apple
  tests run on the Mac (owner rule, AGENTS.md "TestFlight only").

- Last Mac test run before the owner's no-Mac-tests rule (28 Nov 2026, commit `5e7867d`, build
  202611281419; 195 passed, 108 failed, 13 skipped, many failures in other areas). Posting passed on
  iPhone and iPad: all 14 `PostComposerUITests`, including the four quota tests, and all 5
  `PostActionsUITests` (report, delete, blocked note, guidelines). Still failing on both devices,
  with no failure text kept (the result bundle was cleaned up; `mac-check.sh` now saves the failure
  text): `ProfileImagesUITests.testPickerPreparingChosenAndChecking`,
  `testUnavailableCheckOffersTryAgain`, `testPickerSavedStatesOfferChangeAndRemoveAndLabelAiPictures`,
  `testSignupPhotoStepsPrivateThenPublic` (all four read the bare preview's `preview-action` marker
  after a tap; the three that don't, pass), and
  `PostsPagingUITests.testFeedShowsTenPostsThenAroundYouAndShowMore`,
  `testGridPagesTenTilesWithTheBreakBelowThem`, `testViewerLabelsOnlyTheAiItems`. Kit: one failure,
  `ReminderPlanTests.testPlannedNotificationsNameTheChatOnly` (reply-reminders work).
  The composer's press-elsewhere fix (web `54b5578`: collapse after the press ends) needs no Apple
  change, because a SwiftUI tap completes on the view that was touched.

- Plan quotas and the launch promo (28 Nov 2026, mirrors the web composer's quota line,
  `docs/specs/subscriptions.md`): kit `PostQuota.swift` (`PostQuota`, `QuotaCopy`: the line, the
  draft's cost, the limit check, the friendly limit-reached sentences, the demo Free-plan quota),
  `LiveSession.postQuota()` over the core op `post_quota` (the C ABI `sh_core_call`; no header
  change), `post` sends `video_minutes`; `PostComposerModel` loads the quota (live core, or in demo
  mode the posts made on this device) and turns `quota_*` errors into the same sentences;
  `PostComposer` shows the line (`post-quota`) and the limit-reached note (`post-quota-reached`)
  and holds Post. New kit tests: `PostQuotaTests` (4), `LiveQuotaTests` (1). New UI tests:
  `PostComposerUITests.testQuotaLineShowsWhatIsLeftForTheAudience`,
  `testUsedUpQuotaIsAFriendlyNoteAndAnotherAudienceStillPosts`,
  `testTooManyPublicPhotosNameWhatIsLeft`, `testDemoComposerCountsDownTheFreePlan`; named
  screenshots `post-composer-quota`, `-quotaPrivate`, `-quotaPromo`, `-quotaReached`,
  `-quotaMediaReached`, `-quota-demo` (web states in `frontend/scripts/apple-reference.mjs`). Kit
  and kit tests compiled on Linux (`swift build --build-tests`), not run; app files only
  syntax-checked (`swiftc -parse`). Superseded on 29 Nov 2026: the always-visible line became the
  near-limit note and videos got their own allowance (see "Written but unrun", "Composer, limits
  and open beta").
- Interests (28 Nov 2026, mirrors web `9d4b4b2`, branch `interests`): kit `Interests.swift`
  (catalog from `demo.json` `interestCatalog`, fold, synonym search with the web ranking, tag rules,
  visibility, shared count, options yours-first, stable sort inside each circle, limits 30/5, wire
  shape, demo check) and `LiveInterests.swift` (`interest_check`, `public_interests_set`, private
  interests in the shared profile, peers' public interests from `connections` and private ones from
  `private_profile_refresh`). App `Features/Interests`: About me chips (shared highlight, own private
  with a lock, "N interests in common"), the picker in Edit profile (fixture: saved with Save profile;
  live accounts: in the Edit profile sheet; live guests: private only in the rename sheet), the
  optional step (live: step 3 of 3 after the photos; fixture: `-SHSignupInterests`), the Interests
  group with the count badge in People/Events/Spaces filters, chips in event/space details and
  "Interests (optional)" in the space form and the event/project composers (curated, at most 5).
  New kit tests `InterestsTests` (mirror `frontend/tests/unit/interests.spec.ts` plus live ops); UI
  tests `InterestsUITests` (including adding an event with tags, then filtering) with `interests-*`
  screenshots (states in `frontend/scripts/apple-reference.mjs`). Kit compiled on Linux
  (`swift build --build-tests`); app files compile on the Mac with the next TestFlight build.
  Written but unrun (no Mac test runs, owner rule of 28 Nov 2026).

- Owner decisions of 28 Nov 2026 (privacy, mirrors web `e2300bc`):
  - Live mode keeps contacts only in the encrypted core journal (`LiveContacts.swift`,
    `AppModel+LiveContacts.swift`; photos in memory, never in the plain JSON or on disk); app
    folders are excluded from device/iCloud backups.
  - Decrypted feed media lives in a per-launch temporary folder, swept in the background at
    launch and wiped on sign-out.
  - Sign-out wipes the device like "Delete account".
  - Guests are told once about the 3-month expiry.
  - Privacy manifest adds reason 3B52.1.
  - New kit tests: `LiveContactsTests` (2). Changed: `LocalProfileTests` (privacy version r3).
  - To be run on the Mac with `scripts/apple-remote-release.sh --tests-only`.
- Profile verification (28 Nov 2026, mirrors the web on branch `profile-verification`;
  docs/specs/profile-verification.md): "Verify your profile" card on the own profile (Verify / Not
  now / ×; hidden flag in UserDefaults `socialhub.verifyCardHidden`), settings menu entry ("Verify
  your profile" / "Profile verified ✓"), `VerificationFlowView` (consent with required checkbox,
  camera with oval guide, progress ring and bar, direction arrow, live hints, matching, result,
  errors, status with "Remove verification" / "Verify again"), `VerifiedBadgeView` next to the name
  (own profile and connections with their private photo; never public). Camera: AVFoundation front
  camera + Vision landmarks (`Features/Verification/FaceCamera.swift`), the same pose formula and
  state machine as the web (kit `Verification.swift`). Face match: the shared Rust crate
  `socialhub-face` (tract, SFace) through `sh_face_compare` in the core library, the bundled
  `FaceModels/face_recognition_sface_2021dec.onnx` (fetched with SHA-256 by
  `apple/scripts/fetch-face-model.sh`, run by `build-core.sh` and `mac-check.sh`). Live: `verification_status`,
  `verification_submit` (method `apple-vision-sface-v1`), `verification_remove`; peers' badges from
  `profile_image_status.verified`. Demo (fixtures): liveness only, kept on this device. Test hooks:
  `-SHFakeFace` (synthetic head that follows the prompts), `-SHFakeFaceMatch`, `-SHFakeFaceWrong`,
  `-SHFakeFaceCamera denied`, `-SHVerificationPreview <step>`, `-SHKeepVerification`. Kit and kit
  tests compiled on Linux (`swift build --build-tests`), not run; Rust `sh_face_compare` unit test
  passed on Linux. App files are compiled on the Mac only by a TestFlight build (no Apple tests
  run on the Mac, owner rule 28 Nov 2026); first included in the build at `7a534d0`. New kit tests: `VerificationTests` (prompt order and
  pauses, pose on a synthetic face, liveness pass / still photo / wrong direction / timeout / hints,
  alignment, status, badge, card) and `VerificationLiveTests` (image status badge, demo store). New
  UI tests: `VerificationUITests.testTheCardCanBeHiddenAndVerificationStaysInTheSettingsMenu`,
  `testASyntheticPersonFollowsThePromptsAndGetsTheBadge`, `testTurningTheWrongWayFailsWithARetry`,
  `testABlockedCameraExplainsHowToAllowIt`, `testNoMatchErrorScreen`. Screenshots
  `<device>-light-verify-card|verify-consent|verify-prompt|verify-done|verify-badge|verify-error-no-match`
  (web reference states of the same names). Written but unrun (no Mac test runs). Needs a real
  device check of the camera orientation, Vision landmarks and the prompt thresholds (Marco:
  manual steps in docs/specs/profile-verification.md).

- Chats filter (28 Nov 2026, mirrors web `edef290`, branch `chats-apple`): the profile tabs
  (Default · private profile, Sub Community X, Public profile) are gone; Chats is one list of all
  chats. The existing filter panel adds All / Close friends / People you’ve met / Groups next to
  Unread only (kit `ChatFilter.swift`, same rules as web `chatMatches`, on the device only; kept in
  `AppModel.chatFilter` while the app runs, All on launch). An active filter rings the filter
  button with a count badge (`accessibilityValue` "1 active filter") and shows "Filtered: … · Clear"
  above the list. Kit and kit tests compiled on Linux (`swift build --build-tests`), not run; app
  files only syntax-checked (`swiftc -parse`). New kit tests: `ChatFilterTests`
  (`testEachFilterShowsTheRightFixtureChats`, `testRelationsFollowTheCircleOrderRules`,
  `testActiveCountLabelAndClear`); changed `ChatsTests.testListSplitsRecentAndEarlierLikeTheWeb`
  (new `ChatList.filter` signature). New UI tests: `ChatsUITests.testNoProfileTabsAndAllChatsByDefault`,
  `ChatsUITests.testEachFilterShowsTheRightChatsWithBadgeHintAndClear`,
  `ChatsUITests.testFilterStaysWhileTheAppRunsAndResetsOnLaunch`; changed `ChatsUITests.testChatsScreenshots`
  (adds `<device>-<appearance>-chats-filtered`). Screenshot comparison state `chats-filtered` (new in
  `frontend/scripts/apple-reference.mjs`); `chats` on iPad/Mac changes too (no profile tabs). The
  filter button's accent ring (web `.filter-fab[data-active]`) now shows in every section with an
  active search or sort, so search screenshots change slightly.
  Status 28 Nov 2026 evening: the app built on the Mac at `5e7867d` (iOS test build and macOS
  build succeeded; the kit tests passed except one reply-reminders test), but all four
  `ChatsUITests` filter tests and `testChatsScreenshots` failed on iPhone and iPad in that run, next
  to about 40 failures in other areas, so a shared cause (fixtures or layout) is likely. The run
  kept no failure messages, and Mac tests are now off (owner rule), so the cause is open and the
  tests stay written but unrun. Kit and kit tests compile on Linux at `7a534d0`. Parity pass (code):
  same options, rules, count, hint, Clear and reset on launch as the web, including the later
  Unanswered toggle; no differences found, but no native screenshots to compare.
- GDPR (28 Nov 2026, mirrors the web privacy commits): Imprint first in the ••• menu legal links,
  "Export my data" and "Delete account" (Features/Privacy), consent sheet links to the Guidelines
  and the Imprint, PrivacyInfo.xcprivacy. App files only syntax-checked (`swiftc -parse`); kit and
  kit tests compiled on Linux (`swift build --build-tests`), not run (the Linux test runner aborts
  in discovery on the existing `@MainActor` test classes). New UI tests:
  `PrivacyUITests.testImprintTermsPrivacyAndGuidelinesAreInTheMenuForGuestsAndAccounts`,
  `PrivacyUITests.testConsentSheetLinksTheGuidelinesAndTheImprint`,
  `PrivacyUITests.testGuestExportsTheDeviceDataAsAZip`,
  `PrivacyUITests.testGuestDeletesEverythingOnTheDeviceAfterConfirming`,
  `PrivacyUITests.testExportFirstStartsTheExportFromTheDeleteSheet`; screenshot comparison states
  `legal-imprint`, `privacy-menu`, `privacy-export`, `privacy-delete`. New kit tests:
  `ZipArchiveTests` (2), `DataExportTests` (2), `DeviceWipeTests` (1), `LivePrivacyTests` (2), and the
  changed `LivePostsTests` legal titles and `LocalProfileTests` versions. Native difference: the export
  goes to the share sheet (iOS) or Finder (macOS) (allowed: system pickers). Parity pass
  (28 Nov 2026, code side by side, no Mac screens): same menu rows, dialogs, copy, confirmation steps
  and export schema; remaining differences are allowed ones only: share sheet/Finder instead of a
  browser download, "this device" copy, the OS passkey sheet instead of the browser's, and the Apple
  data in the app's encrypted store excluded from backups instead of browser storage. Internal only:
  decrypted post media sit in a per-launch temp folder (swept at launch, wiped on sign-out) instead
  of a memory-only cache. Passkey re-authentication was web-only here; the
  28 Nov catch-up adds it to the native app (authenticator app and email code work on both).
- Connect flow (the commit that adds this entry, mirroring web `0a3782f`…`abe8147`): the plus
  opens the scanner, a scan or a username result continues in the prefilled contact form
  ("Save and send request", private profile via `private_profile_fetch`, QR text with `k=`),
  one progress value for scanner ↔ form, one back button (no Close), About me as messenger
  circles with locks and simple rows, own shared messengers via `profile_shared_set`. Kit
  compiled on Linux (`swift build --build-tests`), tests not run; app files only syntax-checked
  (`swiftc -parse`). New kit tests: `ConnectFlowTests`
  (`testConnectionQRCarriesTheProfileKeyAndOldCodesStillParse`,
  `testSharedProfileBecomesTheDraftWithEverythingMarkedShared`,
  `testScannedCodePrefillLinksTheOwnerAndFallsBackToTheUsername`,
  `testFixturePersonSharesSignalEmailAndHomeCity`,
  `testSharedEntriesHaveNoLockAndYourOwnAreMergedWithoutDuplicates`,
  `testOwnSharedProfileRoundTripKeepsTheOtherFields`, `testAnEventOrSpaceWithin300MetresIsPreferred`,
  `testTheRevealEasesOutFromAnyStartWithAnInjectedClock`,
  `testDragFollowsTheFingerBothWaysAndReleaseGoesToTheNearerEnd`,
  `testOneProgressMovesBothViewsAndReduceMotionOnlyFades`) and `LiveSessionTests`
  (`testConnectionCodeCarriesTheProfileKeyIntoTheQRText`,
  `testPrivateProfileFetchPrefillsTheDraftAndLinksTheOwner`,
  `testOwnSharedProfileIsReadAndStoredThroughTheCore`; the fake bridge gained `profile_key`,
  `private_profile_fetch`, `profile_shared_set` and `profile.shared`). New UI tests:
  `ConnectFlowUITests` (`testThePlusOpensTheScannerWithoutPhotoScanOrShowQRAndOneBackButton`,
  `testEditingAContactHasOnlyTheBackButtonNamedAfterIt`,
  `testTheTransitionFollowsTheDragBothWaysAtIntermediatePositions` (real motion, `-SHRevealHold`),
  `testReleaseSettlesAndSwipingDownFromTheFormReturnsToTheScanner` (real motion),
  `testReduceMotionOnlyFades`, `testASearchResultContinuesInThePrefilledFormAndSaveSendsTheRequest`,
  `testAboutCirclesOpenTheirLinksAndThePlusAddsALockedPrivateMessenger`,
  `testConnectFlowScreenshots`). Changed: `AddContactUITests.testPeopleAddButtonOpensTheScannerWithTheNoCameraState`
  (back button instead of Close), `WideningCirclesUITests.testPrivateMessengersAreOnlyVisibleToYouAndEditable`
  (circles, Edit toggle), `ProfileUITests.testPersonTabsShowAboutMe` (no contact chips),
  `ContactProfileUITests.testSavedContactOpensTheUnifiedProfile` (circles and rows). New
  screenshots `<device>-<appearance>-contact-form-prefilled`, `-add-contact-transition` and
  `-person-about-messengers` (web states of the same names in `frontend/scripts/apple-reference.mjs`,
  which also gained `hold` and `motion` options; `person-private-messengers`, `add_contact`
  and `contact-form` measure the new selectors); the comparison is unrun. Not covered by a UI
  test: a real camera QR scan with `k` against the live API (needs two devices), the automatic
  "where you met" with location already allowed (UI tests run with `-SHNoLocation`; the 300 m
  preference is covered by the kit test) and the own shared messengers on a live profile.
- Profile images (branch `moderation-v2`, the commit that adds this entry, mirroring web `02f9d9b`):
  device processing (ImageIO: orientation applied, metadata dropped by the re-encode, ≈480 px thumb
  and ≈1280 px large JPEG, aspect kept, avatars crop the centred square), the optional signup steps
  after a NEW signup ("Add a photo of you" / "Skip for now", then "Add a public photo" / "Skip and
  finish"), the account's Edit profile sheet with both pickers (guests keep the username sheet), the
  picker states with the web's rejection sentences and guidelines link, own avatar (private, else
  public, else initials; guests the person icon), people's pictures (private for connections, else
  public, else initials) and the icon-only AI label on public AI pictures (top bar, People cards,
  profile header, picker). Core: `sh_core_profile_image` wrapper in `FFICore.swift`,
  `CoreClient.profileImage`, ops `profile_image_set|remove|status`. App files only syntax-checked
  (`swiftc -parse`); kit compiled on Linux (`swift build --build-tests`); nothing ran under XCTest.
  New kit tests: `ProfileImagesTests` (`testVariantSizesKeepTheAspectRatioAndNeverUpscale`,
  `testAvatarCropIsTheCentredSquare`, `testAcceptedTypesMatchTheWebAcceptList`,
  `testCoreErrorsMapToTheWebRejections`, `testRejectionTextsAreTheWebSentences`, `testPickerStateLabels`,
  `testCopyIsTheWebWording`, `testStatusDecidesTheShownPicture`,
  `testOwnAvatarPrivateElsePublicElseInitialsGuestsPersonIcon`, `testOwnImagesLoadAfterSignInAndShowPrivateFirst`,
  `testSetSendsTheThumbAsBase64AndTheLargeAsBytes`, `testGuestsCannotSetProfileImages`,
  `testPeoplesPicturesPrivateElsePublicWithTheAiLabel`, `testANewSignupOpensThePhotoStepsPrivateThenPublic`,
  `testLoggingInDoesNotOpenThePhotoSteps`, `testPickerChooseSaveRejectRetryAndRemove`,
  `testPickerStartsFromTheSavedImageAndShowsInvalidWhenPreparingFails`, `testRemoveFailureKeepsTheSavedImage`);
  `LiveSessionTests`/`LivePostsTests` rerun too (the fake bridge gained the profile image ops and
  `CoreBridge.profileImage`). New UI tests: `ProfileImagesUITests.testPickerEmptyStatesOfferChoosingAPhoto`,
  `ProfileImagesUITests.testPickerPreparingChosenAndChecking`, `ProfileImagesUITests.testPickerRejectionsShowTheWebSentences`,
  `ProfileImagesUITests.testGuidelinesRejectionLinksToTheCommunityGuidelines`,
  `ProfileImagesUITests.testUnavailableCheckOffersTryAgain`,
  `ProfileImagesUITests.testPickerSavedStatesOfferChangeAndRemoveAndLabelAiPictures`,
  `ProfileImagesUITests.testSignupPhotoStepsPrivateThenPublic` (bare states with
  `-SHProfileImagePreview <variant>` / `-SHProfilePhotosStepPreview <variant>`). Screenshots
  `<device>-<appearance>-profile-image-picker-<variant>` (`default`, `publicEmpty`, `signup`, `preparing`,
  `chosen`, `checking`, `noFace`, `aiGenerated`, `explicit`, `guidelines`, `invalid`, `notAllowed`,
  `unavailable`, `suspended`, `done`, `publicDone`, `publicDoneAi`) and
  `<device>-<appearance>-profile-photos-step-<variant>` (`default`, `privateChosen`, `privateChecking`,
  `privateNoFace`, `privateAi`, `privateDone`, `public`, `publicChecking`, `publicDoneAi`), matching the
  new web states of the same names in `frontend/scripts/apple-reference.mjs` (bare previews
  `/dev/preview/ProfileImagePicker?chrome=0&variant=…`, `/dev/preview/ProfilePhotosStep?chrome=0&variant=…`).
  The comparison is written but unrun. Also check by hand on a device with a live account: the
  photo steps after a new signup (not after a login), Edit profile change/remove, and the avatars.

- Posts paging, "Around you" and AI labels (branch `moderation-v2`, the commit that adds this entry,
  mirroring web `e29cf3e`): 10 posts, then the Around you break (people, events and spaces nearby,
  each row linking into its section) and "Show more posts" (live mode loads older feed pages only
  on that tap) in the Posts feed and grid; AI badges top right on cards, tiles (icon-only) and per
  item in the viewer, stacked above the duration and photo-count badges; the disclosure line; media
  boxes for live posts still decrypting; prefetching of the next posts' images. App files only
  syntax-checked (`swiftc -parse`); kit compiled on Linux (`swift build --build-tests`). The kit
  tests marked † were also executed on Linux through the assertion shim and passed; none ran under
  XCTest.
  New kit tests: `PostPagingTests` (`testFirstPageCutsAcrossGroupsAndKeepsTheHeadings`†,
  `testChunksSplitAtPageBoundaries`†, `testBreaksOnlyWhereMorePostsFollow`†,
  `testShowMoreAddsAPageAndLoadsOlderOnlyWhenNeeded`†, `testDeepLinkTargetAlwaysFitsIntoTheShownPages`†,
  `testPrefetchTakesTheNextPostsAndTheOnesBehindTheButton`†, `testFixtureAiFlagDescribesTheFirstImage`†,
  `testPerMediaLabelsLabelOnlyThoseItems`†, `testDisclosureWordingMatchesTheWeb`†,
  `testServerLabelsMapToAttachmentPositions`†, `testCorePostCarriesItsAiLabelsAndMediaCount`†,
  `testBadgeColumnPutsTheAiLabelFirst`†, `testAroundYouPicksNearbyPeopleEventsAndSpacesAndRotates`†,
  `testRotateWrapsAround`†).
  New UI tests: `PostsPagingUITests.testFeedShowsTenPostsThenAroundYouAndShowMore`,
  `PostsPagingUITests.testAroundYouLinksIntoTheSections`,
  `PostsPagingUITests.testGridPagesTenTilesWithTheBreakBelowThem`,
  `PostsPagingUITests.testCardsShowTheAiLabelAndTheDisclosure`, `PostsPagingUITests.testGridTilesNameTheAiLabel`,
  `PostsPagingUITests.testViewerLabelsOnlyTheAiItems` (AI states with `-SHPostsPreview ai`, the web's
  post-preview-media.ts posts with generated colour-band media). Screenshots
  `<device>-<appearance>-<state>` for `posts-paged`, `posts-paged-grid`, `around-you`,
  `post-card-ai-photos`, `post-card-ai-video`, `post-grid-ai` and `post-viewer-ai`, matching the new
  web states of the same names in `frontend/scripts/apple-reference.mjs` (bare previews
  `/dev/preview/PostsOverview?chrome=0&variant=paged` / `pagedGrid`, `/dev/preview/AroundYou?chrome=0`,
  `/dev/preview/PostCard?chrome=0&variant=aiPhotos` / `aiVideo`, `/dev/preview/PostGrid?chrome=0&variant=ai`,
  `/dev/preview/PostMediaViewer?chrome=0&variant=ai`; the native ones are taken in the app, so
  the comparison is approximate; unrun). Affected by the paging (posts after the 10th need "Show
  more posts" now) and the moved badges, rerun too: `PostsUITests` (all), `PostActionsUITests` (all),
  `PostMediaViewerUITests.testPinchOpensMediaFromFeedAndGrid`, `PostsDiscoveryUITests` (all),
  `WideShellControlsUITests` (macOS) and `PostMediaViewerUITests.testMediaViewerScreenshots`.

- Posting with media and moderation (branch `moderation-v2`, the commit that adds this entry,
  mirroring web `4198665`): media prepared on the device (photos in three JPEG sizes; videos
  through AVAssetReader/AVAssetWriter with posters and keyframes), background uploads while the
  post is written, the posting bar, background continuation and notifications, drafts in
  Application Support, the blocked/held/paused/suspended composer states, and thumb → feed → full
  loading of live media. App files only syntax-checked (`swiftc -parse`); kit compiled on Linux
  (`swift build --build-tests`). The kit tests marked † were also executed on Linux through a small
  assertion shim (the Linux XCTest runner crashes on `@MainActor` test classes) and passed; none ran
  under XCTest.
  New kit tests: `PostComposerTests` (`testPhotoVariantsKeepTheAspectRatioAndNeverUpscale`†,
  `testVideoTargetSizeAndBitrate`†, `testVideoPlanRemuxesOnlyWithinThePolicy`†, `testVideoLimits`†,
  `testViolationLabelsMatchTheWeb`†, `testStrikeSentencesMatchTheWeb`†, `testFailureSentences`†,
  `testPostingBarCoversPreparingUploadingCheckingAndDone`†,
  `testQueueUploadsOneAttachmentAtATimeAndResumesAfterAFailure`†, `testRemovingAnAttachmentDiscardsItsHandle`†,
  `testSignedOutAndDiscardAll`†, `testDraftRoundTripRestoresTextAudienceLocationAndMedia`†,
  `testLiveMediaLoadsThumbThenFeedAndTheFullSizeOnlyInTheViewer`†), `LivePublishTests`
  (`testRejectedPublicPostKeepsTheDraftAndUploadsItsMediaAgain`†, `testHeldPostIsWaitingForReview`†,
  `testModerationStatusParsesTheStanding`†); replaced in `LivePostsTests`:
  `testPublishUploadsEachFileItsVariantsAndKeyframesThenPosts`† (was
  `testPublishUploadsEachFileItsPreviewAndKeyframesThenPosts`) and
  `testFailedPublishKeepsTheUploadsForTheRetry`† (was `testFailedPublishDiscardsPreparedHandles`); changed:
  `LivePostsTests.testDeleteReportAuthorPageAndMedia` (feed part). `FakeBridge` gained
  `media_begin`, `media_upload_part`, `media_feed`, `media_poster` and `moderation_status`.
  New UI tests: `PostComposerUITests.testUploadingTilesShowProgressPerFile`,
  `PostComposerUITests.testPreparingVideoShowsItsProgress`, `PostComposerUITests.testPostingBarShowsTheUpload`,
  `PostComposerUITests.testPublicPostIsCheckedAgainstTheGuidelines`,
  `PostComposerUITests.testBlockedPostStaysWithTheWarningStrike`,
  `PostComposerUITests.testBlockedPostWithPausedPublicPosting`,
  `PostComposerUITests.testPausedPublicPostingDisablesEveryone`, `PostComposerUITests.testSuspendedAccountCannotPost`,
  `PostComposerUITests.testRestoredDraftCanBeDiscarded`, `PostComposerUITests.testHeldPostWaitsForReview`
  (launch argument `-SHComposerPreview <variant>`, the web's `PostComposer.preview.ts` states).
  Screenshots `<device>-<appearance>-post-composer-<variant>` for `uploading`, `preparingVideo`,
  `posting`, `checking`, `blockedWarning`, `blockedPaused`, `publicPaused`, `suspended`, `restored`
  and `held`, matching the new web states `post-composer-<variant>` in
  `frontend/scripts/apple-reference.mjs` (bare `/dev/preview/PostComposer?chrome=0&variant=<variant>`;
  comparison unrun). Affected by the new pipeline and the progressive image view, rerun too:
  `PostsDiscoveryUITests.testLocalPhotoPreviewGridViewerAndReset`,
  `PostsDiscoveryUITests.testLocalVideoPosterDurationAndPlayback`, `PostMediaViewerUITests` (all) and
  `PostsUITests.testPostsScreenshots`. Needs a device (not covered by tests): transcoding a real
  4K/HDR/60 fps clip, background posting with the app sent home (iOS 26 continued-processing UI and
  the iOS 18 background-task fallback), the two notifications, a draft restored after the app was
  killed, and live thumb → feed → full loading against the staging API.

- Fullscreen viewer: one swipe axis, hidden controls that last across items, subtle chevrons
  (the commit that adds this entry, mirroring web `b0f50f1`; "Around the world" for unknown
  locations is in the kit since `b0f50f1`, so `CircleOrderTests.testPostsUseTheSameCirclesByAuthorKeepingTheGivenOrder`
  as changed there is unrun too). App files only syntax-checked (`swiftc -parse`); kit compiled on Linux.
  New UI tests: `PostMediaViewerUITests.testOnlyVerticalSwipesMoveBetweenItems` (real motion),
  `PostMediaViewerUITests.testHiddenControlsStayHiddenAcrossItemsUntilTap` (real motion),
  `PostMediaViewerUITests.testChevronsHaveLabelsTargetsAndMoveOneItem`,
  `PostMediaViewerUITests.testReduceMotionMovesInstantlyAndKeepsControlsHidden`; changed:
  `PostMediaViewerUITests.testPhotoFocusCaptionZoomAndSwipe` (moves to the next item with an
  upward swipe instead of a sideways one) and `PostMediaViewerUITests.testMediaViewerScreenshots`
  (new screenshot `<device>-<appearance>-post-viewer-chevrons`, web state `post-viewer-chevrons`
  in `frontend/scripts/apple-reference.mjs`; comparison unrun). `SocialHubUITestCase.launch`
  gained `reduceMotion:` (default `true`, unchanged for every other test). Not covered by a UI
  test: Up/Down and Left/Right hardware keys and trackpad scrolling on iPad/Mac keyboards.

- Widening circles, demo filler, Follow only when not met, real mutual connections, private
  messengers and bars coming back after scrolling (the commits that add this entry, mirroring web
  `c916744`). Kit compiled on Linux (`swift build --build-tests`), tests not run. New kit tests:
  `CircleOrderTests` (`testPeopleFollowTheWideningCirclesOneSectionPerCity`,
  `testPostsUseTheSameCirclesByAuthorKeepingTheGivenOrder`, `testDemoFillerNeverOutranksARealConnection`,
  `testNearbyIsTheCurrentCityOrWithinTheNearbyDistance`, `testOrderingIsPureAndLeavesTheInputUnchanged`,
  `testDemoFillerIsMarkedByFlagOrPopulationId`, `testMutualConnectionsOnlyRealConnectionsNeverFillerEmptyWhenNone`),
  `PrivateMessengersTests` (`testAddChangeAndRemoveEveryFieldInPriorityOrderWithoutDuplicates`,
  `testMessageAndInviteUseThePrivateFieldsInTheMessengerPriority`,
  `testAPrivateRecordLinksToOneProfileAndNeverShowsAsItsOwnContact`,
  `testEmailIsSavedAndKeptAndANewRecordLinksTheProfile`, `testPeopleListLeavesPrivateRecordsOut`),
  `ScrollIdleTests` (`testTheIdleDelayIsTwoAndAHalfSecondsAndConfigurableForTests`,
  `testIdleRunsOnceAfterTheDelay`, `testMovementRestartsTheCountdown`, `testCancelAndDisabledTimersNeverRestore`),
  `LiveSessionTests.testPeerCardMutualsMapToEachPersonsMutualIds`,
  `ProfileTests.testMutualTabIsLeftOutWithoutMutualsAndTheTabFallsBack`,
  `ProfileTests.testFillerIsNeverShownAsMet`, `PeopleTests.testGroupsFollowTheWideningCircles`,
  `PeopleTests.testContactCardsOnePerCityHomeFirstThenMetNewestFirst`,
  `PostsTests.testVisiblePostsHideMetPostsFromStrangersAndGroupByCircles`,
  `PostsTests.testFillerAuthorsOnlyShowPublicPostsAndComeLast`,
  `SocialHubKitTests.testFixturePeopleFollowTheWideningCircles`; changed: `ProfileTests.testTabOrder`,
  `PeopleTests.testContactsJoinTheirCityAndGetAPin`, `PostsTests.testDiscoverAndAudienceFilters`,
  `PostsTests.testLatestOwnPostUsesTimeAndDoesNotFallBackWhenFiltered`. New UI tests
  `WideningCirclesUITests` (iPhone, iPad, Mac): `testPeopleListFollowsTheWideningCirclesWithFillerLast`,
  `testFollowOnlyForPeopleYouHaventMet`, `testFillerProfilesInTheGuestPreviewAreNeverShownAsConnected`,
  `testMutualTabOnlyWithRealMutualConnections`, `testPrivateMessengersAreOnlyVisibleToYouAndEditable`,
  `testBarsComeBackAfterScrollingStops`; changed: `ProfileUITests.testPersonFollowRelationAndMessage`
  (Lena is met: no Follow). Every existing UI test is affected by the new People/Posts headings
  and the merged live "Your people" group; `ContactProfileUITests` and
  `TelegramImportUITests.testSignalAddsLinkAfterTelegramAndShowsBothInProfile` now go through the private messengers editor ("You
  can contact me via" heading and "Open Signal …" labels kept). UI test launches keep hidden bars
  hidden unless they pass `-SHChromeIdleMs <ms>`. Compare `person-met-actions`,
  `person-not-met-follow`, `person-mutual-tab`, `person-private-messengers` and
  `people-bars-idle-restored` (`apple-reference.mjs --only …`, new states). Check on a device:
  the bars returning after a momentum scroll, VoiceOver on the private card, the phone/email
  keyboards.
- Live posts with media, delete, report and moderation outcomes (the commit that adds this entry,
  mirroring web `eed84ea`). Kit: `LivePostsTests` (`testStatusNoteTextMatchesTheWebForEveryState`,
  `testPublishToastsMatchTheComposer`, `testReportReasonsDisclosureAndToasts`, `testReportRequestArgs`,
  `testLegalDocsIncludeTheCommunityGuidelines`, `testCorePostMapsIntoAPostAndUnreadablePostsAreSkipped`,
  `testLivePostsAreVisibleWithoutTheReadersCloseFriendFlag`, `testLiveMirrorSwapsSamplePostsAndNeverPersistsLivePosts`,
  `testFixtureBackendDeletesAndHidesReportedSamplePostsAcrossRelaunches`, `testFeedMapsPostsAuthorsAndMediaDescriptors`,
  `testPublishUploadsEachFileItsPreviewAndKeyframesThenPosts`, `testFailedPublishDiscardsPreparedHandles`,
  `testGuestsCannotPublishLivePosts`, `testDeleteReportAuthorPageAndMedia`, `testSignOutForgetsTheFeed`) and the
  changed `FakeBridge` in `LiveSessionTests` (feed, media, post, report ops and `postMedia`); the kit
  and its tests **compiled on Linux** (`swift build --build-tests`), not run. `FFICore.swift` (new
  `postMedia` over `sh_core_post_media`) **type-checked on Linux** against `SocialHubCore.h`. Unrun
  (needs Xcode): the app build and the new iPhone/iPad `PostActionsUITests`
  (`testReportPostSendsAndHidesThePost`, `testReportCancelKeepsThePost`,
  `testDeleteOwnPostAsksFirstThenRemovesIt`, `testBlockedOwnPostShowsTheNoteAndTheGuidelines`,
  `testCommunityGuidelinesOpenFromTheMenu`; fixture demo, `-SHTestBlockedPost` marks the latest own
  post as blocked), and every existing Posts, Profile and Guest UI test (the post card header now
  has the options button, the ••• menu wraps three legal links). New screenshots, compared with the
  new web reference states of the same names (`frontend/scripts/apple-reference.mjs`, explicit,
  bare previews on the local dev server, light and dark, iPhone and iPad; comparison unrun):
  `post-options-menu`, `post-report-dialog`, `post-delete-dialog`, `post-blocked-note`,
  `legal-guidelines`. Check with a live account on a device: publishing photos and a video
  (upload, keyframes, the blocked/held toasts), decrypted media in the feed and on profiles,
  deleting, reporting (post hidden), the profile Posts tab's author page.

- Live core for guest, connect, chat and account (the commit that adds this entry). Kit:
  `LiveSessionTests` (20 cases: consent gate, journal before result, sign-out, restore per server,
  poller banners, first message of a new chat, badge, names, attach lock, chats into DemoState,
  QR text, friendly errors, signup) **passed on Linux** with `swift test` (93 kit tests);
  `BackendTests` became `async` so XCTest discovery runs on Linux. `apple/CoreSmoke` (the app's
  `FFICore.swift` against `target/debug/libsocialhub_apple_core.a`) **passed on Linux**. Unrun:
  everything that needs Xcode: the app target build with `SocialHubCore.xcframework`, the new
  `LiveGuestUITests` (`testConsentThenOwnProfileShowsTheUsername`,
  `testShareShowsTheLiveConnectionQRAndItRefreshes`,
  `testTermsAndPrivacyOpenFromTheConsentSheetAndTheMenu`, `testGuestSeesTheIntroAndNoFixtureChats`;
  live API, only with `TEST_RUNNER_SH_LIVE_UI_TESTS=1`), and every existing iOS and macOS UI test,
  which now launches with `-SHFixtures`. New screenshots: `live-guest-own-profile`,
  `live-guest-share` (no web reference state yet). Check on a device: scanning a live connection QR
  with the camera, Keychain persistence across launches, the poll pausing in the background.

- TestFlight release tooling for 0.2.0 (the commit that adds this entry): `scripts/apple-testflight.sh`,
  `scripts/apple-remote-release.sh`, `apple/scripts/build-core.sh`, `apple/scripts/mac-env.sh`,
  `apple/scripts/asc-build-status.swift` and the `--skip-rust` step of `mac-check.sh`. Checked with
  `bash -n` and shellcheck on the dev server only; first real run is the 0.2.0 release.
- Guest profile, consent, requests and banners (the commit that adds this entry, mirroring web
  `03f299c`/`dcb862e`). New `GuestSocialUITests` on iPhone and iPad:
  `testProfileButtonShowsGlyphInsteadOfGuestText`, `testConsentSheetBlocksIdentityUntilAcceptedAndStoresVersions`,
  `testTermsAndPrivacyAreReachable`, `testOwnProfileAndShareUseTheOriginalScreens`,
  `testRequestsRowBadgeAndSheetKeepTheGridVisible` (replaced 30 Nov 2026 by
  `testRequestCardsAndBadgeForIncomingRequests`, invite links), `testBannersDismissSwipeAutoDismissAndOpen`,
  `testAttachButtonIsDisabledForGuests` and `testSignupUsernameStartsFromTheLocalNameAndSuggestsFreeOnes`.
  Kit: `LocalProfileTests` (username rules, consent keys and versions, stale versions, username
  suggestions, banner queue, request summary and badge, legal markdown blocks); the kit and its
  tests compiled on Linux, not run. Changed: `PeopleUITests.testGuestSignupHeaderAndSyncCopy` and
  `PostsUITests.testGuestCanReadCommentsAndOpenSignup` (the signup sheet now has the Username
  field; guest launches drop the fixture person's own posts). Compare `guest-profile-button`,
  `guest-consent-sheet`, `guest-own-profile`, `guest-share`, `guest-requests-row`,
  `guest-requests-sheet`, `guest-banner` and `legal-terms` (`apple-reference.mjs --only …`; the
  first four need the staging web app, requests and banners the local component previews).
  Check on a device: banner haptics, VoiceOver announcements, swipe-up dismissal and the Mac
  hover pause.

- `PostsUITests.testGuestCanReadCommentsAndOpenSignup` checks guest read-only replies and the
  sign-up prompt. Compare `guest-comments` against the staging web app. Native uses the existing guest
  fixture and account sheet while the live native backend binding is pending.
- `PostMediaViewerUITests.testPinchOpensMediaFromFeedAndGrid` checks pinch-to-open on an image and a
  video thumbnail. It uses the same viewer as the existing tap and zoom screenshots.

- `PeopleUITests.testGuestSignupHeaderAndSyncCopy` covers the guest banner
  the per-profile dummy overlay and the compact account sheet on iPhone and iPad. Compare `guest-people`,
  `guest-sync` and `guest-signup` against the staging web app. The iPhone,
  iPad and Mac fixture layouts use `-SHGuestPreview` and the optional
  `-SHGuestDataPreview`. Native account creation and encrypted guest chat
  still require the shared core binding.

- Post actions, sharing, and relative time (`25bad79`, `051c08d`) add
  `PostSharingUITests.testPostActionsShareAndMapTimeScreenshots` and `testSharedPostLinkOpensPostDetail`
  on iPhone and iPad, `PostsDiscoveryUITests.testWidePostActionsShareAndMapTimes` on Mac, and
  `PostsTests.testPostTimeUsesCreationDateAndLocalCalendar` in the kit. The existing
  `testCommentsExpandAndAcceptAComment`, `testMediaGridGeometryAndPostDetail`,
  `testDiscoveryComposerAndOwnPostRoutes`, and `testWidePublishAndCommentLinks` cover
  the updated actions and grid. Compare `posts-actions`, `posts-share`, `posts-comments`,
  `posts-pinned-grid`, and `posts-map-times` in light and dark with the web captures.

- Latest-post and media publishing (`48cee03`) update `PostsDiscoveryUITests.testDiscoveryComposerAndOwnPostRoutes`
  and `testColdOwnPostLinkAndOtherProfilesHaveNoComposer` on iPhone and iPad,
  and `testWidePublishAndCommentLinks` on Mac. New cases are
  `testPostsWithNoOwnHistoryHaveNoPin`, `testLocalPhotoPreviewGridViewerAndReset`
  and `testLocalVideoPosterDurationAndPlayback` on iPhone and iPad, and
  `testWideLocalPhotoPreviewGridAndViewer` on Mac. The kit adds
  `PostsTests.testLatestOwnPostUsesTimeAndDoesNotFallBackWhenFiltered` and
  `BackendTests.testFixtureBackendPersistsMediaOnlyPostMetadataAndResetRestoresFixtures`.
  Compare `posts-composer`, `posts-composer-attachment`, `posts-pinned-grid`,
  `own-posts-composer`, `own-post-published`, `own-profile-post-published`,
  `own-post-comments`, `own-post-media-grid` and `own-post-media-viewer` in light
  and dark. Run the screenshot comparison and exercise PhotosPicker and the
  camera on hardware as part of the Mac and device checks.
- Updated discovery fixtures in `PostsUITests` (likes, comments, map toggle, grid
  geometry and screenshots), both `CollectionsUITests` cases,
  `MediaGridUITests.testPostsAndProfileGridsAndReopenedMap` on Mac,
  `SectionSearchUITests.testPostSearchAndCaptionHighlights` on iPhone and iPad,
  `testFindShortcutFiltersPostsAndEscapeClears` on Mac, all three
  `PostMediaViewerUITests` cases and
  `MediaOffUITests.testExpandedClipUsesPlaceholderInMediaOffMode`.
  `ViewOptionsUITests.testComposerPlusRestoresControlsAndFocusesTheField`
  replaces the former modal-close case.

- The People grid-only change updates `PeopleUITests.testGridOpensPersonAndReturns`,
  `PeopleUITests.testFilterPanelSearchNarrowsTheGrid`, and the two wide
  `CollectionsUITests` cases on iPad and Mac. Compare `people`, `people-filter`
  and `wide-people-collection` in light and dark.

- The Posts feed width and gathering columns (`1636002`) update `CollectionsUITests.testLandscapeCollectionTilesAndMaps`
  (iPad), `CollectionsUITests.testWideCollectionTilesPointerAndMaps` (Mac),
  `PostsUITests.testMediaGridGeometryAndPostDetail`, `ProfileUITests.testProfileMediaGridFillsItsContainer`,
  and `MediaGridUITests.testPostsAndProfileGridsAndReopenedMap` (Mac).
  Compare `wide-posts-feed`, `wide-events-cards`, `wide-spaces-cards` and
  `person-posts-list` in light and dark.

- Shared collections and map coverage add `CollectionsUITests.testLandscapeCollectionTilesAndMaps`
  on iPad and `CollectionsUITests.testWideCollectionTilesPointerAndMaps` on Mac, and update
  `ProfileUITests.testProfileEventsReuseMiniMapAndFilters`. Compare the four `wide-*-map` states
  and the `wide-people-collection` and `wide-posts-collection` states on Mac and landscape iPad
  in light and dark. Check Mac and iPad pointer hover with Reduce Motion on and off.

- The view controls and search follow-up (`d4bed45`) adds
  `SectionSearchUITests.testGatheringDetailSearchHighlights` on iPhone and iPad
  and `SectionSearchUITests.testFindShortcutFiltersEventsAndSpaces` on Mac.
  It extends `testEmptyProfilePostsAndEventsHideViewControls` to check that
  the empty Events tab has no map. Compare `events-search-detail`,
  `spaces-search-detail`, and `person-events-empty` in light and dark.
  Recheck the existing `PostMediaViewerUITests` photo and video screenshots
  and the map and grid coverage in `PostsUITests` and `ProfileUITests`.

- The mixed-messenger import fix (`fb7e999`) updates
  `TelegramImportUITests.testTelegramAddsLinksToExistingSignalContact` and adds
  `testSignalAddsLinkAfterTelegramAndShowsBothInProfile`. Run these and the
  Signal and Telegram import regressions on Marco's Mac. Compare
  `telegram-import-updated` and `imported-messengers-profile` plus the updated
  import instructions and review states.

- Demo corrections (`5c6f68e`) add `SectionSearchUITests.testPostSearchAndCaptionHighlights`
  and `testPeopleGatheringsAndChatsSearch` and `testEmptyProfilePostsAndEventsHideViewControls`
  on iPhone and iPad, `SectionSearchUITests.testFindShortcutFiltersPostsAndEscapeClears` on Mac,
  and `SearchTextTests.testAccentCaseAndWholeEmojiGraphemes`.
- Updated cases include `WideShellControlsUITests.testWideShellLayoutHoverAndKeyboard`,
  `ViewOptionsUITests.testLandscapeBottomRowAndTouchRestore`, `PostsUITests.testMapToggle`,
  `testGridMapListSwitchesRepeatedly`, `testMediaGridGeometryAndPostDetail`,
  `ProfileUITests.testProfileEventsReuseMiniMapAndFilters` and
  `EventsUITests.testMapToggleExpandsAndCollapses`.
  Compare `posts-search-highlight`, `posts-search-viewer`, `person-posts-empty` and
  `person-events-empty` with the current web references
  in light and dark alongside the wide controls and media viewer states.
  Check Cmd+F and edge hover on iPad with a hardware keyboard and pointer.

- The wide shell controls change adds `ViewOptionsUITests.testLandscapeBottomRowAndTouchRestore`
  and `WideShellControlsUITests.testWideShellLayoutHoverAndKeyboard`. The Mac check compares
  `wide-posts-controls`, `wide-posts-controls-collapsed`, and `wide-person-controls` in light
  and dark on a landscape iPad and Mac. It also compares `wide-posts-controls-hover`,
  `wide-posts-controls-bottom-hover`, and
  `wide-posts-controls-focus` on Mac.

- The Posts media grid change (`39ad465`) updates
  `PostsUITests.testMediaGridGeometryAndPostDetail` and `testPostsScreenshots`,
  adds `PostsUITests.testGridMapListSwitchesRepeatedly` and
  `ProfileUITests.testProfileMediaGridFillsItsContainer`, and updates
  `ProfileUITests.testProfileScreenshots`. It also adds
  `MediaGridUITests.testPostsAndProfileGridsAndReopenedMap` for macOS.
  Run the native UI tests and compare `posts-grid`, `posts-map-reopened`
  and `person-posts-grid` in light and dark on iPhone, iPad and Mac.

- The Telegram import change (`0dfe165`) adds `TelegramImportUITests.testTelegramSampleAndScreenshots`
  and `testTelegramAddsLinksToExistingSignalContact`. It updates all three
  `SignalImportUITests` methods for the source picker. On Marco's Mac, run both
  classes and compare `contact-import-source`, `telegram-import`,
  `telegram-import-review`, `telegram-import-complete`, `telegram-import-existing`
  and the updated Signal import states on iPhone and iPad in light and dark.

- The Unicode contact repair adds `SignalImportUITests.testContactRecoveryAndScreenshots`
  and iPhone/iPad comparisons for `contact-data-recovery`, `contact-data-recovery-confirm`,
  and `contact-data-recovery-complete`. Run these and the existing Signal import tests on Marco's Mac.

- Run `SignalImportUITests.testSampleImportAndDuplicateDetection` and
  `SignalImportUITests.testSettingsEntryAndSignalImportScreenshots` on Marco's Mac.
  The commit adding these tests also adds the `signal-import`, `signal-import-review`
  and `signal-import-complete` iPhone and iPad comparisons in light and dark.

- Floating view options and full-width feeds (the commit that adds this entry). On Marco’s Mac,
  run `ViewOptionsUITests`, `PostsUITests.testCommentsExpandAndAcceptAComment`,
  `PostsUITests.testMediaGridGeometryAndPostDetail`, `ContactPhotoUITests.testSavedContactPhotoShowsOnTheGridCardAndTheMapPin`,
  `EventsUITests.testEventsScreenshots`, `PostMediaViewerUITests.testMediaViewerScreenshots`
  and `ProofWalkthroughUITests`.
  The iPhone and iPad light/dark comparison includes `posts-controls-collapsed`,
  `person-posts-controls-collapsed`, `person-events-controls-collapsed`
  and `event-detail-controls-hidden`.

- Web and Apple UI batch (the commit that adds this entry). On Marco’s Mac, run
  `SocialHubKitTests.testExpandedPostFixturesMergeWithSavedReactions`,
  `SocialHubKitTests.testAssetNamesMatchTheExportScript`,
  `PostsUITests.testMediaGridGeometryAndPostDetail`, `PostsUITests.testPostsScreenshots`,
  `ProfileUITests.testProfilePostsDefaultToMediaGrid`, `ProfileUITests.testProfileEventsReuseMiniMapAndFilters`,
  `ProfileUITests.testProfileScreenshots`, `ProjectsUITests.testProjectPageFollowAndReturnToProfile`,
  `ProjectsUITests.testProjectDetailScreenshots`, `MediaOffUITests.testExpandedClipUsesPlaceholderInMediaOffMode`,
  `PostMediaViewerUITests.testPhotoFocusCaptionZoomAndSwipe`, `PostMediaViewerUITests.testVideoAutoplaysAndScrubs`,
  and `PostMediaViewerUITests.testMediaViewerScreenshots`.
  The iPhone and iPad light/dark comparison includes `posts-grid`, `post-grid-detail`, `person`,
  `person-posts-list`, `person-posts-map`, `person-events`, `person-events-map`, `project-detail`
  and `media-off-expanded-clip`, plus `post-image-viewer`, `post-image-viewer-focus`,
  `post-image-caption`, `post-grid-viewer`, `post-video-viewer` and `post-viewer-chevrons`. The Foundation-only kit compiled on Linux.

- Media-off changes in the commit that added this entry. Run
  `DemoMediaTests`, `MediaOffUITests.testMediaOffScreensAndVideoViewer`, and the full UI suite in both modes
  with `apple/scripts/mac-check.sh --media none`. The iPhone and iPad screenshot comparison
  includes People, Events, Spaces, Chats, Posts, the video viewer, and the profile in light and dark.
  `ContactPhotoUITests` also covers the contact photo flows with the generated fixture.
Chats on the dev server write Apple code and tests but cannot run them (no Xcode there, no Apple
CI). Each chat that adds or changes Apple tests lists them here with its commit; the next
`mac-check.sh` on the Mac clears the list.

- Since the last Apple CI run (`6112af2`, 23 Nov 2026, before Apple CI was switched off): none listed yet.

## Live core

One tab at a time (web `core.worker.ts`: the device lock, "Use here" and the passive "SocialHub
is open in another tab" screen) is web-only: the Apple app is one process with one core, so it
has no tabs to hand the device between (web-only browser behaviour, AGENTS.md parity list).
The app runs on the shared Rust core by default (`Sources/Core`, `SocialHubKit/LiveSession.swift`),
the same ops as the web's real build (`frontend/src/lib/backend/real.ts`, `social.ts`).

- **Mode**: live unless launched with `-SHFixtures` (or built without `SocialHubCore.xcframework`,
  `#if canImport(SocialHubCore)`). The API is Info.plist `SocialHubAPIURL`, falling back to
  `https://socialhub-api.glowingkitty.com/api`. UI tests pass `-SHFixtures` except `LiveGuestUITests`.
- **Bridge**: `FFICore` calls the C ABI on one serial queue; `CoreClient` (kit actor) stores the
  journal record (`Application Support/SocialHub/core-journal.json`, atomic, file protection until
  first unlock, excluded from backup) and the master key (Keychain, service `dev.socialhub.core`,
  this device only; macOS falls back to the login keychain without a signing team) before each
  result. `sign_out` clears both; a journal for another server is ignored. `-SHUITest` launches use a
  temporary journal and an in-memory key.
- **Live**: local profile + consent before `guest_start`, `guest_connect`, rename (`profile_set`),
  the rotating connection QR, scanning a code ("You found …" → `connection_scan`), requests with
  Accept/Decline, People badge and banners (3 s poll while active), "Your people", chats (list,
  thread, text, stickers as text, files for accounts up to 4 MiB), sign up (email code, username
  check and suggestions, password), log in (email, password, authenticator code), log out (menu).
- **Live posts (accounts)**: the feed (`feed_page`, newest page when Posts shows and after
  publishing), likes (`post_like`), publishing with up to eight photos or one video. Attachments
  are prepared on the device (`Features/Posts/PostMediaProcessing.swift`, policy in the kit's
  `PostMediaPolicy.swift`) and upload in the background while the post is written
  (`PostUploadQueue`: `media_begin` → `media_preview`/`media_feed`/`media_poster`/`media_keyframe` →
  `media_upload_part` two 1 MiB chunks at a time, resumed after a failure, `media_discard` on
  remove/abandon; while the draft is public, `media_ai_check {handle}` right after each upload,
  once per item, for the composer's AI label), then `post` with Met/Close friends/Everyone behind one progress bar. A blocked
  public post stays in the composer with the category, reason and strike sentence; held posts
  clear with the review note; `moderation_status` drives the paused/suspended states. The
  unfinished post (text, audience, location, prepared files) lives in
  `Application Support/SocialHub/PostDraft` (excluded from backup, readable after first unlock) and
  is restored with "Your post wasn’t finished. It’s still here." Posting continues in the
  background (`PostingBackground.swift`: `beginBackgroundTask`, `BGContinuedProcessingTask` on iOS
  26+, local notification when done/failed). Decrypted media (`sh_core_post_media`, kept for the
  launch): the thumb and feed size with the feed, the full photo / video and full poster only when
  the viewer opens the post. Delete (`post_delete`), report
  (`report`, the post is hidden for the reporter), the profile Posts tab's `author_page`, the
  moderation note on own unpublished posts and the Community Guidelines. Close-friend posts show
  when the device could decrypt them (`PostCircles.canViewPost`). Not ported yet: older feed pages
  (the kit has `loadOlderPosts`, no "older posts" button) and live comments (`post_replies`).
  Guests keep the sample posts.
- **Live events and projects (accounts)** (28 Nov 2026, docs/specs/events-projects.md, web
  `756231e`): `SocialHubKit/LiveItems.swift` and `Items.swift` over the core ops `events`,
  `event_get`, `author_items`, `item_create`/`item_update` (media through the post upload queue),
  `item_delete`, `event_rsvp`/`event_leave`, `event_attendees`, `event_ics`, `item_notices`,
  `item_notices_seen` and `report`; the app's `Features/Events` (EventComposer, ProjectComposer,
  ItemComposerParts, EventDetailScreen, notices in EventsScreen) and the Projects tab/page. The
  fixture demo keeps the same flows on the device (`ItemFixtures`).
- **Still fixtures** (labelled "Dummy"): posts for guests, sample events for guests, spaces, the example population, saved
  contacts and their sync, public profiles/posts preview, passkeys and device linking. In the fixture
  demo "Delete post" removes a sample post and a report hides it on this device (`removedPostIds`).
- **Kit tests on Linux**: `PATH=.tools/swift/usr/bin:$PATH swift test --package-path apple/SocialHubKit
  --build-path .local/swiftkit-build`. ABI smoke: `scripts/cargo.sh build -p socialhub-apple-core`, then
  the same with `--package-path apple/CoreSmoke --build-path .local/coresmoke-build`.

## Posts and People parity review

The fixtures release was verified live before the SwiftUI port. The source
comparison uses the live web phone and desktop captures plus reference states
for the iPhone, iPad and Mac. The rendered Apple comparison awaits Marco’s Mac.

| State | Web and Apple implementation |
| --- | --- |
| Posts composer and pin | One compact composer sits over the latest own card and the discovery list or grid. The pin uses the narrow card width, stays outside the grid and follows the same search and filters. Both plus buttons focus their corresponding composer. |
| Own-profile Posts | The same composer sits above the own history on its Posts tab. The list opens by default and includes text posts. Other profiles have no composer or posting plus. |
| Publishing | Posts replaces the pin in place. Own-profile Posts inserts the post first and stays on the tab. Both highlight the new post briefly and respect reduced motion. |
| Cold and comment links | Both select the own Posts tab, scroll to the same post ID, highlight it and show its comments. Apple registers `socialhub://profile/own/posts/<id>` for OS launches. The HTTPS link opens in the browser. |
| Attachments and reset | Both support up to eight photos (40 MB each) or one video (3 minutes), removable previews with upload progress, oriented photos in three sizes (480 thumb for the grid, 1280 feed for cards, 2560 full for the viewer), and videos at most 1080p/30 fps H.264 with a poster in the same sizes, four keyframes and a duration. Full photos and clips open with their captions. Grid tiles show media badges. Web stores attachments in IndexedDB, Apple stores them beside the demo JSON, and Reset demo data clears them. |
| People | Square tiles with the Posts grid dimensions and a 12 px or pt gap. Map and filter are the two view controls at the edge. |
| Events and Spaces | Horizontal cards use one column at narrow widths and two from 900 px or pt on full-width screens. The map spans the available width and both card gaps use the shared token. |
| Posts widths | The reading column and composer cap at 720 px or pt. The wide grid cap is 1280 px or pt. View changes animate the width, with the corner controls anchored to the shell. |
| Map and search | Maps use the selected app appearance and fill their surface. Search scopes and matching highlights are shared in behavior. Apple uses MapKit tiles and the native searchable field for hardware Find. |

Apple uses PhotosPicker, the system camera permission, AVFoundation playback
and MapKit basemaps. The web accepts drag and drop and paste. Camera availability
and video decoding depend on platform support. The composer layout and post
behavior otherwise match at the source level. Rendered spacing, keyboard
behavior, hardware camera and playback still need the native run.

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

## System notifications later
Chat reminders (manual and reply reminders, `Features/Chats/ChatReminders.swift`,
docs/specs/chat-reminders.md) already use local notifications scheduled on each device, named by
the chat only. In-app banners for new messages (`Shell/InAppBanner.swift`) only show while the app
is open. Remote notifications (new messages while closed, or a silent push that withdraws a
reminder cancelled on another device before this device syncs) will need:
- permission through `UNUserNotificationCenter.requestAuthorization`, asked at a moment that
  explains it (for example after the first connection), plus a settings switch;
- the Push Notifications capability (`aps-environment` entitlement) on the App ID and in
  `project.yml`, APNs keys on the server, and registering the device push token with the server
  per device identity (and removing it on sign-out or device unlinking);
- a Notification Service Extension target that decrypts the end-to-end encrypted payload with
  the shared core (keys in an App Group keychain) and shows only a generic text when it cannot;
- an update to the Privacy Policy (push tokens, Apple as processor, what a payload contains).

## Verification status (2026-11-23)
| Area | Simulator (last run: Apple CI, iPhone 17 + iPad Air 11", before 23 Nov 2026; next: `mac-check.sh`) | Mac | Real device |
| --- | --- | --- | --- |
| Shell, navigation, palettes, dark mode | UI tests + screenshots | builds | not yet |
| People, Posts, Events, Spaces, Chats, Profiles | UI tests + screenshots | builds | not yet |
| Add contact (search/link parsing, form, save) | UI tests; camera shows the no-camera state | builds | not yet |
| QR camera scanning, NFC, haptics | not testable on the simulator | n/a | **not yet verified** |
| Profile verification (camera, Vision, face match) | written but unrun (UI tests with a synthetic head; no Mac test runs) | compiled by TestFlight build only | **not yet verified** (Marco: manual steps in docs/specs/profile-verification.md) |
| Visual parity with web | report-only comparison: chats/profile 2–6%, people/posts 3–13%; maps differ (Apple Maps vs OSM tiles) | — | — |

## Post-quantum encryption (5 Dec 2026)

Hybrid post-quantum encryption (docs/reports/post-quantum.md) lives entirely in the shared Rust
core, which the app reaches through the UniFFI binding (`socialhub-apple-core` reuses the web
core's command dispatcher). The app gets exactly what the web gets, with no Swift change:

- X-Wing grants;
- the signed PQ identity and its migration at sign-in;
- pairing links with a key commitment (`LivePairing.swift` passes the link value to the core
  unchanged);
- hybrid MLS chats and their upgrade on recovery;
- the X25519MLKEM768 TLS group in the core's native HTTPS transport.

Parity pass: no differences. Nothing UI-visible changed; the pairing link and code look the same
on both. Kit not rebuilt for this change: no Swift files changed. Written but unrun: none new.
The core paths are covered by `crates/socialhub-server/tests/post_quantum.rs` and
`apple_core.rs` (E2B).

Follow-up (5 Dec 2026, docs/reports/post-quantum.md §7):

- Call frames are AES-256-GCM: `WebRTCCallMedia.swift` creates the LiveKit
  `LKRTCFrameCryptorKeyProvider` with `keySize: 256` (the web frame worker uses a 256-bit
  AES-GCM key). The 32-byte frame key comes from the core.
- Call keys only come from hybrid MLS chats (core). A chat that cannot move up yet shows the
  core's `call_needs_update` text, mapped in `CoreBridge.swift` with the web wording ("Calls need
  everyone in this chat on the current app version. Ask them to update, then try again.").
- Audience link keys (cheaper rotations) are entirely in the core; no Swift change.

Parity pass: no differences. Kit compiled locally (`swift build`); `WebRTCCallMedia.swift` builds
on the Mac with the TestFlight release. Written but unrun: none new.

Showing the state (6 Dec 2026, docs/reports/post-quantum.md §8). Chats and calls describe their
real state: "Post-quantum end-to-end encrypted" only on the hybrid suite for every member,
otherwise "End-to-end encrypted" with the hint that the chat upgrades automatically. Wording comes
from `EncryptionLabel` (kit; web `lib/encryption-label.ts`). The flag comes from the core:
`post_quantum` in the chat list goes to `LiveChat.postQuantum` and `Conversation.postQuantum`,
and `call_keys` to `CallView.postQuantum`. Where it shows:

- the chat's top line (`ChatScreen`);
- chat info (`ChatInfoView`, accounts only);
- group info's member line and privacy note (`GroupViews`);
- the incoming call, the call's top label and Verify encryption (`CallViews`);
- the Watch chat (`WatchChatViews`, the sentence only).

Parity pass:

- **iPhone, iPad and Mac.** Same strings and places as the web. Accessibility values
  `post-quantum`/`classical` match the web's `data-encryption`.
- **Watch** (allowed, small screen): it shows the sentence without the upgrade hint.
- **Group invite sheet, both platforms.** Before joining it keeps "end-to-end encrypted": the
  device has no group to check yet.
- **Privacy policy.** The bundled copy matches the web, with a "Post-quantum encryption" section.

## Cross-posting through Buffer (5 Dec 2026)

Spec: `docs/specs/crossposting.md`. Settings → Connected accounts → Buffer
(`Features/Posts/BufferSettingsView.swift` = web `BufferSettings.tsx`): paste a personal Buffer
API key, see the channels, default channels, "Post now" / "Add to my Buffer queue", refresh,
disconnect (asked first), and the notice of what is sent. The composer's "Also post to…"
(`PostComposer.swift` `crosspostButton`/`crosspostSection`, `CrosspostViews.swift`
`CrosspostPickerView` = web `CrosspostPicker.tsx`) shows only with Buffer connected, is disabled
with the reason for Met and Close friends, checks each platform's limits through the core
(`crosspost_check`) and sends after the post is published (`AppModel+Crosspost.swift`; held posts
and the paid-partnership answer resume later, also when the app becomes active). Own public posts
show the per-channel result with Retry (`CrosspostStatusView` = web `CrosspostStatus.tsx`). Every
action is the web's core op (`SocialHubKit/LiveCrosspost.swift`); the key never leaves the core.

Parity pass (web `8e6b1ee8` vs this port): same copy (kit `Crosspost` = web `crosspost.ts`,
`crosspostSummary`, `BufferSettings.tsx`), same channel rules, limits, counts and results.
Allowed differences: the app resumes waiting cross-posts when it becomes active (scene phase)
where the web uses `visibilitychange` (platform convention); the disabled button's reason is the
VoiceOver hint and the line under the tools (web: `title` tooltip and the same line); the key
link opens in the system browser. Defects: none known; the native screenshots are compared when
`CrosspostUITests` first runs on the Mac.

## Profile verification: picture change and the packed models (5 Dec 2026)

Spec: `docs/specs/profile-verification.md` "The answers" and "Changing the picture".
- Models: `apple/scripts/fetch-face-model.sh` now bundles the packed SFace
  (`face_recognition_sface_2021dec.shface`, 7.1 MB instead of 38.7 MB, made by
  `scripts/pack-face-model.sh`, which needs the Rust toolchain the core build already uses) and
  YuNet (`face_detection_yunet_2023mar.onnx`, 0.23 MB). Method name `apple-vision-sface-v2`.
- Picture change: `LiveSession.setProfileImage(.private, …)` compares a verified person's new
  picture with the verified one through `comparePictures` (set by `AppModel` to
  `FaceMatch.comparePhotos`, the core's `sh_face_compare_photos`: YuNet + SFace, the same Rust
  code as the web worker) and sends `same_person` only for a clear match. Otherwise the badge goes
  and `VerifyProfileCardView` shows "Verify your new picture" with Verify again and Restore
  previous picture (`restorePreviousPicture`, core op `profile_image_restore_previous`).
- The card has the Verified check mark (`VerifiedMarkView`, shared with `VerifiedBadgeView`) and
  the new copy from kit `VerifyCard.title/text` (= web `VerifyProfileCard.tsx`).

Parity pass (web vs this port): same copy, same outcomes and server calls, same states (card,
replaced card with and without Restore, restored badge). Allowed differences: the camera check's
landmarks come from Vision on Apple and from YuNet on the web (both feed the same pose and match
code; Vision is the OS's own face framework, list item "System frameworks" is not on the allowed
list, so this is recorded here as an existing, accepted platform difference from 28 Nov 2026);
toast vs native notice wording "this device" (platform convention). Defects: none known; the
native screenshot `verify-card-replaced` is compared when the UI test first runs on the Mac.
## No outside checks and no AI labels on profile media (19 Dec 2026)

Owner decision: no profile picture, public or private, background or group photo goes to any
outside service, so none is refused as AI-generated or carries the AI label. Kit:
`ProfileImageRejection.aiGenerated` is gone (an old server's `image_ai_generated` reads as
`.failed`), `ProfileImagePickerState.showsAiLabel`, `BackgroundPickerState.ai` and
`ProfileBackgroundStatus.shownAi` are always false and the saved status is plain "Saved.". App: the
AI icons in `ProfileHeaderView` (`profile-portrait-ai`, `profile-header-ai`), `ProfileCard`
(`profile-card-portrait-ai`, `profile-card-background-ai`), `TopBar`, the pickers and
`ProfileMediaSheet` are removed, and the preview variants `aiGenerated`, `privateDoneAi`,
`publicDoneAi` (pictures and backgrounds) and `privateAi` with them (`publicDone` replaces the step
variant `publicDoneAi`). Post composer: `PostComposerModel.syncAiChecks` now calls
`PostUploadQueue.draftAudienceChanged`, which never starts a check; the check runs only from
`ready(publicDraft: true)` when Post is pressed with Everyone (web PostComposer.tsx effect).
Tests (written, not run here): `ProfileImagesTests.testProfilePicturesAreNeverRefusedOrLabelledAsAi`,
`PostComposerTests.testDraftingNeverChecksOnlyPostingWithEveryoneDoes`, updated
`ProfileImagesUITests`/`ProfileBackgroundsUITests`. Parity: web removed the same labels, variants
and the draft-time check (`profile-image-picker.spec.ts`, `post-uploads-ai.spec.ts`); allowed
differences: none. The section below is history.

## AI labels on profile media (5 Dec 2026, superseded on 19 Dec 2026)

Owner rule: the private profile picture is always a real photo (the server refuses an AI-generated
one, `422: image_ai_generated`); the public picture and both backgrounds may be AI generated and
are always labelled.

- Rejection: "AI-generated images aren’t allowed as your private profile picture, because people
  you’ve met need to recognise you." with only "Choose another" and "Cancel" (kit
  `ProfileImageRejection.aiGenerated` = web `REJECTION_TEXT.ai_generated`; the picker, the signup
  photo step and the Profile pictures viewer). Web's picker gained the Cancel the Apple picker
  already had.
- Small views: an AI public picture's icon (`AiLabel(compact: true)`) is centred on the circle's
  bottom edge (`ProfileHeaderView`, `profile-portrait-ai`); an AI background's is centred at the
  top of the header, level with the back button (`profile-header-ai`). People cards
  (`ProfileCardFace`): the picture's icon centred under the picture just above the name (it
  follows the picture when it shrinks on hover), the background's at the card's top centre, shown
  with the background (hidden while the large picture covers it); VoiceOver adds
  ", background AI generated".
- Full screen (`FullProfileMediaViewer`, own sheet and other people's): the post viewer's
  `AiLabel()` top right, next to Close and level with it; never for the private picture. The
  old compact label above the picture controls is gone.

Parity pass (web `ProfileHeader.css`, `ProfileCard.tsx/.css`, `AvatarViewer.tsx` `ViewerAiLabel`,
`ProfileMediaSheet.tsx`, `ProfilePage.tsx` vs this port): same placements and copy. Allowed
differences: none needed. Note for both: the post viewer's AI label has no tap explanation on web
or Apple (it is a plain label), so neither viewer shows one; adding one is a follow-up for both
viewers together.

## Events and Spaces main-thread hangs (6 Dec 2026)

`apple/scripts/perf-hangs.sh` (Mac only; `PerfHangUITests`, stall log from `HangMonitor`) measures
main-thread stalls per step. Fixed: a live map per community card (now a cached snapshot image),
all pins on the top map (now only those near the view), lists filtered, grouped and sorted on every
body pass (now cached), search folding every field on every keystroke (ASCII fast path, cache).

iPhone 17 simulator, Release, live catalog, longest stall in ms, one run each, before -> after:
open 190/310 -> 174/99, scroll 74/67 -> under 50, reopen 188/299 -> 96/76, map 1082/788 -> 207/86,
filter and search 1245/871 -> 1182/646 (Events/Spaces).

Open: the 100 ms target is not met. The first tap into the search field still stalls (call stacks
show the system keyboard appearing among the work; not all of it is attributed); Events open and map
vary between runs (72-207 ms). App launch (about 1-1.9 s) was not part of this change. Not checked on
a real device, iPad or Mac. Written but unrun: `VisibleMarkersTests` and `SearchFoldCacheTests`
passed alone on Linux, the rest of the kit tests not run. Parity: no web change; no intended visible
difference except that card maps are still images.

### Shared card-image check (11 Dec 2026)

`LiveCatalogUITests.testEventScrollFootprint` and `testSpaceScrollFootprint` passed on the
iPhone 17 and 11-inch iPad Air (M3) simulators with iOS 26.5. Both Release builds used the
staging catalog at `f26c7fe1`, the same test and Rust core, and the same three scroll
iterations. The comparison used `15e493b8` and `1b217983`, each with the one-line Swift
compile fix from `6c2c70c4` and the Watch dependency omitted from the simulator-only scheme.
Neither build crashed in these checks.

| Device and list | Mean peak physical app memory | Mean scroll deceleration duration |
| --- | ---: | ---: |
| iPhone Events | 129.6 → 123.1 MB | 2.432 → 2.438 s |
| iPhone Spaces | 179.5 → 143.4 MB | 2.427 → 2.431 s |
| iPad Events | 161.1 → 146.2 MB | 2.416 → 2.416 s |
| iPad Spaces | 210.6 → 160.2 MB | 2.441 → 2.415 s |

The named guest catalog screenshots show one interactive overview map and the same attributed
card images as web staging. The overview uses MapKit on Apple (allowed map-provider difference).
The captures use the platform's safe areas and local time zone. The Watch header opens its
interactive map full screen. Demo and encrypted locations without an uploaded picture use an
original placeholder. The check covered the iPhone and iPad guest lists.

## Chat list instantly from an encrypted cache (6 Dec 2026)

Marco: Chats showed "no chats" for a few seconds. Now the list draws from a sealed file before the
core opens (`Core/ChatListVault.swift`: AES-GCM, Keychain key `AfterFirstUnlockThisDeviceOnly`,
file protection until first unlock, no backup; Watch the same), the first sync is one request and
runs before connections and contacts, and until a sync confirmed an empty list Chats shows skeleton
rows (Watch: "Loading chats…"). Bench at 60 ms RTT, 40 chats: list 2564 ms / 41 requests -> 81 ms /
1 request; nothing queued ahead of it (was 691 ms). Details: docs/specs/chat-list.md. Parity with
web: same content, rules and states; allowed differences only (Keychain + file vs. IndexedDB +
non-extractable WebCrypto key; "this device" storage). Not measured in the simulator (no Apple
runs from the dev server); the os log category `chat-list` prints the times on the Mac.

## Delivered and Read receipts (6 Dec 2026)

Marco: end-to-end encrypted receipts. Under the newest own message `MessageStatusLine` shows
Sent → Delivered → Read (groups "Read by 2 of 4", then Read) from `ChatReceiptsLogic.label`; the
kit fetches `chat_receipts` after every read and marks the chat read only while it is open and the
app active. Chat info: `ChatReadReceiptsSection` (one-to-one Default / On / Off with the reciprocal
note; groups one switch for admins). Settings → Privacy: `ReadReceiptSettingsView` (default, off).
Watch: the same label. Off by default (docs/reports/read-receipts-default.md). Parity with web:
same rules, texts and states; the segmented control and checkbox are drawn natively, no allowed
exception needed. Details: docs/specs/chat-receipts.md.

## Sent messages appear at once (6 Dec 2026)

Marco (iOS, real account): a sent message showed up only after a long delay. Now `LiveSession.send`
and `sendSticker` insert the bubble (id: a lowercase UUID v4) before the core call, the core sends
it under that id (`chat_send` `message_id`), and `readChat` swaps in the server's copy with the same
id, so the bubble never jumps or doubles (`LiveSending.swift`). Under own bubbles
`MessageStatusLine`: "Sending…", "Sent" (newest own message the server has) or "Not sent · Retry"
with the reason (`AppModel.retryLive`); Watch the same under its bubbles. Failures no longer show a
toast for texts; the bubble says it. Parity with web: same states, texts, order and retry; no
allowed exception needed. Delivered/Read: see the next section.
Details and before/after timing: docs/specs/chat-sending.md.

## Profile links (6 Dec 2026)

Marco: a share link must never open with a sign-up or login wall. The share link is now your
public profile with one stable secret code (`/u/<id>#c=<code>&f=<fingerprint>`; old `/i/` links
lead to the same profile; contact invites keep `a=1`). Opening it (universal link, any viewer)
goes straight to the profile in People; Message starts a normal chat at once, after the name
sheet (`Features/Profile/ProfileLinkSheet.swift`: name and terms, slides up over the blurred
profile, no account) on a device without an identity. The owner's chat is marked "via your
profile link" with one action, "We've met in person" (`LinkChatTop.swift`): after "Yes, we've
met" it sends the normal met request ("From your chat" on the other side) and reads "Waiting for
<name> to confirm"; only an accepted request connects them and shares private profiles. The link
and the chat show only public data (public picture, public name, username), never the private
name, since links get forwarded (Marco's correction, 6 Dec 2026). The guest sees the SocialHub card with Sign up. Share → "Share profile link" + copy; Settings →
Privacy and security → Your profile link (copy, reset). Message requests (found in People without
the code) are quiet: no push, banner or email toggle. Watch: the link note on the chat. The core
does the work (`profile_link`, `profile_link_chat`, `profile_link_met`); the inspect call is a
plain POST with the code in the body.

Parity with web: same flows, copy and states. Allowed differences only: the system share sheet
for "Share profile link" (web: Web Share on touch devices, else copy), the "We've met in person"
explanation as a sheet (web modal), the Settings reset confirmation as a system confirmation
dialog (web modal), "Waiting for … to confirm" remembered in UserDefaults (web localStorage),
haptics on send and start. The Watch shows the note only (no actions), like its other chat tops.

## Push notifications fixed (6 Dec 2026)

Marco (iPhone) got no notification for a join request to his group. Causes (docs/specs/push-notifications.md):
the server had no APNs key, so no Apple push was ever sent (calls, requests), and join requests
notified no one; the app asked for notification permission only when a reminder was set. Now the
server pushes every group admin (`kind: group_join_request` + `chat`), logs every send, alerts the
admin on repeated failures or a missing key, and `staging.sh` passes the key from Vault (needs
Marco to create it). App: `AlertPushes` asks for permission once after sign-in, keeps registration
and upload errors, shows the test push while open, opens the group on a join-request tap and shows
an in-app banner for one while open; Settings > Notifications and reminders > Send test
notification (`PushTestRow`, kit `PushTest`) lists each device's result. Simulator payloads:
`apple/scripts/push-samples/*.apns` (`xcrun simctl push <udid> dev.socialhub.app <file>`).
Parity with web: same row, wording (shared vectors) and taps; allowed differences only: APNs instead
of Web Push, "This iPhone/iPad/Mac" instead of "This browser", the system permission prompt.

## Content notifications (6 Dec 2026)

Marco asked for pushes for new 1:1 and group messages, calls, likes and comments, with the content
kept end to end (docs/specs/push-notifications.md "Content notifications"). Apple part:
- Notification key: each device makes an X25519 key pair (CryptoKit). The private key stays in the
  Keychain (after first unlock, this device only) in the access group
  `$(AppIdentifierPrefix)dev.socialhub.shared`, shared by the app and the extension
  (`Core/NotificationKeychain.swift`; Info.plist key `SocialHubKeychainGroup`). After each sign-in
  `AlertPushes.sync` registers the public key (op `notification_key_register`); sign-out and
  account deletion delete it (`wipeDevice`). The iOS app and extension also share the
  `group.dev.socialhub.app.notifications` container for encrypted sender thumbnails.
- Notification Service Extension `SocialHubNotifications` (iOS/iPadOS) and
  `SocialHubNotifications_macOS`, both `dev.socialhub.app.notifications`, embedded in the apps,
  entitlement `keychain-access-groups` (the apps list their own group first, then the shared one,
  so existing Keychain items keep their default group). It opens `sealed` (HPKE X25519 /
  HKDF-SHA256 / AES-128-GCM, info `socialhub-notification-v1`; kit `NotificationSeal`) and sets
  title, body and thread (kit `NotificationTexts`, the web's `notification-seal.js` wording): 1:1
  "Anna" / text; group "Climbing crew" / "Anna: text"; "Anna liked your post" / "Anna and 3 others
  liked your post"; "Anna commented on your post" / text; "Missed video call from Anna" / "Tap to
  open the chat."; Mac "Anna is calling" / "End-to-end encrypted voice call. Open SocialHub to
  answer." with Answer and Decline. Anything that fails keeps the server's generic text; nothing
  is dropped.
- Calls (iPhone, iPad): the VoIP push's `s` names the caller in CallKit at once and `m` sets video;
  every VoIP push is still reported; a push without a call id or without a live session ends at
  once (failed), a call gone by the first poll ends as unanswered. `missed_call` alerts open the
  chat; CallKit keeps no recents and the app posts no local missed-call notification, so nothing
  shows twice. Mac (no CallKit): the `call` alert opens the chat and the engine rings in the app;
  Answer / Decline act on the call once the engine has it.
  Watch: alerts mirror from the iPhone; no Watch code changed.
- Taps: message and missed call open the chat, like and comment the post. While the app is open:
  no system banner; messages come as the in-app message banner (the poll skips the open and muted
  chats), likes, comments and missed calls as a toast with Open (none for the chat or post on
  screen); a Mac call rings in the app.
- Settings > Notifications and reminders > "Notify me about": New messages, Group messages, Calls,
  Likes, Comments (`NotificationTypeSettingsView`; ops `notification_settings{,_set}` for accounts,
  this device for guests and the demo).
- Mutes: muting or unmuting an account's chat calls `chat_mute`; the list's `muted_until` (kit
  `LiveChat.mutedUntil`) is applied to the row, so every device agrees; an older server keeps the
  local mute.
Simulator payloads: `apple/scripts/push-samples/{message,like,comment,missed-call}.apns` (generic
text, as their `sealed` is not for the simulator). Developer portal: automatic signing registers the
App ID `dev.socialhub.app.notifications`; Keychain sharing needs no capability. The release's manual
export fallback (`scripts/apple-testflight.sh`) registers that App ID through the API when it is
missing and makes its own App Store profiles ("SocialHub Notifications iOS/macOS App Store release
<build>"); build 202612062010 failed without them ("SocialHubNotifications.appex requires a
provisioning profile").
Parity with web (`353a389d`): same switches, note, error text, wording, taps and mute sync; allowed
differences: APNs + Notification Service Extension + Keychain instead of Web Push + service worker
+ IndexedDB ("On this device" instead of "In this browser"), CallKit on iPhone and iPad, the Watch
mirroring the iPhone. Likes and generic texts are titles on both (fixed 6 Dec 2026, also the
server's APNs fallback); likes and comments carry the post's excerpt in the body on both.

## Profiles from a group (6 Dec 2026)

Marco: tapping a participant's name or picture in a group did nothing. Now (web `b47fa766`, iOS,
iPadOS, macOS): a member's name or photo on their message (`ChatScreen` `MessageBubble.onAuthor`,
`ChatSenderAvatar` button) pushes `.person(id)`, the same profile Group info opens. Privacy stays
as before: the private profile only for connections, otherwise the public one. Guests (core person
`anonymous` → `LivePerson.anonymous` → `Person.guest`) get the guest card on `ProfilePage`: their
name, the generated placeholder picture, a "Guest" tag (`ProfileHeaderView.tag`) and "<Name> joined
without an account. Guests can send text and stickers, not photos or files, and have no public
profile."; no tabs, Follow, share or "We've met" (web `724ea758`: guests have no posts). Message: with a guest you share a group with (or as a
guest, with a member) the core creates the one-to-one chat at once (`AppModel.openGroupGuestChat`,
kit `GroupProfiles.directChatWithGuest`; the server lets the shared group vouch for it); otherwise
the chat or message request as before. Every other person's profile has Block (ChatInfo's
confirmation) or Unblock, and Report (`ReportPostDialog` kind `profile`, then "Thanks for reporting.
A person will look at it."). Demo: the first join request is the guest Anna (`guest-anna`), who
says "Hi all, thanks for having me!" once accepted.
Watch: a group message's author name opens their profile; a guest's shows the "Guest" tag and the
guest card instead of Follow, "We have met" and tabs. Watch limitation: no Block, Report or
one-to-one chat with a guest from the Watch profile (the Watch has no block/report UI; use the
iPhone).
Parity with web: same entry points, copy, guest card, rules and demo; allowed differences only:
the avatar is a separate tap target hidden from VoiceOver like the web's `aria-hidden` avatar
button, haptics on tap, and macOS presents the report dialog as a sheet.

## Post author picture opens the Posts tab (6 Dec 2026)

Owner: in Posts, tapping a post author's picture (or name) opens that person's profile with the
Posts tab selected, never the post; the rest of the "Your latest post" row still opens the post.
Web `frontend/src/lib/author-profile.ts` (`openAuthorPosts`), iOS/iPadOS/macOS
`AppModel.openPostAuthor` (selects `.posts` in the remembered `profileViews`), `LatestOwnRow` is
now two buttons side by side (`latest-own-author`, ≥44pt, "Open your profile"; `latest-own-row`
opens the post). Watch: `LatestOwnRow` split the same way (picture → own profile with your posts);
feed cards already had the picture and name as their own links, now labelled "Open <name>’s
profile"; a person's Watch profile always opens on Posts. Grid tiles show no author picture on any
platform, so there is nothing separate to tap there. Parity: same targets, copy and behaviour;
allowed differences only (haptics on the iOS press style).

## Space and event mentions (6 Dec 2026)

Owner request: mention a community space or an event in a chat with "@". Web first (core
`mentions.rs`, `chat_send` `mentions`, web `chat-mentions.ts`, `MentionPicker`, `MentionCard`,
`GatheringUnavailable`), then iOS, iPadOS and macOS (kit `ChatMentions.swift`, `MentionViews.swift`,
`MessageComposer` `mentionCandidates`/`onSendMentions`, `MessageBubble` inline runs and cards,
`GatheringUnavailable` in `GatheringDetailParts.swift`) and watchOS (received mentions as chips in
`WatchChatViews.swift`; "isn't available … on this watch" for ids the Watch doesn't hold).
Parity pass against the web states `chat-mention-picker` and `chat-mention-received` (proof
`frontend/scripts/proof-steps/chat-mentions.mjs`): same sections, order, badges, copy, cards, inline
highlight, tap targets and "not available" copy. Remaining differences:
- Allowed: haptics on pick and on opening a mention; Mac/iPad hardware keyboards use the same
  arrows, Enter/Tab and Escape as the web.
- Allowed (native keyboard behaviour): the Apple picker follows the "@" at the end of the draft;
  the web also follows the caret when you go back and type "@" in the middle of a draft.
- Watch: no "@" picker: the Watch writes through the system text entry (`TextFieldLink`), which
  returns the finished text, so there is no typing to follow; received mentions are chips.

## Shared posts in chats (12 Dec 2026)

Owner bug: a post shared to someone through a chat showed a generic link preview. Web first (core
`shared_items.rs`, `chat_send` `shared`, `shared_post`; web `shared-items.ts`, `SharedPostCard`),
then iOS, iPadOS and macOS (kit `SharedItems.swift`, `ChatMessageDetails.shared`, `LiveSession.send`
`shared:`, `LiveSession.sharedPost`; app `SharedPostCardView.swift`, `MessageBubble` (post card, or
the mention card for events, spaces and projects), `RecentShareChats` `shared` from `PostShare` and
`GatheringShareButton`, `AppModel.sharedPostState`/`loadSharedPost`) and watchOS (`SharedItemChip`
in `WatchChatViews.swift`). Parity pass against the web `SharedPostCard.tsx`/`.css` (state
`chat-shared-post`): same header (28pt avatar, name, "time · place", 16pt audience icon), 4-line
text with "Show more"/"Show less", 4:3 media at most 220pt with the compact AI label, play mark and
"+N", dashed neutral card with lock or trash mark, tap anywhere opens the post. Remaining differences:
- Allowed: haptic on opening the post.
- Snapshot avatar: the web draws the generated avatar from `author_id` (or `shared:<name>`); Apple
  uses the same id with `Avatar`, which shows the generated avatar only where `GeneratedAvatars`
  allows it, else an initials/placeholder fill.
- Watch: a compact chip (thumbnail or mark, author or name, one line); a post the Watch doesn't hold
  shows the sender's snapshot (accounts) instead of asking the core, and opens nothing.

## Disappearing messages (6 Dec 2026)

Owner decision: a disappearing-messages timer per chat (one-to-one and groups), like Signal. Web
first (`disappearing.ts`, `DisappearingPicker`, chat info row, top line, timer glyph, 1 s expiry
tick), then iOS, iPadOS and macOS: kit `Disappearing.swift` (`DisappearingTimer`: the 8 options and
labels, top line, note, admins-only text, system text, "Disappears in …", demo stamping and
pruning, `DemoState.setDemoDisappearing`/`tickDisappearing`), `GroupEvent` kind `timer`
(`seconds`), `Message.expiresAt`, `Conversation.disappearing`/`disappearingCanChange`;
`DisappearingPickerView.swift` (picker, `MessageTimerGlyph`, `DisappearingGlyph`),
`AppModel+Disappearing.swift` (set and the 1 s tick in `ChatScreen` and `ChatsScreen`), the row in
`ChatInfoView` (`chat-disappearing`, after Clear chat, before Block, groups too) and the top line in
`ChatMessageLog` (`disappearing-top`, hidden for request chats). Accounts go through the shared core
like the web: `chat_disappearing` {chat} → {seconds, can_change} on the first read of a chat and
after a new timer line, `set_chat_disappearing` {chat, seconds}, and history `expires_at`
(`LiveSession.readDisappearing`/`setChatDisappearing`/`pruneExpired`; the chat-list cache keeps
`expiresAt` so a cached preview vanishes on time too). Parity pass against the web states
`chat-disappearing-picker` and `chat-disappearing-on` (same options, order, check mark, note,
admins-only line, top-line wording, system lines, timer glyph and labels). Remaining differences:
- Allowed (system sheets / platform conventions): the picker is a sheet (iPhone and iPad medium
  detent, macOS window sheet) where the web shows a centred modal; Escape closes it on both.
- Allowed (platform conventions): the timer glyph's "Disappears in …" label is read by VoiceOver
  as part of the bubble (the web reads it as an image label and shows it as a tooltip; macOS shows
  it as a help tag).
- Watch: timer change lines show through the kit's system text; no picker on the Watch (it has no
  chat info either), and timed messages leave the Watch at its next history read.

## Asking for notification permission in context (6 Dec 2026)

Owner request (docs/specs/notification-permission.md): no permission prompt at launch or sign-in
(`AlertPushes.sync` only registers the token and the notification key; the bare system prompt on
the first post in `PostingBackground` is gone). Kit `NotificationAsk.swift`: `decide(moment:
permission:state:)`, `banner(permission:state:)`, wording and the per-device state in UserDefaults
`socialhub.notificationAsk.v1` (same JSON as the web's localStorage). App
`App/NotificationAskFlow.swift` maps `UNAuthorizationStatus` (authorized/provisional/ephemeral →
granted, notDetermined → default, denied → denied), runs the moments and the buttons;
`Shell/NotificationAskCard.swift` draws the card (floating at the top like the web's; outlined bell
in an accent-soft circle, title, body, "Not now" as a light pill and the accent primary) and the
Chats banner (accent-soft strip: bell in a light circle, "Notifications are off. You won’t hear
about new messages.", filled "Turn on", ×) under the list heading.
Moments: `message` when a chat opens that shows a message from someone else (`ChatScreen`
onAppear / chat switch) or when you send (text, sticker, file, media, voice); `post` in
`PostComposerModel.finished` (published or held, every path); `event` after creating one
(`EventComposer.submit`, not editing; demo `AppModel.addEvent`). "Turn on notifications" →
`requestAuthorization`, then reminders' permission refresh and `AlertPushes.registerAgain`
(token and key upload); "Turn on in Settings" → iOS `openNotificationSettingsURLString`, macOS
System Settings → Notifications → SocialHub. The permission is read again when the app becomes
active and when Chats appears, so granting in the system hides card and banner. Reminder flows
(setting a reminder, reply reminders, Send test notification) still ask in context. UI tests see
the flow only with `-SHNotificationAsk <permission>` (`-SHNotificationAskState <json>`).
Remaining differences:
- Allowed (spec): "Turn on in Settings" opens the system settings; the web opens its own Settings
  → Notifications and reminders.
- Parity pass (7 Dec 2026) against the web `NotificationAskCard`/`NotificationAskBanner` proof:
  the Apple card moved to the top, "Not now" became a light pill, the bell is outlined and the
  banner got the web's accent-soft strip and filled "Turn on". Reference states
  `notification-ask-explain`, `-remind`, `-banner` are in `frontend/scripts/apple-reference.mjs`.
  Web cards appear only after the page was used (`userActivation`): an allowed web-only detail.
- Watch: no card (the Watch follows the phone's permission).

## Clear chat for everyone (6 Dec 2026)

Same as web (docs/specs/chat-clear.md): the confirmation "Clear this chat for everyone? Messages
will be deleted on all devices of everyone in this chat." with "Clear for everyone", the core op
`chat_clear` for live chats (`LiveSession.messageAction(.clear)`), the line "<name> cleared the
chat · <time>" (kit `GroupEvent.Kind.cleared`, `GroupChats.systemText`), decrypted media of
cleared messages dropped from memory (`ChatMediaCache.prune`, web `pruneChatMedia`), the demo
leaves the same line. Parity pass against web `ChatMessageActions.tsx`, `ChatsPage.tsx`,
`group-chats.ts`: no differences besides the platform dialog chrome (sheet on Apple, modal on web).

## Media sync (6 Dec 2026)

Same contract as web (docs/specs/media-sync.md); the native app keeps every kind of chat media.
- `ChatMediaStore` (Application Support/SocialHub/ChatMedia, file protection "until first unlock",
  excluded from backup, `index.json`): every decrypted size of photos, videos, voice messages and
  files. Read first by `chatMediaData`; the sender's prepared sizes move in after sending and are
  acknowledged.
- `AppModel+MediaSync`: a pass after new messages (2 s debounce) and every 30 s while active, and
  a `BGAppRefreshTask` (`dev.socialhub.app.media-sync`, iPhone/iPad): registers the device
  (`media_device_seen`), applies refills, downloads new items the core's `media_policy` allows
  (settings × `NWPathMonitor` network, known senders only, two at a time, view-once/timed skipped),
  acknowledges (`media_ack`) only once every needed size is stored, answers other devices'
  `media_requests` with `media_refill` (thumb/feed/poster first, full last), exports and imports
  history, and drives the transfer after a log in, pairing or passkey log in when the account has
  another native device (`media_transfer_start/status/finish`).
- Bubbles: normal media never says "Expired": "Not available on this device" with "Request from
  your other device", then "Requested · waiting for your other device". View-once and timed media
  keep "Viewed" / "Media expired". Unknown senders: blurred preview with "Tap to download";
  voice messages and files a download button. Composer: "Kept in the chat" (was "Kept for 7 days").
- Settings → Storage & data (before Data: export and import): auto-download per type for Wi-Fi
  and Mobile data (defaults: voice and photos always, videos and files on Wi-Fi), "Files over 100
  MB always wait for a tap.", "Media from people you haven’t accepted never downloads by itself.",
  "These choices are for this device."; "Storage on this device": "<size> used by N files", per
  chat with "Delete media in this chat" (confirmation "Delete media in this chat?"), largest files
  with Delete; "Deleting only frees space on this device. It never affects other people or your
  other devices." Deleted items don't download again by themselves.
- Chats: "Transferring chats and media from your other device · N %" at the top while a transfer
  runs.
- Demo: `-SHMediaSyncPreview` (web `?media-demo=native`, the same seeds in kit `MediaSyncDemo`,
  pictures drawn by the app's own code), `-SHMediaTransferPreview` (banner at 34 %).

Parity pass against web `StorageAndData.tsx`, `StorageSettings.tsx`, `AutoDownloadSettings.tsx`,
`ChatMediaGrid.tsx`, `media-sync.ts`, `demo-media-sync.ts`. Differences:
- Web keeps photos only (browser storage) and says "Open on your phone" for the rest; the app keeps
  all kinds and asks "Request from your other device" (allowed: browser storage).
- The per-chat delete confirmation is the app's dialog card over a dimmed backdrop
  (`ChatDialogCard` through `coverPresentation`), like the web `Modal`; same copy and buttons
  (fixed 11 Dec 2026, was inside the settings card).
- The transfer banner on Chats is native-only (allowed: the browser never receives a transfer).
- Background download (iPhone/iPad background refresh) has no web counterpart (allowed: platform).
- Demo states start with a launch argument instead of a URL parameter (allowed: URL routing).
- Known chats still load thumbnails lazily on screen as before; the auto-download policy applies
  to the background pass and the tap rule to unknown senders, like web.
- Not done: removing stored files of messages deleted later (the store keeps them until the chat's
  media is deleted or sign-out). Web reference states: `chat-media-not-available`,
  `chat-media-requested`, `chat-media-unknown-sender`, `settings-storage` in
  `frontend/scripts/apple-reference.mjs` (`chats-media-transfer` is native-only).
- Built: TestFlight 0.2.0 (202612070309 and 202612071546) contain it. Simulator check (7 Dec):
  the Mac run spent its 90 minutes on kit tests, three of which fail outside media sync
  (`ChatsTests.testListSplitsRecentAndEarlierLikeTheWeb`,
  `ContactInputTests.testContactPhotoReachesCardsAndMapPins`,
  `GroupInvitesTests.testDemoRequestsAcceptDeclineAndOpenJoining`); `MediaSyncUITests` and
  `ChatMediaUITests` have not run yet.
## Priority reports, removal requests and nude image blurring (7 Dec 2026)

Same as web (docs/specs/removal-requests.md): the priority reasons "Intimate image shared without
consent", "Threatening to share intimate images (sextortion)", "Fake or AI image of me",
"Impersonation" (profiles, messages and message requests only) and "Child safety" in the report
dialog (`ReportReason.offered(for:)`) and the post report sheet (`ReportCategory`); the demo never
dismisses them (`DemoModerationStore.report`), like web `demoReport`. Settings → "Request removal of
content" (`SettingsGroup.removal`, `RemovalRequestFormView`) is a native form with the web's fields
and words, sent through the core op `removal_request` (`LiveSession.removalRequest`); the fixture
demo answers locally. Parity pass against web `RemovalRequestForm.tsx`, `ReportDialog.tsx`,
`ReportSheet.tsx`, `AppShell.tsx` (states `settings-removal` in `apple-reference.mjs`). Differences:
- Apple only (allowed, owner decision): nude image blurring through SensitiveContentAnalysis when
  the system's Sensitive Content Warning is on (`SensitiveImageGuard.swift`: chat photos in the
  bubble and the viewer, post photos in the feed, the grid and the viewer, from people who are not
  close friends), and the note under Settings → Privacy and security (Mac: "System Settings").
  Entitlement `com.apple.developer.sensitivecontentanalysis.client` in `project.yml`.
- Web only (allowed): the public page `/removal-request` (URL routing); Apple shows its address.
- Platform: radio and checkbox marks are custom rows; the privacy policy link opens the legal sheet.

## Invite links without the private name, group links for 30 days (6 Dec 2026)

Misuse fix 9 (owner): a contact invite link no longer carries the sender's private name (`n=` is
neither written nor read; links made before still open, the name in them is ignored). The invite
sheet says "You’re invited to SocialHub" and, after connecting, "Their name and photo are in
People now"; the name arrives only with the sealed introduction. Group invite links default to
30 days (`GroupInviteLinks.defaultExpiryDays`), "Never" stays a choice. Same as web
(`frontend/src/lib/invite-link.ts`, `InviteSheet.tsx`, `group-invite.ts`). Kit tests
`InviteLinksTests`, `GroupInvitesTests` and `InviteLinksUITests` updated; written but unrun.
Live UI tests send `SOCIALHUB_TEST_ACCOUNT_SECRET` from the runner environment
(`TEST_RUNNER_SOCIALHUB_TEST_ACCOUNT_SECRET`) as the test-account marker, else `1`.
Parity: no differences.

## People map: home and where-we-met pins (7 Dec 2026)

Same as web (docs/specs/people-map.md, web `PeopleMap.tsx`, `PeopleMapLegend.tsx`, `people-map.ts`,
`OwnAbout.tsx`): kit `PeopleDirectory.mapPins` adds a where-we-met pin per person you've met
(`<id>#met`, handshake badge, dashed ring in #b2541a), `sharedProfileAddress`/`visibleProfileAddress`
follow the owner's choice (`HomeVisibility`: close friends only, the default, or everyone met),
`PeopleMapLayers` (legend switches, `socialhub.peopleMapLayers` in UserDefaults like web
localStorage), clusters know both kinds (house bottom right, handshake top right next to it).
`PeopleMapView`: the `MetCard` above a tapped met pin (name, "You met at …", date, View profile),
`PeopleMapLegend` under the top bar (centred from 760pt). `OwnHomeAddressView`: "Who sees it"
radios. `ProfileCardsView` and the Watch person screen show a profile address only when shared
with you (the Watch showed any profile address's point before: fixed). Parity pass against the
web states `people-map-met`, `people-map-met-card` in `apple-reference.mjs`. Differences:
- Allowed (Maps): MapKit tiles instead of OpenStreetMap; pins, clusters, badges and controls match.
- Platform: the card is a map annotation above the pin instead of a Leaflet popup (same content,
  same size); its × is a 32pt button like the popup's.
- Watch: no People map on the watch (it has none); the person screen's "Lives in" and "Where
  you met" follow the same rules.
- Live accounts: the address and its visibility move to the core's owner record and the padded
  peer card (docs/specs/private-profile.md); Apple reads them through the same ops as web.
## Event address and sign-ups (7 Dec 2026)

Same as web (misuse fix 6, docs/specs/events-projects.md "Address and sign-ups"): the composer
asks a public event's host "Who sees the address" (new events: "Only people who sign up"; private
audiences show "Only the people who can see this event see the address."), "Approve each sign-up"
and up to 10 text questions, each Required or not. The core strips the place from the payload
(`item_create`/`item_update` through the same dispatcher as the web). Readers who are not the host
or an accepted attendee get `EventItem.addressHidden` and `area`: the page says "Somewhere in this
area" and "The exact address is shown to people who sign up" (or, waiting, "You’ll see the exact
address once the host accepts your sign-up"), the maps draw a dashed `MapCircle` of 500 m around
the offset centre and a hidden place has no "open in Maps". Joining an event with questions opens
the sign-up form (`ItemSheet.signup`, `SignupSheet`; answers sealed by the core op
`event_signup`); with approval the button reads "Ask to join", then "Waiting for the host ·
Withdraw"; a declined person sees "The host declined your sign-up." The host's list ("See who’s
coming (N waiting)") shows each state, the answers by question and Accept / Decline
(`event_decide`). Notices `signup`, `accepted`, `declined` use the web's sentences.
Parity pass against web `EventComposer.tsx`, `EventDetailParts.tsx`, `EventsPage.tsx`,
`CommunityLeaflet.tsx`, `gatherings.ts`. Remaining differences:
- Allowed: MapKit circle instead of the OpenStreetMap (Leaflet) circle; the sign-up form is the
  app's composer card, the web's a modal.
- Defect, follow-up: no Apple reference screenshots yet for the new states (web proof
  `event-signups`); add `event-composer-signup`, `event-area-circle`, `event-signup-form` and
  `event-host-approval` to `frontend/scripts/apple-reference.mjs` with matching XCUITest shots.
- The demo (fixture mode) has no other host, so approval and the host's Accept/Decline are live
  only, like the web's fixture backend.

## Login with a passkey or a password, account protection (7 Dec 2026)

Same as web (docs/specs/login.md; web `AccountGate.tsx` `LogIn`/`Recover`, `AccountProtection.tsx`,
`protect-account.ts`, `recovery-key-pdf.ts`), through the same core ops as the web worker:
- Log in: "Log in with a passkey" first and without an email (discoverable: `passkey_login_options {}`
  → assertion → `passkey_login_discover` → second assertion with PRF → `passkey_login_finish`),
  "or", Email and Password always shown, "Log in with password" (`password_login`). The code step
  ("Code from the email" with "Send a new code", or "Authenticator code" with "Lost your
  authenticator? Use your recovery key"; "Start over") appears only after a correct password
  (`password_login_code`, `password_login_resend`); `invalid_credentials` is "Wrong email or
  password." "Forgot your password?" opens the recovery form (`recover_email_code`, `recover`),
  which shows the new key once with the save flow before signing in. The app no longer uses
  `authenticator_login` (kit `logIn(email:password:code:)` stays for tests). The generic
  incorrect-password response offers “Sign in with an older account” on both clients. The
  selected factor starts the one-time migration using `password_login_migrate`.
- Settings → Security: "Account protection" status first, "Login on a new device" (email code,
  authenticator app with the QR/setup-key sheet, password only with the warning and the password,
  "Confirm it’s you" when the server asks), recovery keys saved with Save to Passwords / Download
  PDF / Copy and "Type the last 4 characters of the key" before Done.
- "Protect your account so you never lose your chats": the same card policy (kit
  `ProtectAccountPolicy`, UserDefaults per account email), in the shell where the notification card
  sits and only while that card is not shown; the dialog offers the passkey first; "Log out" in
  Settings asks "Before you sign out" with "Sign out anyway" when the account has no passkey or
  recovery key.
Parity pass (web code and preview states against `LiveAccountForms.swift`,
`AccountProtectionViews.swift`, `SecuritySettingsView.swift`, `SecuritySheets.swift`). Remaining
differences:
- Allowed (system pickers / platform): "Save to Passwords" writes an iCloud Keychain shared web
  credential (`SecAddSharedWebCredential`, account "<email> (recovery key)", the
  `webcredentials:` domain) on iPhone and iPad and is hidden on the Mac (the web shows it only
  where the browser has `PasswordCredential`); "Download PDF" opens the system file exporter with
  the same one-page PDF (built byte for byte like the web's); haptics on choices and on Done.
- Allowed: the passkey option is always first on Apple (the web puts it first on Apple and Chrome
  browsers only).
- Same as web: only the account's Log out asks first (web: the account sheet's Sign out); Log out
  on the app-lock screen signs out at once.
- Not covered by an XCUITest: the sign-out ask (Log out exists only for live accounts); the
  code step only in the live-gated `LoginFormUITests.testPasswordThenSecondStep`.
Kit and kit tests compiled on Linux (`swift build --build-tests`); app and UI test files not
compiled here (SwiftUI).

Reference states in `frontend/scripts/apple-reference.mjs`: `account-login`,
`account-recover`, `security-recovery-save`, `security-authenticator-setup`,
`security-second-factor-off`, `protect-card` and `protect-dialog`.

The staging reviewer check passed on an iPhone 17 Simulator on 8 Dec 2026. A fresh device
signed in with the password and reached the demo contact and Sunday Walk without a code.
The web and iPhone recordings show the same two seeded conversations. TestFlight build
`202612072339` compiled and processed for iOS and macOS. The remaining login and protection
UI cases are listed under "Written but unrun".

## Profile picture likes, replies and history (7 Dec 2026)

Same as web (docs/specs/profile-picture-history.md), through the same core ops
(`LiveProfilePictures.swift`, kit `ProfilePictures.swift`):
- **Viewer** (someone's picture, `ProfilePictureCarouselView` in `ReadOnlyProfileMediaViewer`): the
  pictures this viewer may see, current first, swiped sideways and with ‹ › ("Previous picture",
  "Next picture"; arrow keys on iPad/Mac keyboards), "2 of 5" and "From <month year>" on past ones;
  the heart with the count ("Like picture"/"Unlike picture", haptic on like; accounts only, never
  your own) and the reply button ("Reply to picture") wherever the profile shows Message.
- **Reply**: the same path as the profile's Message button (`AppModel.messagePerson`, shared with
  `ProfilePage`): chat, request chat, profile link, shared group, guest sign-up; blocked people and
  message-requests-off strangers get no button. "Replying to Ana’s profile picture" with the small
  picture and ✕ above the composer (also the request composer); the message carries
  `picture_reply {owner, picture}` (`chat_send` / `message_request_send`). Bubbles and incoming
  request cards show the quote; the owner reads "Replied to your profile picture"; a deleted or
  hidden picture shows "Profile picture no longer available". Past pictures keep only their large
  size; the quote decodes it at the drawn size (`ProfileImageFill`).
- **Own pictures** (`ProfileMediaSheet`): Private · Public · Past (n); each past picture with Only
  me · People I’ve met · Everyone ("Making it public…" while an encrypted one is revealed), its
  likes ("Liked by" panel) and Delete (one tap, "Deleted" toast). The current pictures show their
  count, which opens "Liked by". Reposition sends `same_picture` (no past picture, likes kept).
- **Demo** (fixtures, kit `DemoProfilePictures`, same as web `fixtureProfilePictures`): every
  person's current picture plus two past pictures generated in code (`<id>:past-1` Everyone,
  `<id>:past-2` People I’ve met, connections only; drawn by `GeneratedAvatarFill` from the seed
  "<id>/past-n", the web's generated SVG pattern, no media files), the same "From" dates (fixture
  now 1 Dec 2026) and seeded like counts; your own `me:now` and `me:past-1` (Only me, "Liked by"
  the first fixture people). Your own demo picture opens the read-only viewer with the owner
  controls on past pictures (as the web demo outside its test-only profile media mode); the kit's
  `replaced(previous:samePicture:)` keeps a replaced own picture as a past one (Only me) unless it
  was a Reposition, but the Apple demo has no own-picture upload to call it from.
- **Watch**: no full-screen profile picture viewer on watchOS, so nothing to add there.

Parity differences: allowed — haptic on like; swipes are a SwiftUI drag (web pointer events).
Parity pass (7 Dec 2026, against web `ProfilePictureCarousel`, `PictureLikers`, `PictureQuote`,
`ProfileMediaSheet`): wording, labels, the Past (n) tab rule (shown while there are past pictures
or while open) and "No past pictures." match; "Liked by" is a modal on web and a panel over the
viewer on Apple (same content).
Translation (11 Dec 2026): all of it is in the `pictures` namespace (web `t("pictures.…")`, Apple
`L10n.Pictures` through `ProfilePictureCopy`), English and German; month/year and counts use the
locale formatters. Apple's Reply button now shows its word next to the icon, like the web.


## Chat message state verification (11 Dec 2026)

The iPhone 17 and iPad Air simulators on iOS 26.5 each passed three cases at `64a3ebf389f6`.
`ChatMessageStatesUITests` verified attachment previews, the muted italic deletion placeholder,
and long-press deletion for both failed and sending messages. The named screenshots match the
web reference states `chat-preview-photo`, `chat-preview-video`, `chat-preview-file`,
`chat-preview-deleted`, `chat-bubble-deleted`, `chat-unsent-failed`, and `chat-unsent-sending`.
`TranscriptionUITests.testLocalNoticePersistsInTheFirstChat` uses a fixture transcriber and
records `chat-voice-transcription-notice`. It verifies one notice in the first chat, persistence
through relaunch, and absence from another chat. The staging web check covered reconnect and
reload after cancellation. `E2B shell passed f2d1bd3dc926 5m17s`.

The iPhone, iPad and Mac share the chat views. The Watch uses the same cached preview fields and
offers deletion in the pending bubbles it displays. Platform conventions account for the emoji
rendering, safe areas, right-click on desktop, and the Watch system confirmation dialog. The
private notice is triggered only on a device running a voice transcription engine. Web and Watch
display available transcripts and currently have no voice transcription engine.

## Several encrypted post drafts (12 Dec 2026)

The composer's + row has Drafts on iPhone, iPad and Mac, as on the web. The `PostDraftsSheet`
lists drafts (excerpt, relative time, attachment count, Audio, Poll) and offers Open (the open
draft shows "Open now"), Delete with a confirmation step, Close and New draft. An account's drafts
go through the same core ops as the web build:

- `post_drafts`, `post_draft_open` and `post_draft_save`, with the same `ui` JSON shape, so a
  draft started in the browser opens on the iPhone and the reverse.
- `post_draft_delete`, plus `sh_core_draft_media` (`CoreClient.draftMedia`) for the parts of
  opened media.
- `media_begin` reuse and `post` with `draft`.

The demo and guests keep drafts on the device in `PostDraftStore`'s folder (`drafts.json`). The
launch-time prune keeps their media. Each device's copy of the open draft keeps the draft's id
and revision. On start a signed-in device lists drafts, opens a newer revision, or drops a copy
that another device posted or deleted.

Parity pass against `frontend/src/lib/components/PostDrafts.tsx`, `PostComposer.tsx` and the
`post-drafts` web reference. Allowed differences:

- The demo note says "Kept on this device only." instead of "Kept in this browser only."
  (platform conventions, new key `composer.draftsLocalDevice`).
- The sheet is the app's `PostDialogCard` instead of the web modal (platform conventions).

No other differences found. No Simulator or Mac runs while the repository is private. The web live
proof (`frontend/tests/real/post-drafts.spec.ts`) covers the shared core path.

## Chat PDFs and Add space

- The PDF card, page controls, zoom and Add space form have matching web reference captures.
  Native PDFKit uses the document's vector data and system gestures. Native Share uses the
  system share sheet. Browser PDF.js re-renders the visible page at the new scale on zoom.
- `ChatFilesUITests.testDocumentPreviewsAndRasterizedSVG` covers the card, arrows and native
  gesture flow, with named card, page and zoom screenshots. `EventsUITests.testAddSpaceLocationAndInterestsStartEmptyAndCompact`
  captures the form. The kit tests cover the PDF preview-only automatic download, summary
  metadata and the signed-in create-and-save request.

## Pending web changes

- Settings → Account (1 January 2027, docs/specs/account-page.md): the page and its seven subpages (`RefinedAccountPages.swift`,
  `RefinedAllowedPage.swift`, `AppModel+Account.swift`, kit `LiveAccount.swift`, `KeptData.swift`). Guests get no username and email.
  Differences to the web, all allowed:
  - Native: a Contacts row in "What you've allowed" (browsers have no such permission), and a second tap opens the system's settings.
  - Platform convention: signing out and linking a device are two rows; the web has one that opens its account sheet.
  - The saved file goes to the share sheet (Finder on the Mac) instead of the browser's downloads.
- Refined post box (25 Dec 2026, behind `-SHLook refined`): text field with the mark for too much text, lines for
  place, time and linked items, network row, tool row, and the sheets "Add to your post", "Who can see it?", "Post
  later" and the place picker (`Features/Posts/PostBox*.swift`, `PostLaterSheet.swift`, `Common/PlaceChooser.swift`).
  Written, never compiled as an app; `RefinedPostBoxUITests` is unrun. Allowed differences: MapKit and Apple's place
  lookups, the system's photo, file and camera pickers, the system's date and time controls. Defects until followed
  up: the poll and project sheets still have today's look, attachments keep today's size, and the exact place of a
  network's limit in the text comes with the core change that web waits for too.
- Refined Posts page (25 Dec 2026, behind `-SHLook refined`): post cards, comments, headings, latest post, picture
  grid, "Around you" and the full-screen viewer (`Features/Posts/RefinedPostCardParts.swift`,
  `RefinedPostComments.swift`, `RefinedViewerParts.swift`). Written, never compiled as an app; `RefinedPostsUITests`
  is unrun. Defects until followed up: beside the open comments of a wide window the picture is fitted (web fills the
  room), the picture is centred (web a little higher), and an emoji goes to the end of a comment (web at the cursor).
- Refined People (25 Dec 2026, behind `-SHLook refined`): list, filter, "Where are you", request cards, the person's
  page and a saved contact's page, where you met, Share my profile with scanning and "Add someone"
  (`Features/People/`, `Features/Profile/RefinedProfileParts.swift`, `MetSheet.swift`, `ShareLook.swift`). Written, never
  compiled as an app; `RefinedRequestCardsUITests`, `RefinedPersonPageUITests`, `RefinedContactPageUITests` and
  `RefinedShareUITests` are unrun. Known differences:
  - Allowed (native): while scanning, "Read a contact via NFC" stands beside "From a photo" on iPhones that can read
    tags (its icon is a phone, the icon set has none for NFC).
  - Allowed (native): "Share link" opens the system's share sheet, which copies too, so there is no copy button.
  - Defect: "Add someone" searches only people this device knows and always shows the username field. The web asks the
    server by username, and only for signed-in accounts on a paid plan with a validated profile; everyone else gets
    no username field there. Today's add-contact screen has the same gap. Follow-up: the `people` search exists
    in the web core only, so the Apple core needs it first; then the same condition in both screens.
  - Defect: the map does not follow the finger while People is pulled down, it opens on release. Follow-up: move it
    with the pull.
  - Defect: "How do you know …" takes no colour from the portrait. Follow-up: tint the sheet from the picture.
  - Defect: on their own page guests see today's wide Share button at the top right; the web has Share in its refined
    top bar. Neither shows guests "My code" and Share under their name. Follow-up: the refined round button there.
  - Defect: a contact imported without a meeting has no menu for catch-up reminders on its page; the web shows one.
    Follow-up: the same menu.
- Refined settings (25 Dec 2026, TASK-9595, web only so far, behind the design switch): menu order and
  names, one colour per group, own profile on top, list and page side by side from 900 px
  (`refined-settings/RefinedSettings.tsx`, docs/specs/settings-design.md). iPhone, iPad, Mac and Apple
  Watch follow once the shared Apple parts of the refined design exist. Defect until then.
  Known difference: on iPad and Mac the Apple settings list has no tab bar below it; the web keeps it.
- Refined events, spaces, projects and chats (25 Dec 2026, behind the design switch; compiled and seen on
  no device yet). Known differences:
  - Defects: on iPad and Mac the emoji panel opens below the message field, the web floats it above; in the
    space form an address without a map point shows a pin icon, the web a drawn map; swiping on the distance
    slider of a filter moves it instead of scrolling; the project form opens its picture area before the
    system picker, and a new photo doesn't colour the form.
  - Kept on purpose: "Open <place>" under where you met in a chat's start (the web has no such link); save
    errors of the forms stand above their button, where they are always in view.
  - Same on both: chat info, the group page and the event sign-up form have no refined version yet.
  - To check with a real account: the invite list of an event and "People met here" leave out sample people.
- Refined event form (web, after the release): the end's date of an evening past midnight follows from the
  times (`event-days.ts`). Apple's `EventDays` does this already.
- Lockdown device side (LD-11, native only): "New message" notifications, Spotlight, Siri and
  share-sheet suggestions removed, neutral widgets, no Live Activities or calendar entries,
  covered app-switcher preview, no backups of Application Support and Documents. Own code (LD-12):
  both ask for one when lockdown turns on; Apple keeps it in the Keychain, the web is the
  browser's app lock (PIN) set to lock immediately. "Forgot code" uses the existing "Log out"
  label; the core's sign-out still forgets its own journal.
- Lockdown mode in the refined design (docs/specs/lockdown.md; screens approved on 25 Dec 2026):
  `LockdownSheet.swift` draws the steps of the kit's `LockdownSheetFlow`, `LockdownNotice` says why
  something isn't possible ("Not in lockdown mode"). `AppModel.refusedInLockdown(_:)` decides on the
  device; every view that covers the window hosts the notice with `.showsLockdownNotice()`. The row is
  the first one of Settings > Privacy. A device that has never read the switch reads it before
  anything public goes out. `SignupSteps.order` matches `signup-steps.ts`. Tests: `LockdownUITests`,
  `ProfileImagesUITests`, kit `LockdownTests` and `LockdownSheetFlowTests`.

- Chat start card and older-message loading (16 Dec 2026): in parity with web `ChatStart.tsx`.
  Allowed differences: Apple Maps tiles; the Apple map choice is a system confirmation dialog.

- Notification taps (16 Dec 2026): Apple closes open sheets and dialogs before opening the chat. Check that a web notification click does the same.

- Share Extension system coverage still needs a TestFlight check with a synthetic PDF from a
  separate host app, the network interrupted after enqueue, and the Retry action. Record the
  extension's peak footprint and available margin. The matching fixture states are
  `share-sheet-pdf` and `share-sheet-pdf-multiple`. Real photo and video transfers still use the
  containing app's media preparation. A browser page can only finish its sends while it stays open.


- Connected profiles center Message between Call and Met, show one relationship glyph, and keep
  the profile view controls bottom left on web and Apple (never inline; owner, 20 Dec 2026).
  The tabs fit when possible and fade while paging when wider than the screen.
  `ProfileUITests.testConnectedProfileCentersMessage` captures the matching `profile-connected-actions` state. Apple uses SF Symbols for the handset
  and OS safe areas for shell navigation. The simulator screenshot comparison is pending.

- AI summary settings show a device-specific provider list. Apple offers the pinned local downloads
  and their management controls. The web controls the browser-managed Summarizer and displays
  synced native model attribution. The web does not install the Apple GGUF models. Compare
  `settings-summary-model`, `chat-voice-summary-full` and the call-card screenshots after hosted
  iPhone, iPad and Mac checks. Native hardware results are tracked in the
  [local summary model report](../docs/reports/local-summary-models.md).


- Space photo and removal parity. Apple and web consume the same venue links, photo credits,
  event cover fallback and notice endpoint. Apple shows credit in the detail view. Web also
  shows it on the catalog card. Follow-up defect: add credit to the Apple card and compare the
  named detail states on iPhone, iPad and Mac. The native action uses a bottom sheet while the
  web uses a centered dialog. Compare the placement across form factors when screenshots are
  available.

- Discovery map clusters open the regular page list scoped to the pins at that location.
  The list uses the existing cards and a removable location filter on web and Apple. Compare
  the event location-list reference and the matching iPhone and iPad test attachments when
  those runs finish. Allowed differences are MapKit tiles and OS safe areas.

- Questionnaire parity. The browser and SwiftUI use the same question and option limits, one
  response per question, update states, and public results. Apple uses the platform keyboard and
  standard safe areas. Compare the named simulator screenshots against the browser references.
- People request stack "…" menu (11 Dec 2026): on Apple the Report/Block menu opens in place under
  the card's "…" button without the blurred, dimmed backdrop of the web FocusMenu. Follow-up: present
  it on the shell's `AnchoredActionsMenu` layer like the People plus menu.

- Problem reports: macOS has no iOS screenshot notification or shake sensor. The Settings entry
  opens the same reporting flow on Mac. A macOS screenshot cue requires a separately approved
  platform mechanism that keeps screenshot directories and global keyboard activity private.

- Post audio parity. Compared the phone and desktop browser views for the composer and
  highlighted transcript with the SwiftUI implementations. Both use a More entry, editable
  transcript, Include audio default, clip playback and the Loud mode button in Posts filters.
  The microphone prompt uses the OS-owned presentation. Browser headphone autoplay requires
  a confirmed sink; the native app uses the system audio route. The Apple screenshot and
  playback comparison is pending a simulator run. On browsers that reject per-element volume,
  the video stays silent during the clip. Verify an attenuated video track there in follow-up.
  Audio never goes to an outside service (owner, 11 Dec 2026): posts for Everyone carry at most
  the transcript, checked as text, on both platforms. Since 11 Dec 2026 the clip renders inside
  the post card (feed, profile, Your latest post) and in the full-screen viewer, and the post
  composer has no clock button: Scheduled posts sits in "…", scheduling is hold on Post.
  Written but unrun: `PostComposerUITests.testToolbarHasNoScheduleButtonAndMoreListsScheduledPosts`
  and `testClipSitsInsideTheLatestPostCard` (web: tests/flows/post-composer-toolbar.spec.ts,
  tests/flows/post-audio.spec.ts).


- Scheduling parity (11 Dec 2026). The web date, message list and post date references were
  reviewed against SwiftUI's picker, schedule list, edit and cancel controls. Platform
  exceptions: the system date and time picker uses Apple presentation and native apps can
  refresh waiting chat schedules on best-effort APNs background wakes. Web refreshes them
  on browser sync. Full SwiftUI compilation and visual comparison await TestFlight build and
  an owner-requested simulator check. Scheduling attachments and recorded voice messages is
  pending on web and Apple. Group admins can set the release rate via the API, with an in-app
  group setting still pending.

- User-testing follow-up. Reviewed phone and desktop web captures against the shared
  SwiftUI views for the composer, People import, post details, feed sequence and QR.
  System camera, Contacts permission, file pickers and macOS presentation are allowed
  platform differences. The People and composer menus use the button position to
  place their options. Confirming iPhone, iPad and Mac runtime parity and measuring
  Watch launch on the simulator are pending. Composer audio clips remain with the post-audio follow-up.
- Saved-contact discovery has matching signup and Privacy controls on web and Apple. Both use the
  shared Rust preference API and match a synthetic result in the component preview. The simulator
  comparison and TestFlight build are pending. The live match notice, background schedule and
  Connect action on both apps need verified enrollment and live registry and app integration.
  No platform-specific behavior is expected for the current consent or match controls.

- Localization. The `settings-language-german` web references and SwiftUI Appearance source use
  wrap-capable choice buttons. Confirm the named German state in the iPhone and iPad simulators
  and review its macOS layout. The Watch and notification extension still need native display
  verification. System-owned permission prompts and pickers follow the OS language, an allowed
  platform difference.
- Post edit rules and history. Phone and laptop web captures show the three rejection messages and
  the reader’s list of prior versions. The SwiftUI source uses the same menu order, text, dated
  rows and Done action. History spacing, typography, and focus still need a native simulator
  comparison. Private share links show the history encrypted for the same key and audience on
  both clients. Simulator proof of the shared-link menu and history sheet is pending.

- Buffer, managed Discord/Telegram channels and Spotlight (11 Dec 2026). The web references and SwiftUI view review agree on the account rows, actions, defaults and public audience toggles. OS paste and keyboard behavior are allowed differences. The TestFlight invitation belongs to the browser landing screen and Core Spotlight belongs to iOS/iPadOS system search. Simulator evidence is still needed for the native screens and index lifecycle.

- Voice and long-text messages share the same summary headline, full-message switch and
  untruncated fallback. Web phone and laptop reference states were compared with the SwiftUI
  layout and state logic. Apple uses an optional downloaded model and supported browsers can use their installed on-device Summarizer API.
  The [model report](../docs/reports/local-summary-models.md) tracks runtime and hardware measurements.
  Native rendering and actual model output still need device confirmation.

- 40C3, Communities and projects (11 December 2026). The iPhone, iPad and Mac use the web's Congress data and the same public and encrypted item APIs. The web schedule and native view both group by Hamburg local day, open the child event and show the source and confirmed room. The local Foundation package builds. The simulator screenshots and native app archive are pending.
- Allowed differences for this change are the native system date and media pickers, safe-area placement, and MapKit.
- Follow-up parity work: Apple still needs native keyboard navigation for the post mention picker, full project mention discovery beyond the current account and locally loaded items, and verification of multi-place Communities on the native map. Watch shows project mentions as readable chips.
- Inline chat video. `ChatMediaUITests.testVisibleVideoPlaysMutedInTheChatBubble` drives the
  `chat-video-inline` reference state. Web and Apple start eligible videos muted and looping
  in visible bubbles. The poster stays in place for expiring media and unavailable downloads.
  Geometry, timing, and scrolling interruptions need a native simulator comparison.

- Video playback. The `chat-video-loop` web reference and the SwiftUI source both start
  playback muted, repeat the clip and reset sound on navigation. Both expose play and pause,
  elapsed time, seeking, duration and a sound toggle above the caption. The native slider
  appearance and side navigation on phone still need comparison in the simulator. The system
  share sheet is an allowed platform difference.

- Spoken words during playback. Chat transcripts follow the player when the local engine supplies
  timing for the displayed words. The fullscreen post player generates subtitles on request.
  The web uses Whistle, and Apple uses the installed Voz or WhisperKit engine. Availability and
  recognized words can differ, especially on browsers without a cached model for old chat transcripts.
  Compare matched real audio on Apple simulators after the batched build. This remains a parity
  defect until the same test clip produces matching subtitle behavior.

- Contact import parity review used browser captures and the SwiftUI source. Apple Contacts
  and system file and permission pickers are allowed platform differences. Verify the native
  review layouts and real Contacts authorization on iPhone and iPad simulators. The Apple
  screenshot crop uses Vision, and the browser uses the existing local YuNet detector when
  available. Both allow correcting the square crop manually and retain only the selected crop.

- Design system parity review. The hidden native catalog opens with `socialhub://design` and
  uses the same palette roles, typography scale, fixtures and report states as `/design`. The
  browser-local editor is an allowed browser-only workflow. Native safe areas, Close and link
  handling follow platform conventions. Native palette controls and specimen spacing still differ
  visually, and the native catalog needs a rendered comparison of the named screenshots on the
  supported Apple platforms.
- Compare named native screenshots to the web reference on iPhone and iPad simulators. Check
  in particular Quick Look's DOCX/XLSX thumbnail coverage and document text layout against the
  browser's bounded text/cell snapshot. The App Store/TestFlight batch builds iOS and macOS.
- Post documents use the same preview-only presentation and explicit download for public and
  private audiences. Capture the native `post-document-viewer` state and compare it with the
  web reference. The system file chooser and save picker are allowed platform differences.
  Apple Quick Look and web text/cell snapshots can differ in layout.


- User-testing fixes. Compared the web references for People density, profile safety, contact crop
  and meeting dates to the corresponding SwiftUI views. Allowed differences are the system photo
  and exact date/time pickers, MapKit address suggestions and maps, and send haptics.
  The date precision dropdown uses an inline SwiftUI disclosure. Native rendered parity and
  the new UI test results remain open until the Apple build and simulator checks are available.


- December 11 user testing: compare the new Simulator captures with the web references
  `landscape-chat-pane-across-tabs`, `post-composer-scrolled`, and `people-map` when the Mac
  is available for authorized checks. The archived iOS crash shows a SwiftUI environment
  assertion. Contact portrait annotations now receive the model explicitly and can still
  render if the annotation host has no model. The exact crash and reported new-user login
  failure still need a native reproduction. The December 10 voice-call report is tracked in
  the direct-call investigation.
- Sketch zoom parity (15 Dec 2026). The web preview and SwiftUI source use a viewport between the
  toolbars, centered 4:3 paper with bounded two-finger pan, the transient zoom percentage and a
  separate fit button. Both export 1440 × 1080 and use the same snap tolerance. The Apple safe areas
  and Pencil input are allowed platform differences. Rendered comparison on iPhone, iPad and Mac
  remains pending the queued Apple run.
- Drawing parity. Shared tools, local shape snapping, gesture zoom, the post and chat attachment
  paths, and the profile photo eligibility rules were checked against the web states. Apple Pencil
  and system photo pickers are native input differences. The Apple views and Pencil input still
  need runtime confirmation from the batched build and simulator proof. Persisted vectors support
  future editing; this change adds no editor for already published attachments.
- Chat message states (11 Dec 2026). TestFlight build `202612071310` contains the initial
  implementation. The updated behavior passed iPhone and iPad simulator checks at `64a3ebf389f6`.
  Runtime screenshots for the Mac context menu and Watch chat states are still outstanding.

- Apple Watch (5 Dec 2026): events and spaces created on the watch are local only; send them
  through the core like iOS `publishEvent`/`saveSpace` once the watch has an account flow for them.

- **About me audience switch, 5 Dec 2026 (owner correction).** Web `OwnAbout.tsx`,
  `OwnSharedProfile.tsx`, `AboutField.tsx`, `OwnStory.tsx` and the Apple port (`OwnAboutView`,
  `OwnSharedMessengersView`, `AboutFieldView`, `OwnStoryView`, kit `OwnAbout.swift`
  `OwnAboutAudience`) were done in parallel from the same spec. To check in the parity pass: the
  web reference states `own-about-met`, `own-about-everyone`, `own-about-messengers-empty` in
  `frontend/scripts/apple-reference.mjs` (added by the web side) against the native screenshots of
  the same names; the status line after hiding an entry on Everyone (Apple: "<Type> hidden from
  everyone.") and after showing an existing one (Apple: "Saved. Everyone can see it on your public
  profile.") must use the same wording on web.

- Crop before upload (5 Dec 2026, web `2df6577`): (1) `ProfileCropEditor` on the Mac zooms with
  the trackpad pinch, the slider and +/− but not with a mouse wheel (web: wheel zooms); add a
  scroll-wheel zoom on macOS. (2) `ProfileImagePreviewPictures` has no counterpart of the web's
  `widePicture` (1600 × 1000, quadrants, centre circle and cross); the `cropping` previews use
  `landscape` instead. Add a drawn wide picture so the reference screenshots match.

- **About me story, 5 Dec 2026 (owner request).** Web `OwnStory.tsx` / `StoryView.tsx` and the
  Apple port (`Features/Profile/StoryViews.swift`, kit `AboutStory.swift`) are in: prompt cards
  from the shared 36-prompt catalog, a linked project card, up to six square photos opening the
  post, one free order (drag handle + Move up / Move down), per-item People you've met / Everyone,
  shown after the home city in your own About me and after the about text on others' profiles.
  Parity differences: allowed — the drag is a SwiftUI drag gesture with native feel (web pointer
  events) and VoiceOver gets Move up / Move down as actions on the handle (web: arrow keys on the
  handle, keyboard shortcuts are web-only); the photo post opens in `PostsMapDialog` (web
  `PostSheet`), same content. Defects to check in the simulator pass: none known; row tool icons
  are drawn shapes matching the web's inline SVGs, not pixel-compared yet.

- **Landscape everywhere, 5 Dec 2026 (owner request).** Web `landscape.css` (viewport-fit=cover,
  side insets, short-landscape header/cover/share/call/add-contact fits) and the Apple port
  (iPhone landscape orientations, `ScreenLayout` from the whole screen so a ≥ 900pt Pro Max splits
  like the web, compact `ProfileHeaderView`, two-column / scrolling `ShareProfileScreen`, capped
  `GatheringHero`, smaller call photo and camera tile, scrolling scanner) are in. Parity
  differences: allowed — rotation itself, the safe areas (SwiftUI keeps content inside them; the
  web pads with env(safe-area-inset-*)) and the native keyboard in landscape (platform
  conventions). Defects to watch in the simulator pass: none known; the People/Events map height
  in short landscape is unchanged on both (≈ 250pt above the list).

- **One passkey assertion and manual contact covers, 4 Dec 2026.** The updated login takes the
  account email so the first assertion receives the selected credential’s existing PRF salt.
  Existing passkeys keep their encrypted wrappers. Chromium’s virtual authenticator recorded
  one assertion during sign-in, and existing encrypted contact data opened. Browser proof covers
  both the saved background and generated placeholder in the square card and full profile.
  Staging serves the scoped revision `f9ccb2b`. Native source `3208cb2` is on main. The Mac
  has insufficient disk space for the next archive. Apple device confirmation is pending.


- **TestFlight 0.2.0 build `202612041958`** (`3bbab73`, queue job `590fe448`, 4 Dec 2026) carries
  the owner's corrections: one profile screen, message requests in the regular chat (request
  chats), and public names on chats born from requests. It is in beta testing on iOS/iPadOS and
  macOS with What to Test set. Apple tests were skipped.
- **One profile screen for public profiles, 4 Dec 2026 (owner correction).** The web removed its
  separate guest profile page; every public profile opens the existing ProfilePage on both. Apple
  already used ProfilePage. Matching the web: Message keeps its label for guests (a tap says "Sign
  up to send message requests." and opens sign-up), and public profiles of people you haven't met
  (and every profile a guest views) show no "We've met". No UI test covers the guest public
  profile yet; check it on TestFlight (signed out → People → a real profile).
- **Message requests in the regular chat, 4 Dec 2026 (owner correction).** Ported from web
  `f1c9cbd`: the Message sheet is replaced by a request chat in the existing ChatScreen (hint,
  text-only composer, the request as your "Message request" bubble, "Request sent · waiting for …"
  in the header and in place of the composer, no calls or chat options, hand-over to the real
  chat on accept). Guests keep "Sign up to send message requests." and get no chat. A stranger's
  public profile opens Posts as a list (web `10609af`). Kit compiled locally (`--build-tests`);
  the app was only `swiftc -parse`d. See "Written but unrun".
- **Public profiles in People and message requests, 4 Dec 2026.** Ported from web `9e169ed`
  (docs/specs/message-requests.md): the directory after your circles, the "Wants to message you"
  stack, the Message sheet (replaced by the request chat, see above), Settings and Edit profile. The app target was only `swiftc -parse`d on
  Linux; it first compiled on the Mac for TestFlight 0.2.0 build `202612041630` (`5d14055`,
  queue job `b7d4d3a9`), which is in beta testing on iOS/iPadOS and macOS with What to Test set.
  The later build from `4951143` (job `e63d0512`) includes it too. Apple tests were skipped. No
  open parity defects; the web's decline status after the last card (`5ede053`) already matches.
  The allowed differences are listed under "Written but unrun".
- **Native feedback, 4 Dec 2026.** The updated account dialog, message menu, contact surfaces,
  post viewer and Watch sections were implemented with the web reference and the SocialHub
  Figma iPhone, desktop and Watch frames. TestFlight 0.2.0 build `202612041311` from
  `03390d1` is in beta testing on iOS/iPadOS and macOS. The signed iOS/iPadOS, macOS and watchOS
  plists all contain `ITSAppUsesNonExemptEncryption=false`. Apple tests were skipped.
  Browser screenshots cover the iPad-sized account dialog
  and the chat menu at the top, at the bottom, on short and long messages, and on an image.
  Compare the corresponding native states on an installed TestFlight build. The complete native
  overlay and Watch visual comparison is still pending. The Keychain stores the linked device's
  local key on Apple. The web asks for a local device password.
- **iPad passkey.** The 4 December iPad report for build `202612041311` showed the app’s
  foreground warning. That warning came from window selection before AuthenticationServices
  began, so there was no native authorization code for that attempt. Login now binds both
  prompts to the tapped scene, waits for its key window, and reports the OS error domain and
  code if AuthenticationServices fails. TestFlight 0.2.0 build `202612041356` is available on
  iOS/iPadOS and macOS. Follow `apple/TESTFLIGHT_NOTES.md` on a physical iPad
  with Stage Manager on and off, and try a second window or Split View when supported.

- TestFlight author and viewer parity (4 Dec 2026). Compared the browser recordings with the
  Swift views. Photos, posts and viewer navigation use the same author IDs and media order.
  Allowed differences include native safe areas, the macOS sheet, and the system passkey
  prompt. The native guest author route uses the full profile while the web guest route has
  a compact public profile. Anonymous sessions lack the authenticated public background
  request on both platforms. Device checks remain open for the gestures and passkey login.

- Public posts, contact methods, meeting details and the community catalog (4 Dec 2026). The web
  references and Apple code use public avatars for guest cards, an authenticated owner's private
  name, a dated meeting link into About me, and provider marks without visible account IDs.
  Allowed native differences are MapKit tiles, the date picker, and macOS sheets. Live Watch
  delivery, Apple media playback and viewport behavior still require physical device verification.

- Chat link previews (4 Dec 2026). The web reference and SwiftUI chat render the domain,
  optional title and encrypted thumbnail in a clickable card. Both clients fetch from the sender
  only after pressing Add link preview. Browser CORS restricts which sites return metadata on web.
  Both clients keep the plain domain card when the fetch fails. External links open in the system
  browser on Apple. The native screenshots still need device verification.

- Group chat presentation (3 Dec 2026, web `bf198b7`). Compared the light and dark web
  references on iPhone, iPad and Mac with the SwiftUI views. Both use a left sender photo
  that stays in view alongside a tall bubble, the same author color palette, the actual edit
  timestamp from the Rust projection and reaction counts. The pin banner cycles newest to
  oldest, the bottom arrow appears when reading older messages, and the menu keeps the selected
  bubble sharp between reactions and actions. Allowed differences include external links opening
  in the system browser, web keyboard shortcuts, macOS secondary click handling and safe areas.
  Parity follow-up on a device: the Apple overlay is centered in the active pane, while the
  web overlay is centered across the browser viewport. The Apple side of the named screenshots
  and release compilation remain unverified until the Mac build and on-device check.

- Profile-first QR (3 December 2026). The web reference and SwiftUI views put contact methods
  before the bio and keep Message as the SocialHub conversation entry point. Both refresh
  only shared methods through Rust when a scan finds an existing contact. Native camera controls,
  clipboard handling and safe areas are allowed platform differences. Physical QR and native
  screenshot verification remain pending.

- Recovered staging feedback (3 December 2026). Compared the phone, iPad and desktop web
  states with the SwiftUI views for composer focus, post and message menus, the guest author
  list, the fullscreen portrait, and the post viewer. Both clients use the same Rust login,
  moderation and live chat operations. The public author endpoint supplies the text and
  timestamp to both clients. Allowed differences are native photo and passkey pickers,
  keyboard behavior, haptics, and the safe areas and window sizing around fullscreen media.
  The web also opens the message menu with Shift+F10. The native menu has a VoiceOver action.
  TestFlight build `202612031929` started on the Mac at revision `e16801a`. The Mac dropped
  off Tailscale during the build. Native compilation, upload and on-device comparison remain
  unverified.

- Messaging (3 December 2026). The live web references and Swift views show the same
  composer, caption, retention choices, message actions and quote/pin targets. The native
  Photos picker, file importer, Share sheet and window-sized macOS sheet are allowed
  differences. The Apple action card is centred within the active chat pane on wide
  screens while the web centres it in the viewport. The Apple pen controls use two
  rows even when the web fits them in one. Follow up on wide-screen alignment in the
  named messaging screenshots when native device verification is available.

- Onboarding and scan to chat (3 December 2026). Compare the [Apple parity report](../docs/reports/apple-parity-gaps.md)
  with the live web proof. The app uses the system photo picker and MapKit. External camera
  links open the web; in-app scans open the native consent and chat flow. The report lists
  remaining differences and the queued iOS and macOS release status.

- Profile backgrounds and own-profile sheets (web `c09ce9a`, ported 30 Nov 2026; see "Written but
  unrun"). Parity pass (web TSX/CSS vs the Swift views, side by side):
  - Allowed: the system photo picker (PhotosPicker) instead of the file input; the sheets are a
    bottom sheet on iPhone and the centred card on iPad and Mac (macOS convention; Escape closes);
    haptics on opening the sheets; keyboard arrows/+/− on the crop frames need hardware keyboard
    focus (web keyboard shortcuts); no hover highlight on touch.
  - Defect, follow-up: the own profile has no "public view" on Apple (web shows
    `publicBackground` there); `ownPublicBackground` is ready in the kit for when it lands.
  - Defect, follow-up: the web measures the circle per layout (`--circle-*`); Apple uses the fixed
    phone/wide circles of `ProfileHeaderView` (same values as the web defaults; the iPad context
    pane uses the wide or phone circle by width, like the existing curve).
  - Defect, follow-up: Apple's crop editor switches to one column below 480 pt of picker width;
    the web switches at a 520 px viewport.
  - Defect, follow-up: the core's `profile_image.rs` fails `cargo clippy -D warnings`
    (`manual_contains`, line 391, from the web commit); `socialhub-apple-core` itself is clean
    (`--no-deps`).

- Strikes v2 (web `51c5aa5`, ported 30 Nov 2026; see "Written but unrun"). Allowed differences:
  the web push for a hidden post (service worker, also while the browser is closed) is a local
  notification on Apple, posted when a check finds a new notice as the app goes to the background
  (no APNs yet, see "System notifications later"); with the app closed the notice shows as the
  in-app banner on the next launch. "this browser"-only copy does not apply. Follow-up: none known.

- Moderation UI (web `da3f1dd`, ported 30 Nov 2026; see "Written but unrun"). Follow-ups: a
  comment's "· edited" mark has no edit-time tooltip on Apple; `blocked_people` does not sync on
  either app until the core's preference keys accept it.

- Viewer fixes (web `a59d08d`, ported 30 Nov 2026; see "Written but unrun"). Follow-ups: like and
  comment under an expanded caption (Apple fades them out, the web dims them under its shade);
  closing lands with a centred scroll even when the post last viewed is already fully in view
  (the web checks first).

- Composer place picker and photo editing (web `695b88a`, ported 29 Nov 2026; see "Written but
  unrun"). Parity pass: the web diff (`PlacePicker.tsx`, `post-location.ts`, `PostComposer.tsx`,
  `ComposerMediaPreview.tsx`, `PostMediaViewer.tsx` draft mode, `PhotoEditor.tsx`, `photo-edit.ts`,
  `photo-edit-canvas.ts`, `composer-photo-edit.ts`) and `posts-place.spec.ts`,
  `posts-photo-edit.spec.ts`, `composer-photo-edit.spec.ts`, `photo-edit.spec.ts` against the
  Apple code. Same: one picker for "Where you met" and the composer with the per-purpose wording,
  the composer locating as it opens, the event or space within 300 m first and the closest place
  preselected, search, a tap or a pin drag on the map; venue → exact "Venue, City" rounded to
  about 1 m, own spot / pin → named on the device, "Just the city" → the city centre (the picked
  place's city, a reverse lookup for a venue without one, else the profile's), "Country"; the chip
  changes, × removes, Done closes; drafts keep the location and place. Tiles open the viewer in
  draft mode (no likes, comments, author or AI label; "Applying your edits…"; Edit for photos);
  the editor's three tools, presets, Rotate 90°, Straighten ±45° in 0.5° steps, four adjustments
  −100…100, six filters with swatches and a strength, Cancel / Reset / Done, the 1200 px live
  preview, the original kept in memory until posting, the edited copy at the crop's resolution (at
  most 2560 px) through the normal three-size pipeline with a new id, so its upload and AI check
  start afresh. Differences:
  - Lookups are MapKit points of interest, `MKLocalSearch` and reverse geocoding instead of
    Overpass and Photon, on Apple Maps tiles (allowed: Maps), and the note reads "Nearby places and
    search use Apple Maps on this device" instead of "… OpenStreetMap services from this browser"
    (allowed: Maps, "this device" copy).
  - Pixels: Core Image instead of a 2D canvas. The colour math is the web's (the same affine steps
    and clamps in non-linear sRGB, mixed by strength); resampling (Lanczos / bilinear vs the
    browser's high-quality smoothing) can differ by a level at edges. The edited photo then goes
    through the existing Apple pipeline, which encodes every photo as JPEG (the web keeps WebP for
    transparent sources; unchanged, pre-existing).
  - Keyboard: the web's arrow keys on the crop frame (Shift resizes) and on the tool tabs are
    VoiceOver actions on Apple (Move left/right/up/down, Make smaller/larger; allowed: keyboard
    shortcuts). The nearby list is a group of buttons with the selected trait instead of a web
    radiogroup (platform accessibility convention).
  - The editor opens over the viewer in its full-screen cover (a sheet on macOS; allowed: platform
    conventions). The picker's reference screenshots are taken inside the composer, not bare.
- Share links open the author's profile (web `1912495` item 1 as replaced by `8a85556`, ported
  29 Nov 2026; see "Written but unrun"). Parity pass: the web diff (`shared-visit.ts`,
  `SharedVisitPost.tsx`, `ProfilePosts.tsx`, `shared-post.ts`, real.ts `authorPosts` guest branch,
  demo.ts `visitPeople`) and `posts-sharing.spec.ts` against the Apple code. Same: the author's
  profile ("me" or `acct:<id>` from the core's `author_id`; a fixture id in the demo) opens in the
  Posts section on its Posts tab as a list, the post pinned at the top under "Shared with you via
  link" and highlighted 2.6 s, plain (no audience, likes, comments, share, options), the author's
  other posts below without the shared one (signed in: `author_page`; otherwise
  `GET /public/authors/{id}/posts`, public posts with text and time); an unknown author is a
  person for this visit only (username as name, initials, never saved); back goes to Posts; memory
  only (gone after relaunch, sign-out or Dismiss); a stopped, unknown, keyless or authorless link
  shows "This link doesn’t work anymore" with Dismiss at the top of the Posts feed, and "Opening
  the shared post…" there while it opens. `SharedPostScreen` is removed. Differences:
  - URL handling: the web rewrites the address to `/?panel=profile:<id>#posts`; the app has no
    address bar (allowed: URL/deep-link routing details).
  - On iPad/Mac the profile opens in the Posts section's route (the context pane on wide layouts),
    like a person opened from a post.
  - The pinned card's media opens no fullscreen viewer (unchanged from the old viewer).

- Names by audience, author-only audience and link icons, one audience icon language (web
  `1912495` items 2-4, ported 29 Nov 2026; see "Written but unrun"). Parity pass: the web diff
  and its tests against the Apple code. Same: the glyphs (the web's own SVG paths, stroke 1.5,
  sizes 18 / 16 / 14), the labels ("People you have met. Change who can see this", "Shared by
  link. Manage the link"), the star in the accent colour, 36 pt icon buttons beside the name and
  outside its tap area, the audience icon opening "Who can see this post?" and the link icon the
  share panel; no audience on others' posts, in the share-link viewer or (others') media viewer;
  icons in the composer trigger and picker, the change-audience dialog, the Met / Close friend
  trigger and menu, event and project badges and composers, project cards, the People and Posts
  filter chips; the heart only on likes. Names: own profile private name with `@username` below
  (hidden when equal), posts by audience in the feed, pinned post and profile Posts tab; the own
  private name from `profile` on sign-in and updated on change. Differences:
  - The viewer's author name stays the shown name (`person.name`), as on the web (unchanged there).
  - The author's header accessibility label no longer contains the audience (the icon button
    carries it), like the web's author button.
  - Glyph checks in UI tests use a test-only accessibility value; the web uses a data attribute.
  - `@username` line: matches the web `.profile-handle` added in `4e5ff21` (13.6 pt muted, centred,
    6 pt pulled up under the name, 8 pt before "Lives in").

- Post places open the map of the same list, and "Hide AI-generated media" (web `60e5dee`,
  `0a7c4b2`, ported 29 Nov 2026; see "Written but unrun"). Parity pass: the web diffs and flows
  (`posts-place.spec.ts`, `posts-ai-filter.spec.ts`, the `aiFilterPinned` preview) against the
  Apple views and code; no native screenshots yet (Apple tests are not run). The copy ("Hide
  AI-generated media", "N post(s) with AI media hidden", "Show them", "Hidden by your filter: this
  post has AI media.", "Show post"), the rules (only labelled posts, own-post links unfiltered, the
  pinned post collapsed, reset clears it, device key and synced `hide_ai_media`, the account's
  value wins on sign-in) and the scoped map focus match. Differences:
  - The switch is a custom 20 pt accent checkbox row (the web uses a native checkbox with
    `role="switch"`); same label, size and states.
  - Map tiles are Apple Maps (allowed 4); the excerpt tip is a SwiftUI bubble above the pin
    instead of a Leaflet tooltip; if the focused pin is merged into a cluster at the close-up zoom,
    the cluster shows without the tip (check against the web when screenshots run).
  - Closing the map always centres the tapped post; the web scrolls only when it is out of view.
  - Defect (older than this change): the feed's filter button lights for search, sort and the AI
    filter, but not for the circle tabs and visibility, which the web counts (`state.filter`,
    `state.visibility`); follow-up: move them into `AppModel` and count them in `FloatingButtons`.

- Composer, limits and open beta (web `884f7c6`, ported 29 Nov 2026; see "Written but unrun").
  The web flow spec `frontend/tests/flows/post-quota.spec.ts` now expects the quiet demo composer
  too (fixed in `2eee38c`), like `testDemoComposerCountsTheFreePlanQuietly`.

- Post places, one-tap share links, "Show my older posts" (web `2cf8f38`, ported 29 Nov 2026).
  Parity pass: the web code and flows (`posts-place.spec.ts`, `posts-sharing.spec.ts`) against the
  Apple views and code; no native screenshots yet (Apple tests are not run). The copy ("Naming the
  place…", "Show <place> on the map", "Near <city>", "Pinned spot", "Show my older posts", "Got
  it", "Make a new link", "Making a link…", the failure line and "Try again"), the 60 m / 40 km
  rules, the zoom-16 close-up, the highlight (accent ring, 6 pt halo, 1.15×, on top), the focus
  cleared on closing the map, the session link cache and its forgetting on Stop sharing match.
  Differences:
  - The spot is named by the system's on-device lookups (MapKit points of interest within 60 m,
    `CLGeocoder` `locality`/`areasOfInterest`) instead of Photon/OpenStreetMap, so a venue's name
    can differ (allowed 4, Apple Maps/MapKit, and 5, OS-owned services); the rules on the
    results are the same code.
  - Map tiles are Apple Maps (allowed 4).
  - The place's keyboard button: the web shows it as a pill only on keyboard focus; Apple has the
    same button for VoiceOver and Full Keyboard Access with the system focus ring (native keyboard
    behaviour, allowed 5).
  - Apple also forgets a post's session link when its audience changes (the post is encrypted
    again, so the old link no longer opens it); the web keeps it in `sessionLinks` until reload.
    Defect on the web side: follow-up, call `forgetSessionLink(post.id)` in PostCard's
    `changeAudience` (web change, not done here).
  - Follow-up to check on the web: `posts-place.spec.ts` expects "Show my older posts" to open
    `my-community-note`, but by the fixtures' `createdAt` the post after the latest own one is the
    expanded demo post `demo-post-balcony-morning` (Oct 21 vs Monday Oct 19). The Apple tests
    follow the data (`demo-post-balcony-morning`); whichever the web settles on, both must agree.

- Who can see a post and share links (web `dc309fe`, ported 28 Nov 2026). Parity pass: web
  reference states `post-options-own-menu`, `post-audience-dialog`, `post-share-encrypted-warning`,
  `post-share-link-active`, `post-share-only-author`, `shared-post-view`, `shared-post-expired`
  (local capture on 28 Nov 2026) against the Apple views and code; no native screenshots yet. The
  copy (dialog, hints, change notes, result toasts, error sentences, warning, active line, stop
  dialog, viewer, invite, expired state), the menu items and order, the share rules (public:
  anyone; met/close: author only, others "Only the author can share a link to this post."; live:
  no Share action on someone else's met/close post; chats always get the `/p/<id>` address
  without the key) and the demo links (`/s/demo_<id>#k=demo-sample-key`) match word for word.
  Differences:
  - (Superseded 29 Nov 2026: the link now opens the author's profile with the post pinned, see
    "Pending web changes"; the standalone viewer and its "Join SocialHub" are gone on both.)
  - "Share via…" uses the system share sheet (allowed 5).
  - Universal links: `applinks:socialhub.glowingkitty.com` (both app targets) and an `applinks`
    section for `/s/*` only in the AASA written by `infra/staging/Dockerfile` (with
    `SOCIALHUB_APPLE_APP_IDS`; webcredentials kept). iOS and macOS hand the app the whole URL
    (`NSUserActivity.webpageURL`, and SwiftUI `onOpenURL`), fragment included, so the key reaches
    the app without touching a server; not yet tried on a device (needs the next TestFlight build
    and the staging deploy with the new AASA). The demo links (`socialhub-ui-demo.vercel.app`) open
    in the app only from in-app links (chats), never as universal links.
  - The key is held in memory only (`AppModel.sharedVisit`); `ShareLinkTarget` prints without it
    and nothing logs URLs. The app has no address bar, so there is nothing to strip.
  - The shared post's media opens no fullscreen viewer on either platform (the viewer has like
    and comment tiles); fixed on the web in the same task.
  - Parity fix in this port: the close-friends label is "● Close friends" like the web (was
    "♥ Close friends").
  Open points: the live paths (audience change against the real check, share link, stop,
  opening a real link without an account) have kit tests against `FakeBridge` only; a live UI test
  needs a test account. The Apple code was never compiled for iOS/macOS here; the first TestFlight
  build must check it.

- Demo filler after real data (web `demo-filler.ts`, Apple `DemoFiller.swift`). Parity pass
  against the web code and the `dummy-*` reference states: same order (real groups, then the
  filler's own groups), same filters (filler only under Nearby/Discover, All events, All spaces),
  same hint texts, likes local, comments/share/RSVP/save/profile actions off. Open points:
  - Apple has no live spaces yet (web real build lists the server's spaces first), so on Apple all
    spaces are samples; a pre-existing gap, not part of this change.
  - Web keeps filler likes in memory (gone after a reload); Apple keeps them in the device's demo
    state. Both stay on the device and are never sent.
  - The Apple app code is unrun and uncompiled for iOS/macOS until the next TestFlight build.

- Real events and projects (web `756231e`, Apple `e1e0e84`, docs/specs/events-projects.md).
  Accepted differences, all allowed:
  - Start/end date and time use the OS date and time pickers (allowed 5); the web has four
    `<input type="date|time">` fields with the same labels.
  - "Find on the map" searches with MapKit (MKLocalSearch) instead of the web's Photon/OSM search,
    and the event map uses Apple Maps tiles (allowed 4).
  - Cover photos/videos come from the system photo picker (allowed 5).
  - "Add to calendar" opens the system event editor, prefilled, on iPhone/iPad (no calendar access,
    the app never reads the calendar) and Calendar with the entry on the Mac, which has no such
    editor (allowed 5); the web downloads the `.ics` file. The iPhone/iPad icon shows a checkmark
    once saved (kept on this device).
  - "Navigate" asks Apple Maps or Google Maps in a system dialog; the web asks in a sheet on Apple
    devices and opens Google Maps directly elsewhere (allowed 5).
  - Haptics on RSVP answers (allowed 2).
  Parity pass (web reference states events-add, event-composer-online, -external, -invited,
  event-detail-rsvp, event-created-detail, project-composer, project-created against the Apple
  views and code; no native screenshots yet because no Apple tests run): the copy, field order,
  audiences, nudge, external-link label and note, RSVP group, counts line, badges, actions,
  confirm and attendee texts match word for word.
  Open points (defects, follow-ups):
  - The Apple code was written against the web states but never compiled for iOS/macOS nor
    compared on screenshots; the first TestFlight build must check it compiles and a person must
    look at the eight states.
  - The composer's date and time boxes are two compact OS pickers per row, so spacing and box
    heights differ from the web's four inputs (allowed 5 for the picker itself; layout to be
    checked against `events-add`).
  - No macOS UI test covers the event and project composers (iOS/iPadOS XCUITests only).
  - Both composers have the "Interests (optional)" picker since the interests merge (see
    Interests below).

- Chat reminders (web `42062c2`, Apple `42c430e`, docs/specs/chat-reminders.md): reply reminders
  (delay setting, default 2 days, Off), the unanswered mark and filter, manual reminders synced end
  to end encrypted across devices, lock-screen text without message content. Accepted differences:
  - Local notifications scheduled on every device instead of Web Push (allowed difference 3); the
    web has no iOS-Safari note on Apple, and the settings note says "SocialHub" / "the app".
  - Settings use the native choice chips (`ChoiceRow`) instead of the web `<select>`.
  - Open point (defect-level, follow-up): without remote push, an Apple device that stays closed
    can still show a reminder that was cancelled or answered on another device; it is withdrawn
    on the next launch/sync.
  - Open defect (follow-up): in the Mac run of 28 Nov 2026 at `5e7867d` the chats filter
    panel's options were not found by XCUITest (`chats-unanswered-toggle`, and the older
    `chats-who-all` from `9e434d9` too), while the People filter panel passed. Cause not found
    from the code; the first tests run on the Mac must check `ChatsFilterOptions` inside
    `FilterPanel` (nested `ViewThatFits`).
- Interests (web `9d4b4b2`), open points and accepted differences:
  - The own profile has no "public view" on Apple, so the web's public-view chip row (public
    interests only) has no counterpart; `Interests.visible(publicView:)` is there for it.
  - Apple has no fixture "Create a demo profile" signup; the fixture interests step opens with
    `-SHSignupInterests` (UI tests) instead of after a demo signup. Live signups get it as step 3 of 3.
  - Events and projects: the composers have the same "Interests (optional)" picker (curated, at
    most 5) and live events carry and filter by their tags like the web. Live spaces are not on Apple
    yet (fixture list only, a gap from before interests), so `interests` on `GET /spaces` and
    `space_create` are not wired there; the fixture spaces carry and filter by them.
  - A profile's Events tab filter has no Interests group (the web shows the section's group there).
- Profile verification (28 Nov 2026): differences from the web, all allowed or implementation
  details: the camera permission prompt is the OS one (allowed 5); copy says "this device"
  (allowed 6); landmarks come from Vision instead of MediaPipe, reduced to the same five points and
  the same pose formula and thresholds (implementation detail; thresholds to be confirmed on a
  device); on macOS the flow is a centred sheet (allowed 6); the blocked-camera hint points to
  Settings instead of the browser settings (allowed 5); the "couldn't load" error drops "check your
  connection" because the Apple app bundles the face model (the web downloads it). Copy otherwise
  matches string for string (checked 28 Nov 2026). Only one check mark: the seal next to the name
  (29 Nov 2026, Marco); the old ✓ circles on the profile picture (profile header "Connected in
  this demo", share card "Verified profile") are gone on web and Apple.

- Profile images (web `02f9d9b`), ported on `moderation-v2`; open points and accepted differences:
  - Photos come from the system photo picker (allowed difference 5). The Mac app has no Finder file
    importer for profile photos yet (the web's file input takes any file); follow-up if wanted.
  - The own profile has no "public view" on Apple, so the web's `publicAvatar` (own public picture in
    that view) has no counterpart.
  - The live flows (signup steps, Edit profile, people's pictures) have kit tests only; UI tests
    cover the bare picker and step states. A live UI test needs a signed-up test account.

- Posting with media and moderation (web `4198665`), ported on `moderation-v2` with these open
  points and accepted differences:
  - Follow-up: a background `URLSession` upload, so chunks finish even after iOS suspends the app.
    The core's chunk API (`media_upload_part`) encrypts and sends inside the synchronous core call;
    it would need a core op that returns the next encrypted chunk(s) and their upload URL/headers
    (and one that confirms them) so the app can hand files to a background session. Until then the
    app keeps posting alive with `beginBackgroundTask` (about 30 s) and, on iOS 26+, a
    `BGContinuedProcessingTask` (runs until done, with the system's progress UI).
  - Photos are always JPEG on Apple (transparent PNG/WebP/GIF are flattened onto white); the web
    keeps WebP for those. Videos without an AAC encoder don't fall back to Opus (every Apple device
    has AAC); the web's "can't be prepared in this browser" message has no native equivalent.
  - macOS posts no "Your post is shared." notification (the app keeps running in the background
    there and the web has none either); the iOS notification is native-only (allowed difference 3).
  - The Posts and own-profile composers share one draft folder; like the web, the last composer
    to change the draft wins.

- Plan quotas (28 Nov 2026; near-limit note and videos allowance since 29 Nov 2026), parity
  notes: same strings, states and rules as the web
  (`post-quota.ts` ↔ `PostQuota.swift`). Differences: demo mode counts the posts made on this
  device by their UUID ids (the web marks them `localDemo`), the same result; the quota note is
  one `Text` with an accessibility label, where the web uses a paragraph; the web reloads the
  quota on each new focus of the text field, Apple on each focus change to focused. No allowed
  exception is needed. Open: the Apple part is unrun until the next Mac run (see "Written but
  unrun").

- Posts paging and AI labels (web `e29cf3e`), accepted differences: the feed and grid use SwiftUI
  lazy stacks instead of the web's own windowing (no measured-height placeholders; cards reserve
  their media box from the attachment size before the image loads); a profile opened at a
  deep-link post (`.ownPost`) still renders its whole list without laziness so the target scroll
  stays exact; "Show more posts" moves VoiceOver focus to the first new post (the web moves
  keyboard focus; no keyboard focus move on iPad/Mac); fixture photos come from the asset catalogue,
  so only on-device attachments are prefetched.

- Live core on Apple (28 Nov 2026 catch-up): the guest flow, connection QR, requests, banners,
  chats, account sign-up/log-in, posts, comments and privacy already run on the shared Rust core
  through UniFFI against the same API as the live web build (`SocialHubAPIURL`); the former
  "guest mode runs on fixtures" and "web connected via WASM, Apple pending" entries are done.
  Added in this catch-up: the guest's live public preview (`/public/preview`: public profiles on
  People, "Public posts" on Posts, public replies), live comments (`post_replies`, replies with the
  post's audience) and passkeys (log in, "Add a passkey", deletion confirmation; OS passkey sheet
  with PRF). Open points:
  - The live web build serves `/.well-known/apple-app-site-association` since 28 Nov 2026
    (`docs/specs/staging-deploy.md`, build arg `SOCIALHUB_APPLE_APP_IDS`), so the OS passkey
    sheet can use the web app's passkeys; not yet tried on a device.
  - Mac run at 5e7867d (28 Nov 2026, builds 202611281419/202611281556): kit 227/228 (the one
    failure is `ReminderPlanTests.testPlannedNotificationsNameTheChatOnly`); iPhone 113 passed /
    40 failed, iPad 84 / 70. The failures sit in other areas changed the same day: chat filters
    (`chats-who-all`, `chats-unanswered-toggle` missing), media viewer, view options, widening
    circles (guest preview shows only "Other people nearby", no Lena), profile image picker
    (`preview-action`), and the ••• menu, whose lower rows (Export my data, Delete account,
    palettes, Import contacts) were below the screen edge: fixed in 452e707 (the menu scrolls when
    taller than the screen, like the web's `max-height` menu; UI tests use `tapMenuItem`); not yet
    seen on a device (no Apple tests on the Mac since 7a534d0). macOS UI tests skipped: Automation Mode is off on the Mac.
  - "Add a passkey" sits in the ••• menu (the native app has no separate Account dialog).
  - A toast raised inside the map's posts dialog shows under the cover until it closes.
  - No live UI test covers the public preview or live comments (live UI tests need a test
    account and `TEST_RUNNER_SH_LIVE_UI_TESTS=1`); kit tests `PublicPreviewTests`, `PasskeysTests`
    and `LivePostsTests.testRepliesAreReadableTextOldestFirstAndAReplyKeepsTheAudience` cover them.

## Minimum age and the legal kit (7 Dec 2026)

- The consent checkbox reads "I’m 16 or older and accept the Terms of Use and the Privacy Policy"
  on the guest sheet, the group-join sheet and the profile-link sheet, like the web (`ConsentCopy`).
  No birth date, no extra step. The Watch has no checkbox: "By continuing you confirm you’re 16 or
  older and accept …" (`ConsentCopy.watch`; the web has no watch app).
- Legal versions `2026-12-07-draft` (`LegalVersions`): everyone accepts again once.
- A decided appeal shows when a person decided it ("A person reviewed your appeal on 7 December
  2026 and kept the decision."), on posts and on strikes in Moderation status, like the web;
  never who (the server's moderator audit log keeps that).
- Parity: same copy and states as the web; no allowed exception used. Kit and kit tests compiled on
  Linux (`swift build --build-tests`); app, Watch and UI test files syntax-checked only.

## Offline (8 Dec 2026, docs/specs/offline.md)

- Root cause: the kit's `readChat` only ever showed the core's network read (`chat_messages`,
  which began with a server sync and re-fetched the archive once per launch). Offline it failed, so
  after a restart a chat kept only the chat list cache's one-message preview (in the reported chats a
  deleted message). Now `readChat` first shows the history from the encrypted core journal
  (`chat_messages` `local: true`), then syncs; offline the saved history stays.
- Posts, Events and Spaces: the newest 10 posts with card media, 20 events and 50 spaces are sealed
  in `feed.sealed` (AES-GCM, own Keychain key, this device only; `SealedChatListVault.feed()`),
  restored before the network answers, replaced by each newer feed, cleared on sign-out.
- Offline banner (`Shell/OfflineBanner.swift`, `Connectivity` in `App/AppModel+Offline.swift`):
  chat "You're offline · showing messages as of 02:31", Posts/Events/Spaces "You're offline · this
  may be out of date"; back online the open chat, feed, events and spaces refresh.
- Parity: same behaviour and copy as the web. Allowed differences: the network signal is
  `NWPathMonitor` here and `navigator.onLine` on the web (platform API); the sealed record lives in
  the Keychain-keyed file here and IndexedDB on the web (browser storage). Kit and kit tests compiled
  on Linux (`swift build`); app files compile only on the Mac (TestFlight batch).

## Device-owned chat history (11 Dec 2026, docs/specs/chat-history.md)

- Messages live on the account's devices; the server only relays them. Same flows and copy as the
  web (`HistoryCopy` in `SocialHubKit/LiveHistory.swift`): Settings → Backups
  (`Features/Settings/ChatHistorySettingsView.swift`) with a backup file (recommended; the backup
  key is shown once, confirmed by its last 4 characters, never leaves the device), opt-in cloud
  backup (100 MB of messages, "Turn off and delete"), restore from a file or the cloud backup,
  "Bring history to this device", and new devices asking with their code ("Send history" /
  "Decline"). "Bring your chat history" (`HistorySetupView.swift`) and the chat list banner
  (`HistoryBannerView.swift`) after a log in, passkey, device link or recovery here.
- Ordering: `CoreClient.call` commits the journal first, then completes an imported transfer
  (`history_transfer_complete`) and acknowledges stored packets (`relay_ack_pending` →
  `relay_ack`), each followed by its own commit (web core.worker.ts `afterCommit`). The backup
  file comes from `sh_core_chat_backup_file` and its time is committed before it is handed out.
- Removed: the media pass no longer sends history to any device that asks (`history_requests` →
  `history_export`); only an approved transfer does. History an older version sent here is still
  merged (`history_import`).
- Photos and files in the cloud backup (opt-in "Include photos and files", up to 1 GB with the
  messages): `LiveHistory.cloudUpload(withMedia:)` adds the full-size files `ChatMediaStore` keeps,
  newest first (`HistoryLogic.backupMedia`: one per item, at most 100 MiB each, until the cap),
  each through `chat_backup_media_put` (sealed in the core), then publishes; after a cloud restore
  it fetches `chat_backup_media_list` and stores each `chat_backup_media_get` item as the full
  size. Kit tests `HistoryBackupMediaTests`. Allowed difference: the web adds no files (it keeps
  photo previews only) and its note says so.
- Native media cap (`MediaCacheCap`): "Keep media up to" 1, 2, 5, 10 (start), 20 or 50 GB, bounded
  by free space; after each media pass the oldest media (by message date) leaves this device first,
  never something stored in the last 10 minutes; messages are never removed for space.
- Parity pass against the web states `settings-chat-history`, `chat-history-key`,
  `chat-history-setup`, `chat-history-code` and `chats-history-banner` (apple-reference.mjs).
  Allowed differences: the web's "Keep history in this browser" (persistent storage request) is
  browser storage only, natively "This device keeps your history"; "Bring history to this
  browser" reads "this device"; the backup file and key file go to the share sheet (Finder on the
  Mac) where the web downloads them, and the restore file comes from the system file picker; the
  media cap is native only (the browser keeps photo previews only); a haptic on "Send history" and
  on a finished transfer. No open defects. App files compile only on the Mac (TestFlight batch);
  kit and kit tests compiled on Linux, app and UI test files syntax-checked.

## Private pictures on every own device (7 Dec 2026)

Bug (Marco): same account on iPhone and iPad; the iPad showed the private name but the PUBLIC
picture and background. Cause: an own device took the private keys from the owner's record only
at app start or when it had none, so a running device kept the replaced keys; their blobs go (the
background's at once, the picture's after a day), the download failed and the app quietly showed
the public picture. A stale device could also send connections the replaced keys in its card.
Fix in the shared core (server `meta` names the current private checks; own status, start and
card publishing compare and take the record's keys; `pending` while they're not there) and the
same handling on web and Apple (loading fill, backoff, re-check every 3 min and on foreground;
connections' pending pictures too; the Watch shows the loading fill for the own picture).
Parity pass against web `ProfileHeader.preview.ts` `ownPrivateLoading` / `connectedPrivateLoading`
and `real.ts` / `real-backgrounds.ts`: same states, same backoff (5 s doubling to 60 s), same
re-check interval and foreground threshold (web: window focus). Allowed differences used: the
web's fill is an SVG pulse with a spinner arc, Apple's the theme's strong surface breathing with a
system `ProgressView` (platform convention), "app becomes active" instead of window focus.
Remaining difference: the Watch shows no own background (it has no profile header).



## Sharp People grid pictures, upload limits and pinch to open (7 Dec 2026)

Owner report: other people's pictures were blocky in the People grid (iPad, three per row). Two
causes: the portrait-style card drew the picture scaled ×2.04 from a frame half its size, and
`ProfileImageFill` decoded it at that frame's size (fixed: `sharpness`, `CardAvatar` passes
1 / 0.49); and the medium size (≈640 px) was below the ≈840 device px of an iPad or Mac tile.
Medium is now ≈1024 px (`ProfileImageSize.medium.edge`, web `PROFILE_PICTURE_EDGES`), the
background card ≈1024 px high (`ProfileBackgrounds.cardEdge`, web `BACKGROUND_CARD_EDGE`).
Existing pictures get the 1024 medium silently: public ones by the server worker, the private one
by the owner's device in the shared core (Apple gets it through UniFFI with no UI code). Existing
backgrounds keep their ≈640 card until replaced (see below). The image check refuses variants
over 4096 px and the server decodes with limits (docs/specs/profile-images.md "Upload limits").

Pinch: a pinch-out on the profile circle or the header background opens it like a tap
(`ProfileHeaderView` `.onPinchOpen`: iPhone/iPad pinch, Mac trackpad magnify), and the full-screen
picture starts at the pinch's zoom (`FullscreenProfilePicture`, `ViewerZoom.takeOpening`; web
`data-pinch-open`, `ProfileZoomImage`). Kit tests: `ProfileImagesTests` (edges, an iPad tile stays
medium), `ProfileCropTests`, `ProfileBackgroundsTests`. Written but unrun: no new XCUITest; the
pinch is covered on the web by `tests/flows/pinch-navigation.spec.ts`.

Parity pass against the web: same sizes, same size per place, same pinch and tap targets, same
viewer. Remaining differences:
- Allowed (platform conventions): the Mac opens on a trackpad magnify gesture, the web on Ctrl +
  wheel / trackpad pinch and Safari gesture events.
- Defect / follow-up (both platforms alike): existing backgrounds' card variant is not
  regenerated (the public one could be on the server, the private one only on the owner's device);
  they keep ≈640 px until replaced.

### Voice composer, 11 December 2026

The shared iPhone, iPad and Mac composer provides tap-to-record, slide-to-lock,
pause, playback, resume, trash and send. Web and Apple both retain the recorded
duration across pauses. Watch keeps its compact locked recording bar and adds
tap-to-record. Native microphone permissions and hold haptics use platform APIs.

The web reference states are `voice-tap-hint`, `voice-paused` and `voice-locked`.
The corresponding XCUITest coverage is in `VoiceHoldUITests`, with background
recording also covered by `VoiceBackgroundUITests`. The simulator uses a synthetic
audio source.

### Voice recorder queue isolation, 12 December 2026

The TestFlight iPad report for build `202612120018` shows an invalid Objective-C
release while a dispatch queue empties its autorelease pool. The matching dSYM
resolves the app frames on other threads. The crashing stack contains only
system frames, so it leaves the exact object unidentified. The fix serializes
all AVAudioRecorder calls and disposal on the audio queue and keeps playback
from changing the audio session while the mic is active.

`VoiceRecorderLifecycleUITests` covers real recorder pause/resume and restart,
microphone permission denial, interruption, iPad rotation between layout widths,
and backgrounding a locked recording. The interruption case uses a synthetic
audio source and sends the same notification as AVAudioSession. These are native
lifecycle checks. The web composer behavior and reference states are unchanged.


### Overlay and action icon parity

The People plus presents the Add contact scanner directly in a bottom sheet on web, iPhone, iPad
and Mac. Import instead opens the import flow inside that sheet. The sheet obscures the People
controls and preserves the platform's safe area and camera or NFC entry points, the existing
allowed exceptions. The Add contact scanner, import sources and the message long-press menu have
named web and Apple screenshot states.

Message actions, post and comment actions, and chat-list actions use shared glyph names and
matching artwork on each platform. The selected message stays in place. The backdrop blurs the
surrounding conversation. The new group, event, project and space creation screens rise from the
bottom. The Apple queue owns native app compilation, interaction tests and screenshot verification.

### Community moderation parity

Web and Apple share the Rust review request, policy, cap and acceptance logic. Both
show the same three tiers, the pre-join disclosure and the in-channel cloud notice.
The native component UI test records `community-review-local`, `community-review-off`
and `community-review-cloud` against the web states in `frontend/scripts/apple-reference.mjs`.

The feature uses each platform's local media decoder and picker conventions. The
on-device checks share the starter still threshold and the eight-frame ceiling.
Media the current classifier cannot assess is covered until explicit interaction.
The [implementation report](../docs/plans/community-media-moderation/report.md)
tracks the remaining coverage and enforcement work for both clients.

## Fixed image crop frame

Photo and profile crops share the same source-coordinate pan and zoom rules as the web. The frame stays centered while the image moves, and the same original-pixel crop is used for on-device output. The photo editor keeps its Free, Square, 4:5 and 16:9 icons, and avatar editors keep the circle guide. Both implementations omit the optional Free corner handles. Crop presets, pinch anchors, double-tap zoom, edge resistance, and the return from a pinch to a drag use the same geometry. Trackpad pinches use UIKit transform events on iPad, AppKit magnification events on Mac, and browser events on web.

The named `photo-editor-zoomed` screenshot matches the web reference. `ImageCropGestureUITests` checks frame stability, zoom, drag and the profile-sheet pinch on iPhone/iPad. The Mac target runs the photo gesture test using mouse clicks and drag. `ProfileCropTests` checks midpoint anchoring and edge clamping. Apple runtime and physical-device verification remain pending.


## Message selection (13 Dec 2026)

iPhone and iPad enable UIKit word selection after **Select text**. macOS keeps native mouse drag
selection and opens actions through a secondary click or the hover button. **Select messages**
puts both incoming and outgoing checkboxes in the left gutter throughout the chat.

`TranscriptionUITests` covers the touch selection modes for text and voice. The Mac test
`WideShellControlsUITests.testMouseHoldAndDragSelectTranscriptWithoutMessageMenu` covers a
primary hold and drag, copying a partial transcript, a Control-click and the hover button.
The web references capture `chat-select-text`, `chat-voice-select-text` and `chat-message-selection`.

### Chat place cards

The existing location sheet sends a place snapshot in the same encrypted chat
body on web and Apple. The `chat-place-card` web reference matches the
`ComposerSurfaceUITests` capture for name, category, two-line address and map
button order. Both clients can also open a basic card from the older OSM marker
message. Map tiles are absent from chat bubbles, so opening the conversation
does not send coordinates to a provider.

Apple's existing MapKit search supplies the address, category and coordinates
when available. MapKit results have no OSM identifier, so they omit that field.
Web Photon and Overpass results retain the OSM identity. On iOS/iPadOS the
Google Maps button checks for the installed app first. macOS checks for a
registered handler and browsers use the Google Maps universal link. The second
button is Apple Maps on Apple platforms and OpenStreetMap in other browsers.


### Voice messages: long pauses shortened before sending; transcript label (14 Dec 2026)

Replaces the receiver-side pause skipping of 13 Dec (loudness threshold, defeated by background
noise; Marco's test). Now the sender's device finds where nobody speaks with Silero VAD in the
shared Rust core (`crates/socialhub-vad`, C entry `sh_voice_pause_cuts`, model compiled in by
`apple/scripts/build-core.sh`), shortens gaps over 1.5 s to 0.5 s, re-encodes AAC with AVFoundation
(`VoicePauseShortener.swift`, kit `VoicePauses`) and sends the shorter file at once: no preview
step or "Send original" (Marco, 15 Dec 2026). While processing, both composers show the
localized “Removing pauses…” status (Apple `voice-shortening`, web status in the finishing
voice strip). The status clears when preparation finishes. Sent and received bubbles and
transcripts omit pause-removal text, including messages carrying the encrypted marker.
Receivers play the file as it arrived. Voice transcripts start with the grey
label "Transcribed on device:" (`voice-transcript-label`). Web: `voice-pauses.ts`,
`MessageComposer.tsx`, `ChatFiles.tsx` `.cf-transcript-label`.

Parity differences (allowed): model delivery (web downloads 1.25 MB once and lists it in Settings →
Storage, browser storage; Apple ships it inside the app); encoder (web WebCodecs keeps the
recording's AAC/MP4 or Opus/WebM and sends the original where the browser can't encode AAC; Apple
AVFoundation AAC). The status and bubble content match between web and Apple. Kit tests
`VoicePausesTests`; UI tests `VoicePlaybackUITests.testSendWhileRecordingShowsProcessingUntilTheShortenedRecordingIsSent`,
`testReleaseSendsTheShortenedRecording` (screenshots and web references `chat-voice-processing`
and `chat-voice-shortened`) and the received bubble and transcript check in
`TranscriptionUITests.testReceivedVoiceMessageWithoutTranscriptIsTranscribedAutomatically`
(screenshot `chat-voice-transcript-label`, web reference `chat-voice-transcript-label`).


### Signup and chat relationship verification

The shared clients use the same local password policy, required private-photo step and connection
state. The profile-link chat and profile read the active connection and live request states. The
private-photo and attachment pickers use the Apple system picker. A browser-generated transcription
is marked rough on Apple as well. Coverage is in `GuestSocialUITests`, `SecuritySettingsUITests`,
`ProfileLinksUITests`, `ProfileImagesUITests` and `OnDeviceTranscriptionTests`. Native execution and side-by-side proof are tracked in the GitHub Apple queue for the integrated revision.

- On-device summary queue (16 Dec 2026; kit `SummaryQueue.swift`, web `lib/summary-queue.ts`): one
  summary at a time (requested, then the open chat newest first, then other chats), a cancelled message
  never starts by itself again, a new model context per generation. Apple also queues the voice
  messages that are not on screen; the web queues the ones its open chats have shown (difference:
  the web list mounts the chat's messages, Apple's loads rows lazily).
- Local summary models (Marco, 16 Dec 2026; kit `LocalSummaries.swift`): AFM 3 Core Advanced where the
  framework reports it (on by default; built only with the OS 27 SDK), else Gemma 4 E2B on devices with
  8 GB or more (opt-in card or Settings switch), else no summaries at all. Qwen files are deleted at
  launch. Web difference: the web has only the browser's built-in model, so there is no card, download
  or storage row.

## One bottom sheet and one voice recorder (16 Dec 2026)

`Design/BottomSheet.swift` is the only surface that slides up (`SharedSheetGuardTests` fails on
`.sheet(` or detents). `VoiceStrip` is the recorder of both composers. It is a custom component,
not native detents, because a native sheet cannot blur the app behind it. Differences from web
(allowed, platform conventions): the attach choices are a sheet here, the web opens the browser's
file chooser; the Events "Navigate" chooser stays web-specific. The system confirmation for
resetting a profile link stays native.
- Summary rework (Marco, 17 Dec 2026): one pass in the sender's voice (kit `VoiceSummary`; old sentence picking removed).
  Names: space and event names (`KnownNames`) go to transcription and summaries; contacts' private names
  only to a correction kept on this device (kit `NameCorrection`, app `NameCorrections`), because
  transcripts and summaries are shared with the chat. Web differences: no name correction, so no
  "Restore original transcript", and no transcription vocabulary (the browser models take none).

## Catch-up nudges (18 Dec 2026; docs/specs/catch-up-nudges.md)

Kit `CatchUp.swift` (candidates, slots, weekly cap, synced state, lease, queue, words),
`CatchUpNotifications.swift` (local requests, action category, the app-group queue file), app
`Features/Chats/CatchUpScheduler.swift` (plans when chats change and every 15 min; books Tuesday
18:30 and Saturday 17:30 local notifications; the choices sync through `preferences.catch_up`) and
`CatchUpSettingsView.swift` (switch under Notifications, "Don't suggest this person again" on
profiles and contacts). The notification service extension (iPhone/iPad) cancels and re-books from the
queue when a message push arrives for a booked person's chat. Tests (written, run by the GitHub Apple
queue): `CatchUpTests`. Differences from web (allowed): the web has no notification, it shows the same
suggestion as a card above the chat list. Open: the filtering entitlement is not requested; on the Mac
the app re-plans when it runs (the extension queue is iOS only, like the other notification caches).

## Conference schedules (19 Dec 2026; docs/specs/conference-schedules.md)

Kit `Conference.swift` (models `ConferenceSummary`, `ImportedInfo`, tolerant decoding from the server
views, `Programme.days` (days, rooms, "Room to be announced" last), local schedule search, the
"At 40C3 · ticket required" result label), `ConferenceChanges.swift` (change notices; the announced
revision per starred session is remembered in UserDefaults), `ConferenceText.swift` (words, English and
German). `EventItem` gets `ticketRequired`, `room`, `cancelled`, `imported`, `conference`, `SpaceItem`
gets `kind` (community|venue), `EventBody` gets `ticket_required`. App: `AppModel+Conference.swift`
(schedule `GET /public/events/{id}/schedule`, search `GET /public/events/search?q=` from two characters,
starring, change check on launch and every 15 minutes through the reminders loop),
`EventScheduleView.swift`, `ConferenceParts.swift` (badges, change banner, imported footer, attribution).
The bundled `congress-40c3.json` snapshot is only the demo and offline fallback (used while the server told
nothing about a conference). Sessions are marked like community listings (the private Going and Interested
lists, never a server sign-up), so reminders, "My upcoming events" and peer marks ("Alex is interested in this
talk") work by event id. Reminders skip cancelled sessions. The Watch lists starred sessions in its events
(read one by one with `event_get`) with a cancelled/ticket line.

Strings: the shared words are the web's catalog entries in `events.json` (ticketRequired, cancelled,
atConference, atConferenceTicket, starNeedsConference, change*, importedFooter, openAtSource,
ticketRequiredCheck). A few Apple-only texts are not in the catalog yet (it lives under `frontend/`, which
this change did not touch): `ConferenceText` carries English and German itself and the bundle wins once
the key `conference.<name>` exists. Keys to add (namespace `conference`): selfOrganised, sessions,
interestedTalkOne, interestedTalkMoreOne, interestedTalkMoreOther, wasAt, sessionCancelled, scheduleSource.

Written but unrun (Mac runs no tests): `ConferenceTests` (kit: contract decoding with missing keys, ticket
payload key, days and rooms, midnight in the conference zone, cancelled, room pending, search, result label,
talk-interest wording, change notices, banner, reminders, peer marks, venue kind): 18 tests passed on Linux in a separate package with `CongressScheduleTests` (the full package's test discovery crashes there, existing); the kit and its tests build (`swift build --build-tests`, Swift 6.2); app, Watch and UI test files `swiftc -parse` only;
`CongressScheduleUITests.testSessionsAreStarredOnlyOnceTheConferenceIsMarked` and
`testImportedSessionPageHasTheFooterAndTicketBadge` (screenshots `conference-star-hint`,
`conference-starred`, `imported-footer`; the matching web states in `frontend/scripts/apple-reference.mjs`
still have to be added there).

Parity pass. Same as web: schedule days and rooms, pending rooms, cancelled and ticket labels, search,
attribution, star gate, footer, change banner, ticket toggle on any event, venue spaces. Allowed
differences: the change notification is a local notification (web: banner only, as in-app notices);
Watch shows the starred sessions (web has no Watch). Open: the web states for the new screenshots (above)
and the `conference` catalog keys (above).


### Contact profile and Edit contact rework (19 Dec 2026, owner feedback after TestFlight)

About me of a saved contact: the "Don't suggest this person again" row is gone; "Stop catch-up reminders for
<name>" lives in the "…" menus (connection menu; the imported contact's "…" next to the messenger row).
The messenger row is ONE horizontally scrolling row (`PrivateMessengersView` / `MessengerCirclesView`
`tiles: true`): the added ways (brown tiles, long press: jiggle, ×, drag to reorder, hint, Done; the row does not
scroll while editing), then the supported ones not added yet as greyed dotted tiles with a "+"; tapping one opens
the inline editor below (left-aligned field, keyboard per type, Save, Cancel; WhatsApp/Signal/Telegram prefill
the contact's phone). No Add tile, no type chips, no Edit tile (the pencil at the bottom edits). Invite: icon-only
person-plus button left of Message (`ProfileInviteAction`, `AppModel.inviteContact`, kit
`ContactInvite.inviteURL`): WhatsApp, SMS and email open with the text filled in, other messengers copy it and
toast "Invite copied – paste it in the chat"; Message (and the tiles, and Spotlight/Siri) only opens the chat.
Empty tab states carry a tab icon and an "Invite <name>" button; About rows use the shared `SectionHeader`.
Edit contact (`ContactFormView`): the profile's background in the header circle, labelled photo buttons under the
portrait, sections Name / Ways to reach (same tiles, phone and email included) / Where you met / Home / Birthday /
Notes, Save pinned as a bottom inset.
Written but unrun: `ProfileTests.testInviteFillsTextWhereTheMessengerAllows`; the UI tests adapted in
`ConnectFlowUITests`, `WideningCirclesUITests`, `ContactProfileUITests`, `ContactInviteUITests`, `AddContactUITests`.
Differences from web: the row scrolls horizontally in edit mode only via drag of tiles (web scrolls natively);
no Telegram prefill (its user links take no text); screenshots for the new states still have to be named in
`frontend/scripts/apple-reference.mjs`.

### Offline in-person QR (20 Dec 2026, owner request for Congress)

The share screen (iPhone, iPad, Mac) and the Watch show the connection QR made on the device: instantly and
offline ([offline QR](../docs/specs/offline-qr.md)). `LiveSession.runConnectionCodes` asks the core for the
current code and the next seven (`qr_code_local`), rotates through them by the clock every 25 seconds, and
syncs in the background at most every 10 minutes (key registration or rotation, profile publishing); the
server's code is used only until the device has registered its QR key. `ConnectionQR` parses both v1 and v2
codes. The Watch registers its own key during pairing (core `finish_device`), so it shows its code without the
phone. Kit tests: `testTheQRIsMadeOnTheDeviceAtOnceWithoutTheNetwork`,
`testWithoutAQRKeyTheServerCodeIsUsedUntilOneIsRegistered`, `testV2CodesParse`.
Parity pass: the same as web (local code first, the same batch rotation and background sync rule, no username in
v2 codes, same server errors). No differences; the views themselves did not change.

- Placement rules (owner, 20 Dec 2026): the view controls dock bottom left through `ViewControlsDock`
  (Posts, People, Events, Spaces and every profile tab, own or another person's). In the full-screen
  post viewer the "…" (report, hide) sits top right, drawn like the close button; like, comment and
  share stay in the side stack. `ViewControlsPlacementUITests` is written and unrun (screenshots
  `posts-view-controls-bottom-left`, `viewer-options-top-right`).

- Provable reports of chat messages (1 Jan 2027, docs/specs/report-evidence.md "Chats"): "Report message" in
  the message menu for other people's messages, the same dialog, thank-you toast and disclosure as the web
  (`ReportPostDialog`, `AppModel.reportMessage`); the shared core adds the proof. The notice for a strike from a
  message has its own title in the banner and in Moderation status. Kit:
  `testOnlyOtherPeoplesMessagesCanBeReported`, `testHiddenPostHeadingAndNotices`. No parity differences.

- The same message for everyone (1 Jan 2027, docs/specs/chat-same-message.md): the notice "This message can't be
  shown, because its two copies don't match" in the chat, the chat list and on the Watch, drawn like a deleted
  message and reportable, as on the web. Kit: `testOnlyOtherPeoplesMessagesCanBeReported`. No parity differences.

- Guest and Plus overview (1 January 2027), off behind `GuestPlus.released`:
  `PlansOverviewView`, `PlansOverviewArt`, `PlansOverviewUITests`. Not built on a Mac yet and not compared
  side by side. Allowed differences: prices come from the App Store, and the page shows none until they
  load; failures appear in the sign-up's own sheet instead of a line on the page.
- The sheet after the third person a guest met (1 January 2027), behind the same switch: `KeepSafe`
  (when, 30 quiet days), `KeepSafeSheet`, `KeepSafeUITests` (screenshots `<device>-<appearance>-keep-safe`).
  Not built on a Mac yet and not compared side by side. Allowed difference: the App Store's price, and no
  price line until it loads.
- When Plus ends (2 January 2027), behind the same switch: `PlusEndedSheet` (keep Plus, or go on with one
  device), `DevicePausedView` (a paused device keeps everything), `LiveSession.devicePaused`,
  `PlusEndedUITests` (screenshots `<device>-<appearance>-plus-ended-{choose,confirm,never,paused}`).
  Not built on a Mac yet.
- The sheet at a guest's limit (2 January 2027), behind the same switch: `LimitSheet`, `GroupLimit` ("Six
  people is a big group"), `FileLimitHost` ("This video is too big", with a smaller version), `PlanLimits`, `GroupChats.max`, `GroupLimitUITests` (screenshots
  `<device>-<appearance>-limit-{group,video,file}`). Guests start groups without a photo. Not built on a Mac yet.
  Before it is switched on: the join errors still say 20/20 (`problemGroupFull`).
- Signing up for Plus (1 January 2027), behind the same switch: `PlusSignup` (what each answer of the App
  Store leads to), `PlusSignupSheet`, `PlanStore.startSignup`, the account sheet's `plus` form,
  `PlusSignupUITests` (screenshots `<device>-<appearance>-plus-signup-{email,done,stopped,unconfirmed,error}`).
  Not built on a Mac yet, not compared side by side and never run against the App Store's sandbox. Allowed
  difference: the App Store's own payment sheet over the app instead of Stripe's page.
