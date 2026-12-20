# Apple on-device speech recognition: evaluation (20 Dec 2026)

Step 1 of the owner request to prefer Apple's built-in recognition over Voz / WhisperKit.
Method: Apple's documentation JSON for the Speech framework and the WWDC25 session 277 transcript
were read on 20 Dec 2026. The fetch tool summarises pages, so quotes are as returned by it. The
iOS/watchOS 26.x release notes and any watchOS 27 material could not be read: re-check before
relying on the watchOS rows. Nothing here was run on a device yet.

## Availability

| API | iOS / iPadOS | macOS | watchOS |
|---|---|---|---|
| `SpeechAnalyzer`, `SpeechTranscriber`, `AssetInventory` | 26.0 | 26.0 | **not listed** |
| `DictationTranscriber` (same model as system dictation, languages of on-device `SFSpeechRecognizer`) | 26.0 | 26.0 | **not listed** |
| `SFSpeechRecognizer` (`requiresOnDeviceRecognition`) | 10.0 | 10.15 | **not listed** |

- WWDC25-277: "SpeechTranscriber can currently transcribe these languages, with more to come, and is
  available for all platforms but watchOS with certain hardware requirements."
- Hardware: `supportedLocales` is empty when the device does not support the transcriber; Apple
  recommends checking it (or `isAvailable`) and falling back to `DictationTranscriber`. No chip list found.
- **Consequence for the Watch: no documented on-device speech-to-text API for third-party apps.** The
  request's fallback applies: record on the Watch, hand transcription to the iPhone when reachable.
  (System dictation UI on the Watch is user-driven text entry, not an API for recorded audio.)

## Models, languages, privacy

- Models are downloaded once from Apple and managed by the system: "does not increase the download
  or storage size of your application, nor ... the run-time memory size". A network is needed once
  for a locale that is not installed (`AssetInventory.assetInstallationRequest`); afterwards
  transcription is entirely on device. Apps have a limited number of locale reservations.
- Language list **not verified from docs**: read `SpeechTranscriber.supportedLocales` /
  `installedLocales` at runtime; `de-DE` and `en-US/GB` to be confirmed on a device.
- Privacy: Apple states the model runs on device. `SFSpeechRecognizer` may use servers unless
  `requiresOnDeviceRecognition` is set; we never use that mode.
- Files: `analyzeSequence(from:)` with preset `.offlineTranscription`; word timing via
  `.audioTimeRange`. Permissions: microphone for live audio; speech-recognition prompt behaviour
  for SpeechAnalyzer unconfirmed.

## Not yet done (needs the build Mac)

- Step 2: WER and speed against Voz on synthetic German and English casual voice messages
  (the harness must run on the build Mac's real devices; nothing was measured).
- Step 3: the default switches only if step 2 shows Apple is good enough.
