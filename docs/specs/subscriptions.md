# Subscriptions and posting limits (proposal)

Status: **proposal, 28 Nov 2026. Every number below is PROPOSED for Marco's confirmation.**
Nothing is implemented. Prices were checked on 2026-11-28 (sources at the end). USD amounts are
converted at an assumed $1 = €0.86. Amounts are excl. VAT unless they say otherwise.

## 1. What a post costs today

The pipeline follows [posting.md](posting.md), [profile-images.md](profile-images.md),
`moderation_flow.rs`, `ai_detect.rs` and `post-media-limits.ts`.

| Step | Public post | Met / close friends |
| --- | --- | --- |
| Jev (TypeSafe), text + images, ≤ 3 images per call, renditions ≤ 960 px (TypeSafe input limit ≈ 32K tokens) | text; **every** photo variant (thumb, feed, full); a video's poster in 3 sizes plus 4 keyframes (1024 px) | never |
| Known-CSAM hash matching (PhotoDNA, Arachnid Shield) | every image Jev sees | never (reports only) |
| Sightengine `nudity-2.1`, then `genai` | 1 image per photo (feed variant); a video's feed poster plus 4 keyframes (5 images) | never |
| Storage | plaintext-key media in 1 MiB encrypted chunks | ciphertext only; the server never re-encodes |

### Unit prices

| Item | Price | Per unit used here |
| --- | --- | --- |
| Jev 1.14 | $0.042 per 1M input tokens, output free; images ≈ 1 token per 85 px² | photo (4:3): full 1568×1176 ≈ 21.7k, feed 1280×960 ≈ 14.5k, thumb ≈ 2.0k, so **≈ 38k tokens ≈ €0.0014**. Video (16:9): poster ≈ 28.6k + 4 keyframes ≈ 27.8k, so **≈ 56k tokens ≈ €0.002**. Text post: ≈ 2k tokens ≈ €0.0001 |
| Sightengine | Free 2,000 ops/month; Starter $29 for 10k; Pro $99 for 40k; then $0.002/op. **`genai` = 5 ops, nudity = 1, face attributes = 1, per image** | ≈ $0.0025/op ≈ €0.0021. Photo 6 ops ≈ **€0.013**. Video 5 × 6 = 30 ops ≈ **€0.064** |
| CSAM hash matching | PhotoDNA free up to a monthly cap; Arachnid Shield free ([report](../reports/moderation-and-csam.md)) | €0 |
| Object storage | Hetzner: €6.49/month including 1 TB and 1 TB egress, then ≈ €6.47/TB-month and €1/TB egress, ingress free. Scaleway Multi-AZ ≈ €14.6/TB-month (One Zone ≈ €7.5), 75 GB egress free then €0.01/GB. OVH Standard ≈ $9.5/TB-month, egress reported free since 2026 | **€0.013/GB-month** (Hetzner price × 2 for an offsite backup copy) |
| Server traffic | Hetzner Cloud EU: 20 TB included per server, then ≈ €1/TB (check the 2026 plan table) | **€0.001/GB** egress |
| Compute and Postgres | One EU VM plus DB, ≈ €15–55/month ([staging-hosting.md](staging-hosting.md)) | **€0.05 per active account-month** assumed (≈ 1,000 active accounts) |

Media sizes (estimated from the encoder settings, JPEG quality 0.82): a photo is ≈ 1.0 MB full +
0.25 MB feed + 0.04 MB thumb = **≈ 1.3 MB**. Video at 4.5 Mbps plus audio is ≈ **35 MB per
minute** (≈ 104 MB for 3 min), plus ≈ 1.8 MB of poster and keyframes.

### Cost per post

| Post | Moderation (once) | Storage per month | Notes |
| --- | --- | --- | --- |
| Public text | €0.0001 | ≈ 0 | 1 Jev call |
| Public, N photos | €0.0001 + N × **€0.0144** (8 photos: €0.115) | N × €0.00002 | ⌈3N/4⌉ Jev calls, 2N Sightengine requests |
| Public video, any length ≤ 3 min | **€0.066** | €0.0005 per minute | cost does not depend on length; storage does |
| Met / close friends, photos or video | **€0** | same as public | CSAM and Jev only if reported |
| Profile image (public or private), per change | ≈ €0.016 | ≈ 0 | Jev on 2 variants, Sightengine `genai,nudity-2.1,face-attributes` = 7 ops |

