# Subscriptions and posting limits

Status: **14 Dec 2026. Limits and the launch promo are implemented (section 0) with the tier
table's numbers (section 3). Prices are decided (owner, 14 Dec 2026) and paid plans run through
Stripe as merchant of record, sandbox only (section 7). The Apple apps show the plan read-only
until Apple payments are decided ([apple-payments.md](../reports/apple-payments.md)).** Posting stays free for
every signed-up account; guests cannot post; the tiers decide limits only. Prices were checked
on 2026-11-28 (sources at the end). USD amounts are converted at an assumed $1 = €0.86. Amounts
are excl. VAT unless they say otherwise.

## 0. What is implemented

| Part | Where |
| --- | --- |
| Tiers `free`, `plus`, `pro`, `max` from `accounts.plan` (`basic` = Plus, `creator` = Pro, anything else Free) | `limits.rs` `Plan` |
| Quotas per tier, monthly (UTC calendar month) and daily (UTC day): public posts, public photo units (photo 1; videos 0 since 29 Nov 2026), Met + close posts, private media items, **videos** (public and private, own allowance), video minutes, upload bytes | `limits.rs` `Quotas`, `quota.rs` |
| Counting: a `quota_usage` row per account, quota and period, charged in the post's or upload's transaction after the account row is locked; a refused or failed request counts nothing; deleting a post gives nothing back | migration `0020_quotas.sql`, `social.rs` `post_usage`, `media.rs`, `chat.rs` (chat attachments) |
| `GET /me/quota`: plan in force, own plan, `promo_until`, `enforced`, units, and per quota `{month, day}` each `{limit, used, left, resets_at}` (null = no cap); guests get 403 `account_required` | `quota.rs` |
| Errors: 429 `quota_public_posts`, `quota_public_media`, `quota_private_posts`, `quota_private_media`, `quota_videos`, `quota_video_minutes`, `quota_upload_bytes` with `Retry-After` and `{plan, period, limit, left, resets_at}` next to `detail` | `quota.rs` `charge` |
| Launch promo: the first 100 email-verified signups (signup and guest upgrade; guests excluded) get Plus for 30 days, then fall back to their own plan (Free). Stored: `promo_grants(account_id, granted_at, expires_at)` and one atomic counter `promo_counters('launch')` (`UPDATE … WHERE granted < slots`, never decremented). Nothing else (no email, no device key) | `quota.rs` `grant_launch_promo`, `api.rs`, `anonymous.rs` |
| Short-window abuse limits stay on top: posts 10/min, 120/h, 500/day | `limits.rs` `account.posts` |
| Paid plans through Stripe (sandbox): catalog setup, Checkout, the Customer Portal, signed idempotent webhooks that set `accounts.plan`, quota months on the billing anchor, the promo's Plus offer, read-only Apple page | section 7; `billing/`, migration `0120_billing.sql` |
| Client core `post_quota()`; web-core and Apple C ABI op `post_quota`; `post` takes `video_minutes` | `socialhub-client-core`, `socialhub-web-core` |
| Web composer: no always-visible counter (owner decision, 29 Nov 2026); a gentle note only when 2 or fewer posts are left for the audience ("2 public posts left today. More tomorrow."), and the friendly limit-reached notes with the reset time (Post waits; another audience still works); demo mode derives a Free-plan quota from this browser's posts | `frontend/src/lib/post-quota.ts`, `PostComposer.tsx` |
| Apple composer: the same line, notes and demo quota | `PostQuota.swift`, `PostComposer.swift`, `PostComposerModel.swift` |

What the server can and cannot see: a public post's media are known from its plaintext manifest
(photo or video). A Met or close-friends post is encrypted, so its **item count** and the
**video minutes** of any post are the client's declaration (`usage` in `POST /posts`), clamped to
what the post's media references allow (at most 3 minutes per video, at least 1 per public video;
without a declaration a private post counts one item per object reference). Upload bytes are
always counted by the server. Not implemented yet: the storage cap, Apple in-app purchase, a per-email or
per-device promo limit (only the account is stored, as decided; the never-decremented counter
keeps the total at 100).

### Configuration (`SOCIALHUB_LIMITS` JSON)

Partial overrides keep every other number; `null` means no cap for that period.

```json
{
  "quotas": {
    "enabled": true,
    "photo_units": 1,
    "video_units": 0,
    "free": {
      "public_posts":  {"month": 100, "day": 10},
      "public_media":  {"month": 20,  "day": 5},
      "private_posts": {"month": 300, "day": null},
      "private_media": {"month": 150, "day": 30},
      "videos":        {"month": 2,   "day": 1},
      "video_minutes": {"month": 10,  "day": null},
      "upload_bytes":  {"month": 1073741824, "day": null}
    },
    "plus": {"public_posts": {"month": 300, "day": 20}},
    "pro": {},
    "max": {}
  },
  "promo": {"slots": 100, "days": 30, "plan": "plus"}
}
```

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

