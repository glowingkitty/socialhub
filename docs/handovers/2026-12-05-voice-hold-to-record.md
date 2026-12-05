# Voice messages: hold to record, Apple waveform and hang, viewer autoplay (5 Dec 2026)

Owner requests (Marco, 5 Dec 2026, verified owner messages): the Apple voice bug (no waveform,
"Not sent, retry"), the hold-to-record model, the 971 ms Apple hang on a play tap, and Apple
full-screen video autoplay with sound. Spec: [chat-files.md](../specs/chat-files.md) "Voice
messages". Phase 2 (on-device transcription with Voz) is queued in
[voice-transcription.md](../specs/voice-transcription.md) and has not started.

## What changed
- Web `9fc7175`: hold to record (`voice-hold.ts`: 110 px left cancels, 80 px up locks, < 0.4 s is a
  tap that shows "Hold to record"), the mouse works like a finger, keyboard and screen readers
  record hands-free. 5-minute soft limit with a countdown for the last 30 s; at 5:00 the recording
  becomes the preview with a note. The waveform is resampled to fit (`fitBars`).
- Apple `bdfa318`, `29ea20b`, `da53e82`, `701be4f`:
  - `AudioSessionGate`: every session change runs off the main thread. Voice playback, the
    composer preview, recording start and resume use it, and play buttons update at once.
  - The same hold model (`VoiceHold` in the kit) and soft limit.
  - The bubble waveform is drawn in a Canvas, resampled to fit (`ChatFilesLogic.fit`).
  - The full-screen viewer plays at once with sound, also after a swipe; closing gives the feed
    back its muted ambient autoplay (helper agent, `29ea20b`).
- Both: "Not sent · Retry" shows the reason and the error code; Apple also logs it (`os.Logger`,
  subsystem `dev.socialhub.app`, category `chat-send`, codes only).

## Root causes
- **No waveform (Apple, proven from the code)**: the bubble drew 64 capsules with 2 pt gaps in about
  146 pt, so each bar was about 0.3 pt wide and invisible on every voice message, sent or received.
  The web clipped the tail on phones (1 px minimum width).
- **Hang (Apple)**: `AVAudioPlayer.play()` on the main thread activated the session implicitly
  (synchronous XPC). Only two buttons did that: the composer preview and the bubble. Both now
  activate through the gate first. The dSYM of 202612041029 is gone from the Mac (only the
  202612041958 archive is left; old archives are removed by the disk pre-flight), so
  SocialHub+4211580 could not be symbolicated. Marco's stack (Button → play → AudioSessionSetActive)
  matches those call sites.
- **"Not sent" (not proven)**: on staging, the 105,890-byte `chat_file` object of 00:24:21 UTC is
  complete, so the upload worked and `chat_send_media` failed.
  - Ruled out: the payload (the exact Apple op sequence for a 7 s message passes end to end in
    `crates/socialhub-server/tests/apple_core.rs`), the conversation (direct, both members active,
    no pending removal), the recipient (still exists) and the test-account erasure (it ran from
    00:26:36 to 00:26:59, after the failure).
  - Earlier sends in that chat on 3 Dec worked.
  - The server keeps no request logs. The new build shows the code under "Not sent · Retry". Ask
    Marco for a screenshot if it happens again.

## Checks
- E2B: `frontend` and `playwright` passed at `da53e82ff818`, `web-core` (real backend, voice between two accounts) passed at `5f993acc9318`, `shell` (Apple bridge op sequence) passed at `9f5930659b89`. Kit: `swift build --build-tests` on Linux (the Linux XCTest runner crashes
  in discovery, so kit tests are unrun here).
- Simulator: `SOCIALHUB_APPLE_MAC_TESTS=1 scripts/apple-remote-release.sh --tests-only --ios-only
  --only-testing …` for the voice, viewer and guest-mic tests on iPhone 17 and iPad. Requested by
  Marco (simulator check with a recording) and allowed by the 5 Dec simulator rule. `mac-check.sh`
  now records both simulators during filtered runs.
  - **Not completed.** The first run (build 202612050112, commit `701be4f`) hung in the kit tests:
    `CallEngine.startAdapting` spun on the main actor because the call tests' `noSleep` never
    suspends. That is fixed in `74ca6a3` (`noSleep` yields). I stopped the stuck `xctest` process
    and the run went on, but Claude Code then stopped the dev-server side for low memory, and the
    Mac side ended without UI results.
  - Not restarted: the memory notice says not to restart without being asked, and the Mac queue
    is busy with other chats' runs.
  - So the Apple voice and viewer UI tests (`VoiceHoldUITests`, `testPlayButtonsAnswerAtOnce` for
    the hang, `PostMediaViewerUITests.testViewerAutoplaysOnOpenAndAfterSwipe`) are still unrun.
  - Rerun when the Mac is free, with the same command plus `SocialHubUITests/VoiceHoldUITests`.
- TestFlight: no separate release from this chat. Another chat's release, build `202612050227` at
  `44ad740`, contains every Apple change here (`bdfa318`, `29ea20b`, `da53e82`, `701be4f`). The
  What to Test lines for voice and video are in `apple/TESTFLIGHT_NOTES.md`.
- Mac disk: 6 GiB free before the run; the pre-flight freed it to 16 GiB (the 40 GiB target was
  not reached with safe items).

## Staging
Web only, from `8a97ae2` (the deployed server) plus the voice web files: worktree
`.local/staging/wt-voice`, script `.local/staging/deploy-voice-hold.sh`, rollback image
`socialhub-staging-web:before-voice-hold`. The other chat's server and web commits since `8a97ae2`
(projects, event suggestions, about-me text) were left for its own deploy.

## Follow-ups
- The feed never sets the ambient category itself: before the viewer opens once, muted feed videos
  run in the default session and may stop other apps' music. Not changed here, because switching to
  ambient while a voice message plays would cut that message off.
- Retry re-uploads the file from `media_begin`. It could reuse the finished upload.
- No web reference state for the Apple voice screenshots in `apple-reference.mjs` (the pill has
  none either); the web proof `proof-steps/voice-hold.mjs` serves as the reference.
