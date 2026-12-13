# Community and group chat media moderation

**Marco’s decision.** Community admins can choose Off, free On-device only, or opt-in Cloud review. On-device only is the default. Cloud review is free and capped during beta. Marco selected Jev for cloud decisions and deferred package billing.

| Tier | What members get |
| --- | --- |
| **Off** | Strongly discouraged. Warn that harmful media may appear without a warning. Keep manual reporting, personal safety controls, message and media limits, and duplicate suppression. |
| **On-device only** | Free for everyone. Local blur and explicit reveal, capped video and audio checks, a 24-hour wait for new members or earlier admin approval, and encrypted reports to moderators. Local labels require high certainty. |
| **Cloud review** | A decision-making vision and language model applies plain-language rules written by the admin. Choose **images only** or **images and text posts** in community channels. Show before joining and inside the community that **it is no longer fully end-to-end private**. Existing members must acknowledge activation, scope expansion or a material provider change before sending under that policy. |

## What main protects today

The original source audit is pinned to GitHub `main` at `0e56f8f2abfdda2a46b79a063ee0639ecfc4915f`. The local branch and working tree diverge. Findings describe committed paths. They do not establish which revision is deployed or whether Shield is configured.

| Surface | Protection and where it runs |
| --- | --- |
| Still photos in groups and community channels | The shared web and Apple views run Desert Ant **on the receiving device** on eligible decrypted photos from unconnected authors. The default-on switch allows opt-out. The views cover while checking and offer reveal for sensitive or unavailable results. Web checks local blob/data URLs and uses the client people store to infer connections. Apple also has an OS-controlled image check for eligible received photos when the Desert Ant guard is inactive. The shared views give this protection to eligible community photos without a separate community classifier. The uploader's private profile and group artwork checks are separate from sending chat messages. |
| Video, GIFs, stickers and generic files | The chat guard selects image items. Video playback and posters have no equivalent moderation gate. GIF input can enter the still-photo preparation path, but there is no animation-frame moderation. Animated sticker formats, including GIF, WebM/APNG and TGS, and generic files have no automatic visual moderation. Loading blur, unknown-sender download controls, metadata stripping and file validation address other risks. |
| Shield by Project Arachnid | The **server** computes 256-bit PDQ fingerprints of disclosed public post stills and public profile pictures and, when Shield is configured, also samples actual public video at 0/25/50/75% (one frame for sub-second clips). Shield receives hashes only. This matches known child-abuse material and offers no general nudity, gore, hate or violence classification. No private chat media or report image goes through this hash route. |
| Reviewer quorum and silent bans | The module on the **server** selects eligible account seats and computes outcomes. Two clean member votes can release in the design. Three concordant member flags or one moderator flag can produce a ban outcome in the module. Authenticated assignments, delivery quarantine, recipient text classification, bans and MLS removal are unwired for both text and media. The enabled policy flag is persisted. Group-name checks before encryption are a separate server path. |
| Flood protection | The **server** limits accepted application messages across community channels and devices at 20 per member per rolling minute by default. Admins can set 1–60. General abuse, optional group slow mode, file size and daily/monthly upload limits also apply. The limit counts a media album as a message. The current paths have no join-age gate or per-member attachment-count budget. |
| Sticker report | The **reporter** can send a decrypted sticker still when available to SocialHub’s report API. It is an explicit user action and the server receives the pixels. The private-image branch goes to manual review. The persisted evidence object records text and image count, and the code does not attach the pixels to that review record. The report is unverified and the hide flag applies only to posts. There is no reviewer-only community evidence inbox. |

