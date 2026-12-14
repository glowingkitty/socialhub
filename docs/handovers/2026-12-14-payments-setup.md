# Payments setup for Marco (14 Dec 2026)

What to create in Stripe and App Store Connect, and how to store the keys. **Never paste a key
into a chat, a voice message, Discord or git.** Type or paste secrets only into the hidden
prompts of `scripts/secrets.sh` in an SSH session on the dev server. Nothing below needs
OpenMates' Stripe account: SocialHub has its own.

Two environments, the same key names:

| Environment | Vault KV path | Who can read it |
| --- | --- | --- |
| Sandbox (staging) | `kv/socialhub/staging` | the staging deploy token on the dev server |
| Production | `kv/socialhub/production` | only the future production VM (policy `socialhub-production`). The dev server gets a **write-only** token: it can store a value but never read one back |

Switching staging to production later is a configuration change: the production VM reads the
same names from its own path.

Key names: `stripe_secret_key`, `stripe_publishable_key`, `stripe_webhook_secret`,
`apple_iap_key_id`, `apple_iap_issuer_id`, `apple_iap_private_key`.

## 1. Stripe (SocialHub account, sandbox first)

1. dashboard.stripe.com → account switcher (top left) → **SocialHub** → **Sandboxes** → open the
   sandbox. Production keys come later from the same account in live mode, never from OpenMates.
2. **Developers → API keys**: copy the **Publishable key** (`pk_test_…`) and reveal the **Secret
   key** (`sk_test_…`).
3. **Developers → Webhooks → Add destination** (Your account, Webhook endpoint):
   - URL `https://socialhub-api.glowingkitty.com/api/billing/webhook`
   - API version `2026-04-22.dahlia`
   - Events: `checkout.session.completed`, `checkout.session.async_payment_succeeded`,
     `customer.subscription.created`, `customer.subscription.updated`,
     `customer.subscription.deleted`, `customer.subscription.paused`, `invoice.paid`,
     `invoice.payment_failed`
   - After saving, reveal the **Signing secret** (`whsec_…`).
4. Settings → Payments → **Managed payments** stays on (already chosen).

## 2. App Store Connect

1. **Business → Agreements**: the **Paid Apps** agreement accepted by the Account Holder, with a
   bank account and the tax forms; its status must be Active (purchases fail before that).
2. **Small Business Program**: developer.apple.com/app-store/small-business-program → Enroll
   (Account Holder). Apple's commission is then 15 % from the first day; without it the app's
   yearly plans miss the cost rule (docs/specs/subscriptions.md section 3).
3. **Apps → SocialHub → Monetization → Subscriptions → Subscription Groups → +**: reference name
   `SocialHub plans`; group display name "SocialHub" (English and German).
4. In that group, six **auto-renewable subscriptions** (Reference name, Product ID, Duration,
   Level, Price with Germany as the base country; Apple fills the other countries):

   | Product ID | Duration | Level | Price |
   | --- | --- | --- | --- |
   | `dev.socialhub.app.max.month` | 1 month | 1 | €9.99 |
   | `dev.socialhub.app.max.year` | 1 year | 1 | €99.99 |
   | `dev.socialhub.app.pro.month` | 1 month | 2 | €4.99 |
   | `dev.socialhub.app.pro.year` | 1 year | 2 | €49.99 |
   | `dev.socialhub.app.plus.month` | 1 month | 3 | €2.99 |
   | `dev.socialhub.app.plus.year` | 1 year | 3 | €29.99 |

   Each needs a display name (Plus, Pro, Max) and a one-line description in English and German,
   and a review screenshot before the first submission (the Billing page in Settings).
5. **Apps → SocialHub → App Information → App Store Server Notifications**: **Sandbox Server
   URL** `https://socialhub-api.glowingkitty.com/api/billing/apple/notifications`, **Version 2**.
   Leave the Production URL empty until the production server exists.
6. **Users and Access → Integrations → In-App Purchase → Generate In-App Purchase Key** (name
   "SocialHub server"): note the **Key ID**, the **Issuer ID** shown at the top of the page, and
   download the `.p8` file (only possible once).
7. **Users and Access → Sandbox → Test Accounts → +**: one sandbox tester with an email address
   that is not a real Apple ID. TestFlight builds buy in the sandbox automatically.

## 3. Store the sandbox keys (dev server, SSH)

```sh
cd ~/projects/socialhub
scripts/secrets.sh set staging stripe_secret_key        # sk_test_…
scripts/secrets.sh set staging stripe_publishable_key   # pk_test_…
scripts/secrets.sh set staging stripe_webhook_secret    # whsec_…
scripts/secrets.sh set staging apple_iap_key_id         # the Key ID, e.g. 2X9R4HXF34
scripts/secrets.sh set staging apple_iap_issuer_id      # the Issuer ID (a UUID)
scripts/secrets.sh set staging apple_iap_private_key    # the .p8 as one base64 line, see below
scripts/secrets.sh check staging stripe_secret_key stripe_publishable_key stripe_webhook_secret \
  apple_iap_key_id apple_iap_issuer_id apple_iap_private_key
```

For the `.p8`: on the Mac run `base64 -i ~/Downloads/SubscriptionKey_XXXXXXXXXX.p8 | pbcopy`, then
paste at the hidden prompt. Each prompt shows nothing while you type or paste. The server
refuses live Stripe keys (`sk_live_…`) on staging.

## 4. Production later (same names, separate path)

Once, to install the production policies and a write-only token on the dev server:

```sh
scripts/issue-staging-secrets-token.sh production
```

Then, with the **live** Stripe keys (Stripe live mode → Developers → API keys; a live webhook to
the production URL) and the same Apple key (or a second In-App Purchase key):

```sh
scripts/secrets.sh set production stripe_secret_key       # sk_live_…
scripts/secrets.sh set production stripe_publishable_key  # pk_live_…
scripts/secrets.sh set production stripe_webhook_secret   # whsec_… of the live endpoint
scripts/secrets.sh set production apple_iap_key_id
scripts/secrets.sh set production apple_iap_issuer_id
scripts/secrets.sh set production apple_iap_private_key
```

The dev server cannot read these back (`list` and `check` are refused for production). The
production VM gets its own token with the `socialhub-production` read policy when it is set up.
Because this Vault runs on the dev server, an administrator holding the unseal share could
still read it. If that matters, store the live keys only in the production VM's own Vault with
the same commands when that VM exists.

## 5. After storing the sandbox keys

Tell the chat "keys are in" (no values). It then deploys staging, runs
`scripts/staging.sh ~/.config/socialhub-staging/staging.env billing-setup` (creates the Stripe products,
prices and portal), and runs the end-to-end tests with Stripe's test cards.
