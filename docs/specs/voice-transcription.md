# On-device transcription (Phase 2: voice messages implemented on Apple, 5 Dec 2026)

Owner decision: Marco, 5 Dec 2026 (verified owner message). Starts **after** the Apple voice-message
fix and hold-to-record are shipped. Native Apple apps transcribe; the web makes only rough transcripts
on request (Whistle, "Web" below; Marco, 7 Dec 2026). This replaces
the "Transcripts" section of [chat-files.md](chat-files.md) once built (receiver on demand → sender
automatically, receiver as fallback).

## Hard requirement
Audio and transcript content never leave the device unencrypted. Any vendor SDK telemetry is
verified (what it sends, when), disabled where possible, documented here, and reported to Marco
**before shipping**; no audio or text may ever be part of it.

## A. Model: Voz by Desert Ant Labs (Marco's choice, 5 Dec 2026, verified owner message)
- Voz (desertant.com): on-device speech recognition, ~10 min of audio in ~2 s on an iPhone, word
  timestamps, 25 languages, ~337 MB (NVIDIA Parakeet TDT 0.6B v3 underneath).
- To do first (Phase 2 step 1): read its docs and model card; verify and document exactly what
  telemetry the SDK sends (and when), disable it where possible, and make sure audio and transcript
  content can never leave the device; check the licence for a commercial app. **Report to Marco
  before shipping.**
- Marco's clarification (5 Dec 2026, verified owner message): **implement and test Voz without
  waiting for approval.** Free use up to a number of users with fees beyond that is fine. Basic
  device telemetry (usage counts, device/model info, errors) is acceptable. Hard lines only: no
  audio, no transcript text and nothing derived from the content ever leaves the device, and the
  app's privacy promise stays intact. Write the findings (licence and pricing terms, exactly what
  the telemetry sends, how it was verified that no content leaves) into the handover and the
  privacy policy draft. Stop and ask only if it is fundamentally broken: the SDK sends audio or
  text off the device, the licence forbids this use outright, or it can't run on the supported
  devices. Then say why and fall back to a Whisper-class model under the applicable model download policy.
- Open point to note in the handover (not a stop): the planned AGPL-3.0 licence of SocialHub and a
  proprietary SDK; record how it is linked and what that means for going public.
- Known from the evaluation in chat-files.md (30 Nov 2026), to re-check against the current terms
  and raise with Marco: the Desert Ant Labs Source-Available License 1.2 is not open source and
  conflicts with the planned AGPL-3.0; production needs an API key; every model load runs a
  network licence check (install id, app id, no opt-out); fully offline use needs a separate
  custom licence.

## B. Delivery
On Apple, Voz and WhisperKit exceed 30 MB. Request transcription from a received voice message or open Settings → Storage, then confirm the one-time download after reviewing its size. Downloads wait for an unmetered connection and show a progress ring. Installed models are reused, and deleting one in Storage requires consent before downloading it again.

## C. Voice messages
- The **sender's** native device transcribes right after recording and sends the transcript
  end-to-end encrypted inside the same message as the audio. No editing step.
- On web, iPhone, iPad and Mac, the bubble shows the full transcript under the waveform and
  duration. When an on-device summary is ready, the sparkle and summary replace the transcript.
  “Show transcript” switches to the transcript and “Show summary” switches back. While audio
  plays, the transcript can follow playback until the user chooses a view.
- Recordings with more than five lines of transcript or at least ten minutes are eligible.
  Long text chat messages use the same presentation when their text exceeds five lines.
  Apple uses an explicitly downloaded and selected local model. The web uses the browser's Summarizer API only
  when the browser already has an on-device model available. Audio is never input to a summary
  model. Prompts stay on the device. Accepted results sync as encrypted companion messages.
- A participant device automatically transcribes eligible audio during chat sync or when the
  message is opened and has no transcript. It publishes the result as an end-to-end encrypted MLS companion
  associated with the original message ID and audio index. The first valid companion wins and is
  projected into the original bubble. The shared transcript can feed the existing summary flow.

