# Your own profile edited in place, crop before upload, About me story, landscape (5 Dec 2026)

Owner requests (Marco, 5 Dec 2026, task socialhub-45 with two pasted additions): edit your own
profile in place, three picture sizes, Events and Projects tabs, crop on the device before upload,
landscape everywhere, and About me as a story with interests on web and Apple.

## What changed
- About me edited in place (web `OwnAbout.tsx`, `AboutField.tsx`, `own-profile.ts`; Apple
  `OwnAboutView.swift`, commit `62a6a79`): ways to reach you as circles with + and a "Show to
  everyone" option, a private and a public description, home city with the location picker; the
  "From" line shows only a city. No Edit profile button; camera badges on your own picture and
  background; the name edits inline from the header; the username moved to Settings. Your own
  Signal username has no link, so its circle copies it.
- Interests were missing on Apple because Apple's About me was not wired to the own profile; it
  now has an Interests panel with the inline editor (`62a6a79`).
- Picture sizes small / medium / large with a backfill plan, the same for backgrounds
  (`635f655` … `210b994`); the header uses medium, full screen uses large.
- Crop on the device before upload (web `2df6577`, Apple `fb16d238`, `cfb89a2b`): square + circle
  for pictures, wide + curved edge for backgrounds; only the cropped pixels are uploaded, EXIF
  stripped, sizes made from the crop. Replace and Reposition open the same editor. This fixed the
  header full-screen bug (it ignored `crop.header`).
- Events tab: empty texts, floating +, "Is it one of these?" duplicate check (`e20e3a7` … `1ea2958`).
- Projects tab: empty texts, +, project creation end to end; mixed photo/video for public projects
  fixed; a project loads by id (`3c03d0d`, `dbdcb49`, `7b6ed15`, `0411c02`, `27f71cd`).
- About me story (`d3599ad`, `1945ae5`, `7ba6e473`, spec fixes up to `59342dd`): about 36 prompt
  cards, a linked project card and highlighted photos from your own posts, in one free order
  (drag, edit, delete). Visibility per card, default "People you've met" (encrypted in the private
  profile); "Everyone" items go to the public profile and through moderation.
- Landscape on iPhone and iPad and the web at landscape phone sizes (`b022f70`, `691a734`,
  `0e7f7086`).
- Apple archive fix `29917cd6` (an escaping closure in `OwnAboutView`); TestFlight notes `89e55419`,
  `4acb78b1` (App Store Connect refuses "✓" in What to Test).
- Mac disk: Xcode's `XcodeDistPipeline.*` export temp folders (153, 15 GB) had filled the build
  Mac; `apple/scripts/mac-free-space.sh` step 1 now removes them (`90bf01da`).

## Owner corrections after testing (5 Dec 2026, afternoon)
- Messenger circles missing on Apple: `OwnSharedMessengersView` loaded in `.task` on a `Group`
  whose only child appeared after the load, so the task never ran. Now a container that always
  exists, with + and a hint when empty (Apple `0a7f283c`).
- One audience switch at the top of own About me ("People you've met" / "Everyone"), the
  explanation once under it; everything below shows and edits only that version (messengers,
  text, home city, story, name, interests); no per-field captions or hints. On Everyone, + adds a
  public link or shows an existing one; x hides it from everyone. A new story card takes the
  selected audience; moving a public card keeps private ones in place. Web `85a8654d`, Apple
  `0a7f283c`; reference states own-about-met / own-about-everyone / own-about-messengers-empty.
- The "Upload your picture again" prompt is removed (web and Apple); legacy two-size pictures are
  backfilled silently: public ones by the worker from the stored large picture, the own private one
  by the core on the owner's device inside the own `profile_image_status` (bounded retries,
  never fails the status; slower once). `24e8f72b`, `97170be0`, `80dceda8`; coordinated with
  socialhub-29's picture-check fix `8852a9ff`.

## Where it is
- Staging: server, worker and web from `e7d16947` (bundle `index-DrZxZZrc.js`, migration 0042;
  rollback images `before-own-profile` = the `bba6a353` deploy). Checked as a new guest on phone,
  laptop and landscape phone (note, + circle, no captions, no re-upload hint, no overflow).
  socialhub-29 deploys `8852a9ff` after it.
- TestFlight: 0.2.0 (202612050736) from `89e55419` (first profile build; also the post-quantum and
  community catalog build); 0.2.0 (202612051103) from `85a8654d` with the owner corrections; the
  final build from `16df5ac0` adds the backfill and socialhub-29's fix (see the done push).

## Tests
- E2B on `f8e76c6e`: frontend passed, rust-lint passed; playwright shards failed only on
  pre-existing or other chats' failures; rust-test failed on `calls.rs`
  `peer_key_package_pending`, fixed by the post-quantum chat in `020ce2f7`.
- E2B web-core on `bba6a353`: failed(1) against a pre-post-quantum baseline of 23 failures; the only
  new one is `stickers.spec.ts:26`; 5 earlier failures are fixed. `own-about`, `interests`,
  `message-requests`, `verification` passed on `911e72dc`.
- Apple: the app archives for iOS and macOS (TestFlight 202612051103). Simulator landscape run on
  iPhone 17 and iPad Air 11 (build 202612050915, owner-requested): 4 of 8 LandscapeUITests passed;
  the 4 failures are test navigation (a message request above People hides `person-lena`, a
  composer field not scrollable by AX, `share-profile` not found), not layout. XCUITest
  screenshots in landscape come out rotated and cropped; frames from the simulator recordings
  (rotated back) are the landscape proof. The web reference for landscape states is portrait, so
  `compare/summary.md` percentages are meaningless there (tooling defect).

## Open
- `stickers.spec.ts:26` (web-core) is new since the post-quantum work; not investigated here.
- The first own profile status with a legacy private picture runs the backfill synchronously
  (core transport is synchronous); a background step called by web-core and the Apple bridge
  after the status would remove that one-time delay.
- Kit tests failing on the Mac run: `ProfileTests.testHeaderLines` (expects the bare place; since
  `1d7117ec` it is "You met at …") and `VerificationTests` line 102; not from this task.
- Possible bug from the story helper: a met-only post shared before a connection is made does not
  reach that connection later. Not fixed.
- `connected.spec.ts` fails before and after this work (no entitlement step).
- Parity differences: native keyboard field behaviour; a custom check row instead of a checkbox;
  no public-profile view toggle on Apple; the Mac crop editor has no mouse-wheel zoom (defect, in
  `apple/README.md` "Pending web changes"); native drag and VoiceOver actions in the story; the
  photo post opens in `PostsMapDialog`; landscape safe areas and rotation.