- **Media unit**: one public photo = 1 unit. Private media are counted separately as **items**:
  1 per photo or video.
- **Videos** (owner decision, 29 Nov 2026, after "a video can't be added: 5 of 5"): every video,
  public or private, counts against its own allowance and no longer takes photo units. Before,
  a public video was 5 units, so a single photo earlier in the day blocked any video on Free.
  The client core declares a private post's video count (its media types are encrypted); the
  server clamps it to the post's items and counts at least one when video minutes are declared.
- **Text**: 2,200 characters per post (owner decision, 29 Nov 2026; Instagram's caption
  limit). The server refuses longer public text (`invalid_public_body`); the core refuses longer
  text for every post before it is encrypted (`post_text_too_long`). The composer counts from
  2,000 and blocks Post above the limit.
- **Video minutes** count public and private video, rounded up per video. The current 3-minute
  limit per video stays.
- **Upload size** is the total of all uploaded variants (ciphertext size) per calendar month.
- **Storage cap** is everything the account currently stores: post media, profile images and
  chat attachments. Deleting a post frees its space.
- Months follow the subscription's billing period (Free: calendar month, UTC). Daily caps
  reset at 00:00 UTC. Implemented (section 7 "Billing months"): with an entitled subscription
  a quota month runs from one monthly anniversary of its billing anchor to the next (yearly
  plans too; the 31st becomes the last day of shorter months, as Stripe bills).
- The abuse limits in `limits.rs` stay as hard upper bounds for every tier: posts 10/min,
  120/h, 500/day; reports 5/min, 30/h, 100/day. Profile image checks: 10 per day on every tier.
- Replies count as posts of their audience. Text-only private posts are effectively unlimited:
  the cap only stops scripted floods.

## 3. Tiers (limits implemented; prices decided 14 Dec 2026)

**Owner decision, 14 Dec 2026:** Free €0, Plus €2, Pro €5, Max €10 a month, gross (VAT
included), with the limits below. Posting stays free on every tier; the tiers only set limits.
**Yearly plans** for each paid tier: two months free, **Plus €20, Pro €50, Max €100 a year**
(the default in `SOCIALHUB_BILLING`; to be confirmed by Marco).

Gross prices include VAT. The margin uses German 19 % VAT and Stripe Managed Payments (Stripe as
merchant of record: 3.5 % of the gross amount) on top of standard EEA cards (1.5 % + €0.25) and
Stripe Billing (0.7 %). "Cost at full use" assumes every limit is used, the storage
cap is full and media are viewed as above, and it includes the fixed share.

| | **Free** | **Plus €2** | **Pro €5** | **Max €10** |
| --- | --- | --- | --- | --- |
| Public posts / month (per day) | 100 (10) | 300 (20) | 1,000 (50) | 2,000 (100) |
| Public media units / month (per day) | 20 (5) | 50 (10) | 120 (25) | 250 (50) |
| Met + close-friends posts / month | 300 | 1,000 | 3,000 | 6,000 |
| Private media items / month (per day) | 150 (30) | 600 (60) | 2,000 (150) | 5,000 (300) |
| Videos / month (per day), PROPOSED 29 Nov 2026 | 2 (1) | 5 (2) | 15 (3) | 40 (5) |
| Video minutes / month | 10 | 30 | 120 | 300 |
| Upload size / month | 1 GB | 5 GB | 20 GB | 50 GB |
| Storage cap | 5 GB | 25 GB | 75 GB | 200 GB |
| Net after VAT | €0 | €1.68 | €4.20 | €8.40 |
| Stripe fees (Managed Payments + card + Billing) | – | €0.36 | €0.54 | €0.82 |
| **Net revenue** | €0 | **€1.32** | **€3.66** | **€7.58** |
| Moderation at full use | €0.30 | €0.75 | €1.83 | €3.80 |
| Storage at cap | €0.07 | €0.33 | €0.98 | €2.60 |
| Bandwidth + fixed share | €0.06 | €0.10 | €0.15 | €0.30 |
| **Cost at full use** | **€0.43** | **€1.18** | **€2.96** | **€6.70** |
| **Margin at full use** | **−€0.43** | **+€0.14 (11 %)** | **+€0.70 (19 %)** | **+€0.88 (12 %)** |
| Margin, typical use (€0.22) | −€0.22 | +€1.10 | +€3.44 | +€7.36 |