**Sightengine `genai` is ≈ 75 % of all variable cost** (5 of every 6 ops). A public video counts
like ≈ 5 photos. Text, storage and bandwidth are small next to it.

### Typical active account and viewing

Assumed month: 8 public posts (4 text, 3 with 2 photos, one 30 s video), 15 private posts with
25 photos and two 1-minute videos. Each public post is seen by 30 people, a private post by 15.
Viewers load the feed variant (or poster). 30 % open the full photo; a video is watched on open
for half its length.

| | Per month |
| --- | --- |
| Moderation | 4 × €0.0001 + 6 × €0.0144 + €0.066 ≈ **€0.15** |
| Storage growth | ≈ 135 MB/month (8 MB public photos, 20 MB public video, 33 MB private photos, 74 MB private video), so ≈ 1.6 GB after a year ≈ €0.02/month |
| Bandwidth | photo ≈ 0.55 MB per view, 30 s video ≈ 2.9 MB per view, so ≈ 0.6 GB ≈ €0.001 (€0 within the included traffic; ≈ €0.006 on Scaleway) |
| Fixed share | €0.05 |
| **Total** | **≈ €0.21–0.23 per active account** |

Autoplaying videos in the feed would raise bandwidth about tenfold; it would still cost less
than moderation.

## 2. Accounting rules

- **Media unit**: one public photo = 1 unit. One public video = **5 units** (5 images are
  checked). Private media are counted separately as **items**: 1 per photo or video.
- **Video minutes** count public and private video, rounded up per video. The current 3-minute
  limit per video stays.
- **Upload size** is the total of all uploaded variants (ciphertext size) per calendar month.
- **Storage cap** is everything the account currently stores: post media, profile images and
  chat attachments. Deleting a post frees its space.
- Months follow the subscription's billing period (Free: calendar month, UTC). Daily caps
  reset at 00:00 UTC.
- The abuse limits in `limits.rs` stay as hard upper bounds for every tier: posts 10/min,
  120/h, 500/day; reports 5/min, 30/h, 100/day. Profile image checks: 10 per day on every tier.
- Replies count as posts of their audience. Text-only private posts are effectively unlimited:
  the cap only stops scripted floods.

## 3. Proposed tiers (PROPOSED)

Gross prices include VAT. The margin uses German 19 % VAT, Stripe standard EEA cards (1.5 % +
€0.25) and Stripe Billing (0.7 %). "Cost at full use" assumes every limit is used, the storage
cap is full and media are viewed as above, and it includes the fixed share.

| | **Free** | **Plus €2** | **Pro €5** | **Max €10** |
| --- | --- | --- | --- | --- |
| Public posts / month (per day) | 100 (10) | 300 (20) | 1,000 (50) | 2,000 (100) |
| Public media units / month (per day) | 20 (5) | 50 (10) | 120 (25) | 250 (50) |
| Met + close-friends posts / month | 300 | 1,000 | 3,000 | 6,000 |
| Private media items / month (per day) | 150 (30) | 600 (60) | 2,000 (150) | 5,000 (300) |
| Video minutes / month | 10 | 30 | 120 | 300 |
| Upload size / month | 1 GB | 5 GB | 20 GB | 50 GB |
| Storage cap | 5 GB | 25 GB | 75 GB | 200 GB |
| Net after VAT | €0 | €1.68 | €4.20 | €8.40 |
| Stripe fees (card + Billing) | – | €0.29 | €0.36 | €0.47 |
| **Net revenue** | €0 | **€1.39** | **€3.84** | **€7.93** |
| Moderation at full use | €0.30 | €0.75 | €1.83 | €3.80 |
| Storage at cap | €0.07 | €0.33 | €0.98 | €2.60 |
| Bandwidth + fixed share | €0.06 | €0.10 | €0.15 | €0.30 |
| **Cost at full use** | **€0.43** | **€1.18** | **€2.96** | **€6.70** |
| **Margin at full use** | **−€0.43** | **+€0.21 (15 %)** | **+€0.88 (23 %)** | **+€1.23 (16 %)** |
| Margin, typical use (€0.22) | −€0.22 | +€1.17 | +€3.62 | +€7.71 |

Notes:

- **Free** is capped so that the worst case stays below €0.50 per account and month. 1,000
  heavy free accounts cost Marco at most ≈ €430/month; 1,000 typical ones cost ≈ €220. Guests
  (no email) cannot post publicly and keep their existing lower limits.