### Web: rough transcripts in the browser

The sending browser starts Whistle after sending. A receiving browser can also transcribe missing
audio once the chat’s auto-download policy allows it or the person downloads it. The model
(16.9 MB) is loaded from SocialHub, hash-checked and cached. The browser decodes and resamples
the audio locally. A Whistle result is marked as a rough transcript on every device. When no
device can make one, the recording remains playable.

### Previews (Marco, 7 Dec 2026)
- When the last message in a chat is a voice message (sent or received), the **chat list** shows
  the start of its transcript with a mic and the length, up to two lines:
  `🎤 0:07 · Hey, are we still meeting…`. The other person can still listen or read.
- Without a transcript yet: `Voice message · 0:07`; the line updates by itself once one exists
  (the receiver's fallback, made on this device, or this account's saved one).
- The transcript never leaves the device in the clear: it is the one inside the end-to-end
  encrypted message, or this account's end-to-end encrypted saved fallback. Nothing is sent to a
  server for the preview.
- The encrypted chat-list cache (`docs/specs/chat-list.md`) keeps the transcript with the cached
  last message (also the saved fallback), so the line shows at once on the next launch.
- **Notifications**: the sender's device seals the same line into the notification preview
  (`docs/specs/push-notifications.md`), so the Notification Service Extension and the web service
  worker show `🎤 0:07 · …` (cut to 140 characters). A voice message sent before its transcript
  was ready (the sender waits up to 10 s after Stop) notifies `Voice message · 0:07`.
- Web: shows the transcript when one exists (sent with the message or this account's saved
  fallback), else `Voice message · 0:07`. iPhone, iPad, Mac and Watch alike.
- Code: core `notifications::voice_preview`, web `voice-preview.ts` (+ `useListVoiceTranscript`),
  Apple `ChatMediaLogic.voicePreview` / `ChatList.preview(_:name:transcript:)`.

## D. Calls (voice and video, one-to-one and group, local processing)
Marco's correction of 5 Dec 2026 (verified owner message) replaces the first version of this part;
his decision of 12 Dec 2026 adds the elected device, group calls and AI summaries (below).

- A "Transcribe" toggle in the call controls.
- When one participant turns it on, every other participant gets a small inline prompt: "Allow this
  call to be transcribed on device?" with Allow and Decline. Transcription starts only once **all**
  participants have allowed it; if anyone declines, it doesn't start.
- **One** device transcribes the whole call (see "Which device transcribes"), not each phone its own
  speaker; web and app participants mix.
- While active, the toggle shows as active with a subtle glow for everyone: a constant reminder that
  the call is being transcribed and stored.
- **Any** participant can tap the toggle to stop it. It stops at that moment and everything
  transcribed so far is **kept**, so people can transcribe sections and talk off the record without
  ending the call. Turning it on again asks everyone again; each part is saved as its own section.
- Anyone who joins mid-call must allow it first, or transcription pauses.
- After the call, the transcript sections are synced end-to-end encrypted into the chat for all
  participants, and they can be deleted.
- At call end the same device writes an AI summary on device ("Summaries").
- Everyone sees that transcription and the summary are on: the glowing toggle and a line such as
  "Transcribing on Lena’s device · AI summary at the end".
- Consent texts go into the legal docs, flagged for a lawyer's review (German §201 StGB, GDPR).

### The transcript in the chat and its quality (Marco, 12 Dec 2026, evening)

- **One continuous transcript, no sections.** The record still carries a section per stretch of
  transcription (wire format unchanged), but the chat shows one list: each line with its time
  (counted from when transcription first started, `0:05`, `1:02:03`), the speaker's small picture
  and name. The message line is just "Call transcript" (core `call_transcript_line`).
