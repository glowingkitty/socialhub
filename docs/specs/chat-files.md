# Voice messages, any file type and on-device transcripts in chats

Owner request: Marco, 29 Nov 2026. Web first, then Apple; parity.

## Voice messages
- The composer keeps sticker/emoji, camera and microphone inside the message field, with the
  microphone on the right. The first use shows "Tap to record, hold to talk".
  - Tap the microphone or activate it with a keyboard or screen reader to record hands-free.
    The bar shows the recorded time, live waveform, pause/resume, trash and Send. Pausing keeps
    the current recording and enables playback. Resume appends to it and excludes the paused
    time. Send works while recording or paused.
  - Press and hold for the red dot, timer and slide controls. Release sends. Slide left by 110
    pt/px to discard, or slide up by 80 pt/px to lock and show the hands-free controls.
  - If the system takes the touch mid-hold, the recording stays locked. It keeps running while
    switching chats or tabs, and the recording pill brings the user back to their chat.
  - On Watch, hold and release to send, or tap to record and tap Send when finished.
- **Limit: 10 minutes.** The timer counts down for the last 30 s from 9:30 ("0:30 left", red); at
  10:00 the recording stops by itself and stays as the preview, with "Voice messages can be up to
  10 minutes. Yours is ready to send." The core refuses a longer voice message when sending and
  when receiving (`MAX_VOICE_MS`, 10:00 plus one second of rounding); the server only sees
  ciphertext and cannot check the length itself.
- **Minute marks.** At each full minute the device gives one haptic pulse at 1:00, two at 2:00,
  three at 3:00 … nine at 9:00 (none at 10:00, the recording stops). At the same moment the timer
  swells and takes the accent colour for 1.2 s (colour only with reduced motion). iPhone/iPad use
  UIImpactFeedbackGenerator (follows the system haptics setting), Mac the Force Touch trackpad
  (`NSHapticFeedbackManager`), the web `navigator.vibrate` where supported; elsewhere only the
  visual pulse. Paused time does not count. Pure logic: `voiceMinuteMark`, `voicePulseMinute`
  (web) and `VoiceSessionLogic.minuteMark`, `pulseMinute` (Apple). iOS gives no haptics to an app
  in the background (Live Activity, locked screen); the schedule, countdown and auto-stop
  still run there. A call's "Leave a voice message" uses the same chat recorder.
- The waveform is resampled to fit its space (the loudest of each slice, 3 px/pt bars with 2 gaps),
  so it is never squeezed to nothing or cut off (Marco, 5 Dec 2026: invisible in the Apple bubble).
- A failed send shows "Not sent · Retry" with the reason and its code below.
- **A newly signed-in device** (Marco's "Not sent · Retry", 5 Dec 2026; proven by
  `crates/socialhub-server/tests/apple_core.rs` `a_newly_signed_in_device_sends_once_an_enrolled_device_adds_it`):
  it reads its chats from the archive at once but is only in a chat's encrypted (MLS) group once a
  device already in it adds it, so until then its uploads complete and the send fails with
  `device_enrollment_pending`. Both apps now maintain every chat in the background (at most every
  10 min per chat, not only the open one), so the other person's or the account's other devices
  add it soon after they open SocialHub. Meanwhile a direct chat says "This device is being added
  to this chat… Until then you can read but not send." (`chat_live_state`), the error says the
  same, and the Apple app resends what failed for that reason by itself once it was added.
