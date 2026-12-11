# Offline voice-summary model evaluation

Marco requested an optional model for devices without Apple Intelligence, with download size
shown up front, Wi-Fi-only downloads by default and removal under Settings → Storage.

The Apple path uses the built-in `SystemLanguageModel.default` on iOS, iPadOS and macOS 26.
Summary bullets are view state. The generation session receives the transcript as source material,
has no tools and talks to the system's on-device model. The app adds no model download,
persistence, sync or network endpoint for summaries. Long inputs are split at about 1,800 UTF-8 bytes
and combined in fresh sessions so a late topic can contribute to the summary. Apple Intelligence
disabled and warming up are separate states. The visual threshold uses the transcript's wrapped
height at its actual bubble width. Messages of at least ten minutes qualify when they have text.

## Candidates

| Candidate | Weights for the comparison | Status |
| --- | ---: | --- |
| [Desert Ant Title v0.1.0](https://huggingface.co/desert-ant-labs/title/tree/v0.1.0) | 286,449,872 bytes | The Apple SDK uses MLX and returns a title and a one- or two-sentence description. Its native path needs evaluation for German coverage and whether a small number of cards can make good bullets. |
| [Gemma 4 E2B Instruct 4-bit MLX](https://huggingface.co/mlx-community/gemma-4-E2B-it-4bit/tree/238767527555cb75a05732a84dff5d6ba0dd6809) | 3,550,670,554 bytes | E2B is the smallest general-purpose Gemma 4. Later EmbeddingGemma and CellGemma releases serve different tasks. |
| [Qwen3.5 0.8B 4-bit MLX](https://huggingface.co/mlx-community/Qwen3.5-0.8B-4bit/tree/da28692b5f139cb0ec58a356b437486b7dac7462) | 625,229,487 bytes | Multilingual instruction model. Disable its thinking mode for concise summaries. |

Sizes are the chosen weights alone. Tokenizers, configuration and any required runtime files
would count toward the amount shown before download. Title's pinned folder has about 294 MB
of runtime files. [Gemma release history](https://gemma.ai/models/releases/) and
[Qwen model card](https://huggingface.co/Qwen/Qwen3.5-0.8B).

## Linux pre-screen

One deterministic response per case in E2B with `llama.cpp b12812`, six CPU threads,
a 4,096-token context and a 150-token output cap. The models ran locally in the sandbox.
The set used the first four English and first four German Parakeet outputs from the
[STT comparison](speech-to-text-models.md), plus two original scripted voice memos of 739
and 698 words. The clips check grounding on real STT errors. The memos test multi-topic
coverage, dates, negation, requests and deadlines near the end. Manual review checked
factual grounding, the four-bullet limit, source language and which topics were retained.

| Pinned GGUF | Download | English memo | German memo | Highest server RSS | Quality on the memos |
| --- | ---: | ---: | ---: | ---: | --- |
| [Gemma 4 E2B IT QAT Q4_0](https://huggingface.co/google/gemma-4-E2B-it-qat-q4_0-gguf/tree/675cff42a74c774d6cb76f76d8eacb49b48c9b93) | 3.35 GB | 9.68 s | 11.76 s | 4.42 GiB | Four grounded bullets in both languages. Missed the English key-return deadline. Captured the German one, with a short lead-in before the bullets. |
| [Qwen3.5 0.8B Q4_K_M](https://huggingface.co/bartowski/Qwen_Qwen3.5-0.8B-GGUF/tree/f36b1ea49a332ede8fe5f389bbf5b3575ef71f48) | 580 MB | 6.66 s | 6.42 s | 1.31 GiB | Misassigned an English volunteer's role. Invented the German calendar date and changed 18:30 to 19:00. Both answers reached the output cap. |
| [Liquid AI LFM2.5 350M QAD Q4_0](https://huggingface.co/LiquidAI/LFM2.5-350M-GGUF/tree/657e078c94084481950a2d555a941481f715536b) | 219 MB | 2.01 s | 2.95 s | 0.51 GiB | Changed the English key-return deadline to noon and implied the German invitation would include phone numbers. Exceeded four bullets in both languages. |
| Desert Ant Title v0.1.0 | ≈294 MB of model files | — | — | — | The published Apple SDK could not be exercised in the allowed Simulator setup. |

Short inputs exposed the same quality risks. LFM introduced dates and circumstances absent
from the transcript. Qwen added implications and repeated facts. Gemma generally stayed closer
to the source. It dropped the qualifier that the family beaches sometimes get crowded.
Gemma was the strongest of the measured models. Its download and Linux footprint make it a
poor default without hardware evidence. None of these runs qualifies a model for the app.

RSS is the Linux server process high-water mark with all ten cases in one process. End-to-end
generation time starts immediately before the loopback request and includes prompt processing
and decoding. The memos are roughly five to six minutes at a conversational pace. An iPhone
benchmark still needs longer, coherent 10+ minute German and English cases alongside the STT
clips. The original weights, prompts, and runtime used on iPhone may yield different results.

- Gemma and Qwen: `E2B shell passed a03000014eac 2m19s`.
- Liquid AI: `E2B shell passed a03000014eac 0m37s`.

## Target and privacy gates

- An iPhone 13 Pro Simulator profile reproduces screen and OS behavior. Simulator performance
  and memory reflect the host Mac. The published Apple Title path uses the MLX GPU, which
  upstream explicitly doesn’t support in iOS Simulator. Title's Android export uses a
  different runtime and context configuration.
  [Simulator performance](https://developer.apple.com/documentation/metal/developing-metal-apps-that-run-in-simulator),
  [MLX Simulator status](https://github.com/ml-explore/mlx/issues/2605),
  [Title SDK](https://desertant.com/docs/title/).
- The existing Voz approach uses a pinned SDK, locally installed model files, a shared
  Desert Ant configuration and separate licensing and inference paths. In Title at that
  same SDK tag, the input text goes to MLX's local processor. Licensing receives SDK/model
  metadata and the inference-context device identifier through a separate call. The native
  license grant is encoded from the install ID, SDK/model information, app ID and platform.
  No transcript or result field appears in that request model. This is a source review.
  [Voz audit](voz-evaluation-2026-12.md),
  [Title inference](https://github.com/Desert-Ant-Labs/desert-ant-core/blob/v6.0.1/Sources/Title/Title.swift),
  [License request code](https://github.com/Desert-Ant-Labs/desert-ant-core/blob/v6.0.1/Sources/Usage/Licensing.swift).
- The current [Desert Ant license](https://license.desertant.com/latest) permits SDK evaluation
  without a key. Production requires the account's own API key or an offline license and must
  use the published SDK. A Title release needs the exact pinned SDK reviewed, traffic checked
  on first load, inference and renewal with synthetic canaries, and only the allowlisted
  license fields and model-download destinations accepted. Repeat inference after installation
  with external egress denied and verify that it still works. A capture showing only TLS
  destinations does not establish which fields were sent.
- No offline fallback has been selected. The remaining decision is whether to authorize a
  one-off iPhone 13 Pro benchmark for the published Title SDK and the smallest credible
  alternatives. This would test quality on the same inputs, cold and warm latency, peak memory,
  and the licence network traffic. After selection, finish the explicit sized download, Wi-Fi-only
  default and Settings → Storage removal. No fallback is bundled or offered in the Apple
  Intelligence implementation.

## Real spoken transcript follow-up

Gemma 4 E2B IT QAT Q4_0 ran locally on the Linux E2B CPU using the same pinned
GGUF and llama.cpp version as the pre-screen. Each request generated a fresh
answer with six threads and a 150-token output cap. The 15- and 16-word cases
are Parakeet output for FLEURS clips. Longer English cases are excerpts from
the [delivered Energy UK speech](https://www.gov.uk/government/speeches/energy-secretary-speech-to-energy-uk-conference-2025).
Longer German cases are from the
[Bundestag's stenographic report, sitting 47](https://dserver.bundestag.de/btp/21/21047.xml),
speeches `ID214702200` and `ID214702700`. The two shorter German excerpts use
the first speech. The long case includes part of both speakers' remarks.

| Input | Words | Wall time | Process peak RSS through this request |
| --- | ---: | ---: | ---: |
| English STT | 15 | 1.27 s | 4.42 GiB |
| English short | 90 | 3.51 s | 4.33 GiB |
| English medium | 339 | 7.58 s | 4.35 GiB |
| English long | 1,100 | 8.67 s | 4.37 GiB |
| German STT | 16 | 1.79 s | 4.43 GiB |
| German short | 83 | 6.03 s | 4.39 GiB |
| German medium | 350 | 8.83 s | 4.40 GiB |
| German long | 1,100 | 11.52 s | 4.41 GiB |

Both STT outputs captured the traffic-flow and driver-behaviour point in the
original language. The long English output identified the grid queue reform
and demand projection, but incorrectly credited the conference host, Energy
UK, with government actions. The medium and long German runs hit the output
cap mid-bullet. The long German output had not represented the second
speaker's position when decoding stopped. These results leave Gemma as a
comparison model. They do not qualify it as the app's offline fallback.

RSS is the Linux server process high-water mark, including loaded weights.
It is cumulative in execution order (English/German speech excerpts first,
then the two STT cases) and is not an iPhone memory measurement.

`E2B shell passed 7a3cc3421c8e 2m03s`

A second E2B run changed the output cap from 150 to 256 tokens. For the
1,100-word cases, English took 8.86 s and German took 18.41 s. The
maximum cumulative process peak was 4.43 GiB. The German answers finished
but still blended speakers' positions, and the English answer still attributed
the government's work to Energy UK. A larger output budget did not resolve the
fidelity issue. `E2B shell passed 39332760411a 2m26s`.