- **Collapsed by default** to the first three lines (two lines of text each), with "Show full
  transcript · N lines". Expanded, a **Download** button makes a text file on the device ("Call
  transcript · <date>", a blank line, then `[0:05] Name: text` per line; `SocialHub call transcript
  <date> <time>.txt`) and hands it to the share sheet (iPhone, iPad, phone browsers) or the save
  panel / a download (Mac, desktop browsers). Nothing is uploaded. Web `transcript-view.ts`, Apple
  `CallTranscriptRecord.entries` / `CallTranscriptFile`, shared vectors
  `frontend/tests/unit/call-transcript-file.vectors.json`.
- **Same model and settings as voice messages.** Call transcripts were much worse than voice
  messages because calls used a different path: on Apple a separate Voz *live* session fed 10 ms
  chunks (little context, streaming decoder), on the web 1–14 s pieces cut at every half-second
  pause, resampled live to 16 kHz with the app's UI language as the hint. Now each speaker's stream
  (own microphone after echo cancellation, each participant's decoded track) is kept separately at
  its own sample rate, cut into pieces at a pause (Apple 45–90 s, web 20–60 s) and transcribed by
  the voice messages' model with their settings: Apple `SpeechModelStore.speech` (Voz, WhisperKit
  fallback) reading a 16-bit WAV of the piece from the temporary folder (deleted right after);
  web Whistle on the piece resampled offline like a voice message file, with the browser's
  language as the hint. Audio and text never leave the device.
- **Quality checks.** SocialHubKit `CallSpeechTapeTests`: the same fixture audio as a voice message
  file and as a call (10 ms chunks with jittered arrival through the tape and
  `CallPieceTranscriber`) reaches the model losslessly and gives the same words at the same
  times. Web `tests/quality/call-transcription-quality.spec.ts` (`scripts/e2b.sh
  transcription-quality`): a real speech clip through a WebRTC connection, transcribed by the real
  Whistle model, compared with the voice-message transcript of the same audio and with the old
  short pieces.

### Which device transcribes (Marco, 12 Dec 2026)

- Every device in a call says what it can do in a sealed `transcribe` signal with `state: "cap"`,
  `level` and `power` (core `calls::signal_ok`; nothing else rides along). Levels: **4** is reserved for older clients, **3** the app with a selected offline
  summary model, **2** the app with its speech model only, **1** a
  browser on a computer (rough, Whistle), **0** none (phones' and tablets' browsers, the app before
  its speech model is ready). Power: **2** a Mac or charging, **1** on battery, **0** low battery
  (< 20 %) or Low Power Mode.
- Every device sorts the participants the same way: level, then power, then the smaller participant
  id (`transcriberOrder`/`transcriberOf` in `transcribe.ts`, `CallTranscribe.transcriber` in
  SocialHubKit, same JSON vectors). The first one transcribes while the run is active.
- It hears its own microphone (after echo cancellation) and every other participant's decoded
  audio stream, which it already receives separately (one-to-one: the remote track; group mesh:
  one track per person), and labels each line by its stream (account ids on the wire). Lines are
  merged per speaker at pauses over 1.6 s (`transcriptLines` / `CallTranscriptLines`).
- Handover: when the elected device leaves, or fails and says so (`cap` with level 0), every device
  recomputes and the next one starts at once. Each device keeps the sections it transcribed and
  posts them when the call ends for it (a handover can give two transcript messages for one call;
  both carry the call id). Who turned it on no longer matters for who transcribes: the requester
  leaving doesn't end the run while two or more people remain.
- Anyone may turn it on when some device in the call can transcribe (the toggle is greyed out only
  when none can, with the "Get the app" note).
- Browser transcription (evaluated 12 Dec 2026 from the Whistle measurements in
  [speech-to-text-models.md](../reports/speech-to-text-models.md#whistle-for-the-web-app-measured-11-dec-2026)):
  about twice the app's word errors (en 12.8 %, de 20.4 %), 0.09× real time per stream on a desktop
  CPU (3 beams) but 0.24–0.39× per stream on a throttled phone stand-in. A computer keeps up with a
  mesh call's streams; a phone browser doesn't. Decision: a browser on a computer is level 1 and
  transcribes only when no app in the call can; its transcript is marked "Rough transcript · made in
  a browser" (`rough: true`), and it makes no summary.
- The browser cuts each stream at pauses (≥ 1.2 s of audio and 0.5 s of quiet, at most 14 s), skips
  silent pieces and transcribes them one at a time in the Whistle worker
  (`frontend/src/lib/calls/call-transcriber.ts`).

### Summaries (Marco, 12 Dec 2026)

- At call end the elected device, when it can (level ≥ 3), summarizes available complete transcript
  parts on device with the selected model. Available trial models and measurements are in the
  [local summary model evaluation](../reports/local-summary-models.md).
- The summary syncs as a separate end-to-end encrypted companion. Its existing `bullets` field
  holds one paragraph, with the exact installed model identified in `model`. Its card offers
  “Show transcript” and “Show summary.” Only the original conversation content appears in the chat list.
- No capable device at call end: the transcript is posted alone and shows "The AI summary is added
  once a device that can make one opens this chat." The first participant's app with a selected local model that opens the chat (a speaker in that transcript) writes it then. Two devices
  racing write two; the chat shows the first.

### The call card (Marco, 13 Dec 2026)

- One call used to leave several chat entries ("Voice call started", the line with its length,
  "Call transcript", "AI summary of the call"). The chat now shows **one card per connected call**.
  The messages on the wire are unchanged (still separate, end-to-end encrypted); the card is
  presentation only: web `frontend/src/lib/calls/call-card.ts` + `CallCard.tsx`, Apple
  `CallCards` (SocialHubKit) + `CallCardView`, the same rules checked against the shared vectors
  in `frontend/tests/unit/call-card.vectors.json`.
- Grouping: a "started" line and the next line with a length of the same kind (voice or video,
  one-to-one or group) are one call; a transcript goes to the latest call of its kind without one;
  a summary goes to the card whose transcript names its call (a second summary of the same call
  is not shown). The card sits where the call's first message is, on the caller's side.
- Header: call icon, "Voice call" / "Video call" / "Group voice call" / "Group video call", the
  start time, and the length ("12 s" under a minute, "4 min 12 s", "1 h 2 min"); a call still
  running has no length yet.
- Under it, one of:
  - the AI summary with the sparkle (shown by default), then "Show full transcript";
  - "Summarising…" with the sparkle while a summary is expected: an app transcript for up to two
    minutes after it arrived (summaries normally follow within seconds);
  - when no summary will come (a browser transcript, or none arrived within two minutes): the
    first two lines of the transcript as a preview, then "Show full transcript";
  - with no transcript: nothing (just the call details).
- "Show full transcript" opens the continuous transcript (time, small picture and name per line,
  no sections) and only then shows Download; "Show less" closes it again.
- Missed, cancelled, declined, busy and failed calls keep their own compact line.

### AI summaries: rules, Summarize and sync (Marco, 14 Dec 2026)

Replaces the bullet summaries. Shared rules: SocialHubKit `VoiceSummary`, web `#lib/message-summary`,
checked by `frontend/tests/unit/message-summary.vectors.json` (both platforms).

