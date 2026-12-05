# Voz (Desert Ant Labs) for on-device transcription: evaluation

Research of 5 Dec 2026 for [voice-transcription.md](../specs/voice-transcription.md) (Phase 2, step 1).
Owner decision (Marco, 5 Dec 2026, verified owner message): use Voz. Freemium fees and basic
telemetry are fine. Hard lines: no audio, no transcript text and nothing derived from the content
ever leaves the device.

How this was checked: the Swift package source was cloned at tag `v6.0.1` (commit `4146b0a2`, 3 Dec
2026) and read as text. It was not built or run, and no network traffic was captured. The licence,
the terms and the model repo were downloaded and read. Labels used below:

- **[source]**: verified by reading the SDK source or the files on Hugging Face.
- **[vendor]**: stated by Desert Ant Labs in its docs, licence or terms, and not checked independently.
- **[unknown]**: not established.

Short links used below:
`core` = <https://github.com/Desert-Ant-Labs/desert-ant-core/blob/v6.0.1>,
`terms` = <https://license.desertant.com/terms>.

## Verdict

**Not fundamentally broken. Go ahead with Voz.** None of the three stop-conditions applies:

1. **No content leaves the device.** [source] The only network code in the SDK does two things:
   it downloads the model from Hugging Face, and it sends a licence request to
   `events.desertant.com`. The licence request body contains no audio, no text and no results.
2. **The licence allows this use.** It covers a commercial app that ships the SDK, with a free API
   key, attribution and a free tier of 100,000 monthly licences. It also explicitly allows
   publishing the source code without a key. AGPL-3.0 is an open point for when the repo goes
   public, not a prohibition (section 3).
3. **It runs on our targets.** The package floor is iOS 17 and macOS 14, and the README says iOS
   18+ and macOS 15+. Our app targets iOS 18 / macOS 15 today, and iOS 26+ is planned. watchOS is
   not supported, so Voz stays out of the Watch app.

What changes compared with the earlier evaluation in [chat-files.md](../specs/chat-files.md):

- **The licence check does not run on every model load.** [source] It runs only when the device has
  no valid monthly licence, or when that licence has not yet recorded this model. In practice that
  is about once a month per device.
- **Transcription works without a network.** [source] Inference is never blocked by the licence
  state. A failed check is retried in the background.

Before shipping:

- ~~Get the API key (section 4).~~ Dropped: Marco, 5 Dec 2026: no API key requirement and no licensing email; the model comes straight from Desert Ant's Hugging Face repo, never self-hosted. The SDK runs without one.
- Set `DesertAnt.fasterNeuralEngineCompile = false` (section 2).
- Add the attribution line.
- Disclose the licence check in the privacy policy (section 5).

## 1. Distribution

**Package** [source]

- Swift Package `https://github.com/Desert-Ant-Labs/desert-ant-core.git`, `from: "6.0.1"`. Add the
  `Voz` product, plus `DesertAnt` for `configure(apiKey:)`. See `core/docs/models/voz.md` and
  `core/docs/setup.md`.
- The package is **source, not a binary**. It has no `binaryTarget` for Apple (`core/Package.swift`).
  Voz drives Core ML directly.
- Package manifest platforms: `[.iOS(.v17), .macOS(.v14), .tvOS(.v16), .visionOS(.v1)]`
  (`core/Package.swift`, line ~746).
- [vendor] The README says "the Swift package requires iOS 18+, macOS 15+ … and Swift 6.2+
  (Xcode 26). An older OS can't load the Core ML models" (`core/README.md`, "Swift").
- The repo is about 39 MB as a shallow clone and has many targets. Only the products you add get
  linked.
- The manifest also declares mlx-swift-lm, swift-transformers, swift-xet and COnnxRuntime as
  package dependencies. They are gated by traits or by platform.
- [unknown] Whether SwiftPM still fetches those gated dependencies during resolution. It probably
  does, which costs only resolve time.

**Model** [source]

- Hugging Face `desert-ant-labs/voz`, revision `v0.5.0`, pinned in `core/Sources/Voz/Catalog.swift`
  (`VozModel.revision`).
- Apple files: `encoder.mlmodelc/`, `mel.mlmodelc/`, `decoder.mlmodelc/`, `meta.json`,
  `vocab.json` and `embedding.f16`. Together they are **336.7 MB**, measured from the HF tree API
  for `v0.5.0`.
