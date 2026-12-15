# Local summary models for Apple devices

The comparison targets iPhone 13 Pro (A15, 6 GB), newer iPhones, iPad and Mac. It starts with the
[earlier voice-summary evaluation](voice-summary-models.md) and the December 12 synthetic iPhone
work from chat `a34ccec3`. The app takes text from a long message, voice transcript or consented
call transcript. Audio transcription is a separate step.

## Test options

| Candidate | Exact download | RAM and speed evidence | What to compare |
| --- | ---: | --- | --- |
| [Qwen3.5 0.8B](https://huggingface.co/Qwen/Qwen3.5-0.8B), Q4_K_M | 579,615,840 bytes | Earlier E2B Linux CPU test peaked at 1.31 GiB RSS. English/German memo runs took 6.66/6.42 s, both reaching the output cap. | Smallest option. It swapped a volunteer’s role in English and invented a date and time in German. Apache-2.0. |
| [Qwen3.5 2B](https://huggingface.co/Qwen/Qwen3.5-2B), Q4_K_M | 1,396,198,496 bytes | E2B Linux CPU peak 2.17 GiB RSS. Short EN/DE 6.89/6.32 s, long 9.95/10.30 s. | Mid-size option. Earlier German outputs were English and the short case changed the time. This version disables thinking and rejects detectable language mismatches and novel numeric expressions. Apache-2.0. |
| [Gemma 4 E2B IT](https://gemma.ai/models/gemma-4/model-card/), official QAT Q4_0 | 3,349,516,256 bytes | E2B Linux CPU peak 4.39 GiB RSS. Short EN/DE 5.77/7.26 s, long 8.28/9.80 s. An earlier set peaked at 4.42 GiB. | Generally stayed closer to the source than the smaller models in the earlier tests. It still missed or changed deadlines and occasionally answered in English for German input. Apache-2.0. |

The sizes are decimal bytes for the pinned text-only GGUF files. The app verifies size and SHA-256
before installation. Linux CPU timing includes prompt and decode and excludes weight download.
RSS is the Linux process high-water mark. Apple Metal buffer use, cold load time and iOS memory
limits differ. These figures cannot certify fit or speed on an A15, iPad or Mac.

The Qwen 2B/Gemma follow-up came from `E2B shell passed 6d88afd5355c 2m52s`. Its prompt
predates the current explicit language and sentence constraints. The Qwen 0.8B data come from
the [earlier Linux pre-screen](voice-summary-models.md#linux-pre-screen).

## Alternatives reviewed

| Candidate | Disposition |
| --- | --- |
| [Gemma 4 E4B](https://gemma.ai/models/gemma-4/model-card/) | Apache-2.0. Higher weight and memory cost than E2B. Keep for a later higher-memory comparison if E2B leaves enough room. |
| [Qwen3 1.7B](https://huggingface.co/Qwen/Qwen3-1.7B), [Qwen3.5 4B](https://huggingface.co/Qwen/Qwen3.5-4B) | Apache-2.0. The official Qwen3.5 small instruction tier in this range is 2B. The older 1.7B is from Qwen3. The 4B model is a quality comparator after measuring the 2B tier. The reviewed [Qwen4](https://huggingface.co/blog/qwen4) and Qwen3.8 releases are materially larger. |
| [Ministral 3 3B Instruct](https://huggingface.co/mistralai/Ministral-3-3B-Instruct-2512) | Apache-2.0, with English and German coverage. Good next comparator if Qwen 2B proves unreliable. No matched quality or hardware readings. |
| [Phi-4-mini-instruct](https://huggingface.co/microsoft/Phi-4-mini-instruct) | MIT, 3.8B, multilingual including German. Consider on Mac and higher-memory Apple devices. No matched quality or hardware readings. |
| [Llama 3.2 3B Instruct](https://huggingface.co/meta-llama/Llama-3.2-3B-Instruct) | English and German are explicitly supported. Its custom community licence and acceptable-use conditions add obligations. The evaluation build uses models under Apache-2.0. |
| [Liquid LFM3 1.7B QAD Q4_0](https://huggingface.co/LiquidAI/LFM3-1.7B-GGUF) | 1,049,615,680 bytes for the pinned benchmark file. Edge-oriented and supports both languages. Its [custom model licence](https://huggingface.co/LiquidAI/LFM3-1.7B-GGUF/blob/cd0c74c575b5c416f3011b5b4c298077f26ca8c2/LICENSE) needs separate review before including it. Earlier LFM2.5 350M tests changed a deadline and invented a detail. |
| [Desert Ant Title](https://huggingface.co/desert-ant-labs/title/tree/v0.1.0) | About 294 MB of model files. Its focused output format is promising, but German fidelity was unmeasured and the production SDK has separate licence traffic. |

## Runtime and privacy

The trial uses MIT-licensed [llama.cpp b13171](https://github.com/ggml-org/llama.cpp/releases/tag/b13171)
and Metal across native iPhone, iPad and Mac. One model runs at a time. The runtime maps weights
from disk and sizes its context for the passage. [MLX Swift LM](https://github.com/ml-explore/mlx-swift-lm)
is an Apple GPU alternative. MLX and Core ML would need matched tests and separate pinned exports.
Throughput from different devices or inference stacks is insufficient to choose between them.

Native **Settings → AI → Summary model** begins at Off. Download and selection are explicit.
Downloads wait for an unmetered connection and can be cancelled or deleted. Selecting Off blocks
new inference on that device. End-to-end encrypted summaries from another participant’s device
remain readable. The browser has its own existing installed-model option and shows the same synced
native model names. Native GGUF files are used by the native apps.

Only weight requests go to the model host. Inference has no network interface or licence telemetry.
The app shares accepted summaries through the existing end-to-end encrypted companion records.
Prior Apple Intelligence summary notes and old list previews are invalidated locally. Clients hide
legacy companions by their model field and remove them from the device journal on its next save,
including when syncing or restoring old history. Original messages and transcripts remain readable.
Old servers or backups can retain the original encrypted envelopes.

The guard rejects outputs past the token limit, incomplete paragraphs, lists, more than two
sentences, novel numeric expressions and, on Apple, detected language mismatches and unsupported
tagged names, places or organizations. The prompt asks for the final correction. Comparisons against
source words and entities cannot establish that the model attached the right action to the right
person or used the corrected deadline when both dates occur. The original remains accessible.

## Physical verification and recommendation

The earlier iPhone 13 Pro runs collected no usable model measurements. A run timed out on the
Xcode lock. Subsequent launch attempts hit the locked phone or yielded no fixture result.
A successful uninstall was confirmed for the last earlier run. Those attempts give no iPhone
latency, RAM or quality result. The A16 iPad and Apple Silicon Mac had no matched measurements
in that earlier report.

On 15 December, the benchmark build signed successfully after a retry with the configured
keychain. The build Mac is an Apple M1 with 8 GiB. Its first fixture stalled waiting for a
SwiftUI window over SSH. The command-line fixture completed using the same engine. TestFlight
build `202612151249` from `4fea92cc2c92` processed on iOS and macOS.

The physical iPhone 13 Pro ran iOS 27.2.1, and the engine reported **Apple A15 GPU**:

| Qwen3.5 2B Q4_K_M fixture | Cold elapsed | Output | Observed process footprint peak |
| --- | ---: | --- | ---: |
| Short English chat | — | Model download connection dropped | — |
| Short German chat | — | No result before the harness deadline | — |
| Long English voice transcript | 11.96 s | Two sentences. Kept the corrected start and repair restrictions. Omitted the key-return deadline. | 163.2 MiB |
| Long German voice transcript | — | Reached the 128-token cap. The engine withheld the truncated output. | — |
| English call transcript | 5.35 s | One sentence. Kept the corrected meeting time and entrance, omitted the equipment assignments, and mentioned the old entrance as context. | 162.8 MiB |
| German call transcript | 8.55 s | Three sentences. Kept the revised plan and assignments, but repeated the superseded time and entrance. The app’s sentence-count guard would reject this response. | 162.5 MiB |

| Qwen3.5 0.8B Q4_K_M fixture | Cold elapsed | Output | Observed process footprint peak |
| --- | ---: | --- | ---: |
| Short English chat | 5.96 s | Too many sentences. Converted the written times to digits. | 721.8 MiB |
| Short and long German transcripts | — | Both reached the output cap. | — |
| Long English voice transcript | 6.20 s | Mostly copied the opening, including the superseded time. Missed the key-return correction. | 167.3 MiB |
| English call transcript | 1.53 s | Repeated the first speaker’s proposal and missed the correction. | 163.9 MiB |
| German call transcript | 2.45 s | Reported both meeting times and confused which entrance was closed. | 164.2 MiB |

These are raw, single-pass benchmark outputs. The app applies its checks and retry after
generation. The measured process footprint comes from `TASK_VM_INFO`. It does not represent
the total RAM required to run the model, including file-backed weights and memory used by Metal
outside the process footprint. The iPhone harness times loading and inference after the
download. Gemma 4 E2B made no measurable iPhone response in this pass. Its first fixture timed out
with a partial download of about 3.12 GB of 3.35 GB, and the locked phone denied the next
launch. That establishes neither model fit nor latency. The temporary benchmark app was
removed and the device app inventory confirmed its absence.

The command-line run on the **Apple M1** returned the same Qwen outputs as the iPhone
where both devices finished a fixture. The additional Qwen3.5 2B short English result
had more than two sentences. Both Qwen variants reached the output cap on the short and
long German inputs.

| Mac candidate | Short English | Long English | English call | German call | Largest observed process footprint |
| --- | ---: | ---: | ---: | ---: | ---: |
| Qwen3.5 2B Q4_K_M | 6.50 s | 4.09 s | 1.90 s | 3.48 s | 1,490.3 MiB |
| Qwen3.5 0.8B Q4_K_M | 2.16 s | 2.95 s | 0.81 s | 1.29 s | 725.1 MiB |
| Gemma 4 E2B QAT Q4_0 | 10.54 s | 3.54 s | 3.83 s | Reached output cap | 3,385.8 MiB |

Gemma produced two sentences for each English fixture. For the short chat it preserved the
18:30 access time, the entrance and the key pickup, but omitted the volunteer deadline. For
the long voice transcript it kept the corrected opening times and omitted the repair restrictions
and key-return deadline. For the call it kept the final meeting time and entrance, and Ben’s
projector assignment. It omitted Nora’s cable assignment and moved the explanation for the
closed entrance from Iris to Nora. All three German Gemma fixtures reached the 128-token cap
and the engine withheld their outputs.

The largest footprints above include the first process’s download and verification work, which
the elapsed inference figures exclude. Gemma’s reported footprint for the two cached runs that
produced a response was 190.3–200.5 MiB. File-backed and Metal memory caveats still apply.

Web staging serves revision `4fea92cc2c92`. Verification includes the frontend suite
(`E2B frontend passed 4fea92cc2c92 2m02s`), focused Chromium phone and laptop flows, and the
real encrypted sync run (`E2B web-core passed 44340b399aca 20m30s`). The sync run checked a
replacement on the receiving participant and on a second device using history sync. It also
checked that the original message stays in the chat list and that the observed requests contain
neither summary in plaintext. The browser test uses a deterministic local model stand-in.

The [fixture harness](../../scripts/benchmarks/apple-summary) records cold inference elapsed time,
prefill and decode times, and the process physical-footprint high-water mark. It takes only bundled
synthetic text. Score English and German fixtures for factual fidelity, final times and places,
correct attribution, completion and source language. Repeat successful runs to distinguish
stable behavior from a single good response.

Keep Off as the default. Start on iPhone with Qwen3.5 2B, which produced a result on both tested
English voice and call fixtures. On the Mac, try Gemma 4 E2B for English chats and calls if the
larger download fits. It preserved more key details on those two fixtures but still made an
attribution error. Qwen3.5 0.8B is the small baseline. None of the three was dependable on the
German fixtures. Count any incorrect corrected time or speaker attribution as a failed result.