- **When**: automatically only for voice messages (and calls, by the transcribing device) of about six
  lines or more (280 characters or 50 words). Text messages and PDFs only with **Summarize** in the
  message menu (also voice messages and call cards: **Summarize again**). The entry shows only when an
  on-device model exists (a selected native download or the browser's
  built-in Summarizer).
- **What**: One plain paragraph of 1–2 complete sentences in the message’s language, without bullets or speaker labels. The outcome, not a play-by-play:
  what is decided, what is asked of the listener (who, what, when), the final time and place. When the
  speaker corrects something ("16:30… no, probably 17:00"), only the final version.
- **Checked**: kept only when complete (ends with a full stop, no "…", no list), not over 40 % of the
  original, within the sentence limit, and without novel numeric expressions. Apple also checks
  the detected language and named entities. Rejected outputs get one retry, then show the full text.
- **Progress**: "Summarising…" with a bar (real progress through a PDF's pages and the chunks) and
  Cancel. PDFs up to 30 pages are read whole; longer ones by their outline and section starts.
- **Sync**: a summary is an end-to-end encrypted chat message beside its original (core
  `message_summary_record`: `{target, part, text, model, again}`; calls keep `call_summary` with
  `again`). Every device of every participant shows it on the original, devices without a model too,
  and new devices get it with the history; the server sees only ciphertext. The latest **Summarize
  again** replaces it for everyone; otherwise the first one wins when several devices raced (a device
  checks again before sending and does not resend). Unsent ones (offline) stay sealed on the device and
  go out later. They never notify and never show as their own entry; a summary without its message or
  call is hidden. Small grey attribution names the selected local model or the browser’s built-in
  model. Legacy Apple Intelligence companions are hidden and their device summary cache is cleared.
- **Why the Mac summary stayed on the Mac** (before this change): voice and text summaries were made
  and kept on each device; only call summaries were sent to the chat.

## Status and implementation decisions (5 Dec 2026)

Implemented in the Apple app (iOS, iPadOS, macOS; written, built only on the Mac for TestFlight,
tests written but unrun per the owner rule). Web shows the sender's or a saved transcript and
otherwise offers "Transcribe here" for a rough one ("Web" above). D. Calls
is implemented on web and Apple (status in D below). How Voz is wired and why:
[voz-evaluation-2026-12.md "How integrated"](../reports/voz-evaluation-2026-12.md#how-integrated).

**A. Model**
- Voz through SwiftPM `desert-ant-core` (products `Voz`, `DesertAnt`), **pinned exactly at 6.0.1**
  (asked for "from 6.0.1"; the telemetry review covers 6.0.1 only, so a bump needs a re-read of
  `Sources/Usage`). Model `desert-ant-labs/voz` at `v0.5.0`. Not in the Watch app (its target
  compiles no transcription source and links no Desert Ant product).
- `DesertAnt.fasterNeuralEngineCompile = false` before the first load; `DesertAnt.configure(apiKey:)`
  from Info.plist `DesertAntAPIKey` = build setting `DESERT_ANT_API_KEY` (empty by default). **No key in the build**
  (Marco, 5 Dec 2026): in the SDK source (6.0.1, `Sources/Usage`) the key is optional
  (`hostProvidedApiKey()` returns nil without one, and models load and run), and its README says
  "You can build and test without a key". The same README says "An app in production needs an API
  key. Keys are free" (platform.desertant.com); the licence 1.2 and terms §3/§20 count testers
  outside the company as production use, so a free key is needed before external TestFlight
  testers or the App Store (docs/reports/speech-to-text-models.md); it is this one build
  setting, which the TestFlight script passes from the Mac's environment when set (redacted from
  logs). The model downloads directly from `huggingface.co/desert-ant-labs/voz` through the SDK after consent.
- Engine per device: Voz has no language detection and no language parameter. The app picks the
  engine from the device's first preferred language: Voz when Voz covers it (25 languages), else
  WhisperKit (≈ 99 languages, detects the language itself). The transcript's `lang` is recognised
  from the text on device (NaturalLanguage, ≥ 60 % confidence; else none), never guessed from the
  device language. A Voz result recognised as a language Voz doesn't cover (Voz then produces
  "confident nonsense"), or a Voz failure, is redone with WhisperKit when its model is present.