Yearly (two months free): Plus €20 nets ≈ €15.42 a year after VAT and fees (≈ €1.29 a month),
Pro €50 ≈ €38.84 (≈ €3.24), Max €100 ≈ €78.03 (≈ €6.50); the €0.25 card fee is paid once a year.

**Videos with their own allowance (PROPOSED, needs the owner's confirmation).** A public video
costs ≈ €0.066 to check (Sightengine, 5 images). Counted on top of the photo units, a month of
public videos at the cap adds ≈ €0.13 (Free), €0.33 (Plus), €0.99 (Pro) and €2.64 (Max), so
the cost at full use becomes ≈ €0.56 / €1.51 / €3.95 / €9.34 and the full-use margin of Plus,
Pro and Max turns slightly negative (−€0.12 / −€0.11 / −€1.41). Typical use stays profitable
(a typical month has one public video). Options if full use matters: fewer public videos per
month, or checking a video's poster and one keyframe only (§5, 30 → 15 ops per video).

Notes:

- **Free** is capped so that the worst case stays below €0.50 per account and month. 1,000
  heavy free accounts cost Marco at most ≈ €430/month; 1,000 typical ones cost ≈ €220. Guests
  (no email) cannot post publicly and keep their existing lower limits.
- **€2 is fee-heavy**: the €0.25 fixed fee plus percentages take 17 % of net. Proposed fixes, in
  order: an **annual plan at €20/year** (fees ≈ €0.69 a year instead of €3.53, net ≈ €16.12,
  equal to €1.34/month); SEPA Direct Debit is a flat €0.35 and therefore worse for €2. Premium
  or non-EEA cards (2.8–3.15 % + €0.25) cut the €2 margin to ≈ €0.18 at full use.
- **VAT** (decided 14 Dec 2026): Stripe is the merchant of record ("Managed payments"), so Stripe
  sells to the customer, charges and remits VAT in every country, and handles fraud and
  disputes. No separate Stripe Tax and no invoicing product. The buyer's VAT rate (17–27 % in
  the EU) shifts net by up to ±€0.10 on €2; the table uses 19 %.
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

## 5. Launch promo (implemented, see section 0)

- The **first 100 accounts** (email-verified signups, guests and staff excluded) get the
  **Plus (€2) tier free for their first month**: 30 days from verification.