- Audio playback and recording never activate the audio session on the main thread (Apple
  `AudioSessionGate`; Marco's 971 ms hang report, 5 Dec 2026); play buttons update at once.
- Encoding on the device: AAC in MP4 (`.m4a`) where available (Safari, the Apple apps), else Opus
  in WebM. The sender's device computes a 64-bar waveform (0…255 peaks) and the duration; both
  travel **inside the MLS-encrypted message** (`{kind:"audio", duration_ms, waveform, mime, file}`).
- The audio is a `chat_file` media object (below), encrypted in chunks like every chat media.
- The bubble: play/pause, the waveform, the time and the speed (1×, 1.5×, 2×). The chat list says
  "🎤 0:12 · <transcript>", else "Voice message · 0:12" (voice-transcription.md "Previews").
- **Playback** (Marco, 5 Dec 2026, like Telegram; web `voice-playback.ts` + `ChatFiles.tsx`, Apple
  kit `VoicePlayback` + `ChatFileViews.swift`):
  - The played part of the waveform is bright (accent), the rest darker, and the boundary moves
    every frame (a bright copy of the bars clipped at the position; web `requestAnimationFrame`,
    Apple `TimelineView`). Tap or drag on the waveform seeks (arrow keys, Home, End; VoiceOver
    adjustable).
  - One voice message plays at a time: starting one pauses the other.
  - When one ends, the next message plays by itself if it is a voice message from the same sender
    (a second voice message in the same message first), and the chat scrolls to it. A message from
    someone else, any other message (text, photo, file) or the end of the chat stops it; system
    lines (joins, renames) and call history lines don't. Pausing by hand stops the chain.
  - Under each voice message, show the full transcript or, once available, its on-device AI
    summary with a sparkle and “Show full message”. “Show summary” returns to the summary.
    Without a transcript the web offers “Transcribe here” under received voice messages
    (voice-transcription.md “Web”).
  - The transcript starts with a small grey label, **“Transcribed on device:”** (German “Auf dem
    Gerät transkribiert:”), whose hint says it was made automatically and may contain mistakes
    (Marco, 14 Dec 2026; web `.cf-transcript-label`, Apple `voice-transcript-label`).
- **Pauses** (Marco, 13–14 Dec 2026). Long stretches in which nobody **speaks** are shortened on
  the **sender's** device when the recording is finished, before it is sent, so the upload and the
  download are smaller and listeners don't sit through silence. "Nobody speaks" includes background
  noise, hum, traffic or music without a voice: voice activity detection decides, not loudness.
  - Detector: Silero VAD (MIT, `silero_vad_16k_op15.onnx` at upstream commit 446da2ad, 1.25 MB,
    SHA-256 pinned) run by tract in the shared Rust crate `crates/socialhub-vad`, on a 16 kHz mono
    copy. Speech starts at probability 0.5 and ends below 0.35; voices shorter than 0.25 s are
    ignored; every stretch of speech keeps 0.3 s of padding on each side so words are never clipped.
  - Rule: a gap between speech longer than **1.5 s** keeps **0.5 s** (a quarter second on each
    side; at the start and end of the recording the half second next to the speech). Shorter pauses
    are untouched. A recording without any detected speech, or that would save less than 1 s, is
    sent unchanged. Constants: `socialhub_vad::{MINIMUM_PAUSE, RETAINED_PAUSE, SPEECH_PAD_SECONDS}`.
  - The cut keeps the recording's own sample rate and channels, fades 12 ms at each join and
    encodes again in the recording's own format: web AAC in MP4 or Opus in WebM with WebCodecs
    (`mediabunny`); Apple AAC in MP4 with AVFoundation. Web: `frontend/src/lib/voice-pauses.ts`
    (detector in `voice-pauses.worker.ts`); Apple: `VoicePauseShortener.swift` with the kit's
    `VoicePauses` and the core's `sh_voice_pause_cuts`.
  - The composer shows “Removing pauses…” while the recording is being processed (at most 15 s
    for pause removal, then the original).
    There is **no preview step and no choice** (Marco, 15 Dec 2026): Send (while recording,
    paused or after Stop) and hold-and-release send the shortened recording at once; nobody needs
    the long version. A draft restored after a closed app is shortened the same way.
  - The encrypted message may carry `pauses_removed: true` when audio was shortened. Sent and
    received messages display the audio and transcript without a pause-removal note.
  - The transcript is made from the version that is sent (Apple sender: `TranscriptStore` keys it
    by the bytes), and word timings are measured on
    the received file, so highlighting stays aligned with what plays.
  - Receivers play the file as it arrived: no analysis or toggle (the first version skipped
    pauses on the receiving device with a loudness threshold, which background noise defeated; it
    was removed on 14 Dec 2026).
  - Model delivery: web downloads it once from SocialHub's own origin (`models/vad/`, Cache API,
    hash checked, listed in Settings → Storage as “Silero voice pause detection”); the Apple apps
    have it compiled into the core (`apple/scripts/build-core.sh`), so they never download it.
    Without WebCodecs audio encoding (older Safari) or the model, the web sends the original.
  - Tests: `crates/socialhub-vad/tests/noisy_speech.rs` and
    `frontend/tests/quality/voice-pauses.spec.ts` mix pinned synthetic speech clips with pink
    noise, mains hum and a fan whine and long noise-only gaps (`scripts/e2b.sh vad`).