- The model is loaded once and kept (first load after a download specialises it for the Neural
  Engine, 10–30 s; pre-loaded right after the download), and dropped on a memory warning.

**B. Delivery**
- The Background Assets extension stays parked because Voz is above the automatic download limit.
- Apple checks for an existing installation at launch. Missing models download only after consent, using the SDK’s Application Support location over Wi-Fi or other unmetered connections. The same confirmation and progress appear from the voice message and Storage.
- Storage lists the installed models and their on-disk sizes. Delete removes the files and clears consent for that model.

**C. Voice messages**
- Sender rule (`SenderTranscriptRule`): when Stop or hold-to-record release ends a recording, the
  app transcribes it at once off the main thread, if the model is ready (else: no transcript).
  Sending shows the bubble at once ("Preparing…"); the upload waits for the transcription only
  while it runs and at most until **10 s after Stop**, then sends with or without it. An empty
  result is no transcript. No editing step. A recovered draft is transcribed when it comes back.
- A message without a transcript triggers `ensureTranscript` when eligible. The client queues
  the local model and sends an encrypted chat companion with the first valid result.
- Seam for the bubble (on `AppModel`, see `SpeechModelStore.swift`): `transcript(for:index:)`,
  `transcriptionModelState`, `ensureTranscript(for:index:)`.
