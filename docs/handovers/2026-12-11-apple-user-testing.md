# December 11 Apple user testing

## Changes and follow-up

| Report | Finding and change | Remaining check |
| --- | --- | --- |
| New email/password account | The login rework chat completed and its shared core is already on main. The native bridge accepted both a direct new account and a guest upgrade, then signed in a fresh device with the emailed second step. The Apple form now finishes immediately after authentication instead of waiting for an extra chat request. The input filters the email code the same way as the web. | Reproduce the reported failure in the iPhone Simulator with a clean account and record the displayed error and build. The shared-core test did not reproduce it. |
| iOS map crash | MapKit could receive invalid coordinates or out-of-range fitted camera spans. The People and Posts maps reject invalid points, constrain spans and handle an invalid camera zoom. The web People/Posts map also rejects invalid coordinates. | Reproduce the original crash and confirm which map and camera state caused it. Check the Simulator map with an empty list, zoomed out and with far-apart pins. |
| Split view closes on a tab switch | The Apple detail stack belonged to the tab being left. A wide-screen tab switch now carries it with the open detail and its history, matching the browser. | Compare iPad Simulator screenshots with the web reference. |
| Post input remains selected on scroll | The composer watched its full rectangle, which can remain visible after the text field scrolls out. Both clients now watch the field too and keep the draft. | Check keyboard dismissal and the saved draft in the iPhone Simulator. |
| Voice calling | GitHub had no reports. Searches of the development and production reported-issue lists found no December 10 SocialHub report. The live TestFlight feedback reader requires the build Mac, and SSH was unreachable. | Retrieve the matching report, then reproduce its exact symptom on Simulator and web before changing call behavior. |
| Slow profile images and post cache | A cold private thumbnail on E2B took three requests and spent 11.18 ms in transport versus 1.69 ms in all other client work, including decryption and integrity checks. The browser and app now keep recent author thumbnails in their existing account-scoped sealed feed cache and reuse matching revisions. Cached posts retain up to 12 MiB of card media, with thumbnails for at most ten authors at 128 KiB each. Duplicate browser card downloads and duplicate Apple profile-size requests share one load. | Time the original device/network conditions separately from the isolated E2B measurement. |

## Evidence

- `E2B playwright passed 58ab670f5484 1m54s` — 52 checks passed.
- `E2B rust-test passed 405d7081daa8 6m28s` — new account and guest upgrade followed by password sign-in on a fresh Apple bridge.
- `E2B rust-test passed 382b49898bfe 4m28s` — private profile timing and image integration.
- `E2B proof passed 4f5c3177f63e 1m34s` — post composer focus.
- `E2B proof passed 7de398b99c8d 1m45s` — map and open chat across tabs.
- Browser evidence is in the dev host's gitignored `.local/marco-dec11-proof`. The app and Simulator tests still need the build Mac.