- The repo as a whole is about 3.2 GB, because it also holds the LiteRT, ONNX and web exports. The
  SDK fetches only the Apple files.
- The model is not bundled. The SDK "bundles nothing: its models are downloaded on demand"
  (comment in `core/Package.swift`).
- The download goes to `https://huggingface.co` (`core/Sources/ModelStore/FoundationBackend.swift`,
  `ModelStore.swift`), using URLSession's default headers. No `HF_TOKEN` is sent unless the
  environment sets one.
- The HF repo is not gated. Its licence field is `other` / `desert-ant-labs-source-available`.

**Hosting the model ourselves** [source]

The SDK supports this:

- `Voz(modelDirectory: URL)` loads files you manage yourself.
- `Voz(directory:)` and `Voz.download(directory:)` adopt files already in that folder and
  download nothing.
- `core/docs/notes/offline.md`: "download its files and point the SDK at the folder. The SDK then
  needs no network" (for the download; the licence check still runs, see section 5).

The licence:

- [vendor] The licence lets you "embed and distribute them in your application"
  (<https://license.desertant.com/1.2.txt>).
- The terms forbid distributing the Models "on their own … as a standalone product, model, SDK, or
  hosted service" (`terms` §6). They also say: "Embedding the Models and SDKs in your application
  and shipping that application is what the license is for."

So:

- Bundling the weights in the app is allowed.
- **Apple Background Assets with Apple-hosted asset packs** (iOS/macOS 26+; up to 200 GB per app,
  according to Apple forum answers) ship the weights as part of our App Store app. My reading is
  that this is "embedding in your application", but the terms do not name it.
- [unknown] Whether a self-hosted copy on our own CDN, served only to our app, counts as a
  "hosted service". The terms do not address it either.
- Recommendation: use an Apple-hosted asset pack, load with `Voz(modelDirectory:)`, and confirm by
  email to licensing@desertant.com. **Superseded** (Marco, 5 Dec 2026: no API key requirement and no licensing email; the model comes straight from Desert Ant's Hugging Face repo, never self-hosted.)
- Fallback: `Voz.download { progress in … }` from Hugging Face. It works today without asking.
- Apple docs:
  [downloading Apple-hosted asset packs](https://developer.apple.com/documentation/backgroundassets/downloading-apple-hosted-asset-packs)
  and [WWDC25 session 325](https://developer.apple.com/videos/play/wwdc2025/325/).

**Notes for the asset pack**

- [vendor] Ship the compiled `.mlmodelc` folders unchanged. "If you turn them back into an
  `.mlpackage`, Core ML recompiles them on every launch" (`core/docs/models/voz.md`).
- [vendor] The first load after install takes 10–30 s while Core ML specialises the model for the
  Neural Engine. Later loads take about 0.2 s. Pre-load after the download.

## 2. API

These calls come from `core/Sources/Voz/Voz.swift`, `Voz+Audio.swift` and `Live.swift`. [source]

```swift
import DesertAnt
import Voz

DesertAnt.configure(apiKey: key)              // once, before the first model loads (production)
DesertAnt.fasterNeuralEngineCompile = false   // see below: avoid a private Core ML API

// Download ahead of time, with progress (DownloadProgress: completedBytes, totalBytes, fraction)
if !Voz.isDownloaded(directory: dir) {
    try await Voz.download(directory: dir) { p in update(p.fraction) }
}
let voz = try await Voz(directory: dir)               // or Voz(modelDirectory: assetPackURL)

// File (m4a/AAC works: AVAudioFile streams it, any rate, downmixed and resampled)
let r = try await voz.transcribe(url, vocabulary: names) { p in /* p.fractionCompleted */ }
r.text; r.words          // [Word] with start/end in seconds, 80 ms frames
r.realtimeFactor

// Live (calls): feed tap buffers, read committed and tentative words
let live = voz.liveTranscriber()                      // LiveConfiguration: updateInterval 1 s, …
Task { for await u in live.updates { show(u.committedText, u.tentativeText) } }
await live.append(samples, sampleRate: format.sampleRate)   // mono Float, any rate
await live.finish()                                         // last update has isFinal == true
```

- **Live mode** [source] re-transcribes a sliding tail of up to 15 s about every second. Words that
  agree across passes are committed, and their audio is then dropped (`Live.swift`).
- **Language detection: none.** [source] "It does not detect which one it is hearing, and audio in
  a language that is not here produces confident nonsense rather than an error."
  - `Voz.supportedLanguages` lists 25 ISO codes: bg cs da de el en es et fi fr hr hu it lt lv mt
    nl pl pt ro ru sk sl sv uk.
  - The vendor recommends the separate **Ear** model (`desert-ant-labs/ear`, revision `v0.2.0`) to
    identify the language first, then routing to a fallback recogniser for other languages
    (`core/docs/models/voz.md`).
  - Ear is under the same licence, adds no new licence cost and needs a separate download.
- **Accuracy** [vendor]:
  - WER 6.43 % on the Open ASR Leaderboard sets, against 7.00 % for Whisper large-v3-turbo.
  - On FLEURS, Italian scores 5.05 % and Greek 36.60 %.
  - Word starts are about 80 ms off on average.
  - Measure German and English ourselves before relying on these numbers.
- **Private API** [source]
  - On M6 and A20 Pro chips the SDK sets a private Core ML key (`e5rtCustomANECompilerOptions`)
    by default. The key name is assembled at runtime "so the name isn't a literal in the binary"
    (`core/Sources/Inference/NeuralEngineCompile.swift`).
  - This is an App Store review risk. Setting `DesertAnt.fasterNeuralEngineCompile = false` turns
    it off.
  - The cost of turning it off: the first load on those chips takes about 33 s instead of 9.5 s.

## 3. Licence

The licence is **Desert Ant Labs Source-Available License 1.2** (25 Nov 2026,
`LicenseRef-DAL-Source-Available-1.2`, <https://license.desertant.com/1.2.txt>). It incorporates the
**Terms of Service** of 25 Nov 2026 (`terms`), under Dutch law. All points below are [vendor]:

- **Use:** "use, reproduce, and modify … and embed and distribute them in your application".
  - The licence is "Source-available, not open source".
  - Derivatives of the SDK stay under this licence.
- **SDK only:**
  - Models are loaded only through a published Desert Ant SDK, never through another runtime.
  - The shipped build must use the SDK as published. It may not have the licence check or the
    usage reporting removed or altered.
  - Patching is allowed only for development and testing.
- **Keys:**
  - Development use needs no key.
  - Production use needs an API key from our own single account, or an offline licence.
  - Production use includes betas, TestFlight testers from outside the company, and customer
    pilots (`terms` §3, §20).
- **Model weights:**
  - Allowed: embedding them in our app and shipping it.
  - Not allowed: redistributing them on their own or as a hosted service (§6).
  - The Parakeet weights underneath are CC BY 4.0. Voz's
    [THIRD_PARTY_NOTICES.md](https://huggingface.co/desert-ant-labs/voz/blob/main/THIRD_PARTY_NOTICES.md)
    must be kept, which puts NVIDIA's CC BY credit in our acknowledgements.
- **Attribution** (§10 and the [attribution guide](https://license.desertant.com/attribution)):
  - Required wording: "Powered by Desert Ant Labs" or "Voz by Desert Ant Labs".
  - It must link to desertant.com.
  - It must appear once, somewhere users can find it: an About, Settings or Acknowledgements
    screen, or the App Store listing.
- **Other terms:**
  - No training of a competing model on the outputs.
  - Indemnification of the vendor.
  - Liability is capped at the greater of the fees paid and €100.
  - The vendor may audit compliance at most once a year.
  - The terms may change. A change gives 30 days to comply or to remove Voz (§17), and price
    changes need 30 days' notice.
- **Termination** (§12, §15):
  - A curable breach first gets 30 days' notice to cure.
  - After termination no new releases with the models may ship.
  - Shipped copies keep running until the monthly licences they hold expire.
  - Suspension stops new licences only (§4).
- **AGPL-3.0 interaction (open point, not a stop):**
  - The licence explicitly allows publishing source code without an API key. Whoever builds it for
    production sets their own key (§3).
  - SocialHub would depend on the SDK through SwiftPM and never vendor it, so the public repo holds
    no Desert Ant code.
  - However, a combined AGPL app linking a proprietary library is not covered by plain AGPL-3.0.
    [docs/reports/licence-agpl.md](licence-agpl.md) also says new dependencies must be
    AGPL-compatible, and this decision overrides that rule for Voz.
  - Recommendation for going public: add an AGPL §7 additional permission for linking the Desert
    Ant SDK. This needs the same contribution rights as the App Store exception already discussed
    in licence-agpl.md.
  - Also keep Voz behind the kit's `SpeechModel` protocol, so a fork can build with the WhisperKit
    path alone.

## 4. Pricing and API key

All [vendor]:

- **Free tier:** 100,000 monthly licences per calendar month per account. One licence is one app
  on one device per month, and it covers all of our models used there. Inference is unlimited and
  there is no per-call fee.
- **Above the free tier:** pay per licence. No public price: "Contact licensing@desertant.com for
  pricing" (`terms` §3). Price changes need 30 days' notice.
- Sources: `terms` §3, <https://desertant.com/models/voz/>.
- **Counting** [vendor]:
  - Each app counts separately.
  - A reinstall generates a new install id and counts as a new device.
  - Our iOS and macOS builds count separately per device.
- **The API key is not needed for development or the demo. It is needed before anyone outside the
  team uses the app**, and TestFlight testers outside the company count as production use.
- **Getting a key: self-serve and free.** Marco does it:
  - Sign in at <https://platform.desertant.com> with GitHub, Hugging Face or email.
  - Choose a team ID.
  - Click "New API key", choose "iOS or desktop", then "Create API key". The key is shown once.
  - Optionally restrict the key to the bundle ID.
  - Create one key per app and platform.
  - Source: `core/docs/setup.md`.
- The key ships inside the app. It must never be committed: read it from a gitignored file, as
  setup.md shows.
- Rule (§3): only one account per company, and users may never be asked for their own key.

## 5. Telemetry and network

**Hosts** [source]. These are the only network calls in the SDK sources:

- `https://huggingface.co` (the tree API and file downloads, plus HF's CDN redirects). This
  happens only when the model is not already present.
- `https://events.desertant.com/api/v1/license` and `/api/v1/activate`
  (`core/Sources/Usage/Licensing.swift`, `defaultLicenseEndpoint`).
- A `grep` over `Sources/` finds no other URL, no analytics and no crash reporter. A 27 Nov
  strace of the Node SDK in E2B ([moderation-and-csam.md](moderation-and-csam.md)) saw only those
  two destinations.

**Payload of the grant request** (`LicenseGrantRequest`, `Licensing.swift` and `Wire.swift`) [source]:

| Field | Value on our app |
| --- | --- |
| `installId` | a random UUIDv4 generated on device, stored in UserDefaults `ai.desertant.usage.deviceId` (not IDFA/IDFV) |
| `model`, `modelVersion` | `voz`, `v0.5.0` |
| `sdk` | `{name: "desert-ant-core", version: "6.0.1"}` |
| `platform` | `ios` on iPhone and iPad; **`server` on macOS** (the SDK maps every desktop to `server`) |
| `app.id` | `Bundle.main.bundleIdentifier` |
| header `Authorization: Bearer <apiKey>` | only if a key is set |

**Other requests and data** [source]:

- The activate request sends the signed licence token, `model` and `modelVersion`.
- No device model, no OS version and no counts are sent:
  - `DesertAnt.sendsDeviceContext` is deprecated with "Has no effect. The SDK sends no device
    context".
  - The privacy manifest (`core/Sources/UsagePrivacy/Resources/PrivacyInfo.xcprivacy`) declares
    only a DeviceID, not linked and not tracking, and says "No model input or output is ever sent:
    no text, audio, or results."
- The vendor still receives the IP address and URLSession's default User-Agent, as with any web
  request.
- [vendor] The vendor says it never stores the install ID, the API key, the IP address or the
  headers. It keeps a monthly licence ID derived with a one-way function (`terms` §8).

**When it is sent** [source]:

- Loading a model (`licenseOnLoad`, in every `Voz` initialiser) starts a detached background task.
- The task makes a network request only if no valid signed licence is stored, or if that licence
  has not yet recorded `voz`.
- Licences last one month and are checked locally against built-in public keys
  (`LicenseVerifier.swift`). So in practice there is about one request per device per month, plus
  one activation per further model.
- `transcribe` calls `licenseOnRun`, which returns at once on a phone or Mac. It only does work in
  a server deployment that has a device-id secret (`DeviceLicensing.swift`).

**Offline behaviour** [source]:

- The licence task never blocks or fails the model load or transcription. No code outside `Usage/`
  reads the licence state.
- With no network it retries every 5 minutes while the process runs.
- On HTTP errors it backs off from 1 minute up to 6 hours.
- On a refusal (400 or 422) it stops for 24 hours.
- [vendor] The terms nevertheless say "The SDK needs a license to run a model" and that the
  licence check "has no opt-out" (§3, §8). Contractually we must not block it. The code does not
  enforce it.

**Can it be disabled or reduced?** No.

- Removing, blocking or spoofing the check breaches §6.
- `DAL_LICENSE_ENDPOINT` (an environment variable) only redirects it, and using it would also
  breach §6.
- A signed offline licence that needs no check exists only under a custom agreement.
- The volume is already minimal: about one request a month, with no content.

**Disclosure** [vendor]:

- Desert Ant Labs is an independent controller of this data (`terms` §8).
- We must name the licence check in our privacy notice.
- App Store privacy label: "Device ID, not linked, app functionality". This comes from the SDK's
  privacy manifest.

**Open item:** macOS reports `platform: "server"`. A Mac app used by one person is not a "Server
Deployment" under the terms' definition, and the SDK sends no device id for it.
[unknown] Whether the vendor counts it correctly. Ask licensing@ together with the hosting
question.

## 6. Fallback

Not needed: Voz passes all three stop-conditions.

If that changes (a future SDK sends content, the terms forbid the use, or a target device fails),
fall back to the existing WhisperKit path:

- Argmax, MIT licence.
- `openai_whisper-small`, 216 MB.
- Downloaded from Hugging Face. After that it makes no network request.
- Code: `apple/SocialHub/Sources/Features/Chats/SpeechModelStore.swift`, behind the kit's
  `SpeechModel` protocol.

Keep that path compiled for two reasons:

- It handles languages outside Voz's 25 (Whisper detects about 99).
- It is the build for AGPL forks without a Desert Ant key.

## How integrated

Done on 5 Dec 2026 in the Apple app (iOS, iPadOS, macOS). Decisions and the exact rules are in
[voice-transcription.md "Status and implementation decisions"](../specs/voice-transcription.md).
Nothing was built or run here: the dev server compiles the kit only; the app builds on the Mac.

- **Package**: `apple/project.yml` package `DesertAntCore` (`desert-ant-core`, pinned exactly at
  6.0.1, because this review covers 6.0.1), products `Voz` and `DesertAnt`, linked into
  `SocialHub` and `SocialHub_macOS` only. The Watch target links none of it.
- **Setup** (`SpeechEngines.swift`, `DesertAntSetup`): `fasterNeuralEngineCompile = false`,
  `logLevel = .error`, and `configure(apiKey:)` only when Info.plist `DesertAntAPIKey` (build
  setting `DESERT_ANT_API_KEY`) is non-empty. Nothing else is configured; the licence check and
  usage reporting are untouched, as the terms require.
- **Loading**: `Voz(modelDirectory:)` from the app-group folder the Background Assets extension
  fills, or `Voz.download(directory:)` + `Voz(modelDirectory:)` from Application Support. One
  instance (`VozEngine`), pre-loaded after the download; unloaded on memory warnings.
- **Files and hosting**: the extension downloads exactly the Apple files of `v0.5.0` (18 files,
  336,665,673 bytes; list and sizes pinned in SocialHubKit `VozAssets`) from Hugging Face resolve
  URLs, the same source the SDK uses. Apple-hosted asset packs were not used, so the "hosted
  service" question in section 1 does not arise.
- **Transcribing**: `voz.transcribe(url)` on the m4a (sender: right after Stop; receiver: the
  decrypted audio in a temporary file, deleted afterwards). The language tag comes from
  NaturalLanguage on the text. WhisperKit remains the fallback behind the kit's `SpeechModel`
  (`RoutedSpeech`).
- **Live**: `VozLiveTranscriber` wraps `voz.liveTranscriber()` for the calls work (append tap
  buffers, incremental segments with timestamps, stop); no UI.
- **Network**: unchanged from section 5: Hugging Face for the model, `events.desertant.com` for the
  licence; no content in either. The privacy policy draft names both with the exact fields.
- **Attribution**: menu → About → Acknowledgements: "Voz by Desert Ant Labs" linking desertant.com,
  and the NVIDIA Parakeet CC BY 4.0 credit.
- **Still to do**: Marco's report on telemetry (this file). The API key and the licensing email are
  dropped (Marco, 5 Dec 2026: no API key requirement and no licensing email; the model comes straight from Desert Ant's Hugging Face repo, never self-hosted.).
