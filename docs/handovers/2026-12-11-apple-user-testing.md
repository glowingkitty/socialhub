# December 11 Apple user testing

## Changes and follow-up

| Report | Finding and change | Remaining check |
| --- | --- | --- |
| New email/password account | The login rework chat completed and its shared core is already on main. The native bridge accepted both a direct new account and a guest upgrade, then signed in a fresh device with the emailed second step. The Apple form now finishes immediately after authentication instead of waiting for an extra chat request. The input filters the email code the same way as the web. | Reproduce the reported failure in the iPhone Simulator with a clean account and record the displayed error and build. The shared-core test did not reproduce it. |
| iOS map crash | MapKit could receive invalid coordinates or out-of-range fitted camera spans. The People and Posts maps reject invalid points, constrain spans and handle an invalid camera zoom. The web People/Posts map also rejects invalid coordinates. | Reproduce the original crash and confirm which map and camera state caused it. Check the Simulator map with an empty list, zoomed out and with far-apart pins. |
| Split view closes on a tab switch | The Apple detail stack belonged to the tab being left. A wide-screen tab switch now carries it with the open detail and its history, matching the browser. | Compare iPad Simulator screenshots with the web reference. |
| Post input remains selected on scroll | The composer watched its full rectangle, which can remain visible after the text field scrolls out. Both clients now watch the field too and keep the draft. | Check keyboard dismissal and the saved draft in the iPhone Simulator. |
| Voice calling | GitHub had no reports. Searches of the development and production reported-issue lists found no December 10 SocialHub report. The live TestFlight feedback reader requires the build Mac, and SSH was unreachable. | Retrieve the matching report, then reproduce its exact symptom on Simulator and web before changing call behavior. |
| Slow profile images and post cache | Across two isolated E2B runs, a cold private thumbnail took three requests and spent 11–16 ms in transport versus 1.7–2.4 ms in all other client work, including decryption and integrity checks. The browser and app now keep recent author thumbnails in their existing account-scoped sealed feed cache and reuse matching revisions. Cached posts retain up to 12 MiB of card media, with thumbnails for at most ten authors at 128 KiB each. Duplicate browser card downloads and duplicate Apple profile-size requests share one load. | Time the original device/network conditions separately from the isolated E2B measurement. |

## Evidence

- `E2B playwright passed fc9490fd12c5 2m05s` — 52 checks passed.
- `E2B rust-test passed 405d7081daa8 6m28s` — new account and guest upgrade followed by password sign-in on a fresh Apple bridge.
- `E2B rust-test passed 8c6511f824ad 7m00s` — thumbnail revision, timing and image integration.
- `E2B web-core passed 58ab670f5484 11m33s` — offline restart and recovery against the real backend.
  The recording shows the saved post and chat, plus a transient transport-error toast while reconnecting.
- `E2B proof passed 4f5c3177f63e 1m34s` — post composer focus.
- `E2B proof passed 58d464b9e218 1m49s` — map and open chat across tabs.
- Browser evidence is in the dev host's gitignored `.local/marco-dec11-proof`. The app and Simulator tests still need the build Mac.

## December 12 TestFlight follow-up

- TestFlight processed SocialHub 0.2.0 build `202612120018`, revision `cce94d96e35f`, for iOS and macOS. It contains `ae3b25f441ba`.
- App Store Connect confirmed the three December 10 reports on build `202612072339`. The map crash trapped while resolving a SwiftUI environment value. A saved-contact photo on a People map pin used a required model lookup inside MapKit-hosted content. The follow-up gives the annotation its model explicitly and makes the photo refresh optional when no model is provided. The existing saved-contact photo test now reopens the map and checks the pin again. The Swift kit built and the changed native files parsed. Simulator reproduction remains open.
- The voice-call report is tracked in the December 10 direct-call investigation. That work reproduced a staging STUN reachability fault. The original connection's signaling had expired, and paired Apple/browser verification remained open.
- The login feedback screenshot shows the password entry screen. It does not establish a failing request or an error code. The new-user regression and the remaining native reproduction are still separate evidence.

## December 12 web verification

- `E2B playwright passed 42f2847b9407 2m16s` — 38 checks passed and two skipped across the split pane, People map, post composer and feed cache.
- `E2B web-core passed 42f2847b9407 12m30s` — Chromium passed the password and email-code flow, direct audio and video after signaling loss, and offline restart.
- The exported offline recording shows the saved post and chat and a transient `transport_failed` toast. The run did not export a call recording or independently verify public staging STUN reachability.
- Under the December 12 policy, Simulator checks are skipped while the repository is private. The Chromium login and call checks do not reproduce the original Apple reports.
- TestFlight processed build `202612121139` of SocialHub 0.2.0 for iOS and macOS from `81fe428254cc`. It includes the saved-contact map annotation fix in `5c3a1bcc217d`. The two E2B results above cover `42f2847b9407`.
- `E2B playwright passed 81fe428254cc 1m53s` — 38 checks passed and two skipped on the exact TestFlight source revision.
- `E2B web-core passed 81fe428254cc 12m10s` — Chromium passed password login, direct audio and video during signaling loss, and offline restart. The exported offline recording again shows the saved post and chat and the transient `transport_failed` toast. The call test verified live media through packet counters and exported no audio recording. The native login and voice reports remain unverified.
