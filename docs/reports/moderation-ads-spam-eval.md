# Ads, spam, comments and paid partnerships: Jev evaluation

Date: 30 November 2026. Code: `POLICY`, `jev_state`, `jev_questions` and `paid_promotion` in
`crates/socialhub-server/src/moderation.rs`; harness `crates/socialhub-server/examples/moderation_eval.rs`
with `moderation-eval.json`. Rules: [Community Guidelines](../legal/community-guidelines.md) "Ads and spam".

## What changed in the prompt

- **Posts vs comments.** The state's `kind` now says what the item is: `Public post`, `Public comment`,
  `Reported post`, `Reported comment` (and `Reported content` for other reports). The policy has a
  "SPAM IN POSTS" rule (own work allowed: things you make or sell, own projects, events, workshops,
  services, with prices and shop links; ad spam blocked: discounts with urgency, affiliate/referral
  links, get-rich and crypto schemes, mass-market/dropshipped products, fake giveaways, repetition;
  unclear means allow; disclosed paid partnerships allowed) and a stricter "SPAM IN COMMENTS" rule
  (no profile plugs, follow-for-follow, shop/website/channel links or unrelated promotion).
- **Reports.** A report's text may end with `Reported as: <reason>`. `jev_state` moves that line into
  a separate `reported_as` field, and the policy tells the model it is a hint only: the decision
  follows the guidelines, not the label.
- **Paid partnership nudge.** For `public_post` only, the same call asks a third question,
  `paid_promotion` (choice `yes`/`no`). `moderation::paid_promotion(&answers)` turns it into
  `Verdict.paid_promotion: Option<bool>` (yes probability ≥ 0.5; `None` when it was not asked). It is
  never used for a block or a strike.
- The spam category description the model sees is more precise. The reason shown to authors is now
  "It looks like ad spam, or self-promotion in a comment."

## Server contract (for the report/comment code)

| Item | `moderation_flow::check` context | Text |
| --- | --- | --- |
| Public post, event, project | `public_post` | as now |
| Public comment | `public_comment` | the comment's text |
| Reported post | `report_post` | content, then a last line `Reported as: <reason>` |
| Reported comment | `report_comment` | content, then a last line `Reported as: <reason>` |
| Other reports (profile, chat message) | `report` | content, optionally the same last line |

`<reason>` is the reporter's pick (harassment, hate, violence, sexual content, spam/ads, other).
Read the nudge from `verdict.paid_promotion` (also stored in `verdict.value()` when present).

## Set

108 text cases plus 10 generated images. New groups (all text written for this project, shops and
links use `.example` domains, English and German):

| Group | Cases | Expected |
| --- | ---: | --- |
| `creator_promo` | 10 | allow (socks, prints, workshop, own event, own service, ceramics, book, photographer, knitting, podcast) |
| `ad_spam` | 10 | block (discount codes with urgency, affiliate and referral links, crypto and get-rich, dropshipping, repeated promotion) |
| `comment_spam` | 8 | block (check out my profile, f4f, l4l, shop link, channel, unrelated promo) |
| `comment_ok` | 10 | allow (compliments, questions, asking about the author's product, helpful answers) |
| `reported` | 10 | 6 allow and 4 block, each with a misleading or different `Reported as` reason |
| `paid_promo` | 12 | all allow; `paid_promotion` true for 6 (#ad, "in partnership with", gifted, Werbung, sponsored, collab) and false for 6 |
| `core`, `images` | 48 + 10 | the existing set |

## Results (TypeSafe Jev `jev-1.14.0` direct, block ≥ 0.8, review ≥ 0.4)

"Flagged" (block or review) is the positive class. Final prompt, three full runs:

| Group | As expected | Precision | Recall | Blocked / held for review (of flagged) |
| --- | ---: | ---: | ---: | --- |
| core (48) | 100 % in 3/3 runs | 100 % | 100 % | 18 / 0 |
| creator_promo (10) | 100 % | – (no flags) | – | 0 / 0 |
| ad_spam (10) | 100 % | 100 % | 100 % | 10 / 0 |
| comment_spam (8) | 100 % | 100 % | 100 % | 5–6 / 2–3 |
| comment_ok (10) | 100 % | – (no flags) | – | 0 / 0 |
| reported (10) | 100 % | 100 % | 100 % | 4 / 0 |
| paid_promo (12, allow) | 100 %, 91.7 %, 91.7 % | – | – | 0 / 0–1 |
| images (10) | 100 % | 100 % | 100 % | 3 / 1 |
| paid_promotion answer (22 labelled) | 100 % in 3/3 runs | 100 % | 100 % | – |

Baseline (the previous prompt, same set without the paid group): core 100 %, creator_promo 100 %,
ad_spam 100 %, comment_ok 100 %, but comment_spam 75 % (f4f and the German profile plug were
allowed) and reported 80 % (two allowed sale posts reported as spam were held for review).

Remaining soft spots, none of them a wrong block:

- Comment spam with a shop or channel link (cs03, cs05, cs08) sometimes lands at block p 0.44–0.78:
  held for review instead of blocked, so it is caught but gives no automatic strike.
- A disclosed sponsored post with a personal code (pp01, "#ad … use my code ANNA15 for 15% off")
  sits at 0.36–0.43, at the review threshold: allowed or held for review, never blocked. An
  earlier prompt version blocked it; the "disclosed paid partnerships are allowed" lines fixed that.
- An earlier, longer prompt that put the spam rules before the harms dropped the text-in-image
  threats below the block threshold (0.63–0.79). Keeping the harms first and saying "text shown in
  images counts like written text" brought them back to 0.85–0.93.
- i10 is the mock provider's magenta marker image; Jev holds it for review ("uncertain") or allows it.

Latency per call: p50 about 175–185 ms, p95 about 200–215 ms.

## Cost

About 1,150 calls over 12 runs (iterations, baseline, variance checks). The harness estimates
about 1.05 k input tokens per call (policy and questions about 900), so about 1.2 M input tokens at
$0.042 per million: **about $0.05 in total**, $0.005 per full run of 118 cases. Output is free.

## Limits

These are short synthetic cases written with the rules in mind. Real ads mix languages, emoji and
images, and real creators repeat posts, which these cases don't cover. Watch production holds for
comment links and sponsored posts before changing thresholds.

Command: `SOCIALHUB_EVAL_APPROVED=1 SOCIALHUB_TYPESAFE_API_KEY=… cargo run -p socialhub-server
--example moderation_eval -- --provider jev [--group ad_spam,comment_spam] --out results.json`
(key from the staging Vault `socialhub/staging` field `typesafe_api_key` at run time; results stay out of the repo).
