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
- No offline fallback has been selected. Finish the target comparison before offering
  a model download. Keep Web and server outside the feature.