- UI tests use a fake engine behind `-SHTestTranscriber` (plus `-SHTestTranscriberDownloading`).
- Legal: the privacy policy draft describes on-device processing, the Hugging Face download and the
  Voz licence check (exact fields), flagged "Draft — for lawyer review (§201 StGB, GDPR)". The
  About screen of the Apple app carries "Voz by Desert Ant Labs" (link to desertant.com) and the
  NVIDIA Parakeet CC BY 4.0 credit. Licence audit: [licence-agpl.md](../reports/licence-agpl.md).

**D. Calls** (5 Dec 2026: core, web and Apple)
- Consent state machine: one pure step function with the same rules in TypeScript
  (`frontend/src/lib/calls/transcribe.ts`) and Swift (SocialHubKit `CallTranscribe.swift`), run
  against the same JSON vectors (`frontend/tests/unit/call-transcribe.vectors.json`). It lives in
  the clients, not the Rust core, because the call screens step it synchronously from sealed call
  signals; the core validates and carries the signals and the transcript. Status: `off`,
  `asking` (this device allowed, waiting for others), `asked` (this device must answer), `active`
  (everyone in the call allowed), `paused` (someone joined who hasn't allowed yet). A decline
  ends the request and shows "X declined transcription" to everyone; a stop ends the section at
  once and keeps it; a new request has a new section id. Group-call joins are in the machine only
  (calls are one-to-one today).
- Signals: a new sealed call signal kind `transcribe` with `state` ∈ request, allow, decline,
  active, paused, stop, a short `section` id and the `requester`; the core
  (`socialhub-client-core` `calls::signal_ok`) refuses any other key or value on send and on
  receipt.
- Transcribing (5 Dec, replaced on 12 Dec by "Which device transcribes"): only the requester's device, and only in the app. Apple: `VozCallTranscriber`
  runs two `VozLiveTranscriber` sessions, one on the microphone after WebRTC's echo cancellation
  (a capture post-processing hook on the factory's audio processing module) and one on the other
  side's decoded audio (an audio renderer on the remote track); the two streams give the speaker.
  Muting stops the microphone's stream. Words are merged into lines per speaker at pauses over
  1.6 s (`CallTranscriptLines`). A device that can't transcribe (the web, or the app before its
  speech model is downloaded) shows the toggle greyed out, not hidden (Marco, 5 Dec 2026). A tap
  explains: on the web "Transcription runs offline in the SocialHub app. Get the app to transcribe
  calls." with "Get the app" linking to `APP_URL` (`VITE_SOCIALHUB_APP_URL`, until set Apple's
  TestFlight app); in the app "Transcription runs offline on this device. The speech model is still
  downloading; try again once it's ready." (a popover; readiness is read again on every tap). Both
  add "You can still allow it when someone in the call starts it.": such a device shows the
  prompt, the glow and the status, can allow, decline and stop.