- **Guests** send text. Voice messages, photos, videos, files and stickers with uploaded artwork
  require signup. The microphone, camera and file controls open the signup sheet with the reason.
  Guests can play or download received media, and existing messages from guests remain readable.
- **Guest and Plus** (built, off: `limits.chat_files_by_plan` on the server, `GUEST_PLUS` on the web,
  `GuestPlus.released` in the app; all three are switched together). Guests send files of up to 10 MiB,
  100 MiB a day, which wait seven days; with Plus 100 MiB a file, thirty days. Without the setting
  everything above stays as it is. The server checks the declared and the received size (413
  `file_too_large`, 429 `daily_files_limit`; files taken back still count) and `GET /me/limits` tells
  the apps (`file_bytes`, `files_left_today`, `plus.file_bytes`). Over the limit a sheet asks before
  anything is sent: a video can go as a smaller version of about 9 MB while it still looks good (up to
  about 110 seconds), other files need Plus. A guest's message may then be as large as an account's,
  since a message with ten photos carries their keys and previews and the server can't see which one
  does. Code: web `file-limit.ts`, `FileLimitSheet.tsx`; Apple `LimitSheet.swift`, `PlanLimits.swift`.
  When it is switched on, the privacy policy's "Guests can send text in chats" has to change too.

## Recording while you move around
Owner request: Marco, 30 Nov 2026. Web (`frontend/src/lib/voice-session.ts`,
`VoiceRecordingPill.tsx`) and Apple (`VoiceSession.swift`, `VoiceRecordingPill.swift`).
- The recording lives at app level, not in the chat screen: once started in a chat it keeps running
  while you switch tabs (People, Posts, Events, Spaces), open other chats or profiles.
