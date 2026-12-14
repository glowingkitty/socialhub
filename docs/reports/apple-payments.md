# Selling SocialHub plans in the Apple apps: options and costs

Status: **decided 14 Dec 2026 (owner): the iOS, iPadOS and macOS apps sell the plans through
Apple In-App Purchase (StoreKit 2, one subscription group); the web keeps Stripe.** Reason: under
the EU terms since 1 Oct 2026 an IAP auto-renewal costs 15 % (Small Business Program, and every
renewal after a subscriber's first year), a link-out also 15 % and alternative processing 20 %,
so a link-out saves nothing. Implementation: docs/specs/subscriptions.md section 7 "Apple In-App
Purchase"; setup steps: docs/handovers/2026-12-14-payments-setup.md. One subscription per
person: a web subscriber sees "Manage on the web" in the app (no purchase offered), an App Store
subscriber sees "Manage in the App Store" on the web. The research below (accessed 2026-12-14)
stays as the background; prices are now €2.99 / €4.99 / €9.99 a month and €29.99 / €49.99 /
€99.99 a year in the apps (web: €3 / €5 / €10, €30 / €50 / €100). ⚠ marks points that need
confirmation.

## Recommendation

**StoreKit In-App Purchase with the App Store Small Business Program (15 %), next to Stripe on
the web.**

1. Enrol in the Small Business Program now (free; the reduced rate starts about 15 days after the
   end of the fiscal month in which Apple approves it).
2. Sell Plus, Pro and Max, monthly and yearly, as auto-renewing IAP subscriptions in one
   subscription group, with Apple's generated local prices. Apple is the seller for those (it
   collects VAT), and the server learns about them from App Store Server Notifications v2 and
   sets `accounts.plan` exactly as the Stripe webhooks do (same plans, one subscription table with
   a `provider` column; a person has either a web or an Apple subscription).
3. This satisfies guideline 3.1.1 and 3.1.3(b) (multiplatform services may unlock what was bought
   on the web only if the same items are also offered as IAP), so the read-only page can stay
   for people who subscribed on the web, without review risk.
4. Do **not** opt into the EU alternative terms or link-outs: they cost more than SBP IAP once
   Stripe's fees are added, and an opt-in binds for 12 months.
5. Optional later, US storefront only: a "Subscribe on the web" button next to IAP (0 %
   commission today, see below), built so it can be switched off if a fee comes back.

Why: at €2 the fixed €0.25 card fee makes Stripe more expensive than Apple's 15 %; at €5 they are
level; only at €10 does Stripe keep slightly more. IAP also removes the review risk of a
subscription service that is not offered as IAP.

## Costs per month (first year, German buyer, prices incl. 19 % VAT)

Apple's commission is on the price net of VAT. Stripe Managed Payments: 3.5 % (on the gross
amount) + EEA card 1.5 % + €0.25 + Billing 0.7 % ≈ 5.7 % + €0.25 (⚠ whether Billing's 0.7 %
applies on top of Managed Payments).

| What you keep | Plus €2 | Pro €5 | Max €10 | Notes |
| --- | --- | --- | --- | --- |
| Net after VAT (reference) | 1.68 | 4.20 | 8.40 | |
| IAP standard, 30 % (non-EU storefronts) | 1.18 | 2.94 | 5.88 | 15 % from a subscriber's second year |
| IAP EU storefronts, 26 % (since 1 Oct 2026) | 1.24 | 3.11 | 6.22 | 15 % after year one |
| **IAP + Small Business Program, 15 %** | **1.43** | **3.57** | **7.14** | Apple handles VAT, refunds, billing. ⚠ maybe 10 % after year one |
| EU link-out, 15 % + Stripe | 1.07 | 3.04 | 6.32 | only sales within 7 days of the tap |
| EU link-out, SBP 10 % + Stripe | 1.15 | 3.25 | 6.74 | |
| US link-out, 0 % Apple + Stripe | 1.32 | 3.67 | 7.58 | a fee of ≈ 5–15 % may return in 2027 |
| Web only (no purchase in the app), Stripe | 1.32 | 3.67 | 7.58 | 3.1.3(b) review risk without IAP |

Yearly plans dilute Stripe's €0.25: Plus yearly at €20 keeps ≈ €15.41 on Stripe against ≈ €14.29
with SBP IAP.

## The options in detail

### 1. StoreKit In-App Purchase

- Standard commission 30 %, 15 % for auto-renewing subscriptions after a subscriber's first paid
  year.