Pinned source paths and line numbers are in [plan.yml](plan.yml). Relevant read paths include `ChatMediaGrid.tsx`, `ChatMediaViewer.tsx`, `ChatMediaViews.swift`, `StrangerPhotoGuard.swift` and the separate web and Apple sticker message views. The [community handover](../../handovers/community-chat-moderation.md) records the missing delivery integration. [Project Arachnid Shield](https://projectarachnid.com/en/) · [PDQ reference](https://github.com/meta/ThreatExchange/blob/main/pdq/README.md)

## Offline model shortlist

| Model | Download and runtime | Published evidence and decision |
| --- | --- | --- |
| Desert Ant Moderator v1.1.0 | 9.7 MB INT8 Core ML on Apple, 9.2 MB INT8 LiteRT in browser | Vendor holdout of 464 images at threshold 0.5 gives 87.8% recall and 93.7% specificity for NSFW with accurate crops. Fast mode gives 74% recall and 97% specificity per frame. Adult sexual content only. Best pilot candidate using existing runtimes, subject to licence scope and a stricter threshold. [Model card](https://huggingface.co/desert-ant-labs/moderator) · [SDK](https://desertant.com/docs/moderator/) |
| NudeNet 320n | 12.15 MB upstream ONNX. A third-party Core ML conversion is 6.2 MB unpacked and 5.6 MB zipped | Exposed anatomy only. Desert Ant reports 82.6% recall and 87.1% specificity for its NudeNet comparison, with insufficient detail to assign those figures to the pinned 320n. AGPL-3.0 repo. Verify weight and export rights. Benchmark as the ONNX option with WebGPU and WASM fallback. [Upstream](https://github.com/notAI-tech/NudeNet) · [Core ML export](https://github.com/Mr-7mdan/cronica-models) · [ONNX Runtime Web](https://onnxruntime.ai/docs/get-started/with-javascript/web.html) |
| Apple Sensitive Content Analysis | OS framework, zero additional app-managed weights | Apple documents image and video APIs and announced gore/violence and sexually explicit categories in its June 2026 update. Verify OS availability and policy/entitlement behavior. Accuracy and runtime are unpublished. Useful for OS-controlled native warnings with limited coverage across devices. [Apple media integration](https://developer.apple.com/documentation/sensitivecontentanalysis/detecting-nudity-in-media-and-providing-intervention-options) · [Apple framework update](https://developer.apple.com/documentation/updates/sensitivecontentanalysis) |
| reddesert/nsfw_detection | 85.29 MB ONNX, OpenMDW-1.0. No validated small Core ML or web artifact found | 82% aggregate training-validation accuracy, with gore around 0.2% of the listed dataset and no published per-class metrics. Excludes real-time edge deployment from its stated uses. Defer. [Model card](https://huggingface.co/reddesert/nsfw_detection) · [File listing](https://huggingface.co/reddesert/nsfw_detection/tree/main) |
| ShieldGemma 2 Image 4B | About 2 GB at four bits per parameter before overhead, under Gemma terms | Vendor precision/recall are 87.6%/89.7% for sexually explicit and 80.3%/90.4% for violence and gore. Research reference only due to size and mobile validation gaps. [Google model card](https://gemma.ai/models/shieldgemma/model-card-v2/) |

The earlier project Linux CPU smoke evaluation put Moderator at 171 ms median and 213 ms p95 on ten synthetic images. Comparable iPhone, Mac and browser timings remain open. The plan proposes warm end-to-end p95 targets of 250 ms on native and WebGPU, 600 ms on WASM, and two seconds for sampled short video after bytes are available. Measure these before rollout. Validate at the clip level because the false-positive rate grows as more frames are tested. Vendor default thresholds are unsuitable for high-certainty labels. If a category misses the precision gate, show a generic covered state where applicable and omit the AI label. Apple’s newer gore/violence capability is worth evaluating, and no small cross-platform gore/violence model had sufficient evidence for rollout. The project’s existing Desert Ant licence exception is documented for private-photo use and needs review for expanded coverage. [Linux model evaluation](../../reports/moderation-and-csam.md#measured-on-the-58-case-set-e2b) · [Project licence audit](../../reports/licence-agpl.md)

## Device work and battery abuse

Native voice already has sender dictation and an automatic receiver fallback for missing transcripts. Web offers its rough Whistle transcript on request. None of those paths moderates audio today. Reuse an existing local transcript for a cheap text check, but validate a sample of the actual audio before drawing a conclusion. A forged, missing or inaccurate transcript leaves coverage incomplete. Start with up to 10 seconds across three windows, including video soundtracks and voice notes. Spoken threats and repeated spam go through the local text policy. Non-speech noise, unsupported languages and unchecked sections stay eligible for user reports. Voz is about 337 MB on Apple and needs one-time download consent. Whistle is 16.9 MB on web. A browser without a validated small text moderator uses the unchecked state. [Voz model card](https://huggingface.co/desert-ant-labs/voz/blob/v0.5.0/README.md) · [Voice flow](../../specs/voice-transcription.md#c-voice-messages) · [Whistle measurements](../../reports/speech-to-text-models.md#whistle-for-the-web-app-measured-11-dec-2026)

- **Sender.** Check limits and cached community hashes before upload. Reuse existing local transcription for a warning. Receivers assume a modified sender can bypass or falsify preflight.
- **Receiving device.** Apply eligibility, verified exact-digest cache and signed community blocklist first. Run one bounded job at a time, only as a still is about to render or on deliberate playback. A video gets at most eight classified frames from start/end, scene-change keyframes and receiver-randomized windows. Cap bytes, seeks, decode frames, pixels, PCM and scratch memory. Cancel on scroll or backgrounding. Defer heavier checks in low power or high heat, and prefer charging for expanded checks. Skip automatic work and cover media from new or throttled accounts. Use a local encrypted, versioned cache over verified bytes to avoid repeating work.
- **One designated reviewer device.** For an explicit report, let one opted-in native reviewer do bounded deeper review of the selected segment, using installed models while power and thermal conditions permit. A shared hold, removal or ban still requires the applicable human decision. Each receiver keeps control over their own display.
- **Server.** Enforce community admission, attachment counts, encoded bytes and observable metadata. The clients validate actual duration and decoded resource use. Start with 25 MB/30 s videos, 5 MB/60 s audio, and two uncached jobs and three CPU-seconds per sender per minute on each receiving device, with a second ceiling across all senders.

**Cost estimates.** At 2 W incremental power on a 12 Wh phone, a 0.25–0.6 s still costs roughly 0.5–1.2 J, a 0.5–2 s video sample or audio scan costs 1–4 J, and the 3 s combined A/V cap corresponds to 6 J (about 0.014% battery). Budget up to 0.6, 2 and 3 CPU-seconds respectively for still, a single track, and combined A/V. These are warm planning envelopes. The existing Whistle desktop test used about 0.9 s for 10 s of audio and 3.9 s on a 4× throttled proxy. The latter would time out before text moderation. Measure CPU, elapsed time, memory, energy above idle, and thermal throttling on actual devices, including cold load and repeated near-cap traffic. [Whistle measurements](../../reports/speech-to-text-models.md#whistle-for-the-web-app-measured-11-dec-2026)

## Admission, reports and repeated messages

- Add media-specific send caps on top of the existing default of 20 application messages per member per rolling minute. Proposed pilot defaults are **5 media items per minute and 30 per day**, plus byte and duration limits. Count across channels and devices. A media album uses one message slot and one media slot per item.
- Start with opted-in moderators. An explicit report hides the item for the reporter and encrypts the selected evidence to authorized reviewer devices. A shared hold needs independent human authorization. Use a scoped encrypted PDQ list for confirmed removals.
- **Every chat** shows repeated identical messages from the same sender only once within a time window, with no repeat counter. The sender may still see their own copies. A separate implementation chat owns the receiver-side content hash, window and any optional opaque server hint for rate-limiting repeat bursts. The server cannot compare end-to-end encrypted content.

On-device models can catch nudity and can catch gore on supported devices with a validated gore model. The first cross-platform model covers nudity. Sampled video can miss brief frames, and transcription can mishear speech. These local checks cannot reliably judge propaganda, hate symbols in context, harassment or misinformation. Use human reports for those cases. Cloud decisions also require accuracy checks and a human review path.

## Cloud privacy and operation

The proposed flow submits only eligible new content to a review service before release. In-scope pixels or text are readable by that service and any configured processor. MLS still protects ordinary message delivery. Images-only excludes captions and text. Both scopes exclude other chats, existing history, video and audio, files, transcripts and moderator evidence. Show the provider and exact scope before joining and in a persistent in-community indicator. At the hard cap or during an outage, hold affected submissions with a clear status. Give reviewers a structured decision and a rule reference. Keep ambiguous and consequential outcomes open to human review and appeal.

Use a swappable provider adapter with versioned rules, bounded requests and a common decision format. A later self-hosted model on an EU server is a target for weeks or months, subject to quality and operational readiness. The service would still read the selected content. Before any beta, obtain counsel review of lawful basis, potentially sensitive data, notice, assessment, processor terms, retention, transfers and applicable reporting duties. [GDPR](https://eur-lex.europa.eu/eli/reg/2016/679/oj/eng/) · [Digital Services Act](https://eur-lex.europa.eu/eli/reg/2022/2065/oj/eng/)

## Cloud beta costs

Use direct TypeSafe Jev. TypeSafe lists $0.042 per million input tokens and free output tokens. Aggregate provider-reported usage by UTC date, community, check type, model and verdict category. A request without reported usage must be visible as unpriced. Discard request content and the raw provider response after the decision. [TypeSafe pricing](https://typesafe.ai/pricing) · [TypeSafe data retention](https://help.typesafe.ai/articles/5974925716-how-is-submitted-data-used-or-retained)

For planning, assume 500 billed input tokens for one text check and 2,000 for one image check, including the rules and instructions. That gives $0.000021 per text check and $0.000084 per image check. A mix of 60% text and 40% images averages $0.0000462 per check. At the 250-check beta cap, that would be about $0.012 per community per month. Jev usage in the report will replace these assumptions.

| Illustrative future package | Monthly checks at five per member | Jev input cost at the assumed mix |
| --- | ---: | ---: |
| Up to 50 members | 250 | $0.012 |
| Up to 200 members | 1,000 | $0.046 |
| Up to 500 members | 2,500 | $0.116 |

These are provider cost scenarios. Hosting, monitoring and human review have separate costs. All communities in the beta have the same limits, with no package billing.

A direct Jev smoke check with synthetic fixtures returned 407–421 input tokens per text item and 703 for a generated 320-pixel JPEG. That is about $0.000017 per text check and $0.000030 for that image. Clear examples returned the expected allow and block decisions, while an ambiguous text and a borderline compliant text were held by the release threshold. This checked the provider contract and token reporting. The in-app end-to-end run used the isolated mock provider. No member content was sent.

### Read the cost report

Run this server command with the normal server database configuration.

```sh
socialhub-server community-cloud-costs --since 2026-12-01 --community COMMUNITY_ID
```

Omit `--community` for every community. The result is one JSON row per UTC date, community, check type, model and verdict category. Sum `cost_usd` for billed-input estimates and inspect `unpriced_checks` when the provider did not return usable usage. Each successful direct Jev response is priced from its reported input-token count. Failed or ambiguous results do not store the submitted item or a provider response body.

On staging, pass the usual scoped Vault token and staging env file to the project helper.

```sh
scripts/staging.sh /path/to/staging.env community-cloud-costs --since 2026-12-01
```

Set `SOCIALHUB_COMMUNITY_CLOUD_REVIEW=true` only after confirming zero data retention on the configured TypeSafe organization. The deployment defaults to disabled. Current direct processing is in the United States. The toggle is separate from the public-post Jev configuration. [TypeSafe zero data retention](https://help.typesafe.ai/articles/9520184411)

### Initial implementation coverage

The beta implements the three policy tiers, both cloud scopes, per-community caps and local still protection with bounded video sampling. Audio, imported stickers and document previews use an unchecked state where there is no validated on-device path. Encrypted moderator case delivery, a community PDQ list, calibrated audio and gore labels, and scene-change selection are separate implementation gaps in this increment. Acquaintance-level stranger-photo protection remains a personal preference. Cloud channels currently reject scheduled sends so a plaintext check cannot run later without its policy context.

The relay receipt is tied to the outgoing MLS packet and current policy version. The relay cannot prove that a modified sender submitted the plaintext inside that packet to Jev. Full receiver-verifiable binding and a case/appeal workflow remain prerequisites for treating the cloud tier as an enforced pre-publication policy across untrusted clients.