- **The pill**: while recording and the recording's chat isn't on screen, a compact dark pill at the
  top of every screen: red dot, running time, the chat or person ("● 0:42 · Anna"), then Pause/Resume,
  Stop and Cancel. Tapping the time or name goes back to that chat with the recording controls
  (bin, Pause/Resume, Stop). Stop from the pill keeps the recording in that chat, ready to send ("Your
  voice message for Anna is ready to send in the chat."). It sits above the bars that hide while
  scrolling and never hides with them.
  - Phones (below 900 px/pt): the screen moves down 44 px to make room (web `body` padding and the
    sticky top bar / detail panes; Apple a top safe-area inset), so the pill never covers the ••• or
    share buttons. Wide screens: it floats in the free middle of the top edge. Notification banners
    move below it.
- **Pause**: the composer strip and the pill pause and resume (the time leaves pauses out). The
  system taking the microphone away pauses the recording by itself ("Paused: microphone
  interrupted"), so the message never has a silent gap; Resume continues if the microphone is back,
  else send what was recorded.
- **One at a time**: the microphone in another chat shows "Finish your voice message first" (Not
  now / Go to recording; just OK when you're already in that chat).
- **Calls never wait for a recording** (owner, 13 Dec 2026): a call ringing in, answered (also on
  the iOS lock screen through CallKit) or started while recording pauses the recording by itself
  and keeps the draft ("Paused: microphone interrupted"). Accept starts the call normally; Decline
  leaves the paused recording. After the call the recorder shows the paused draft with Resume,
  Send and Cancel. (Blocking the answer made two TestFlight calls end "failed": CallKit had
  already answered.)
- **Drafts**: what was recorded is kept on the device as it goes (web: IndexedDB
  `socialhub-voice-drafts`, every second and when the page is hidden or closed; Apple: the CAF file the
  recorder writes in Application Support/VoiceDrafts with a small JSON note). A stopped recording stays
  there until it is sent or deleted. After a reload or a closed app, opening that chat shows it as the
  preview, marked "Recovered". Drafts never leave the device unencrypted (sending encrypts them like
  any voice message); signing out and "Delete account" remove them. If a browser can't read an
  unfinished recording back (some AAC recorders), the draft is dropped with a note.
- **Background**: Apple keeps recording with the app in the background (the `audio` background mode;
  iOS shows its red recording indicator). Browsers: desktop browsers keep recording in a background
  tab. iOS Safari (checked 30 Nov 2026 against WebKit's bug tracker and Apple's developer forums; not
  yet on a device): a page in a Safari tab can usually keep the microphone in the background, but a
  web app added to the Home Screen loses it as soon as it goes to the background or the screen locks,
  and other capture or a phone call can mute it. SocialHub notices the muted or ended track, pauses
  and saves the draft; the in-app navigation case works fully everywhere.

## Any file type
- Accounts can send documents up to **10 MB** and other file types up to **100 MB** (`limits.chat_file_bytes`, core `MAX_CHAT_FILE`),
  up to 10 items per message together with photos and videos. The old single-blob attachment
  path keeps working for old messages; its cap follows the same limit.
- A file is a `chat_file` media object: the core encrypts it in 1 MiB chunks with its own key and
  uploads them resumably with progress (`media_begin` with `file: true`, `media_upload_part`), the
  same pipeline as videos. The daily upload allowance and the plan's monthly quota still apply;
  the server deletes chat files after 7 days like other chat media (`CHAT_RETENTION_DAYS`).
- The server can't scan encrypted files, so nothing is blocked by type. Instead the apps **warn
  before opening** apps, scripts, installers, web pages and macro documents, and archives that may
  hold them ("Open this file?", Cancel / Download anyway).
- PDFs open in-app after the recipient opens or downloads the original. Apple displays the
  document in PDFKit's PDFView and preserves vector content when zooming. A bundled PDF.js
  worker loads the original on the web and paints only the visible page at the current display
  scale and device pixel ratio, with a 16-megapixel canvas limit. Both provide page arrows,
  horizontal paging gestures, double-tap zoom, pinch zoom and panning.
- When sending a PDF in chat, the device renders the first page as a JPEG up to 960 pixels
  on its longest edge and includes the page count. The first page fills the card width, with
  the filename, file size, page count and download or share action below. Older messages keep
  their original preview resolution. Short, readable PDFs can also get an optional summary
  when a local model is already available. Summary text travels in the encrypted chat body
  and appears with the card without opening the original. On web, DOCX and PPTX previews paint
  document text and XLSX/CSV previews paint worksheet cells in a static snapshot. On Apple, Quick
  Look Thumbnailing renders supported non-PDF documents. The file card shows a type icon when a
  file is unsupported, damaged or locked. The original size limit is 10 MiB for documents and 100 MiB
  for other chat files.
- Chat thumbnails are uploaded as their own encrypted media object and referenced inside the
  encrypted message. Devices fetch PDF thumbnails automatically for known senders. They fetch
  the original on opening or downloading it.
  The title shown is the chosen filename. Embedded title and author fields are never copied to
  the message. Audio and legacy file messages keep working without a thumbnail.
- SVG attachments go through a static drawing allowlist. Scripts, event handlers, external
  resources, embedded HTML, XML declarations for external entities, and animation are excluded.
  The sanitized drawing is decoded off the page and sent as a raster image in Chats and Posts.
  Older SVG files stay behind the existing download warning.

## Metadata

Owner decision, 6 Dec 2026 (docs/reports/misuse-threat-assessment.md 3.5): every file and voice
message loses the metadata its format carries before it is encrypted, on web and Apple alike.
The shared core does it in `media_begin` with `file: true`
(`socialhub_media_meta::clean_file`, `crates/socialhub-media-meta/src/files.rs`), so the web
app, the Apple app (same dispatcher) and every future client get the same result. The answer
says `"metadata": "removed"` or `"unchanged"`. The content stays byte for byte; a file the
cleaner can't read with certainty is sent **unchanged** rather than blocked or broken. There is
no "Send original" (not trivial to offer safely; skipped).

| Format | Removed | Kept |
|---|---|---|
| JPEG, PNG, WebP, GIF, MP4/MOV (camera brands only) | as for photos and videos ([posting](posting.md) "Media metadata"): EXIF, GPS, XMP, ICC, comments, dates, timed-location tracks | the picture and sound data |
| M4A (voice messages from Apple) | the same MP4 cleaning: dates zeroed, `udta`/`meta` (iTunes tags, cover) blanked | the sound |
| HEIC, AVIF | the Exif item becomes an empty Exif block, XMP items blank packets, in place | every image item and offset |
| PDF | every document information dictionary (author, creator, producer, dates, title) is emptied and its trailer reference blanked; every XMP metadata stream becomes a blank packet of the same length (uncompressed, its filter removed) | every page, font, image and offset (the cross-reference table stays right) |
| Word, Excel, PowerPoint (`.docx` and the other OOXML files) | `docProps/core.xml` (creator, last modified by, revision, dates, title), `app.xml` (company, manager, editing time, template), `custom.xml`: replaced by empty parts | every other part, copied byte for byte |
| OpenDocument (`.odt`, `.ods`, `.odp`, …) | `meta.xml` (creator, dates, editing cycles and time): replaced by an empty one | `mimetype` first, every other part |
| MP3 | ID3v2 (front and back), ID3v1 and APEv2 tags (artist, comments, cover, GPS frames) | the audio frames |
| FLAC | Vorbis comments, pictures, application blocks, padding | stream info, seek table, cue sheet, audio |
| Ogg Vorbis, Opus (voice messages from some browsers) | the comments; the comment header is rewritten and the following pages renumbered with new checksums | the encoder name (as in every file of that encoder), the audio pages |
| WAV | `LIST`/`INFO`, `bext`, `iXML`, `id3 `, XMP and any other chunk | `fmt `, `fact`, `data`, `cue `, `smpl`, `inst` |
| WebM/Matroska (voice messages from Chrome and Firefox, WebM stickers) | title, muxing and writing application, track names (cleared in place), the date, tags and attachments (`Void` elements of the same size), their seek entries and changed CRC-32 elements | every cluster and cue; nothing moves |

Sent **unchanged** (and why):

- Encrypted PDFs (their metadata is encrypted with the document; rewriting it would break it),
  a PDF whose information dictionary sits compressed in an object stream (its trailer reference
  is still removed, so readers show nothing, but the compressed bytes stay), XMP inside page
  content.
- ZIP64 and password-protected archives; plain archives (`.zip`, `.epub`, `.jar`) are not
  opened at all (their entries keep their own metadata).
- Inside Office files: names in tracked changes, comments and `people.xml`, the embedded
  thumbnail, photos inside the document (these are document content, not file properties; Word
  and LibreOffice can remove them with "Remove personal information").
- TGS stickers (gzip-compressed Lottie: the core has no compressor on purpose), Ogg files with
  more than one stream (video, chained files), any other format (text, SVG, RAW camera files,
  executables, …).

## Transcripts (native apps only, made on device: sender first, receiver as fallback)
Replaced on 5 Dec 2026 by Phase 2 of [voice-transcription.md](voice-transcription.md) (Marco's
verified decisions); the earlier "receiver taps Transcribe, optional Whisper download" flow is gone.
Hard rule: no external transcription API; audio and transcripts never leave the device
unencrypted.

- **Engine: Voz by Desert Ant Labs** (NVIDIA Parakeet TDT 0.6B v3 underneath, 25 languages, Core
  ML on the Neural Engine; SwiftPM `desert-ant-core` 6.0.1, products `Voz` + `DesertAnt`; model
  Hugging Face `desert-ant-labs/voz` at `v0.5.0`, 337 MB). WhisperKit (`openai_whisper-small`,
  216 MB, MIT) stays compiled behind the kit's `SpeechModel` as the fallback: devices whose
  preferred language Voz doesn't cover use it instead, and Voz results that fail or are
  recognised (on device, NaturalLanguage) as a language Voz doesn't cover are redone with it when
  it is present. Licence, telemetry and network: [voz-evaluation-2026-12.md](../reports/voz-evaluation-2026-12.md).
- **Delivery**: the model is not in the app. A Background Assets extension downloads it right
  after install or update into the app group, with no prompt, on Wi-Fi or mobile data; if the app
  opens first, it takes those downloads over (or downloads with the SDK). Only while downloading,
  a received voice message without a transcript shows "Transcription model downloading" with a
  progress bar. Settings can remove the model; it then stays removed until "Download again".
- **Sender**: the sender's device transcribes right after Stop or hold-to-record release, and the
  transcript (`{text, lang}`) travels end-to-end encrypted inside the same message as the audio
  (`chat_send_media` item `transcript`, carried by the core and web-core). Sending never waits for
  a model that isn't ready and waits at most until 10 s after Stop; no editing step.
- **Missing transcript**: a capable participant device transcribes eligible audio when shown,
  after following the chat’s download and opening policy. The web sender starts Whistle after
  sending the audio. The first valid MLS companion for a message ID and audio index is attached
  to that item by the shared core. It appears on both sides without a second bubble. Whistle’s
  transcript is marked rough. Existing saved private transcripts are still readable by their owner.

## Tests
- Metadata: `crates/socialhub-media-meta/src/files_tests.rs` builds one file per format in code
  (no external media) and checks what goes, that the rest stays byte for byte (PDF offsets, ZIP
  CRCs, Ogg page checksums and numbers, Matroska sizes) and that cut or flipped files never panic
  and come back unchanged when they can't be cleaned.
- Server/core: `crates/socialhub-server/tests/chat_files.rs` (voice and files decrypt identically
  one-to-one and in a group, waveform inside the encrypted message, any type, no plaintext on the
  server, the server's and the client's size caps, malformed items, guests, transcripts encrypted
  and per account).
- Web demo: `frontend/tests/flows/chat-files.spec.ts`; real backend:
  `frontend/tests/real/chat-files.spec.ts` (two accounts, 50 and 100 MB chunked, identical
  download, above-limit refusal, archive warning, the transcript note, no plaintext in requests,
  guests blocked).
- Recording while you move around: `frontend/tests/flows/chat-voice-background.spec.ts` (the timer
  runs on across Posts, People and another chat; the pill on every tab covering no control; tapping it
  returns to the right chat still recording; Stop sends the whole length; Cancel and Stop from the
  pill; one recording at a time; a call, started or ringing in, pauses the recording and keeps the
  draft, answering and declining both work; a draft after a reload, gone once sent). Apple:
  `VoiceSessionLogicTests` (kit) and `VoiceBackgroundUITests` (written, not run on the Mac).
- Apple: kit tests `ChatFilesLogicTests`, `TranscriptionTests` (the model mocked; no network
  request; the transcript saved through the core), `OnDeviceTranscriptionTests` (Voz files, engine
  per language, the send rule, which transcript shows, Voz → WhisperKit routing), and UI tests
  `ChatFilesUITests` and `TranscriptionUITests` (fake engine `-SHTestTranscriber`; written, not run
  on the Mac: owner rule).


## Selecting message text and transcripts

Touch and hold a message to open its actions. **Select text** enables the system's text selection
and Copy controls for the chosen message or voice transcript. Tap outside the bubble to exit.
Text is initially nonselectable on touch. On the web and Mac, a mouse drag selects text directly.
Secondary click, Control-click on Mac and the desktop hover button open message actions.

**Select messages** enters the mode for copying, forwarding and deleting whole messages.
Checkboxes occupy a left gutter for both incoming and outgoing bubbles. Voice transcripts use
the same body text size as ordinary chat messages.
