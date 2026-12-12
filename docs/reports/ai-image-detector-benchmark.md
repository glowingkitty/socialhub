# AI image detector benchmark

12 December 2026. Research evaluation for public SocialHub post photos and sampled video
frames. The product keeps Sightengine as the fallback after on-device C2PA and IPTC.
This comparison evaluates pixel scoring only. No user media was used.

## Method

The benchmark ran on an E2B x86-64 CPU sandbox. It used the same prepared JPEG bytes for
every model. Images were rendered to a maximum long edge of 1,280 pixels. Four rendition
groups cycled through the sample order. The standard rendition used JPEG quality 85.
Other groups used a centred crop, JPEG quality 60, or ordinary contrast and saturation
adjustments before the quality 85 encode. The encode removed source metadata.

- **Genuine phone controls.** Wikimedia Commons camera categories, with JPEGs carrying
  an iPhone or Samsung camera model in the Commons original-file metadata and a public
  reuse licence. Filenames with the same base after removing trailing sequence numbers
  were deduplicated within each category. HTTP-limited categories were skipped. These
  are convenience samples and include already-resized Commons renditions. They should
  not be interpreted as a representative distribution of SocialHub users.
  [Wikimedia Commons phone photographs](https://commons.wikimedia.org/wiki/Category:Photographs_taken_with_mobile_phones)
- **Full generation and local edits.** DailyBench revision
  `e1ed6c1bf5b28ccb020eb76a04d923cd80685bd7`. FakeBench subsets were Nano Banana 2,
  GPT Image 2 and FLUX.2, with prompt identifiers deduplicated across those subsets.
  ManipulationBench contributed Nano Banana 2 removals and replacements. The source set
  is public and the dataset card lists Apache-2.0. No images or derivatives are in Git.
  [DailyBench dataset](https://huggingface.co/datasets/WhiteJiangzz/DailyBench)
- **Face swaps.** The `hq_swap_` portion of the BitMind test split, revision
  `bef3ff0a292a73d3b6fdfe9d0f3acad2c454a8bd`, listed as Apache-2.0. This was used for
  sandbox-only research. The dataset card gives little provenance at the individual
  image level. No face images were retained for the report or sent to a vendor.
  [BitMind face-swap dataset](https://huggingface.co/datasets/bitmind/face-swap)

The calibration and evaluation sets split the genuine controls in half. The cutoff for each
model was set using only calibration negatives, allowing at most 1% false positives in
that split. Recall is measured on positive evaluation images at that cutoff. ROC-AUC
uses evaluation negatives and all positives. The held-out false-positive rate is
reported separately. An observed rate close to 1% in a small set has substantial
sampling uncertainty. Precision in production also depends on prevalence.

Latency is single-image wall time including JPEG decoding and model preprocessing, after
one warmup, with two inference threads. It excludes model download and cold startup.
Size is the weight artifact in decimal MB. It excludes the inference runtime.

## Models and interpretation

The Community Forensics reference used the OwensLab 384-pixel PyTorch weights, revision
`6076002bf0d9dd37537f965ee2f06f826c333b61`. The unquantized ONNX export and Q4 used
revision `f9fc6516b37cd7d1bec3b94847b3682ce97249f0`. All three received the upstream
440-pixel short-edge resize, 384-pixel centre crop and ImageNet normalization so the
Q4 comparison measures the model artifact on the same inputs. Other weights used
their own published normalization and input size.
[OwensLab reference](https://huggingface.co/OwensLab/commfor-model-384) · [Upstream evaluation code](https://github.com/JeongsooP/Community-Forensics) · [ONNX artifacts](https://huggingface.co/onnx-community/CommunityForensics-DeepfakeDet-ViT-ONNX/tree/main/onnx)

Sightengine staging reported `quota_exhausted` before testing. Its latest provider check
at 16:35 UTC on 12 December still reported the rolling 30-day usage limit as exhausted.
The run did not consume paid capacity or submit research images to the service. The
same-image Sightengine baseline remains open. Published cross-corpus scores cannot fill
that row.

Sightengine lists five operations per `genai` image and free limits of 500 operations
per day and 2,000 per month. At those rates, scoring all 358 images would use 1,790
operations over at least four days before accounting for app traffic on the same account.
Check the remaining allowance before each batch and retain scores keyed by rendition
hash so a batch can resume after a quota refusal without resubmitting scored images.
[Sightengine operation counts](https://sightengine.com/faq/what-is-an-operation) · [Free-plan limits](https://sightengine.com/faq/if-exceed-a-plan)

The AIGI-26 repository includes MAFDNet's architecture and points to a Quark share for
its checkpoints. The share listed `model_epoch_best.pth` at 12.1 MB and prompted for an
account login when Download was selected. I found no directly downloadable, pinned
artifact in the authors' repository or a model registry. The checkpoint was
unavailable to the E2B evaluator, so its paper metrics are excluded from this table.
[AIGI-26 code and checkpoint instructions](https://github.com/Dingding250/AIGI-26/tree/e85ec414856658247e93cb630e22e071af0b311c/checkpoints) · [AIGI-26 paper](https://arxiv.org/abs/2611.30236)

## Results

The run measured 358 images on an Intel Xeon x86-64 sandbox. It used 103 genuine photos
for calibration and 103 for evaluation, alongside 72 fully generated images, 28 object
removals, 28 object replacements and 24 face swaps. The first run reported
`E2B shell passed 10410a650e48 11m25s` and supplies the reference, Tamarillo and
Distilled results. Each model within a run used the same samples.

| Model | ROC-AUC | Calibrated cutoff | Held-out false positives | Generation recall | Removal recall | Replacement recall | Face-swap recall | p50 / p95 | Weights |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Community Forensics 384 reference | 0.690 | 0.12044 | 4/103 (3.88%) | 20/72 (27.8%) | 1/28 (3.6%) | 0/28 | 0/24 | 162 / 178 ms | 87.26 MB |
| Community Forensics ONNX FP32, legacy | 0.637 | 0.76071 | 4/103 (3.88%) | 3/72 (4.2%) | 0/28 | 2/28 (7.1%) | 3/24 (12.5%) | 260 / 283 ms | 143.85 MB |
| Community Forensics ONNX Q4, legacy | 0.627 | 0.72330 | 1/103 (0.97%) | 1/72 (1.4%) | 0/28 | 2/28 (7.1%) | 1/24 (4.2%) | 299 / 331 ms | 24.42 MB |
| Community Forensics ONNX FP32, corrected | 0.690 | 0.12044 | 4/103 (3.88%) | 20/72 (27.8%) | 1/28 (3.6%) | 0/28 | 0/24 | 180 / 203 ms | 87.44 MB |
| Community Forensics ONNX Q4, corrected | 0.695 | 0.10465 | 1/103 (0.97%) | 15/72 (20.8%) | 0/28 | 0/28 | 0/24 | 206 / 224 ms | 15.79 MB |
| Community Forensics ONNX Q4, corrected, CLIP preprocessing | 0.715 | 0.05857 | 2/103 (1.94%) | 11/72 (15.3%) | 0/28 | 0/28 | 0/24 | 195 / 217 ms | 15.79 MB |
| Tamarillo Guard Tiny FP32 ONNX | 0.813 | 0.99428 | 1/103 (0.97%) | 12/72 (16.7%) | 1/28 (3.6%) | 0/28 | 14/24 (58.3%) | 155 / 176 ms | 87.50 MB |
| JacobAllessio Distilled FP32 ONNX | 0.448 | 0.81081 | 0/103 (0%) | 0/72 | 0/28 | 0/28 | 0/24 | 38 / 45 ms | 58.41 MB |
| Sightengine `genai` | — | — | — | — | — | — | — | — | Hosted |
| MAFDNet | — | — | — | — | — | — | — | — | Share listing 12.1 MB |

The candidate weights were Tamarillo revision `da96bda9092052c878308736283e19a1896e0dd6`
(Apache-2.0) and the ONNX Community distilled export revision
`7f067e23521eeb6d6525221af82c613fb746aaff` (MIT). Both rows used the full FP32 export.
Q4 was slower than FP32 in both Community Forensics ONNX comparisons on this CPU.
Phone and browser latency were outside the scope of the run.
[Tamarillo Guard Tiny](https://huggingface.co/Tamarillo/ai-image-forensics-guard-tiny) · [Distilled ONNX export](https://huggingface.co/onnx-community/ai-image-detect-distilled-ONNX)

### Community Forensics export follow-up

A second E2B run replayed the sampling procedure and obtained the same category
counts and reference metrics. It recorded 358 unique rendition SHA-256 hashes with
their source IDs, split and preparation. The manifest is retained privately outside
Git. Its SHA-256 is `33c2519bc14e97e285ad6997456fa905c415b8db7f1f9b0893189e3af3d888f1`.
The ONNX rows above use this run, which reported `E2B shell passed 0334d7ad1f46 18m08s`.
All parity comparisons below use identical bytes within that second run.

The original analysis applied sigmoid to the first legacy output logit. Both legacy
exports produce two logits, so the updated results use class 1 from a two-class
softmax, following the original dataset's fake-class index. The artifact has no
explicit class map. The corrected exports use a single sigmoid, as documented by
their maintainer. The common-input runs use upstream ImageNet preprocessing. The
separate CLIP row uses the port's documented normalization and bicubic resize.
[Upstream data loader](https://github.com/JeongsooP/Community-Forensics/blob/main/dataloader.py) · [Corrected export and preprocessing](https://huggingface.co/buildborderless/CommunityForensics-DeepfakeDet-ViT/blob/ac6ee457bea904a373065754107451793b56db00/README.md)

| Export | Comparison | Mean absolute score difference | p95 absolute difference | Decisions different at 0.50 |
| --- | --- | ---: | ---: | ---: |
| Legacy Q4, 24.42 MB | PyTorch reference | 0.493 | 0.697 | 190/358 |
| Legacy Q4, 24.42 MB | Legacy FP32 | 0.023 | 0.054 | 8/358 |
| Corrected FP32, 87.44 MB | PyTorch reference | 0.00000037 | 0.00000292 | 0/358 |
| Corrected Q4, 15.79 MB | PyTorch reference | 0.030 | 0.190 | 8/358 |
| Corrected Q4, 15.79 MB, CLIP preprocessing | PyTorch reference | 0.034 | 0.189 | 11/358 |

The requested 24.42 MB artifact diverged substantially from PyTorch. Its model
configuration retains the 3,072-wide MLP and 12 heads that the port maintainer
corrected to 1,536 and six when regenerating the exports from the training checkpoint.
The corrected FP32 export reproduced the reference decisions. The corrected Q4 cut
weight size to 15.79 MB and detected 15 of 72 fully generated images at 1 of 103
held-out false positives. It missed all object edits and face swaps at that cutoff.
[Legacy artifact configuration](https://huggingface.co/onnx-community/CommunityForensics-DeepfakeDet-ViT-ONNX/blob/f9fc6516b37cd7d1bec3b94847b3682ce97249f0/config.json) · [Port maintainer's changelog](https://huggingface.co/buildborderless/CommunityForensics-DeepfakeDet-ViT/blob/ac6ee457bea904a373065754107451793b56db00/CHANGELOG.md)

**Keep Sightengine for now.** Tamarillo was the strongest candidate in this experiment at
the calibration target, with 27/152 positives detected and 1/103 false positives in
evaluation. Its removal and replacement recall is too low to support a switch. One false
positive in 103 controls also gives a wide 95% Wilson interval of approximately 0.17–5.30%.
When the free quota resets and the MAFDNet checkpoint is available, rerun the available
detectors together on a frozen set of renditions verified against the manifest. A
replacement needs stronger recall on a larger, independent set of genuine photos and
object edits at the same false-positive target. Leave the product and retry queue on
the current provider in the meantime.