- **Small Business Program**: 15 % from day one for developers with ≤ USD 1M proceeds in the
  previous calendar year (new developers qualify). Apply as Account Holder after accepting the
  Paid Apps agreement. [Apple: Small Business Program](https://developer.apple.com/app-store/small-business-program/)
- Pricing: 800 price points (+100 on request); a base-country price generates 174 storefronts in
  43 currencies. [Apple: set a price](https://developer.apple.com/help/app-store-connect/manage-app-pricing/set-a-price/)
- VAT: Apple Distribution International is the commissionaire and remits consumer VAT.
  [Apple: understanding taxes](https://developer.apple.com/help/app-store-connect/making-payments-to-apple/understanding-taxes)

### 2. EU (DMA) terms since 1 Oct 2026

Apple's unified EU terms (Attachment 14 of the developer agreement) replaced the 2025 model and
dropped the initial acquisition fee and store-services tiers.
[Apple newsroom, Aug 2026](https://www.apple.com/newsroom/2026/08/apple-announces-changes-for-apps-in-the-european-union/),
[DMA and apps in the EU](https://developer.apple.com/support/dma-and-apps-in-the-eu/)

| Path (App Store app, EU storefronts) | Standard | Reduced (SBP; subscriptions after year one) |
| --- | --- | --- |
| Apple IAP | 26 % | 15 % |
| Alternative payment in the app (own PSP) | 20 % | 10 % |
| Link-out to the web (sales within 7 days of the tap) | 15 % | 10 % |
| Distribution outside the App Store (CTC) | 5 % | – |

Paths can be combined with IAP; a choice binds for 12 months; alternative payments need monthly
transaction reports to Apple (⚠ how that works with Stripe as merchant of record), and link-outs
are not allowed in Kids apps or for under-13s. ⚠ Whether the EU rates apply to the VAT-inclusive
price.

### 3. United States

Since the April 2025 contempt order in *Epic v. Apple*, US storefront apps may show buttons and
links to web purchases without commission (guidelines 3.1.1(a), 3.1.3(a)). The Ninth Circuit
(Dec 2025) allowed a cost-based fee in principle; Apple proposed 15 % / 10 % / 5 % for SBP
members (Aug 2026), and the Supreme Court hears Apple's appeal on 11 Jan 2027. Plan for a fee of
roughly 5–15 % returning in 2027. [App Review Guidelines](https://developer.apple.com/app-store/review/guidelines/),
[MacRumors, Dec 2025](https://www.macrumors.com/2025/12/11/apple-app-store-fees-external-payment-links/),
[MacRumors, Apr 2026](https://www.macrumors.com/2026/04/29/epic-games-wins-reversal-app-store-fee-battle/)

### 4. Other countries

- Japan (MSCA, from Dec 2025): IAP 26 % (15 % SBP), link-out 15 % (10 % SBP).
  [Apple, Dec 2025](https://www.apple.com/newsroom/2025/12/apple-announces-changes-to-ios-in-japan/)
- South Korea: in-app third-party payment at 26 % of the VAT-inclusive price; no link-out.
  [Apple: KR entitlement](https://developer.apple.com/support/storekit-external-entitlement-kr/)
- Netherlands: dating apps only. Reader apps (External Link Account Entitlement): magazines,
  books, music and video only; a social network does not qualify.
  [Apple: reader apps](https://developer.apple.com/support/reader-apps/)

### 5. What the guidelines allow while nothing is sold in the app

- 3.1.3(b) Multiplatform Services: an app may unlock subscriptions bought on the web "provided
  those items are also available as in-app purchases within the app". Without IAP there is a
  real (if inconsistently enforced) rejection risk.
- Outside the US, the app may not encourage buying elsewhere: no price, link or "subscribe on the
  web" text. Telling people about the web price outside the app (email, website) is allowed.
- 3.1.3(f) free companion apps without IAP are limited to VoIP, cloud storage, email and web
  hosting; arguing that upload quotas are "cloud storage" is weak.

That is why the read-only page shows only the plan in force, its status and every tier's limits.

### 6. macOS

The Mac App Store follows the same rules (⚠ how the EU terms apply to the Mac). A Developer ID
build distributed outside the Mac App Store may use Stripe Checkout with no Apple commission and
no App Review, at the cost of its own update channel.
[Apple: macOS distribution](https://developer.apple.com/macos/distribution/)

## Open decisions for Marco

1. IAP with the Small Business Program (recommended), or keep the apps read-only for now.
2. If IAP: the same three tiers and two intervals at Apple's nearest price points (€1.99 /
   €4.99 / €9.99 and €19.99 / €49.99 / €99.99) or the exact web prices where a point exists.
3. Later, US only: a web-purchase button next to IAP.