- Speaker labels come from the audio source, not from telling voices apart: the transcribing
  device runs one Voz session on its own microphone (after echo cancellation, so the other side
  from the speaker isn't heard twice) and one on the call's remote audio track. Words from the
  microphone are labelled with the transcribing person, words from the remote track with the
  other person (calls are one-to-one). The other person needs no app or model: their voice reaches
  the transcribing device as the call's remote audio. Two people talking into one phone get one
  label; group calls (phase 3, SFU) will give one remote track per participant, so the same rule
  labels each of them.
- After the call: the transcribing device sends one end-to-end encrypted chat message per call
  (`call_transcript_record`, body `{text: "Call transcript · N sections", call_transcript: {call,
  media, sections[{started_at, seconds, lines[{speaker, at, text}]}], truncated?}}`); at most 20
  sections, 2,000 lines, 120,000 bytes (10,000 for guests); what doesn't fit is cut at the end and
  marked. It can't be edited or forwarded; it can be deleted like any message. Speakers are
  account ids on the wire and people in the UI ("You" or the name). No summaries.
- UI: the Transcribe toggle before End call (glows while on, dashed while asking), the inline
  prompt or a status line above the controls, a "Transcribing" tag on the minimised pill, and the
  transcript item in the chat with expandable sections. Demo: `?transcribe=N` on the web,
  `-SHTranscribeCall N` in the app (the simulated person asks N times; turning it on yourself,
  they allow after a moment).
- Legal: the privacy policy drafts describe it, flagged "Draft — for lawyer review (§201 StGB,
  GDPR)".
- Unverified until a device check: real transcription during a call (the microphone tap with the
  platform audio device module, two live Voz sessions on one loaded model).

**Open points**

- No API key and no licensing email (Marco, 5 Dec 2026); the weights come from Hugging Face, the
  SDK's own source. Apple-hosted asset packs are not used.
- AGPL §7 additional permission for the SDK before going public (licence-agpl.md).

## Apple's built-in recognition and the Watch (20 Dec 2026)

Owner request: prefer Apple's on-device recognition where developers can reach it; Voz and WhisperKit
stay the fallback. Research: [apple-speech-evaluation-2026-12.md](../reports/apple-speech-evaluation-2026-12.md).

- **iOS / iPadOS / macOS 26+**: `AppleSpeech` (SpeechAnalyzer + SpeechTranscriber, app file
  `AppleSpeech.swift`) is the primary engine of `RoutedSpeech`; the existing Voz/WhisperKit chain is its
  fallback. It is used for a language only when `AppleSpeechPolicy.verifiedLanguages` contains it, i.e.
  when the benchmark (`-SHSpeechBenchmark`, `SpeechBenchmarkRunner`, kit `SpeechBenchmark`) showed Apple's
  word error rate within 1 point of Voz's or better. Until numbers exist the set is empty, so nothing
  changes for users. When Apple is used the Voz/Whisper download and its consent are skipped; Apple's
  model is system-managed (no size in the app, downloaded by the OS once).
- **Benchmark**: synthetic German and English sentences spoken by the device's own voices
  (AVSpeechSynthesizer), no recordings of people; writes `Documents/speech-benchmark.json` (WER and
  real-time factor per engine and language). Caveat: synthetic speech is cleaner than casual speech.
- **watchOS**: no speech API and Voz is not available there (package floor iOS 17 / macOS 14, 337 MB).
  Voice messages recorded on the Watch go through `WatchVoiceOutboxStore`: sealed on the watch (AES-GCM,
  key in the watch Keychain), audio queued to the paired iPhone with WatchConnectivity `transferFile`,
  the iPhone transcribes with its engine and answers with the text only (`transferUserInfo`), and the
  message is sent when online. The send waits at most 15 s for the transcript
  (`WatchVoiceOutboxLogic.phoneWait`), then goes without it (the receiver's fallback applies); a transcript
  arriving while the message is still queued is added. Failed sends stay queued for up to 7 days.
- Not done: a visible "waiting to send" state on the Watch (needs translated text), measured numbers.
- Live text on the Watch itself (investigated 25 Dec 2026, not built):
  [watch-live-transcription-2026-12.md](../reports/watch-live-transcription-2026-12.md).