- Afterwards they fall back to **Free**. Implemented (14 Dec 2026): when the 30 days end, Settings
  → Plan offers Plus at the normal price ("Your launch gift has ended. Keep Plus for €2 a month.
  Nothing is charged unless you choose it."). No card was ever taken, so nothing renews by
  itself; choosing the offer opens a normal Checkout.
- After the fall-back, media above the Free limits stay readable. Only new uploads are blocked
  until the account is back under the Free cap or pays.
- Implemented (owner decision 28 Nov 2026: no extra personal data): `promo_grants` keeps only
  the account id, the grant time and the expiry, granted in the signup transaction with an
  atomic counter (`UPDATE … WHERE granted < 100`). There is no per-email or per-device check;
  the counter is never decremented, so deleting and re-registering cannot raise the total above
  100. "Staff excluded" is not implemented (no staff flag exists). The composer shows "Plus until
  <date>, a launch gift."
- Cost to Marco: at most 100 × €1.18 ≈ **€118** at full use; ≈ €22 for typical use.

## 6. Open questions for Marco

1. ~~Tier names and prices~~ decided 14 Dec 2026 (Free / Plus €2 / Pro €5 / Max €10).
2. Free tier budget: is a worst case of ≈ €0.43 per account and month acceptable?
3. **Yearly prices**: confirm two months free (Plus €20, Pro €50, Max €100 a year).
   ~~Merchant of record~~ decided: Stripe Managed Payments.
4. ~~VAT status~~ handled by Stripe as merchant of record.
5. Should private media count against tiers at all, beyond storage? It costs only storage.
6. **Apple payments**: In-App Purchase with the Small Business Program (recommended), or keep
   the apps read-only ([apple-payments.md](../reports/apple-payments.md)).

## 7. Payments (Stripe, implemented 14 Dec 2026, sandbox only)

Owner decisions (14 Dec 2026): Stripe is the **merchant of record** ("Managed payments" chosen in
the dashboard of the Stripe account "SocialHub" under Marco's personal organization, separate
from OpenMates). Stripe handles VAT, fraud and disputes; no Stripe Tax, no invoicing product. EUR
is the base currency; Stripe's Adaptive Pricing (always on with Managed Payments) shows local
currencies in Checkout. Staging only, with sandbox keys: the server refuses live keys
(`sk_live_…`, `pk_live_…`, `rk_live_…`) and live-mode events.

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

Prices come from `SOCIALHUB_BILLING` (`{"prices":{"plus":{"month":200,"year":2000},…},
"currency":"eur","tax_code":"txcd_10103000","managed_payments":true}`), API version
`2026-04-22.dahlia` on every request.

### Routes

| Route | What it does |
| --- | --- |
| `GET /billing/plans` | Every tier's gross prices and limits, `available` (keys configured) |
| `GET /me/billing` | Plan in force, own plan, promo end, the deciding subscription (`status`, `interval`, `current_period_end`, `cancel_at_period_end`, `payment_failed`), `quota_month_ends_at`, `manage`, the promo `offer`, and the catalog. Guests: 403 |
| `POST /billing/checkout {plan, interval}` | No entitled subscription: a Checkout Session (`mode=subscription`, `managed_payments[enabled]=true`, `client_reference_id` and `subscription_data.metadata.account_id` = account, the known customer if any; no email). With one: the portal's `subscription_update_confirm` page for the new price (Stripe shows the proration; nothing changes until its webhook). 409 `already_subscribed`, 409 `payment_overdue` (pay the open invoice in the portal first) |
| `GET /billing/checkout/{cs_…}` | The return from Checkout: reads the session and its subscription from Stripe and applies it at once (only for the account that started it), so the plan shows before the webhook |
| `POST /billing/portal` | A Customer Portal session (payment method, invoices, change, cancel); 409 `no_subscription` |
| `POST /billing/webhook` | Stripe's events, see below |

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

- **Plan**: the highest plan of a subscription that is `active`, `trialing` or `past_due` (grace
  while Stripe retries the renewal); otherwise Free. `accounts.plan` is set from it.
- **Order**: each row keeps the newest applied event's `created`; older events are skipped, so
  out-of-order delivery cannot roll the state back. The account is found by the row, the
  subscription's `metadata.account_id`, or the customer, so a subscription event that arrives
  before Checkout's still lands.
- **Erased accounts**: deleting an account queues its live subscriptions in
  `billing_cancellations`; the worker cancels them at Stripe (retries with backoff). A late
  event for an erased account queues the cancellation instead of applying. Stripe keeps its own
  records as merchant of record.

### Billing months

With an entitled subscription, quota months (`quota_usage` `m` rows) start at the monthly
anniversary of the subscription's billing anchor, for yearly plans too; `GET /me/quota`'s
`resets_at` and `/me/billing`'s `quota_month_ends_at` show the end. Free and the launch promo
keep UTC calendar months. Subscribing starts a fresh quota month; a downgrade or cancellation
keeps the usage counted so far in the running month (on the calendar month again once the
subscription has ended).

### Clients

- **Web** (Settings → Plan, `PlansSettings.tsx`): the current plan and its status line, the
  promo offer, a monthly/yearly toggle ("2 months free"), the four tiers with gross prices and
  limits, Choose/Switch buttons (Checkout or the confirm page), Manage subscription (portal),
  "See what's left this month" (`post_quota`), and the notes "Posting is free on every plan" and
  "Prices include VAT; Stripe sells the subscription as the merchant of record". The return from
  Stripe opens the page (`?settings=plan`) and confirms the result.
- **Apple** (`PlansView.swift`): the same page **read-only**: plan, status line, tier limits and
  what is left; no prices, toggle, offer or buttons, and nothing pointing to the web (Apple
  guideline 3.1.3; see the report). The core refuses `billing_checkout`, `billing_portal` and
  `billing_return` outside the web build.
- Core ops: `billing_status`, `billing_checkout {plan, interval}`, `billing_portal`,
  `billing_return {session}`.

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

### Setup on staging (Marco)

1. Stripe dashboard, **sandbox** of the "SocialHub" account → Developers → API keys: the secret
   key (`sk_test_…`) and the publishable key (`pk_test_…`).
2. Developers → Webhooks → Add endpoint: `https://socialhub-api.glowingkitty.com/api/billing/webhook`,
   API version `2026-04-22.dahlia`, events `checkout.session.completed`,
   `checkout.session.async_payment_succeeded`, `customer.subscription.created`,
   `customer.subscription.updated`, `customer.subscription.deleted`,
   `customer.subscription.paused`, `invoice.paid`, `invoice.payment_failed`; copy its signing
   secret (`whsec_…`).
3. Vault KV `socialhub/staging`: `stripe_secret_key`, `stripe_publishable_key`,
   `stripe_webhook_secret`. Then a staging deploy and `scripts/staging.sh … billing-setup`.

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
