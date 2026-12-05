# Voice playback like Telegram, transcripts in the bubble, the "Not sent" cause (5 Dec 2026)

Owner request (Marco, verified owner message of 5 Dec 2026, 13:12 UTC): the simulator check rerun,
Phase 2 on-device transcription with Voz, new playback requirements on web and Apple (smooth
played/unplayed waveform with seek, autoplay of consecutive voice messages from the same sender,
the first transcript line with "Show more"), and the "Not sent · Retry" investigation until the
cause is proven. Specs: [chat-files.md](../specs/chat-files.md) "Voice messages" and "Playback",
[voice-transcription.md](../specs/voice-transcription.md).

## What changed
- Core (`351dc0c`): an audio item may carry the sender's on-device transcript `{text, lang}`,
  validated (≤ 20,000 characters, a short language tag) and carried both ways by web-core.
- Web (`351dc0c`): `voice-playback.ts` (one voice message at a time, `nextVoice` for autoplay),
  `voice-transcripts.ts` (the sent or the account's saved transcript), `ChatFiles.tsx`: two layers
  of bars with the bright one clipped at the position every frame, the transcript's first line with
  Show more, "Open the app to transcribe" under received messages without one. Preview fixture with
  a generated tone. Specs `tests/components/chat-voice-playback.spec.ts`,
  `tests/flows/chat-voice-autoplay.spec.ts`.
- Apple (`d63fb50`): kit `VoicePlayback` (same rule) with `VoicePlaybackTests`; the bubble draws
  in a `TimelineView` (the player read every frame), ends through the player's delegate
  (AVAudioPlayer puts `currentTime` back to 0 at the end, so polling missed the end), pauses when
  another starts, the chat scrolls to the next one; transcript first line + Show more
  (`voice-transcript-more`). `VoicePlaybackUITests` (written, unrun).
- Voz Phase 2 on Apple (helper agent, `d7fc0c3`…`5830a47`): see voice-transcription.md "Status"
  and [voz-evaluation-2026-12.md](../reports/voz-evaluation-2026-12.md) "How integrated".
- Call transcription (D, helper agent): `18f13614` core (`transcribe` call signals, the encrypted
  call transcript message), `c8bede64` web (toggle with glow, Allow/Decline for everyone, stop
  keeps the section, transcript item in the chat; the web can't transcribe, so starting there says
  "Open the app to transcribe calls"), `05e3aa0f` Apple (same rules in the kit, `VozCallTranscriber`
  on the local mic after echo cancellation and on the remote track), `f70242d2` spec status and the
  privacy-policy paragraph (draft, for lawyer review: §201 StGB, GDPR), `e8ddec2e` phone call
  controls fit in one row with the sixth button.

## "Not sent · Retry": the cause (proven)
- Staging, 5 Dec 00:24:21 UTC: the 105,890-byte voice upload of account `61734183…` is complete,
  no message followed. No voice message from that account was ever delivered; its last message
  in any chat is from 3 Dec 15:04 (text, from its primary device).
- The account has its primary device (`device_id` = the account id) and four later sign-ins
  (`e7284624`, `2d9617e3`, `11e2c655`, `576ae8cc`). In all three of its chats the only commit and
  welcome are from the chat's creation (26/27 Nov, the welcome to the partner); none of the four
  later devices was ever added to any chat, and their key packages are unclaimed.
- A newly signed-in device reads chats from the archive (so everything looks normal) but can only
  encrypt once a device already in the chat adds it (`group_maintain`). That ran only when someone
  opened that very chat. Until then the upload completes and `chat_send_media` fails with
  `device_enrollment_pending`; Retry uploads again and fails the same way.
- Reproduced end to end: `crates/socialhub-server/tests/apple_core.rs`
  `a_newly_signed_in_device_sends_once_an_enrolled_device_adds_it` (E2B `shell` passed at
  `415c1cef4cf8`): the second device's upload is `ready`, the send fails with
  `device_enrollment_pending`; after the partner's maintenance (or the account's own first device's
  for a third device) it sends and the partner decrypts it.
- The only link not visible from the server is which of the four ids is Marco's iPhone (push tokens
  carry no device id). Apple's upload errors now show the code under "Not sent · Retry".
- Fix (`8943b33`, web and Apple): every chat is maintained in the background at most every 10 min
  (not only the open one), so the partner's or the account's other devices add a new device soon
  after they open SocialHub; a direct chat says "This device is being added to this chat … Until
  then you can read but not send." (new web-core op `chat_live_state`); the error has its own
  message; Apple resends what failed for this reason by itself once the device was added.
- Marco's current phone needs one of: his first device (whichever signed up on 26 Nov) or the
  chat partner opening SocialHub once with the new build.
- Not changed: a new device still can't add itself (MLS external joins would need GroupInfo on the
  server); the outbox is one slot per device, so one undeliverable pending change blocks the next
  send (`pending_outbox_requires_retry`), noted as a follow-up.

## Checks
- Voice playback and transcript fields: `E2B frontend passed` and `E2B playwright passed` (voice
  specs) at `d63fb50c`, `E2B rust-lint passed` at `b05c4bdc`; `web-core` at `b05c4bdc`: the voice
  real-backend specs pass, 23 failures elsewhere (other chats' areas: chat options, sign-up,
  community, group member picker, daily call limit text).
- "Not sent" reproduction: `E2B shell passed 415c1cef4cf8 2m28s`.
- Call transcription: `E2B frontend passed e8ddec2ea4db 1m37s`, `E2B playwright passed
  e8ddec2ea4db 2m24s` (transcription specs and `calls.spec.ts`), `E2B rust-lint passed
  f70242d285d0 1m56s`, `E2B rust-test passed 02656446df49 30m44s`; `web-core` failed(19) at
  `02656446` in community-catalog, connected, demo-filler, events, guest-preview, own-about,
  profile-backgrounds, tabs and onboarding-daily, none in calls or chats (the verification chat
  reports `E2B web-core passed 38a8d4eee9a9` on its revision).
- Kit: `swift build --build-tests` on Linux. The app files are compiled first by the next
  TestFlight build (riskiest points: WhisperKit resolution, the Background Assets extension, App
  Group signing, the WebRTC audio processing delegate and the `LKRTCPeerConnectionFactory`
  initializer, which changes the audio device setup for every call).
- Simulator check (`VoiceHoldUITests`, `VoicePlaybackUITests`, viewer, hang): **not run**. The loop
  `.local/apple-release/sim-check-loop.sh` retries every 10 minutes; every attempt so far ended
  "offline or asleep" because this dev server's Tailscale is logged out (not the Mac).

## Staging and TestFlight
- Staging: voice playback and the enrollment fix deployed from `7442a0ca`; call transcription is
  live since the verification chat's deploy at `73dad15c` (bundle `index-94DuA8KI.js`, checked for
  "Open the app to transcribe calls", the enrollment notice and Show more).
- TestFlight: none yet. socialhub-e3's build failed on the same Tailscale logout; once Tailscale is
  logged in again it builds `origin/main`, which contains all of the Apple work here.

## Follow-ups
- Outbox: one undeliverable pending change blocks later sends (`pending_outbox_requires_retry`).
- A new device can't add itself to a chat (needs MLS external joins).
- Before external testers: a Desert Ant API key (`DESERT_ANT_API_KEY`) and a reply from
  licensing@desertant.com about hosting the model for Background Assets.
