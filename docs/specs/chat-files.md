# Voice messages, any file type and on-device transcripts in chats

Owner request: Marco, 29 Nov 2026. Web first, then Apple; parity.

## Voice messages
- A microphone button right of the sticker button. Tap: recording starts (live level, timer);
  Stop ends it and shows a preview to play; the bin discards it; Send sends it. At most
  15 minutes per recording (the core accepts up to four hours).
- Encoding on the device: AAC in MP4 (`.m4a`) where available (Safari, the Apple apps), else Opus
  in WebM. The sender's device computes a 64-bar waveform (0…255 peaks) and the duration; both
  travel **inside the MLS-encrypted message** (`{kind:"audio", duration_ms, waveform, mime, file}`).
- The audio is a `chat_file` media object (below), encrypted in chunks like every chat media.
- The bubble: play/pause, the waveform that fills as it plays (tap or drag to scrub; arrow keys,
  Home, End), the time and the speed (1×, 1.5×, 2×). The chat list says "Voice message (0:12)".
- **Guests**: voice messages count as files; guests receive and play them but can't send any
  (the microphone shows "Create an account to send files", like the attach button; the core and
  the server refuse a guest's upload).

## Any file type
- Accounts can send any file up to **100 MB** (`limits.chat_file_bytes`, core `MAX_CHAT_FILE`),
  up to 10 items per message together with photos and videos. The old single-blob attachment
  path keeps working for old messages; its cap follows the same limit.
- A file is a `chat_file` media object: the core encrypts it in 1 MiB chunks with its own key and
  uploads them resumably with progress (`media_begin` with `file: true`, `media_upload_part`), the
  same pipeline as videos. The daily upload allowance and the plan's monthly quota still apply;
  the server deletes chat files after 7 days like other chat media (`CHAT_RETENTION_DAYS`).
- The server can't scan encrypted files, so nothing is blocked by type. Instead the apps **warn
  before opening** apps, scripts, installers, web pages and macro documents, and archives that may
  hold them ("Open this file?", Cancel / Download anyway).
- The bubble shows an icon for the type, the name, the size and Download (Apple: Save or share).
  PDFs open in the full-screen viewer (web: the browser's PDF viewer in the media viewer; Apple:
  Quick Look, the system viewer); images and videos are sent as photos and videos.

## Transcripts (native apps only, on demand, on the receiver's device)
Hard rules (Marco): no external transcription API, no audio leaves the device unencrypted,
transcription only when the **receiver** taps "Transcribe", on their own device; nothing is
transcribed on the sender's side or sent with the audio.

- Model choice: **Whisper through WhisperKit** (Argmax, MIT licence; Core ML on the Neural
  Engine), model `openai_whisper-small` in its 216 MB compressed form (multilingual, about 99
  languages, language detected per message).
  - Desert Ant Labs **Voz** (NVIDIA Parakeet TDT 0.6B v3, 337 MB, 25 European languages, very
    fast) was evaluated and **not used**: its licence (Desert Ant Labs Source-Available License
    1.2) is not open source and is incompatible with the planned AGPL-3.0; production needs an API
    key; every model load runs a mandatory licence check over the network (install id, app id, no
    opt-out); fully offline use needs a separate custom licence.
- The model is an **optional download**, offered the first time someone taps Transcribe (size,
  a Wi-Fi hint); it comes from Hugging Face (`argmaxinc/whisperkit-coreml`) and can be removed in
  Settings. Downloading sends no audio. After that, transcription makes no network request
  (WhisperKit is loaded from the downloaded folder with downloads turned off).
- The transcript is saved for the account as an end-to-end encrypted owner record (`transcript`
  purpose, padded; `limits.transcripts` per account) so it is there next time and on the
  account's other devices; guests keep theirs on the device. Core:
  `save_transcript`/`transcripts`, web-core ops `chat_transcript_save`/`chat_transcripts`.
- The web never transcribes: browsers' speech recognition sends audio to Google or Apple. Received
  voice messages say "Transcripts are made on your device in the SocialHub app for iPhone, iPad
  and Mac."

## Tests
- Server/core: `crates/socialhub-server/tests/chat_files.rs` (voice and files decrypt identically
  one-to-one and in a group, waveform inside the encrypted message, any type, no plaintext on the
  server, the server's and the client's size caps, malformed items, guests, transcripts encrypted
  and per account).
- Web demo: `frontend/tests/flows/chat-files.spec.ts`; real backend:
  `frontend/tests/real/chat-files.spec.ts` (two accounts, 50 and 100 MB chunked, identical
  download, above-limit refusal, archive warning, the transcript note, no plaintext in requests,
  guests blocked).
- Apple: kit tests `ChatFilesLogicTests`, `TranscriptionTests` (the model mocked; no network
  request; the transcript saved through the core) and `ChatFilesUITests` (written, not run on the
  Mac: owner rule).
