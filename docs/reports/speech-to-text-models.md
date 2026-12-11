# On-device speech-to-text models for the Apple app

Research of 5 December 2026. Follows [voz-evaluation-2026-12.md](voz-evaluation-2026-12.md), which
covers the Voz SDK source, network calls and terms in detail. Nothing here was built or run on a
device. Numbers are as published by the named source, on the named dataset.

**Summary.** Voz is NVIDIA's Parakeet TDT 0.6B v3, compressed for the Neural Engine. Parakeet v3 is
the strongest German + English model under 1 GB that we can run on an iPhone today. The same base
model is also available in open form through FluidAudio (Apache-2.0 code, CC BY 4.0 weights), with no
API key, no licence check and no device cap. Recommendation: keep Voz for voice messages for now. Swap
the WhisperKit-small fallback for FluidAudio + Parakeet v3, and evaluate NVIDIA's Nemotron Unified ASR
0.6B (streaming, German) through FluidAudio for live call captions. Measure German on our own
recordings before deciding to switch fully.

## Voz facts checked against Desert Ant's own text

**"No API key": only true for development.** I could not find the wording "on-device, scriptable, no
API key" on desertant.com, in the desert-ant-core README or docs, in the Hugging Face model card or in
the CLI README (all fetched 5 Dec 2026). "Everything runs on-device … with no account or API keys" is
the wording of the **Moonshine** README, not Desert Ant's. Desert Ant says:

- desert-ant-core README, "API key": "An app in production needs an API key. Keys are free, from
  platform.desertant.com. … You can build and test without a key."
  ([README](https://github.com/Desert-Ant-Labs/desert-ant-core#api-key))
- `docs/setup.md`: "The models run without a key, so you can build and test first." and "An app in
  production needs an API key." ([setup](https://github.com/Desert-Ant-Labs/desert-ant-core/blob/main/docs/setup.md))
- Licence 1.2: "You may use the SDKs without an API key to build, test, and evaluate your
  application, and to publish your source code. Production Use, as the Terms of Service define it,
  needs an API key from your own Account or an offline license."
  ([1.2.txt](https://license.desertant.com/1.2.txt))
- Terms §3: "Development Use needs no API Key. Production Use does" and "Production Use without a
  valid API Key is a breach of these Terms." §20: "Testers recruited or paid from outside your
  organization, and customer pilots, are Production Use." ([terms](https://license.desertant.com/terms))
- Where the key is used: only in the licence check (`Authorization: Bearer` on
  `events.desertant.com/api/v1/license`). The model download from Hugging Face needs no key. The SDK
  does not block inference without a key; the requirement is contractual
  ([voz-evaluation-2026-12.md](voz-evaluation-2026-12.md) §5). Terms §8: "The License Check has no
  opt-out" and "never sends your inputs, Outputs, or users' content, and the SDKs send no analytics."

**"Free up to 100K devices": correct, with a narrower unit.**

- Voz page and homepage: "Free up to 100k monthly active devices across models. Unlimited
  inference." FAQ: "Contact us for custom licenses." ([Voz](https://desertant.com/models/voz/))
- Terms §3: "Your Account receives 100,000 Monthly Licenses for free per calendar month." "A Monthly
  License is for one of your applications on one device" and "a device that runs three of your
  applications requires three Monthly Licenses." "We charge or invoice your use above the free tier."
  "Contact licensing@desertant.com for pricing." ([terms](https://license.desertant.com/terms))
- README: "Most apps can use the SDK for free. At scale, you need a commercial license."
- So the cap is 100,000 app-device pairs per month per account, not 100,000 users. Our iOS and macOS
  apps count separately, and the price above the cap is not public.

## Comparison

WER = word error rate, lower is better. Datasets differ between rows, so compare within a column only
where the same source is named. "OAL" = Hugging Face Open ASR Leaderboard average (the set of datasets
changed over time; see notes).

| Model | Size on disk | English WER | German WER | iPhone speed | Licence (code / weights) | Telemetry | Integration |
| --- | --- | --- | --- | --- | --- | --- | --- |
| **Voz** (Parakeet TDT 0.6B v3, compressed) | 337 MB | 6.43 % (6 OAL sets, vendor; turbo 7.00 % same method) | not published; base model 5.04 % FLEURS | 10 min in 0.98 s on iPhone 18 Pro (615x), 2.0 s on 17 Pro, 2.1 s on 15 Pro (vendor) | DAL Source-Available 1.2 / same (+ NVIDIA CC BY 4.0) | Monthly licence check to events.desertant.com, no content; key needed in production | SwiftPM, Core ML on ANE, file + live (sliding 15 s window), word timestamps, self-host OK |
| **Parakeet TDT 0.6B v3** via **FluidAudio** | ~480 MB (v3); ~220 MB (Redux, 2-bit) | 6.34 % OAL (NVIDIA card) | 5.04 % FLEURS, 4.84 % CoVoST (NVIDIA); 5.9 % FLEURS for the Core ML port (FluidAudio, M4 Pro) | not published for iPhone; ~200x on M4 Pro (FLEURS de) | Apache-2.0 / CC BY 4.0 | none found; downloads from huggingface.co or a mirror, offline mode | SwiftPM, Core ML on ANE, batch + sliding window, word timestamps, custom vocabulary |
| **Nemotron Unified ASR 0.6B** via FluidAudio | unknown | 4.68 % offline, 5.41 % at 1.12 s (cleaned OAL sets, not comparable) | 4.32 % offline, 5.45 % at 1.12 s, 6.30 % at 0.56 s (FLEURS+CV+MLS avg, NVIDIA) | unknown | Apache-2.0 / OpenMDW-1.1 | as FluidAudio | SwiftPM, true streaming 0.16–2.08 s, punctuation; released 27 Oct 2026, new |
| **WhisperKit** whisper-small | 216 MB | 8.59 % OAL (old set) | 10.2 % FLEURS (Whisper paper) | unknown on iPhone; 35x on M4 Mac mini (small.en, Argmax) | MIT / MIT | none found; HF download | SwiftPM, Core ML, streaming, word timestamps, 99 languages + language ID |
| WhisperKit large-v3-turbo (quantized) | 626–632 MB | ~7.0 % (6 OAL sets, Desert Ant's measurement) | not published (large-v2: 4.5 % FLEURS) | unknown | MIT / MIT | as above | as above |
| WhisperKit distil-large-v3 | 594 MB | 9.7 % short-form (distil card, own set) | English only | unknown | MIT / MIT | as above | as above |
| **whisper.cpp** (small / turbo q5_0) | 466 MiB / 547 MiB | same weights as Whisper; quantisation effect unknown | as Whisper | unknown | MIT / MIT | none; you fetch the files | C API, XCFramework, Core ML encoder, experimental word timestamps |
| **Moonshine** Small / Medium Streaming | unknown (123 M / 245 M params) | 7.84 % / 6.65 % OAL (float) | 7.5 % Small Streaming (400-clip FLEURS+MLS sample, quantized) | iPad A16 per-update latency 95 ms / 174 ms (not RTF) | MIT / MIT (legacy non-English non-streaming models are non-commercial) | none found; download.moonshine.ai | ONNX Runtime C++ core, Swift package (iOS slices only), streaming, word timestamps |
| **Apple SpeechTranscriber** (iOS 26) | system asset, not in app | 14.0 % on earnings22 subset (Argmax; small.en 12.8 %, parakeet-v2 11.7 %) | not published | unknown on iPhone; 70x on M4 Mac mini (Argmax) | Apple system framework | Apple OS; asset via AssetInventory | Swift, async streams, volatile + final results, timing; iOS/macOS 26+ and supported devices only |
| **SFSpeechRecognizer** on-device | system | not published | not published | unknown | Apple system framework | on-device only with `requiresOnDeviceRecognition` | old API, custom vocabulary, per-locale on-device support |

## Candidates

### Voz (Desert Ant Labs), integrated today

- Vendor docs: "Voz is NVIDIA's Parakeet TDT 0.6B v3, converted and compressed to run on phones,
  laptops and in the browser." So its quality ceiling is Parakeet v3, packed into 337 MB.
- The only published iPhone speed numbers for a Parakeet model are Voz's. Fastest runs of three on
  10 min of audio. Memory use on iPhone is not published; the docs say long files need no more
  memory than short ones.
- 25 European languages, no language detection (needs the separate Ear model).
- Costs: production API key, monthly licence check (no content), 100,000 app-device licences per
  month free, unknown price above. Source-available, not open source. Needs an AGPL §7 exception
  when SocialHub goes public. Private Core ML key must be switched off (see the evaluation).
- German WER after Voz's compression is not published. Only the uncompressed base model's 5.04 %
  FLEURS is known.

### Parakeet TDT 0.6B v3 / v2 through FluidAudio

- FluidAudio (FluidInference) is an Apache-2.0 Swift package (iOS 17+, macOS 14+) that runs Parakeet
  on the Neural Engine. Weights on Hugging Face as `FluidInference/parakeet-tdt-0.6b-v3-coreml`,
  licence CC BY 4.0 (attribution to NVIDIA).
- FluidAudio's own FLEURS run of its Core ML port: German 5.9 %, English 5.4 % (M4 Pro). Variants:
  "Ultra" (moondream post-training, ~630 MB, better FLEURS mean 11.67 vs 14.81 %) and "Redux" (2-bit,
  ~220 MB, iOS 18+). The licence of the Ultra/Redux weights was not checked.
- Network: a grep of the library sources finds only huggingface.co (model download). `ModelHub
  .offlineMode` disables all downloads; `ModelRegistry.baseURL` points at our own mirror. No key, no
  licence check, no telemetry found. No usage cap.
- Integration: word timestamps, custom vocabulary boosting (CTC 110M), VAD and diarization in the
  same package. iPhone RTF is not published; Encoder first compile on iPhone 16 Pro Max took 3.4 s
  cold, 0.16 s warm.
- Parakeet v2 is English only (6.05 % OAL) and not useful for German.

### NVIDIA Nemotron Unified ASR 0.6B (streaming)

- Multilingual successor of Parakeet Unified: same 25 languages, punctuation, one model for offline
  and streaming. Latency set at run time from 2.08 s to 0.16 s.
- German, NVIDIA card (average of FLEURS, Common Voice, MLS): 4.32 % offline, 5.45 % at 1.12 s,
  6.30 % at 0.56 s, 10.01 % at 0.16 s.
- Licence OpenMDW-1.1 ("ready for commercial/non-commercial use"). Permissive; I did not review it
  formally for AGPL.
- FluidAudio ships a Core ML port (`FluidInference/nemotron-labs-unified-asr-0.6b-coreml`). Size and
  iPhone speed are unknown. FluidAudio warns that some int8 encoders fail to load on A16; use fp16
  on iOS. Released 27 Oct 2026, so expect rough edges.

### WhisperKit (Argmax) with Whisper small, large-v3-turbo, distil

- MIT Swift package (now `argmax-oss-swift`), iOS 16+, macOS 13+. Our current fallback
  (`openai_whisper-small`, 216 MB). Source grep shows only Hugging Face downloads, no telemetry.
- German: Whisper small 10.2 % FLEURS, about twice Parakeet v3's error. large-v3-turbo is better but
  632 MB and OpenAI publishes no German number for it; OpenAI notes "lower accuracy on low-resource
  … languages". distil-large-v3 is English only, so it is out.
- Strengths: 99 languages and language identification, streaming, word timestamps. Argmax's
  Parakeet support is in the paid Pro SDK only.
- Argmax's WhisperKit paper (arXiv 2507.10860) reports 0.46 s latency and 2.2 % WER for its best
  configuration; the device and model are not named in the abstract.

### whisper.cpp

- MIT, C/C++, Metal and an optional Core ML encoder (the Core ML model must be generated with
  Python tools). XCFramework and a SwiftUI example exist.
- Same Whisper weights, so same German quality as WhisperKit at the same size; quantized
  large-v3-turbo q5_0 is 547 MiB.
- Streaming is an example tool, word timestamps are experimental. More glue code than WhisperKit for
  no quality gain on Apple. iPhone speed unknown.

### Moonshine (Moonshine AI, formerly Useful Sensors)

- MIT code and MIT weights for all streaming models and all English models. Only legacy
  non-streaming models for other languages (Arabic, Japanese, Korean, Mandarin, Spanish Base,
  Ukrainian, Vietnamese) use the non-commercial Community License. German Streaming is MIT.
- German Small Streaming 7.5 % (quantized, 400-clip FLEURS + MLS sample, not a full benchmark).
  English Medium Streaming 6.65 % OAL. Built for low-latency live speech with caching.
- Runs on ONNX Runtime (CPU), not Core ML. The Swift package's XCFramework has iOS slices only; macOS
  needs a manual build. Models download from download.moonshine.ai. Ten STT languages only.

### Apple SpeechAnalyzer / SpeechTranscriber (iOS 26) and SFSpeechRecognizer

- SpeechTranscriber: iOS, iPadOS, macOS 26.0+. The model is a system asset managed by AssetInventory,
  so it costs no app download. Not every device supports it; Apple says to check support and fall
  back to `DictationTranscriber`. Supported locales come from a runtime query; I did not verify
  German from Apple's docs.
- Apple publishes no WER. Argmax measured 14.0 % on an English earnings-call subset (biased source:
  Argmax sells a competitor). No German numbers from any source.
- Privacy: processing on device; the asset download goes to Apple. No vendor key, no cap, nothing
  for AGPL to worry about (system framework).
- SFSpeechRecognizer: older API. Only on-device when `requiresOnDeviceRecognition` is set, otherwise
  audio goes to Apple's servers, which our rules forbid. Quality is not published. Keep it only as a
  last-resort fallback for devices without SpeechTranscriber.

## Recommendation

**Voice messages (German + English, file-based):** Parakeet TDT 0.6B v3 class models are the best
quality under 1 GB for both languages. Keep **Voz** for now: it is integrated, has the only published
iPhone speed numbers, and passes our privacy rules. Its costs are the production key, the monthly
licence ping, the 100,000 app-device cap with unknown pricing above it, and the AGPL exception.

**Fallback and AGPL build:** replace WhisperKit `openai_whisper-small` behind the `SpeechModel`
protocol with **FluidAudio + Parakeet TDT 0.6B v3**. Same base model, about half Whisper-small's
German error, open licences (Apache-2.0 + CC BY 4.0, both usable with AGPL-3.0), no key, no network
except the model download, which we can mirror. Keep a WhisperKit model only if we need languages
outside the 25.

**Before relying on either:** measure German and English WER and iPhone speed for Voz and FluidAudio
on the same test set (FLEURS de/en plus voice notes recorded by the team). WER can be measured on
the build Mac; speed needs a real iPhone (the Simulator has no Neural Engine), which only Marco can
approve. If FluidAudio matches Voz on German within about 0.5 points and
runs fast enough on an iPhone 13–15, switch to it and drop Voz before going public.

**Live call transcription:** start with the existing `VozLiveTranscriber` (sliding window, about one
update per second). Evaluate **Nemotron Unified ASR 0.6B via FluidAudio** as the streaming
replacement: true streaming with German at 5.45 % WER at 1.12 s latency. On iOS/macOS 26 devices
where it is supported, **Apple SpeechTranscriber** is a zero-download fallback for live captions, but
its German quality is unmeasured. Do not use SFSpeechRecognizer server mode.

## Whistle for the web app (measured 11 Dec 2026)

Marco asked (7 Dec 2026) whether Whistle (Cactus Compute; 16.9 MB, 7 languages, word timestamps;
weights `Cactus-Compute/whistle`, Apache-2.0) can transcribe voice messages in the web app, which
had no speech-to-text. A Hacker News tester reported poor accuracy (70/170 sentences vs Qwen
168/170), so this was measured, not taken from a model card.

**Setup.** 50 English and 50 German FLEURS test sentences (one recording per sentence; references
from the dataset; clips used in E2B only, never committed). Whistle through the pure-Rust port
`whistle-rust` (commit `8ade7ab`), natively and as WASM (simd128, one thread) in headless Chromium.
The app's model (Voz) only runs on Apple devices, so NVIDIA Parakeet TDT 0.6B v3 (int8,
sherpa-onnx), the network Voz compresses, stands in for "the app's transcripts". WER on lower-cased
words without punctuation. E2B sandbox: 8 vCPU Intel Xeon 2.6 GHz; a phone is approximated by
Chromium's 4× CPU throttling (no real phone or laptop was measured).

| System | WER en | WER de | Exact sentences en / de |
|---|---:|---:|---:|
| Parakeet v3 (app's model family) | 6.3 % | 9.3 % | 23/50, 14/50 |
| Whistle, 3 beams (default) | 12.8 % | 20.4 % | 9/50, 0/50 |
| Whistle, 1 beam | 14.7 % | 23.6 % | 6/50, 0/50 |

Whistle against Parakeet's own output: 11.2 % (en), 22.1 % (de). Automatic language detection
picked the right language on all 100 clips and never looped. Typical errors are near-homophones
and names ("steining" for "studying", "Einkaufspromonate", "Salgosgebürge"); German compounds and
inflections suffer most.

| Browser run | Transcription speed (audio time) | Model load | WASM memory (load / peak) |
|---|---|---:|---|
| Desktop CPU, 3 beams | 0.092× (10 s clip ≈ 0.9 s) | 0.1 s | 61 / 120 MB |
| Desktop CPU, 1 beam | 0.055× | 0.15 s | 61 / 120 MB |
| 4× throttled (phone stand-in), 3 beams | 0.39× (10 s ≈ 3.9 s) | 0.6 s | 61 / 90 MB |
| 4× throttled, 1 beam | 0.24× | 0.6 s | 61 / 90 MB |

Download: model 16.9 MB (15.9 MB gzip, so served as is), WASM 0.50 MB (0.18 MB gzip).

**Decision: use it on the web, as an opt-in rough transcript.** About twice the app's errors, and
German is clearly weaker, but most sentences keep their meaning, and a voice message is usually
short and casual. It runs entirely in the browser (end-to-end encryption intact), fast enough even
throttled, and loads only when asked. Shown with a "Rough transcript" mark; a native app replaces
it with its own. 3 beams (the default): +40 % time for 2–3 points of WER. Spec:
[voice-transcription.md "Web"](../specs/voice-transcription.md). Not a candidate for the Apple app,
where Voz/Parakeet is twice as accurate.

## Sources

- Desert Ant Labs: [Voz page](https://desertant.com/models/voz/),
  [Voz docs](https://github.com/Desert-Ant-Labs/desert-ant-core/blob/main/docs/models/voz.md),
  [core README](https://github.com/Desert-Ant-Labs/desert-ant-core),
  [setup.md](https://github.com/Desert-Ant-Labs/desert-ant-core/blob/main/docs/setup.md),
  [licence 1.2](https://license.desertant.com/1.2.txt), [terms](https://license.desertant.com/terms),
  [HF model](https://huggingface.co/desert-ant-labs/voz), [CLI](https://github.com/Desert-Ant-Labs/desert-ant-cli)
- NVIDIA: [parakeet-tdt-0.6b-v3](https://huggingface.co/nvidia/parakeet-tdt-0.6b-v3),
  [parakeet-tdt-0.6b-v2](https://huggingface.co/nvidia/parakeet-tdt-0.6b-v2),
  [nemotron-labs-unified-asr-0.6b](https://huggingface.co/nvidia/nemotron-labs-unified-asr-0.6b)
- FluidAudio: [repo](https://github.com/FluidInference/FluidAudio) (commit 5be40c5, 1 Dec 2026),
  [Benchmarks.md](https://github.com/FluidInference/FluidAudio/blob/main/Documentation/Benchmarks.md),
  [Models.md](https://github.com/FluidInference/FluidAudio/blob/main/Documentation/Models.md),
  [parakeet-tdt-0.6b-v3-coreml](https://huggingface.co/FluidInference/parakeet-tdt-0.6b-v3-coreml)
- Argmax: [WhisperKit / argmax-oss-swift](https://github.com/argmaxinc/WhisperKit),
  [whisperkit-coreml models](https://huggingface.co/argmaxinc/whisperkit-coreml),
  [Apple and Argmax benchmark](https://www.argmaxinc.com/blog/apple-and-argmax),
  [WhisperKit paper](https://arxiv.org/abs/2507.10860)
- OpenAI Whisper: [paper, Table 13 FLEURS WER](https://arxiv.org/abs/2212.04356),
  [large-v3-turbo card](https://huggingface.co/openai/whisper-large-v3-turbo),
  [distil-large-v3 card](https://huggingface.co/distil-whisper/distil-large-v3)
- whisper.cpp: [README](https://github.com/ggml-org/whisper.cpp),
  [model sizes](https://github.com/ggml-org/whisper.cpp/blob/master/models/README.md)
- Moonshine: [repo and LICENSE](https://github.com/moonshine-ai/moonshine),
  [available models](https://github.com/moonshine-ai/moonshine/blob/main/docs/models/available-models.md),
  [accuracy](https://github.com/moonshine-ai/moonshine/blob/main/docs/models/accuracy.md),
  [Moonshine vs Whisper latency](https://github.com/moonshine-ai/moonshine/blob/main/docs/moonshine-vs-whisper.md)
- Apple: [SpeechTranscriber](https://developer.apple.com/documentation/speech/speechtranscriber),
  [SpeechAnalyzer](https://developer.apple.com/documentation/speech/speechanalyzer),
  [requiresOnDeviceRecognition](https://developer.apple.com/documentation/speech/sfspeechrecognitionrequest/requiresondevicerecognition)
- Leaderboard: [Open ASR Leaderboard](https://huggingface.co/spaces/hf-audio/open_asr_leaderboard)
  (raw result files are access-restricted; figures above are as quoted by the model vendors)