- **€2 is fee-heavy**: the €0.25 fixed fee plus percentages take 17 % of net. Proposed fixes, in
  order: an **annual plan at €20/year** (fees ≈ €0.69 a year instead of €3.53, net ≈ €16.12,
  equal to €1.34/month); SEPA Direct Debit is a flat €0.35 and therefore worse for €2. Premium
  or non-EEA cards (2.8–3.15 % + €0.25) cut the €2 margin to ≈ €0.18 at full use.
- **VAT**: digital services to EU consumers are taxed at the buyer's country rate (one-stop shop,
  OSS); 17–27 % shifts net by up to ±€0.10 on €2. The table uses 19 %. Whether Marco's business
  charges VAT at all (Kleinunternehmer regime) changes these numbers and needs his tax adviser.
  Stripe Tax, if used, adds its own fee.
- Over-limit behaviour: the composer shows the remaining quota. Uploads over a limit are
  refused before upload (a new error `quota_exceeded`, with the reset date). Nothing is ever
  deleted. On a downgrade, existing media stay; only new uploads count against the lower cap.

## 4. Levers if moderation costs run high

1. Run `genai` on a video's poster and one keyframe instead of all five (30 → 15 ops; video
   ≈ €0.034, worth 3 units instead of 5).
2. Send nudity and `genai` in one Sightengine request: the ops stay the same, but there are
   fewer requests and less latency.
3. Move to an offline nudity model (Shieldstral or similar; see the
   [report](../reports/moderation-and-csam.md#offline-moderation-model)). This leaves only
   `genai` on Sightengine.
4. Jev: send the thumb and feed variants only after the full variant passes the perceptual-hash
   match (the hashes already prove they show the same picture). Saves ≈ 40 % of tokens; small in
   euros.
5. **Risk to check**: TypeSafe rejects requests above ≈ 32K input tokens (measured
   2026-11-08). A call with 4 images at 1568 px is ≈ 70–90K tokens. Batch by a token budget
   (≈ 26K) or use ≤ 1024 px renditions before real traffic. This does not change cost, but
   failed calls leave posts pending.

## 5. Launch promo (PROPOSED)

- The **first 100 accounts** (email-verified signups, guests and staff excluded) get the
  **Plus (€2) tier free for their first month**: 30 days from verification.
- Afterwards they fall back to **Free** until payments exist. When payments exist, they are
  offered Plus at the normal price, with no automatic charge.
- After the fall-back, media above the Free limits stay readable. Only new uploads are blocked
  until the account is back under the Free cap or pays.
- Implementation outline: a `plan_grants` record (account, tier, source `launch_promo`,
  `starts_at`, `ends_at`), granted in the verification transaction with an atomic counter
  (`UPDATE … WHERE granted < 100`). One grant per verified email address and per device key, so
  deleting and re-registering cannot repeat it. The profile and composer show "Plus until
  <date>".
- Cost to Marco: at most 100 × €1.18 ≈ **€118** at full use; ≈ €22 for typical use.

## 6. Open questions for Marco

1. Confirm the tier names, prices and every limit above, or the target margin (15–25 % at full
   use).
2. Free tier budget: is a worst case of ≈ €0.43 per account and month acceptable?
3. Offer the annual €20 Plus plan, and use Stripe Checkout or a merchant of record?
4. VAT status (OSS registration or small-business regime).
5. Should private media count against tiers at all, beyond storage? It costs only storage.

## Sources (accessed 2026-11-28)

- TypeSafe Jev 1.14 price: [OpenRouter model page](https://openrouter.ai/typesafe/jev-1.14);
  image tokens and the 32K cap: TypeSafe measurement 2026-11-08 (OpenMates `docs/apis/typesafe-jev.md`).
- Sightengine: [pricing](https://sightengine.com/pricing), [what is an operation](https://sightengine.com/faq/what-is-an-operation).
- PhotoDNA [Cloud Service](https://www.microsoft.com/en-us/photodna/cloudservice), [Arachnid Shield](https://projectarachnid.ca/en/api/accounts/register/).
- [Hetzner Object Storage](https://www.hetzner.com/storage/object-storage/), [Hetzner Cloud](https://www.hetzner.com/cloud/), [Hetzner traffic docs](https://docs.hetzner.com/robot/general/traffic/).
- [Scaleway storage pricing](https://www.scaleway.com/en/pricing/storage/), [OVHcloud Object Storage](https://us.ovhcloud.com/products/public-cloud/object-storage).
- [Stripe pricing (DE)](https://stripe.com/de/pricing).
