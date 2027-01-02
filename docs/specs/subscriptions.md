# Subscriptions and posting limits

Status: **14 Dec 2026, owner's final decisions (they replace every earlier price and the "posting
is free" rule).** Free accounts chat, sync contacts, read, join events and join communities;
publishing (posts, events, projects) and hosting communities need Plus or higher. Paid plans run
through Stripe as merchant of record on the web and through Apple In-App Purchase in the iOS,
iPadOS and macOS apps, with one shared entitlement on the server (section 7). Sandbox only until
production exists. The posting limits were replaced by the **owner decisions of 23 Dec 2026**
(sections 2 and 3). Prices were checked on 2026-11-28 and 2026-12-14 (sources at the end). USD
amounts are converted at an assumed $1 = €0.86. Amounts are excl. VAT unless they say otherwise.

### Owner decisions, 14 Dec 2026

**What's free and what's paid: the line is joining vs publishing.**

| | Without account (guest) | Free account | Plus, Pro, Max |
| --- | --- | --- | --- |
| 1:1 text chat | ✓ | ✓ | ✓ |
| Chat with images and files (stored on the server for a limited time, like Signal), group chats | – | ✓ | ✓ |
| Contact book synced across devices, on-device features (transcription, …) | – | ✓ | ✓ |
| Reading posts, joining events, joining communities | – | ✓ | ✓ |
| Replying to posts (text) | – | ✓ (100 a month) | ✓ |
| Sending message requests to people you haven't met (owner, 1 Jan 2027) | – | – | ✓ |
| **Publishing** public, Met and close-friends posts | – | – | ✓ (tier limits, section 3) |
| **Creating** events and projects | – | – | ✓ unlimited (anti-spam: 10 new a day each) |
| **Hosting** (creating) communities | – | – | ✓ |
| Event planning horizon | – | – | Plus 3 months ahead; Pro and Max 12 months |

**Prices** (gross, VAT included; yearly = two months free):

| | Web (Stripe, merchant of record) | Apps (Apple In-App Purchase) |
| --- | --- | --- |
| Plus | €3 a month, €30 a year | €2.99 a month, €29.99 a year |
| Pro | €5 a month, €50 a year | €4.99 a month, €49.99 a year |
| Max | €10 a month, €100 a year | €9.99 a month, €99.99 a year |

