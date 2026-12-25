# Live speech-to-text on the Apple Watch: evaluation (25 Dec 2026)

Question: can a small model show the words of a voice message live on the Watch, offline, in German
and English? Follows [voice-transcription.md](../specs/voice-transcription.md) ("Apple's built-in
recognition and the Watch") and [speech-to-text-models.md](speech-to-text-models.md). Investigation
only: nothing changed in the app and nothing ran on a Watch.

Labels: **[measured]** here on a Linux server, **[source]** read at the primary source on 25 Dec 2026,
**[unknown]** not established.

## Recommendation

**Try live text on the Watch with the Kroko streaming model, as a preview that Voz on the iPhone
replaces. Do not use Whisper tiny or base. Keep today's iPhone route in the app until a small test on
a real Watch passes.**

- Kroko is the only Watch-sized candidate whose German is usable: about 1 word in 7 wrong. The next
  best (Moonshine Small) gets 1 in 4 wrong and 2 in 3 with background noise; Whisper tiny and base get
  4 to 5 in 10 wrong live. Kroko's English: 1 in 11. [measured]
- Its words rarely change once shown (6–8 %), and it needs the least computing time. [measured]
- Voz stays clearly better (German 5 %, English 4 %), so replacing the Watch text when the iPhone is
  reachable is worth it. [measured]
- Two things can still stop it: speed and memory on a real Watch are **[unknown]**, and the model's
  licence needs one clarification (below). If either fails, keep the iPhone route. No other candidate
  is good enough in German to take its place.

## Results

WER = share of words wrong, missing or extra; lower is better. "Chat set" = 15 human recordings per
language, so the ranges are wide; the 50-sentence control set is steadier. All [measured].

| Model (size on disk) | German chat set, live | English chat set, live | German control, finished | English control, finished |
|---|---:|---:|---:|---:|
| **Voz** (comparison, iPhone; finished recording only) | **5.3 %** (1–12) | **3.6 %** (2–6) | 7.2 % | 7.1 % |
| Parakeet v3 (Voz's base model; finished only) | 8.3 % (2–17) | 2.3 % (1–4) | 5.6 % | 7.2 % |
| **Kroko 128-L** (71 MB per language) | **13.6 %** (7–21) | **9.0 %** (4–14) | 9.0 % | 11.1 % |
| Moonshine Small Streaming (122 / 142 MB) | 26.0 % (9–48) | 14.5 % (7–22) | 10.5 % | 14.1 % |
| Whistle (16.9 MB, all languages) | 36.6 % (24–52) | 19.7 % (12–28) | 23.7 % | 16.2 % |
| Moonshine Tiny Streaming (32 / 45 MB) | 37.4 % (19–58) | 33.0 % (17–53) | 14.7 % | 23.3 % |
| Vosk small (96 / 71 MB unpacked) | 40.7 % (28–56) | 27.9 % (17–37) | 23.7 % | 22.5 % |
| Whisper base (147 MB for WhisperKit) | 40.9 % (25–60) | 11.6 % (6–17) | 25.6 % | 12.9 % |
| Whisper tiny (77 MB for WhisperKit) | 49.5 % (33–68) | 20.8 % (11–30) | 36.7 % | 18.3 % |

In brackets: 95 % bootstrap range over the clips.

**Parts of the chat set, and synthetic voices** (WER German / English; Voz finished, others live):

| Model | Spontaneous phone speech (8 + 8) | Read sentences (7 + 7) | The noisy ones of these (5 + 5) | Synthetic voices (5 + 5, separate) |
|---|---:|---:|---:|---:|
| Voz | 7.3 / 2.5 % | 2.5 / 5.4 % | 13.4 / 2.3 % | 6.1 / 0.9 % |
| **Kroko** | 10.3 / 8.8 % | 18.5 / 9.3 % | 19.4 / 9.5 % | 5.1 / 6.3 % |
| Moonshine Small | 29.1 / 12.2 % | 21.6 / 18.1 % | 65.7 / 28.2 % | 13.1 / 2.7 % |
| Whistle | 34.6 / 22.8 % | 39.5 / 14.7 % | 64.2 / 25.9 % | 24.2 / 1.8 % |
| Moonshine Tiny | 41.5 / 40.9 % | 31.5 / 20.6 % | 76.1 / 57.7 % | 16.2 / 8.1 % |
| Whisper base | 47.0 / 13.8 % | 32.1 / 8.3 % | 64.9 / 16.8 % | 21.2 / 3.6 % |
| Whisper tiny | 52.6 / 25.3 % | 45.1 / 13.7 % | 87.3 / 35.0 % | 35.4 / 4.5 % |

Background noise is what breaks the small models in German. Kroko is the exception.

**Finished recording against live** (chat set, German / English): Whisper base 31.3 / 12.0 % finished,
40.9 / 11.6 % live. Whisper tiny 45.7 / 17.7 %, 49.5 / 20.8 %. Whistle 32.6 / 16.4 %, 36.6 / 19.7 %.
Moonshine Small 40.9 / 15.3 %, 26.0 / 14.5 %. Moonshine Tiny 38.9 / 34.7 %, 37.4 / 33.0 %. Kroko and
Vosk have only the live mode, so both are the same.

### Live behaviour

Audio was fed in 0.1 s pieces. The delay runs from the end of a spoken word until it is shown,
**without** computing time, so a Watch adds its own on top. "Changed" = shown words that were later
altered or removed, per 100 final words; it can exceed 100 when text is rewritten repeatedly.

| Model | Delay, median (slowest 10 %) | Changed, German / English | Computing time per second of audio (server) |
|---|---:|---:|---:|
| **Kroko** | 0.95 s (1.5 s) | **8 / 6 %** | **0.03–0.04 s**, 1 thread |
| Vosk small | 0.25 s (0.55 s) | 56 / 48 % | 0.1–0.2 s |
| Moonshine Small | 0.5–0.6 s (1.1 s) | 67 / 78 % | 0.3–0.4 s |
| Moonshine Tiny | 0.5 s (1.0 s) | 89 / 103 % | 0.2 s |
| Whistle | 0.4–0.5 s (1.3 s) | 110 / 30 % | 0.75–0.8 s, 1 thread |
| Whisper tiny | 0.45 s (1.0 s) | 126 / 44 % | 0.6–1.6 s, 8 threads |
| Whisper base | 0.45 s (1.4 s) | 104 / 30 % | 1.1–2.5 s, 8 threads |

- Kroko shows text in blocks, about every 1.3 s, then leaves it alone. The rest update faster but
  keep rewriting.
- Whisper reads the whole recent recording again every second. Base could not keep up even on the
  server. The Neural Engine differs, but the wasted work is the same.
- The computing times compare models roughly; they are not Watch speeds.

### Names, places, times and numbers

Correct in the read and synthetic clips (plus two amounts from a phone clip); same mode as the first table.

| | Voz | Kroko | Moonshine Small | Moonshine Tiny | Whisper base | Whisper tiny | Whistle | Vosk |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| Names and places, German (20) | 16 | 14 | 15 | 13 | 10 | 7 | 7 | 13 |
| Names and places, English (23) | 19 | 16 | 19 | 17 | 18 | 17 | 18 | 19 |
| Times and numbers, German (19) | 19 | 16 | 18 | 14 | 17 | 14 | 15 | 17 |
| Times and numbers, English (21) | 21 | 20 | 19 | 21 | 21 | 17 | 21 | 20 |

Typical mistakes:

- **Kroko**: unusual names ("Codebussertor" for "Kottbusser Tor"); years and decimals (1976 became
  "This non-shundert sechsundsiebzig"). It writes numbers as words ("vierzehn Uhr"), and the final
  full stop is often missing.
- **Whisper tiny/base and Whistle in German**: fluent but wrong sentences, and invented ones in noise.
  Whisper base returned only "... ... ..." for one clear clip.
- **Moonshine**: invents phrases in noise ("It's a Christmas party" six times).

### Examples

| | Text |
|---|---|
| **Reference** (German, noise) | Schönen guten Tag, ich möchte gerne eine Zahlung tätigen. Könnten Sie mir da eventuell behilflich sein? |
| Voz | … Könnten Sie mir da eventuell **benötigt** sein? |
| Kroko | Schönen guten Tag, ich möchte gerne eine Zahlung tätigen. Könnten Sie mir da eventuell behilflich sein? |
| Whisper base | Schönen guten Tag, ich möchte gerne einen **Zahlung-Titin kümmern, wie mir da Eventuell will.** |
| Whistle | **Das ist Schönen und sagen**, ich möchte gerne einen **Zahlungkätigen** könnten Sie mir da eventuell **wiederfest bleiben**. |
| **Reference** (German) | Hallo, ich versuche online eine Zahlung zu tätigen und mir wurde gesagt, dass ich einen Bestätigungscode per SMS bekomme. Stimmt das? |
| Voz | Same as the reference |
| Kroko | … dass ich einen Bestätigungscode per SMS bekomme, stimmt **es**? |
| Whisper tiny | Hallo, ich **verwuchte meine** Zahlung **für** tätigen und mir wurde gesagt, dass ich ein **Bestätigung Code-Pair-Sen-S-Bekommen stimmt ist**. |
| **Reference** (German, noise; Kroko's worst phone clip) | … weil ich nicht will, dass da was passiert und ich habe da Probleme und ich würde Sie bitten, mir dabei zu helfen. |
| Voz | … weil ich nicht will, dass da was passiert und **[rest missing]** |
| Kroko | … weil ich nicht will, dass **wenn das** passiert. Und ich habe **ein Problem eigentlich zur Welt**. |
| **Reference** (English) | Hi, I want to set up a joint account with my partner and I'm not sure how to do this. If you could let me know, thank you. |
| Kroko | … I'm not sure how to do this. If you could let me know **[thank you missing]** |
| Moonshine Tiny | Hi, I **once said I'm trying to count** with my partner, and I'm not sure how to do this. Um, **Thank you, good luck, Mina.** Thank |
| **Reference** (German, synthetic, noise) | Treffen wir uns am Samstag um vierzehn Uhr im Café Morgenrot? Falls es regnet, gehen wir zu Sophie nach Neukölln. |
| Voz | … um 14 Uhr im Café **Morgenbrot**. Falls es regnet, gehen wir zu Sophie nach Neukölln. |
| Kroko | … um vierzehn Uhr im **Kaffee morgenrot**. Falls es regnet, gehen wir zu Sophie nach Neukölln. |
| Whisper tiny | **Wir treffen uns an** Samstag **und** 14 Uhr in **Kaffee morgen rot**. Falls es regnet, gehen wir zu **so viel** nach **Neukein**. |

## Candidates: route to the Watch, memory and licence

| Model | watchOS in the source | Languages | Licence |
|---|---|---|---|
| Whisper tiny/base via WhisperKit | **Yes** [source]: package declares watchOS 10+, its CI tests in a Watch simulator, and its model list names `Watch7`/`Watch8` hardware (S9, S10) with tiny (default) and base | one model, detected the language on 30 of 30 clips [measured] | MIT / MIT |
| Kroko (streaming Zipformer) | **Not from the makers** [source]: sherpa-onnx and ONNX Runtime have no watchOS build option. Own route through Rust below | one model **per language** | Community models "CC-BY-SA" per the model card, see below |
| Whistle | No official watchOS support, but pure Rust; compiles for both Watch chip types [measured] | 7 in one model, detected on 30 of 30 clips [measured] | Apache-2.0 / Apache-2.0 |
| Moonshine Streaming | No [source]: Swift package lists iOS and macOS; ONNX Runtime | one model per language | MIT / MIT (all streaming models, German included) |
| Vosk small | Not found; not pursued because of its accuracy | one model per language | Apache-2.0 |
| Voz | No [source] | 25 | see the Voz evaluation |

**Route for Kroko.** The Watch app already contains the project's Rust core for both Watch chip types
(`arm64`, `arm64_32`). `rten`, a runtime written in Rust (MIT or Apache-2.0):

- compiles for `aarch64-apple-watchos` and `arm64_32-apple-watchos` [measured, compile only];
- loads the published German Kroko files unchanged, and on one test block its result was within 2 %
  of ONNX Runtime's [measured]. A whole transcript through `rten` was **not** compared;
- needed 0.10 s on one server thread per 1.28 s block, and 116 MB of memory at most including loading
  [measured on Linux].

**Memory of the others** on Linux [measured]: Whistle 65–80 MB at most. The remaining test programs do
not predict memory on a Watch, so their values are left out.

**App size.** App Store Connect lists 75 MB as the maximum for watchOS apps [source]. German and
English Kroko together are 142 MB, so the models must be downloaded after installation, with the
same consent as the iPhone models.

**Language.** Kroko must be told the language before speaking starts. Possible rule: the chat's last
language, otherwise the device language, with a switch on screen. Not tested.

**Kroko licence: clarify before shipping.** The model card says the community models are "CC-BY-SA",
but gives no version, names the licence "test" and links a `LICENSE` file that is **empty** [source].
CC BY-SA 4.0 would allow commercial use with credit, and a separately downloaded model file should not
affect our AGPL code; that is my reading, not legal advice. Ask the makers (Banafo) to confirm the
version and that it covers the converted files. No cost or account is involved in asking.

**Apple.** No change: SpeechAnalyzer, SpeechTranscriber and SFSpeechRecognizer remain unavailable to
apps on watchOS according to [the evaluation of 20 Dec](apple-speech-evaluation-2026-12.md); not
checked again for watchOS 27.

## Test material and method

- **Human recordings, 15 German + 15 English, 7 to 24 s:** 8 per language from MInDS-14 (spontaneous
  requests to a bank by phone) and 7 from FLEURS (read sentences with names, places, dates, numbers).
  Both CC BY 4.0. A third of them got voices and rumble mixed in at 10 dB below the speech.
- **References:** FLEURS ships exact texts; four were adjusted to what was spoken. The MInDS-14 texts
  are visibly machine-made and wrong ("Treppe" for "Transaktion"), so they were corrected where
  Whisper large-v3 and Parakeet v3 agreed or the context was clear. **Nobody listened to the clips.**
  This favours Voz and Parakeet slightly on the phone clips.
- **Synthetic, reported separately:** 5 + 5 invented chat messages with names, places and times, spoken
  by Piper voices.
- **Control:** 50 + 50 further FLEURS sentences without noise.
- **Not covered:** real chat messages recorded on a wrist, dialects, mixed languages, wind. No openly
  licensed set of German chat voice messages with reliable texts was found.
- **Scoring:** punctuation, capitals and filler sounds ignored; "14 Uhr" equals "vierzehn Uhr".
- **Versions:** faster-whisper 1.2.1 (full precision, WhisperKit's live logic rebuilt from its source),
  sherpa-onnx 2.0.4 (Kroko of 6 Aug 2025), moonshine-voice 0.1.6, vosk 0.3.45, whistle-rust `8ade7ab`,
  `rten` 0.28.0, and Voz through Desert Ant's Linux command line 1.3.0 (SDK 7.1.1; the app uses 6.0.1).
- Everything ran on E2B. No audio, model or test script is in this repo.

**AssemblyAI: not used.** SocialHub has no AssemblyAI access. Its sample files are public, but offered
for sending to its own API, with no reuse licence stated. The terms (22 Dec 2026) allow use of the
services only "for the internal business purposes of Customer" and forbid "competitive analysis or
benchmarking". Using the samples needs AssemblyAI's written permission; an account or payment would not
settle it. Little is lost: only one listed file is a short phone message (27 s, English), none is
German, and only expected snippets are published, not full reference texts.

## What the server cannot show

- Speed on a Watch, and whether a block is ready before the next one arrives.
- How much memory watchOS gives the app. Apple publishes no figure that I found, and the app is
  terminated when it uses too much.
- Heat, battery use, and what happens when the wrist drops or the screen turns off.
- The Watch microphone's sound. The phone clips here are narrowband and probably harder.
- Exact accuracy on Apple hardware: WhisperKit's Core ML models, Voz on the Neural Engine, and Kroko
  through `rten` can each differ from the builds measured here.

## Smallest real-Watch test (proposal, not built)

A separate throwaway Watch app, not the SocialHub app, with one button:

1. Load the German Kroko model through `rten`; run the 10 synthetic clips from files, then
   one minute from the microphone while also recording.
2. Log time per 1.28 s block, load time, free memory (`os_proc_available_memory`), heat state, and
   battery before and after 10 minutes of continuous use.
3. Compare the text with the server's text for the same clips.

**Pass:** the slowest 5 % of blocks take under 0.6 s, the app is never terminated, the heat state stays
below "serious", and the text matches the server within 1 point of WER. **Fail on any of these:** keep the
iPhone route.

It needs Marco's go-ahead, a Watch of the oldest chip we want to support, and one signed build.
Clarify the Kroko licence first, because it costs nothing and can end the idea.

## Sources

- WhisperKit: [Package.swift](https://github.com/argmaxinc/argmax-oss-swift/blob/main/Package.swift),
  [Watch tests in CI](https://github.com/argmaxinc/argmax-oss-swift/blob/main/.github/workflows/unit-tests.yml),
  [models and device list](https://huggingface.co/argmaxinc/whisperkit-coreml) (commit `65e902c`)
- Kroko: [model card](https://huggingface.co/Banafo/Kroko-ASR),
  [files used](https://github.com/k2-fsa/sherpa-onnx/releases/tag/asr-models)
- [ONNX Runtime build options](https://github.com/microsoft/onnxruntime/blob/main/tools/ci_build/build_args.py),
  [rten](https://github.com/robertknight/rten),
  [Rust on watchOS](https://doc.rust-lang.org/rustc/platform-support/apple-watchos.html)
- Moonshine: [models](https://github.com/moonshine-ai/moonshine/blob/main/docs/models/available-models.md),
  [licence](https://github.com/moonshine-ai/moonshine/blob/main/LICENSE);
  Whistle: [whistle-rust](https://github.com/larsbrubaker/whistle-rust);
  Vosk: [models](https://alphacephei.com/vosk/models)
- Apple: [maximum build file sizes](https://developer.apple.com/help/app-store-connect/reference/app-uploads/maximum-build-file-sizes/),
  [os_proc_available_memory](https://developer.apple.com/documentation/os/os_proc_available_memory)
- Test data: [MInDS-14](https://huggingface.co/datasets/PolyAI/minds14),
  [FLEURS](https://huggingface.co/datasets/google/fleurs),
  [Piper voices](https://huggingface.co/rhasspy/piper-voices)
- AssemblyAI: [sample files](https://www.assemblyai.com/docs/samples),
  [terms](https://www.assemblyai.com/legal/terms)