**Cost rule**: at full use of every included limit, variable costs (moderation, storage,
bandwidth, checks) stay at or below **57 % of net revenue** (after VAT, the payment provider's
fees and Apple's commission), monthly and yearly, on both payment paths; at least 43 % is left
for servers and profit. Section 3 has the table.

**Apple** (decided 14 Dec 2026): the apps sell the same tiers as auto-renewing subscriptions in
one subscription group (StoreKit 2). Under the EU terms since 1 Oct 2026 an IAP renewal costs 15 %,
the same as a link-out (alternative processing 20 %), so a link-out saves nothing. Someone who
pays on the web sees "Manage on the web" in the app and is offered no purchase there; someone who
pays in the app sees "Manage in the App Store" on the web.

**Nothing is ever deleted** when a plan ends (promo, cancel, downgrade, failed renewal): published
posts, events and projects stay. Only new publishing is blocked above the plan's limits.

## 0. What is implemented

| Part | Where |
| --- | --- |
| Tiers `free`, `plus`, `pro`, `max` from `accounts.plan` (`basic` = Plus, `creator` = Pro, anything else Free) | `limits.rs` `Plan` |
| Quotas per tier (owner decisions 23 Dec 2026), monthly and daily (UTC day): **new posts** per day (`posts`, public and private together), public replies (`public_posts`), Met + close replies (`private_posts`), public media units shared by photos (1) and videos (5) (`public_media`), private media items (`private_media`, photos and videos alike), upload bytes | `limits.rs` `Quotas`, `quota.rs` |
| Counting: a `quota_usage` row per account, quota and period, charged in the post's or upload's transaction after the account row is locked; a refused or failed request counts nothing; deleting a post gives nothing back. Migration `0137_quota_posts.sql` moved the root posts of the running periods out of the reply counters and filled today's `posts` row | migration `0020_quotas.sql`, `0137_quota_posts.sql`, `social.rs` `post_usage`, `media.rs`, `chat.rs` (chat attachments) |
| `GET /me/quota`: plan in force, own plan, `promo_until`, `enforced`, units, and per quota `{month, day}` each `{limit, used, left, resets_at}` (null = no cap); guests get 403 `account_required` | `quota.rs` |
| Errors: 429 `quota_posts`, `quota_public_posts` (public replies), `quota_public_media`, `quota_private_posts` (Met + close replies), `quota_private_media`, `quota_upload_bytes` with `Retry-After` and `{plan, period, limit, left, resets_at}` next to `detail` | `quota.rs` `charge` |
| Launch promo: the first 100 email-verified signups (signup and guest upgrade; guests excluded) get Plus for 30 days, then fall back to their own plan (Free). Stored: `promo_grants(account_id, granted_at, expires_at)` and one atomic counter `promo_counters('launch')` (`UPDATE … WHERE granted < slots`, never decremented). Nothing else (no email, no device key) | `quota.rs` `grant_launch_promo`, `api.rs`, `anonymous.rs` |
| Short-window abuse limits stay on top: posts 10/min, 120/h, 500/day | `limits.rs` `account.posts` |
| Paid plans (sandbox): Stripe Checkout, Customer Portal and signed idempotent webhooks; Apple In-App Purchase (StoreKit 2, signed transactions and App Store Server Notifications V2); one entitlement in `accounts.plan` with its source; quota months on the billing anchor | section 7; `billing/`, migration `0120_billing.sql` |
| Free vs paid: 402 `plan_required` for root posts, events, projects, communities and the AI pre-check on Free; replies stay free; event horizon per plan (402 `plan_horizon`); storage cap (429 `quota_storage`); profile image checks (`quota_profile_checks`); events and projects outside the post quotas; at most 4 video keyframes | `quota.rs`, `social.rs`, `gatherings.rs`, `community.rs`, `media.rs`, `profile_images.rs` |
| Launch promo for the first 100 (existing accounts included), welcome note, reminder email 7 days before the end | migration `0120_billing.sql`, `billing::maintain` |
| Web: Settings → Billing, upgrade sheet, welcome note; Apple: the same with StoreKit 2 | `PlansSettings.tsx`, `UpgradeSheet.tsx`, `PlanWelcomeSheet.tsx`; `PlansView.swift`, `UpgradeSheet.swift`, `Store.swift` |
| Client core `post_quota()`; web-core and Apple C ABI op `post_quota`; `post` still takes `video_minutes` (sent, no longer counted) | `socialhub-client-core`, `socialhub-web-core` |
| Web composer: no always-visible counter (owner decision, 29 Nov 2026); a gentle note only when 2 or fewer new posts are left today ("2 new posts left today. More tomorrow."), and the friendly limit-reached notes with the reset time (Post waits; for public units another audience still works); demo mode derives the quota from this browser's posts | `frontend/src/lib/post-quota.ts`, `PostComposer.tsx` |
| Apple composer: the same line, notes and demo quota | `PostQuota.swift`, `PostComposer.swift`, `PostComposerModel.swift` |

What the server can and cannot see: a public post's media are known from its plaintext manifest
(photo or video). A Met or close-friends post is encrypted, so its **item count** is the client's
declaration (`usage.media_items` in `POST /posts`), clamped to what the post's media references
allow (without a declaration a private post counts one item per object reference). The older
`usage.videos` and `usage.video_minutes` fields are still accepted and ignored. Upload bytes are
always counted by the server. Not implemented yet: recurring event series (their pause and resume on a plan change is specified in section 5), a per-email or
per-device promo limit (only the account is stored, as decided; the never-decremented counter
keeps the total at 100).

### Configuration (`SOCIALHUB_LIMITS` JSON)

Partial overrides keep every other number; `null` means no cap for that period.

```json
{
  "quotas": {
    "enabled": true,
    "photo_units": 1,
    "video_units": 5,
    "free": {
      "posts":         {"month": null, "day": null},
      "public_posts":  {"month": 100, "day": 10},
      "public_media":  {"month": 0,   "day": 0},
      "private_posts": {"month": 300, "day": null},
      "private_media": {"month": 0,   "day": 0},
      "upload_bytes":  {"month": 1073741824, "day": null}
    },
    "plus": {"posts": {"day": 10}, "public_media": {"month": 45, "day": 15}},
    "pro": {},
    "max": {}
  },
  "promo": {"slots": 100, "days": 30, "plan": "plus"}
}
```

A configuration that still sets the dropped `videos` or `video_minutes` loads; those numbers are
ignored.

`quotas.enabled: false` keeps counting but stops enforcing (the seeded E2B web stack and bulk
tests). `promo.slots: 0` turns the promo off. Usage rows older than two months are deleted by the
worker. "GB" in the table is GiB (1024³ bytes).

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
| Public profile image or background, per change | ≈ €0.016 | ≈ 0 | Jev on the variants, Sightengine `genai,nudity-2.1` |
| Private profile image or background, per change | 0 | 0 | Checked on the device only (no server-side model) |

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

Owner decisions, 23 Dec 2026 (they replace the video allowance of 29 Nov and the post counts of
14 Dec 2026):

- **New posts**: every new root post counts once in `posts`, public and private together,
  whatever its photos or videos. There is a daily cap only (Plus 10, Pro 15, Max 20), no monthly
  one. Events and projects are not posts (their own anti-spam caps; their media count as media).
- **Replies** (comments) are not posts: they have their own counters, public replies
  (`public_posts`) and replies to Met and close-friends posts (`private_posts`). The wire names
  stayed; the clients call them replies. Chat messages are not counted here at all.
- **Public photos and videos** share one allowance in **units**: a photo is 1 unit, a video
  5 units (`photo_units`, `video_units`), per month and per day. There is no separate video or
  minute limit. The upload-time AI check (`/media/ai-check`) takes the item's units at once.
- **Private videos** (Met and close friends) have no limit of their own: like photos they are
  one private item each, and count against upload and storage. The 3-minute limit per video
  stays (clients).
- **Making a private post public later** runs the public checks and takes the public units of its
  media at that moment; it is not counted as a new post. Over the units it is refused and the
  post stays private. A post a client creates as private never becomes public without this step.
- **Free** stays as it was: replies only, 100 public replies a month (10 a day) and 300 replies
  to Met and close friends a month.
- **Days are UTC days** (00:00 UTC to 00:00 UTC). A day in the user's own time zone would tell
  the server roughly where someone is, so the server does not use one. The limit-reached texts
  say "tomorrow" and never name a local midnight or time.
- **Limit-reached texts** are friendly and plain, without shaming or upsell pressure, in every
  language, for example "That's 10 posts today. You can post again tomorrow." and "1 video counts
  as 5 photos".
- **Text**: 2,200 characters per post (owner decision, 29 Nov 2026; Instagram's caption
  limit). The server refuses longer public text (`invalid_public_body`); the core refuses longer
  text for every post before it is encrypted (`post_text_too_long`). The composer counts from
  2,000 and blocks Post above the limit.
- **Upload size** is the total of all uploaded variants (ciphertext size) per month.
- **Storage cap** is everything the account currently stores: post media, profile images and
  chat attachments. Deleting a post frees its space.
- Months follow the subscription's billing period (Free: calendar month, UTC). Daily caps
  reset at 00:00 UTC. Implemented (section 7 "Billing months"): with an entitled subscription
  a quota month runs from one monthly anniversary of its billing anchor to the next (yearly
  plans too; the 31st becomes the last day of shorter months, as Stripe bills).
- The abuse limits in `limits.rs` stay as hard upper bounds for every tier: posts 10/min,
  120/h, 500/day; comments 10/min, 120/h, 500/day; reports 5/min, 30/h, 100/day. Profile image
  checks: 10 per day on every tier.
- Scheduled posts (owner, 23 Dec 2026) count for the day and month they go out, not the day
  they are made: scheduling 50 posts in a row is fine as long as no single day is over its
  daily allowance (429 `scheduled_day_full` names the day). Moving one counts it for the new
  day and gives the old day back; deleting gives it back. At most 100 wait at once
  (`scheduled_waiting_full`); the only short-window guard is 20 a minute and 120 an hour
  (`scheduled_too_fast`, limits.rs `scheduled_posts`). The earlier "3 scheduled a day, 10
  waiting" rule is gone.

## 3. Tiers and the cost table (owner decisions 23 Dec 2026)

### Limits

| | **Free** | **Plus** | **Pro** | **Max** |
| --- | --- | --- | --- | --- |
| New posts per day, public and private together (no monthly limit) | – (replies only) | 10 | 15 | 20 |
| Public photo units / month (per day); photo 1, video 5 | – | 45 (15) | 75 (25) | 160 (50) |
| Public replies / month (per day) | 100 (10) | 400 (15) | 750 (25) | 1,000 (40) |
| Replies to Met and close friends / month | 300 | 1,000 | 3,000 | 6,000 |
| Private photos and videos / month (per day) | – | 600 (60) | 2,000 (150) | 5,000 (300) |
| Events and projects | join only | unlimited, 10 new a day each | same | same |
| Event planning horizon | – | 3 months | 12 months | 12 months |
| Communities | join | create and host | same | same |
| Public profile image checks / month (per day) | 4 (2) | 4 (2) | 4 (2) | 4 (2) |
| Upload / month (chat attachments included) | 1 GB | 3 GB | 6 GB | 15 GB |
| Storage cap (everything stored: post media, profile images, chat attachments) | 2 GB | 10 GB | 20 GB | 40 GB |

The 14 Dec 2026 table had monthly post counts (Plus 300 public, 20 a day), 30 / 50 / 110 public
photos and a separate video allowance (3 / 5 / 10 videos, 9 / 15 / 30 minutes); the table above
replaces them. Events and projects do not count as posts; their cover photos and videos count as
public media.

### Unit costs (re-checked in the code, 14 Dec 2026)

| What | Cost | From |
| --- | --- | --- |
| Public text (post, reply, event, project) | €0.0001 | one Jev call |
| Public photo | €0.0144 | Jev ≈ 38k tokens (€0.0014) + Sightengine `nudity-2.1,genai` on one variant, 6 ops (€0.013) |
| Public video | €0.066 | poster + 4 keyframes: 5 × 6 Sightengine ops + Jev. The server refuses more than 4 keyframes (8 would cost €0.115). At 5 units a video costs €0.0132 per unit, a photo €0.0144: all-photo use is the costlier case |
| Upload-time AI pre-check (`/media/ai-check`) | counted as the photo or video it checks | it takes the item's units at once; posting that item later is not counted again |
| Public audio clip | ≈ €0 | transcribed on the server's own CPU (Whistle), text checked like a post |
| Public profile image check | €0.016 | Jev + Sightengine `genai,nudity-2.1` |
| Private profile pictures, backgrounds, group photos | €0 | checked on the device only |
| Met and close-friends media | storage only | end-to-end encrypted, never checked |
| Storage | €0.013 per GB-month | Hetzner Object Storage × 2 for an offsite copy |
| Bandwidth | €0.001 per GB | assumed: each uploaded GB is downloaded 10 times |

### Cost at full use and net revenue (per month)

Full use = every limit above used: 31 days of new posts and the month's public replies, events
and projects at their anti-spam caps (600 a month), all public units (as photos, the costlier
case), 4 profile checks, the storage cap full and the month's upload served 10 times. Net =
gross ÷ 1.19 (German VAT) minus fees: Stripe Managed Payments 3.5 % + EEA card 1.5 % + €0.25 +
Billing 0.7 %; Apple 15 % of the price without VAT (Small Business Program, and auto-renewals
after year one). `limits.rs` `costs_stay_within_57_percent_of_net_revenue` recomputes this from
the configured defaults.

| | Free | Plus | Pro | Max |
| --- | --- | --- | --- | --- |
| Public text (new posts × 31 + public replies + 600 events and projects) | €0.01 | €0.13 | €0.18 | €0.22 |
| Public media (units as photos) | – | €0.65 | €1.08 | €2.30 |
| Profile image checks | €0.06 | €0.06 | €0.06 | €0.06 |
| Storage at the cap | €0.03 | €0.13 | €0.26 | €0.52 |
| Bandwidth | €0.01 | €0.03 | €0.06 | €0.15 |
| **Cost at full use** | **€0.11** | **€1.00** | **€1.65** | **€3.26** |
| Net, web monthly (€3 / €5 / €10) | – | €2.10 (48 %) | €3.67 (45 %) | €7.58 (43 %) |
| Net, web yearly (€30 / €50 / €100), per month | – | €1.94 (52 %) | €3.24 (51 %) | €6.51 (50 %) |
| Net, app monthly (€2.99 / €4.99 / €9.99) | – | €2.14 (47 %) | €3.56 (46 %) | €7.14 (46 %) |
| Net, app yearly (€29.99 / €49.99 / €99.99), per month | – | €1.79 (56 %) | €2.98 (55 %) | €5.95 (55 %) |

The percentage is the cost at full use as a share of net; every paid case is at or below 57 %
with the 15 % commission. The tightest case is the app's yearly plan. Typical use (section 1)
costs ≈ €0.20 a month. Not in the variable costs: the server and database (≈ €0.05 per active
account at 1,000 accounts), which come out of the remaining share. A Free account costs at most
≈ €0.11 a month (chat attachments expire; replies are text only).

**Apple commission until the Small Business Program is confirmed**: the enrolment was submitted
on 23 Dec 2026. Until Apple confirms it, the EU commission is 26 %, which puts the app's yearly
plans at about 63–65 % (Plus 65 %, Pro 64 %, Max 63 %) and the app's monthly plans at 52–54 %.
The apps sell nothing for now (sales are switched off on the server, section 7), so this costs
nothing until sales are switched on.

Notes:

- Premium and non-EEA cards (2.8–3.15 % + €0.25) lower the web nets by ≈ €0.05 at €3. Apple's
  standard 30 % (outside the Small Business Program, first year) would put the app's yearly Plus
  at ≈ 76 %: the program must be confirmed before the apps sell (section 7, App Store Connect).
- VAT: Stripe (merchant of record) and Apple (commissionaire) charge and remit VAT. Rates of
  17–27 % move the nets by a few cents; the table uses 19 %.
- Over a limit: the composer shows what is left; the server refuses with 429 `quota_<metric>` and
  the reset date. A Free account trying to publish gets 402 `plan_required` and the upgrade sheet
  (section 7, "Clients"). Nothing is deleted on a downgrade.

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

## 5. Launch promo (decided 14 Dec 2026)

- The **first 100 email-verified accounts get Plus free for their first month**, including those
  who signed up before 14 Dec 2026: on deployment, accounts that already used up the old promo
  (when posting was still free) and further verified accounts in signup order, up to 100 in
  total, get 30 days from that moment; later signups get 30 days from verification. Guests are
  excluded; the counter is never decremented (deleting and signing up again cannot exceed 100).
- **Welcome note**, shown once (on the first device that opens the app afterwards): "As one of
  the first 100, you get Plus free for a month: post, create events, host a community.
  Afterwards it's €3 a month." (Apple: the App Store price.) Stored as `promo_grants.welcomed_at`.
- **Reminder** about 7 days before the end: an email (account language) and a note in Settings →
  Billing. `promo_grants.reminded_at` keeps it to one.
- **No card is ever taken**, so nothing renews by itself. At the end the account falls back to
  Free with no charge, and Settings → Billing offers Plus at the normal price.
- Everything created stays: published posts and events remain. Recurring event series (not built
  yet, [events-projects.md](events-projects.md)) will stop adding new dates while the organiser
  has no paid plan, tell the organiser, and resume when they subscribe again.
- Implementation: `promo_grants` (account, grant, expiry, `welcomed_at`, `reminded_at`); no
  extra personal data.
- Cost to Marco: at most 100 × €1.00 ≈ **€100** at full use; ≈ €20 for typical use.

## 6. Open questions for Marco

1. ~~Prices, yearly plans, merchant of record, VAT, Apple payments~~ decided 14 Dec 2026.
2. Replies on Free: text replies stay free (100 public and 300 Met/close-friends a month)
   so Free accounts can take part in conversations. Confirm, or make replies paid too.
3. Profile image checks: 4 a month on every plan (each costs ≈ €0.016). Enough?
4. Should private media count against tiers at all, beyond storage? It costs only storage.

## 7. Payments (Stripe on the web, Apple in the apps)

Owner decisions (14 Dec 2026): Stripe is the **merchant of record** ("Managed payments" chosen in
the dashboard of the Stripe account "SocialHub" under Marco's personal organization, separate
from OpenMates). Stripe handles VAT, fraud and disputes; no Stripe Tax, no invoicing product. EUR
is the base currency; Stripe's Adaptive Pricing (always on with Managed Payments) shows local
currencies in Checkout.

### Test and live mode (23 Dec 2026)

- **The mode is explicit**: `SOCIALHUB_STRIPE_MODE` is `test` (the default, staging, E2B, every
  test) or `live`. Only production's compose file (`infra/hetzner/compose.yaml`) names `live`.
- **Strictly apart**: a key of the other mode (`sk_/rk_/pk_live_…` outside live mode, any
  `…_test_…` key in live mode), live mode on a development server or against another API base,
  or a malformed key turns billing **off** (`Settings::billing_refusal`): every payment route
  answers 503 `billing_unavailable`, the webhook answers 503 (Stripe retries later), the worker
  calls Stripe never, and the app shows the plans as without keys. Webhook events must carry the
  server's `livemode`; others answer 400 `livemode_mismatch`.
- **The owner's switch**: `SOCIALHUB_STRIPE_LIVE_ENABLED` (default false). In live mode billing
  stays off until it is true, so keys and catalog can be prepared first. On production it is set
  with `app-secret billing on|off` (asks for `YES`, rolls back unless the server then reports
  `available: true`).
- **Credentials**: production keys exist only on the VM in `/etc/socialhub/local.env` (root,
  mode 600), set by Marco with `app-secret set NAME` (hidden input, key check, health check,
  rollback); never in Vault, git, CI or backups, and `provision.sh --steps secrets` never touches
  them. The server holds them in a `Secret` type whose `Debug`/`Display` is redacted, and every
  billing log line and `billing-setup` output passes `billing::stripe::redact` (tested). A
  **restricted key** (`rk_live_…`) is required on production; the full secret key is refused.
  Permissions (everything else None): Products Write, Prices Write, Customer portal Write,
  Checkout Sessions Write, Subscriptions Write, Customers Write, Invoices Read, Events Read,
  Webhook Endpoints Write ([runbook](../runbooks/stripe-live.md)). The publishable key is not
  needed (Checkout and the portal are Stripe-hosted pages).
- **Catalog on production**: `app-secret billing-setup` (dry run) / `--apply`
  [`--check-checkout`] runs `billing-setup --live` in the server image on the VM with the VM's
  key, prints ids and changes only, and stores a newly created webhook endpoint's signing secret
  in `local.env` without showing it. Running it again changes nothing. `--check-checkout`
  creates one Checkout Session with Managed Payments and expires it at once (nobody pays): it
  shows whether Stripe accepts Checkout before Managed Payments is finished in the dashboard.
  Until then a real Checkout refused by Stripe answers 503 `billing_unavailable`, not a
  provider error.
- **No account id at Stripe**: Checkout sends a random per-account reference (`billing_refs`,
  16 random bytes, base64url) as `client_reference_id` and `metadata.billing_ref`. Events find
  the account by it (or, for subscriptions made before references, by the old
  `metadata.account_id`). A reference that names no account any more (erased) cancels the
  subscription at Stripe.

### What the server stores

Only the Stripe customer id (`billing_customers`), the subscription id with its plan, interval,
status, billing anchor and period (`billing_subscriptions`), the ids of handled webhook events
(`billing_events`, 60 days) and subscriptions of erased accounts still to cancel
(`billing_cancellations`). Never card data, names, addresses or emails: Checkout collects them on
Stripe's page, and no email is sent to Stripe from here.

### Catalog (`socialhub-server billing-setup`, idempotent)

`scripts/staging.sh <config> billing-setup [--dry-run] [--webhook-url URL]`:

- Products `socialhub_plus`, `socialhub_pro`, `socialhub_max` ("SocialHub Plus" …) with the
  Managed Payments tax code `txcd_10103000` (SaaS, personal use) and `metadata.socialhub_plan`.
- One active price per plan and interval, gross (`tax_behavior=inclusive`), EUR, found by lookup
  key `socialhub_<plan>_<month|year>`. A changed amount creates a new price and moves the lookup
  key (`transfer_lookup_key`); running it again changes nothing.
- The Customer Portal configuration (`metadata.socialhub=plans`): change plan between all six
  prices with prorations, cancel at the period's end, payment method, invoice history; no
  name or address editing (Stripe's as merchant of record).
- Checks that the webhook endpoint exists with the events below (`--create-webhook
  --secret-file FILE` creates it and writes its signing secret to a new mode-600 file).

Prices come from `SOCIALHUB_BILLING` (`{"prices":{"plus":{"month":300,"year":3000},…},
"currency":"eur","tax_code":"txcd_10103000","managed_payments":true}`), API version
`2026-04-22.dahlia` on every request.

### Routes

| Route | What it does |
| --- | --- |
| `GET /billing/plans` | Every tier's gross prices and limits, `available` (keys configured) |
| `GET /me/billing` | Plan in force, own plan, promo end, the deciding subscription (`status`, `interval`, `current_period_end`, `cancel_at_period_end`, `payment_failed`), `quota_month_ends_at`, `manage`, the promo `offer`, and the catalog. Guests: 403 |
| `POST /billing/checkout {plan, interval}` | No entitled subscription: a Checkout Session (`mode=subscription`, `managed_payments[enabled]=true`, `client_reference_id` and `subscription_data.metadata.account_id` = account, the known customer if any; no email). With one: the portal's `subscription_update_confirm` page for the new price (Stripe shows the proration; nothing changes until its webhook). 409 `already_subscribed`, 409 `payment_overdue` (pay the open invoice in the portal first). An earlier payment page of the account is expired first; if it was paid meanwhile, its plan applies and the answer is 409 `already_subscribed`, so nobody pays twice from two tabs |
| `GET /billing/checkout/{cs_…}` | The return from Checkout: reads the session and its subscription from Stripe and applies it at once (only for the account that started it), so the plan shows before the webhook |
| `POST /billing/portal` | A Customer Portal session (payment method, invoices, change, cancel); 409 `no_subscription` |
| `POST /billing/webhook` | Stripe's events, see below |
| `POST /billing/apple/transactions {signed_transaction}` | The app sends a StoreKit 2 transaction (JWS) after a purchase, a restore or a `Transaction.updates` event; verified and applied for the signed-in account (section "Apple") |
| `POST /billing/apple/notifications` | App Store Server Notifications V2 (`signedPayload`), no account |
| `POST /me/billing/welcome-seen` | The launch-promo welcome note was shown |

Without keys every payment route answers 503 `billing_unavailable`; plans and status still show.
Return URLs: `<web>/?settings=plan&checkout=success&session_id={CHECKOUT_SESSION_ID}`,
`…&checkout=cancel`, `…&change=done`, `…&portal=return`.

### Webhooks (`billing/machine.rs`, the state machine)

Signature first: `Stripe-Signature` `t=…,v1=…` is HMAC-SHA256 over `"{t}.{raw body}"` with the
endpoint secret, compared in constant time against every `v1` (a rolled secret sends two),
within 300 s. Then the event id is inserted into `billing_events`: a repeated delivery answers
`{"duplicate": true}` and changes nothing. The event and its effect commit in one transaction;
a failure answers 500 and Stripe retries.

| Event | Effect |
| --- | --- |
| `checkout.session.completed`, `checkout.session.async_payment_succeeded` | links the account (`client_reference_id`) to its customer |
| `customer.subscription.created/updated/deleted/paused/resumed` | stores the full subscription state (plan from the price's metadata or lookup key; period from the items, API ≥ 2025-03-31, or the subscription before) and recomputes `accounts.plan` |
| `invoice.paid` | `past_due`/`unpaid`/`incomplete` → `active`; never revives an ended subscription |
| `invoice.payment_failed` | `active` → `past_due`, `payment_failed` shown ("Update your payment method") |
| `charge.refunded` (in full) | the refunded PaymentIntent's invoice (`/v1/invoice_payments`, `/v1/invoices`): if it is the subscription's latest invoice, the subscription is `canceled` at once (`last_payment = refunded`, plan recomputed) and cancelled at Stripe so it does not renew, like an Apple refund. A partial refund or a refund of an older period changes nothing |

- **Plan**: the highest plan of a subscription that is `active`, `trialing` or `past_due` (grace
  while Stripe retries the renewal); otherwise Free. `accounts.plan` is set from it.
- **Order**: each row keeps the newest applied event's `created`; older events are skipped, so
  out-of-order delivery cannot roll the state back. The account is found by the row, the
  subscription's `metadata.account_id`, or the customer, so a subscription event that arrives
  before Checkout's still lands.
- **Reconciliation** (worker, every `sync_minutes`, default 15): Stripe's event list of the last
  `sync_days` (default 3) for the events above is applied oldest first through the same code as
  the webhook (handled ids are skipped, older states never win), then every entitled
  subscription whose period ended over an hour ago is read back from Stripe. A missed, failed or
  late webhook therefore never leaves someone paid but locked out, nor the reverse. Events of the
  other mode are skipped.
- **Erased accounts**: deleting an account queues its live subscriptions in
  `billing_cancellations`; the worker cancels them at Stripe (retries with backoff). A late
  event for an erased account queues the cancellation instead of applying. Stripe keeps its own
  records as merchant of record.

### Apple In-App Purchase (server)

- **Products**, one subscription group "SocialHub plans" (levels: Max 1, Pro 2, Plus 3):
  `dev.socialhub.app.plus.month`, `….plus.year`, `….pro.month`, `….pro.year`, `….max.month`,
  `….max.year` (`<bundle id>.<plan>.<interval>`). Prices: €2.99 / €4.99 / €9.99 a month and
  €29.99 / €49.99 / €99.99 a year, Apple's generated local prices elsewhere.
- **Account link**: the app passes a random per-account UUID (`billing_refs.apple_token`, from
  `GET /me/billing` `apple.account_token`; never the account id) as `appAccountToken` to
  `Product.purchase`; Apple returns it in every transaction and notification, and the server
  finds the account by it (older test purchases: by the account id they carried).
- **Verification**: every JWS (transaction, renewal info, notification) is checked against the
  Apple Root CA G3 (`certificates/apple_root_ca_g3.pem`): the `x5c` chain (leaf, intermediate,
  root, Apple's marker extensions), then the ES256 signature, then the bundle id and the
  environment named in the signed transaction. Staging (`Sandbox`) takes only sandbox purchases.
  Production takes only `Production` purchases (owner rule, 23 Dec 2026: "definitely no test
  purchases"): a `Sandbox` one (TestFlight) is refused with `403 sandbox_purchase_refused`, and
  its notifications change nothing. The one exception is `apple.sandbox_accounts`, a server-side
  list of account ids (empty; adding anyone, Apple's review account included, needs the owner's
  yes); their sandbox purchases are stored apart (`sandbox:<originalTransactionId>`) and read
  from the App Store Server API's sandbox URL. Anything else (`Xcode`, `LocalTesting`) is refused. With the App Store
  Server API key configured, the server also reads the subscription's current status
  (`GET /inApps/v1/subscriptions/{originalTransactionId}`, a JWT signed with the `.p8` key) so a
  transaction the app sent is checked against Apple's own record.
- **State** (stored in `billing_subscriptions` with `source = 'apple'`, the id is the
  `originalTransactionId`), from the newest transaction and renewal info:
  - revoked (`revocationDate`: refund, Family Sharing revoked) → `canceled`, no plan;
  - `expiresDate` in the future → `active` (upgrades take effect at once with a new
    transaction; a downgrade shows as `autoRenewProductId` and applies at the next renewal);
  - expired but in the billing grace period (`gracePeriodExpiresDate`) → `past_due`, still
    entitled, "Update your payment method";
  - expired and in billing retry without grace → `unpaid`, not entitled;
  - otherwise `canceled`. `autoRenewStatus = 0` → ends at the period's end.
  Notifications older than the stored one (`signedDate`) are skipped; each `notificationUUID`
  is handled once (`billing_events`).
- **One entitlement**: `accounts.plan` is the highest plan of any entitled subscription, Stripe
  or Apple; `GET /me/billing` names its `source`. A Stripe Checkout is refused (409
  `subscribed_in_app`) while an Apple subscription is entitled, and the app offers no purchase
  while a Stripe subscription is (`subscription.source = "stripe"`).
- Refunds and revocations end the plan at once; nothing is deleted.

### Billing months

### Billing months

With an entitled subscription, quota months (`quota_usage` `m` rows) start at the monthly
anniversary of the subscription's billing anchor, for yearly plans too; `GET /me/quota`'s
`resets_at` and `/me/billing`'s `quota_month_ends_at` show the end. Free and the launch promo
keep UTC calendar months. Subscribing starts a fresh quota month; a downgrade or cancellation
keeps the usage counted so far in the running month (on the calendar month again once the
subscription has ended).

### Clients

- **Upgrade sheet, in context only** (web `UpgradeSheet.tsx`, Apple `UpgradeSheet.swift`): when a
  Free account taps Post with a public audience, Create event, Create project or Create
  community (or the server answers 402 `plan_required`), a bottom sheet over the blurred app
  says publishing needs **a subscription** — any plan, never "needs Plus" (owner correction,
  14 Dec 2026): titles such as "Posting needs a subscription", the lead "Free accounts chat, read
  and join. Publishing is part of every plan.", what every plan includes (unlimited events and
  projects, own communities) and why it costs money ("Every public photo and video is checked
  for safety, and everything is stored and served from our servers. No ads, no selling data:
  your plan pays for it."). The person chooses by need, monthly or yearly:

  | Plan | Line | Key limits shown |
  | --- | --- | --- |
  | Plus — **Recommended**, pre-selected | For regular posting | 10 posts a day, 45 photo units a month (1 video counts as 5 photos); events 3 months ahead |
  | Pro | For lots of photos and video | 15 posts a day, 75 photo units a month (1 video counts as 5 photos); events 12 months ahead |
  | Max | For creators and organisers | 20 posts a day, 160 photo units a month (1 video counts as 5 photos); events 12 months ahead |

  Continue reads "Continue with <plan>" and buys the chosen plan and interval. The horizon
  variant (402 `plan_horizon`) shows only Pro (pre-selected) and Max. Web: Continue opens Stripe
  Checkout. Apps: Continue starts the StoreKit purchase with Apple's localized price. No
  banners, no nagging elsewhere.
- **Settings → Billing** (web `PlansSettings.tsx`, Apple `PlansView.swift`): the current plan and
  its status, the promo welcome and reminder, usage against the limits, monthly/yearly toggle,
  the four tiers with prices and limits, each paid tier with its "for" line and Plus marked
  Recommended while the person has no subscription, Choose/Switch, and Manage: web → the Stripe Customer
  Portal (payment method, cancel, invoices); apps → Apple's subscription sheet
  (`manageSubscriptionsSheet`) and Restore purchases. Paid elsewhere: the app shows "Manage on
  the web" (text, no link or price), the web shows "Manage in the App Store".
- Core ops: `billing_status`, `billing_checkout {plan, interval}`, `billing_portal`,
  `billing_return {session}` (web only), `billing_apple_transaction {signed_transaction}`
  (apps only), `billing_welcome_seen`.

### Testing

- Unit: `billing::machine` (plan from prices, both API shapes, statuses, payments, ordering,
  anniversary months), `billing::stripe` (signatures, live keys).
- Integration (`tests/billing.rs`, a local Stripe stand-in): Checkout parameters, signed and
  idempotent webhooks through subscribe, failed renewal, recovery, upgrade, downgrade, cancel at
  period end, deletion and unpaid; the return before the webhook; plan change through the
  confirm page; the promo offer; erasure cancelling at Stripe.
- Sandbox end-to-end (with the keys, `frontend/tests/real/billing.spec.ts`): Stripe test cards
  4242 4242 4242 4242 (success), 4000 0000 0000 0002 (decline), 4000 0000 0000 0341 (attaches,
  renewal fails), cancel, upgrade and downgrade through the portal.

### Setup (Marco)

Secrets never go into chats, voice messages or git; paste them only into Vault on the dev server.
Sandbox keys live in Vault KV `socialhub/staging`, production keys in `socialhub/production`
(same key names, read only by the production VM's own Vault policy; the staging token cannot
read it). `docs/handovers/2026-12-14-payments-setup.md` has the exact commands and where each
value is found.

1. Stripe (SocialHub's own account, never OpenMates'): sandbox API keys and a webhook endpoint
   `https://socialhub-api.glowingkitty.com/api/billing/webhook` with the events listed above.
2. App Store Connect: Paid Apps agreement, banking and tax; Small Business Program; the
   subscription group and six products above; an App Store Server API key (In-App Purchase);
   the sandbox notification URL `https://socialhub-api.glowingkitty.com/api/billing/apple/notifications`
   (Version 2).
3. Vault keys: `stripe_secret_key`, `stripe_publishable_key`, `stripe_webhook_secret`,
   `apple_iap_key_id`, `apple_iap_issuer_id`, `apple_iap_private_key` (the `.p8`, base64).
   Then a staging deploy and `scripts/staging.sh ~/.config/socialhub-staging/staging.env billing-setup`.

## Sources (accessed 2026-11-28)

- TypeSafe Jev 1.14 price: [OpenRouter model page](https://openrouter.ai/typesafe/jev-1.14);
  image tokens and the 32K cap: TypeSafe measurement 2026-11-08 (OpenMates `docs/apis/typesafe-jev.md`).
- Sightengine: [pricing](https://sightengine.com/pricing), [what is an operation](https://sightengine.com/faq/what-is-an-operation).
- PhotoDNA [Cloud Service](https://www.microsoft.com/en-us/photodna/cloudservice), [Arachnid Shield](https://projectarachnid.ca/en/api/accounts/register/).
- [Hetzner Object Storage](https://www.hetzner.com/storage/object-storage/), [Hetzner Cloud](https://www.hetzner.com/cloud/), [Hetzner traffic docs](https://docs.hetzner.com/robot/general/traffic/).
- [Scaleway storage pricing](https://www.scaleway.com/en/pricing/storage/), [OVHcloud Object Storage](https://us.ovhcloud.com/products/public-cloud/object-storage).
- [Stripe pricing (DE)](https://stripe.com/de/pricing).
- Stripe Managed Payments (accessed 2026-12-14): [overview](https://docs.stripe.com/payments/managed-payments),
  [set up](https://docs.stripe.com/payments/managed-payments/set-up),
  [pricing](https://support.stripe.com/questions/managed-payments-pricing),
  [webhook signatures](https://docs.stripe.com/webhooks), [test cards](https://docs.stripe.com/testing).
