# Live Stripe payments on production (socialhub-1)

Spec: [subscriptions.md section 7](../specs/subscriptions.md#7-payments-stripe-on-the-web-apple-in-the-apps).
Production runs Stripe in **live mode** (fixed in `infra/hetzner/compose.yaml`); payments stay
**off** until Marco runs `app-secret billing on`. With the switch off the app behaves as without
keys: plans are shown, nothing can be bought.

Everything below is done by Marco. Secrets are typed only into `app-secret` on socialhub-1 (hidden
input). Never paste them into a chat, Discord, a voice message, a file or a screenshot.

## 1. Stripe dashboard (the SocialHub account, not the onesie shop's)

Account: **SocialHub** live account `acct_1UmYg12MGhEfCh7H`, under Marco's personal organization.
**Not** the "glowingkitty" account (the onesie shop). Check the account name at the top left
before every step, with "Test mode" / "Sandbox" **off**.

Create the restricted key: Developers → API keys → Create restricted key → "Building your own
integration". Name: `socialhub-1 server`. Set exactly these, everything else **None**:

| Dashboard resource | Permission | API identifier | Why |
| --- | --- | --- | --- |
| Products | Write | `product_write` | `billing-setup` creates and updates SocialHub Plus / Pro / Max |
| Prices | Write | `plan_write` | the six prices, found by lookup key |
| Customer portal | Write | `customer_portal_write` | portal configuration and portal sessions (manage, change plan) |
| Checkout Sessions | Write | `checkout_session_write` | subscribe; read the session on return; the setup check's expire |
| Subscriptions | Write | `subscription_write` | read subscriptions; cancel the ones of deleted accounts or refunds |
| Customers | Write | `customer_write` | Checkout makes and reuses the customer |
| Invoices | Read | `invoice_read` | find the subscription of a refunded payment (invoice payments) |
| Events | Read | `event_read` | reconcile missed webhooks |
| Webhook Endpoints | Write | `webhook_write` | `billing-setup` creates the endpoint (and adds missing events) |

Optional but recommended: in the key's settings, limit it to socialhub-1's IP addresses (IPv4 and
IPv6). Stripe shows the key once: keep the page open and go to step 2. Nothing else is needed from
the dashboard: the publishable key is not used, and the webhook secret is created and stored by
the script.

## 2. On socialhub-1 (as `shadmin`)

```sh
app-secret set SOCIALHUB_STRIPE_SECRET_KEY     # paste the rk_live_ key twice (hidden)
app-secret billing-setup                       # dry run: what would be created
app-secret billing-setup --apply               # products, prices, portal, webhook endpoint
app-secret billing-setup --apply --check-checkout   # again: changes nothing, checks Checkout
app-secret billing status
```

- `set` refuses a test key, the full `sk_live_` key and a key Stripe rejects, before anything
  changes; then it restarts the server and worker and rolls back if the health check fails. The
  value goes only into `/etc/socialhub/local.env` (root, mode 600), never into shell history,
  a process list, a log or Vault.
- `billing-setup` runs the server image on the VM with the VM's key and prints **only ids and
  changes**: products `socialhub_plus|pro|max` ("SocialHub Plus" …, tax code `txcd_10103000`, no
  description), prices EUR 3 / 5 / 10 a month and 30 / 50 / 100 a year (VAT included, lookup
  keys `socialhub_<plan>_<month|year>`), the Customer Portal configuration, and the webhook
  endpoint `https://<api host>/api/billing/webhook` with the events the server handles. The new
  endpoint's signing secret goes straight into `local.env` (not shown). Running it again changes
  nothing.
- `--check-checkout` creates one Checkout Session with Managed Payments and expires it at once.
  Nobody pays and nothing is charged. `"checkout_check": {"ok": true}` means Stripe accepts
  Checkout with Managed Payments; `ok: false` shows Stripe's error code only. Until that passes,
  a real Checkout answers "billing unavailable" cleanly.

## 3. Finish Managed Payments in the dashboard

Managed Payments' setup stops at "Create product" until a product exists. After step 2 the three
products exist: finish that setup in the dashboard, then run
`app-secret billing-setup --apply --check-checkout` again.

## 4. Switching live payments on (needs Marco's yes)

```sh
app-secret billing on      # asks for YES; rolls back unless the server reports payments available
app-secret billing off     # back to the app as today, at once
```

## Failure and rotation

- Roll the key in the dashboard, then `app-secret set SOCIALHUB_STRIPE_SECRET_KEY` with the new one.
- A lost webhook secret: delete the endpoint in the dashboard, `app-secret unset
  SOCIALHUB_STRIPE_WEBHOOK_SECRET`, then `app-secret billing-setup --apply`.
- Missed webhooks need nothing: the worker reads Stripe's event list every 15 minutes.
- `local.env` is not in any backup. After rebuilding the VM, repeat step 2 with a new key.

## Apple In-App Purchase (the apps)

The iOS, iPadOS and macOS apps sell the same plans through Apple only (App Store rules; no link to
Stripe in the apps). App code and server verification are ready. App Store Connect has, as of
23 Dec 2026 (`apple/scripts/asc-iap-status.swift`, read only): **no subscription group, no
subscriptions, no server notification URLs**. Missing, all for Marco:

1. Business: done. The Paid Apps agreement is active (23 Nov 2026 to 3 Jul 2027), with the bank
   account and tax forms. Small Business Program enrolment submitted 23 Dec 2026; until Apple
   confirms it, the EU commission is 26 %, not 15 %.
2. Subscription group "SocialHub plans" with six auto-renewable subscriptions
   `dev.socialhub.app.{plus,pro,max}.{month,year}`, levels Max 1, Pro 2, Plus 3, prices
   €2.99 / €4.99 / €9.99 a month and €29.99 / €49.99 / €99.99 a year, a display name and
   description in each language, and a review screenshot each.
3. App Store Server Notifications V2: production URL `https://<api host>/api/billing/apple/notifications`
   (and the sandbox URL to staging).
4. An In-App Purchase key (Users and Access → Integrations → In-App Purchase) for the server
   (`SOCIALHUB_APPLE_IAP_KEY_ID`, `_ISSUER_ID`, `_PRIVATE_KEY` as base64 of the `.p8`, via
   `app-secret set`).
5. A sandbox tester, then one sandbox purchase from TestFlight (no real charge).

Environments (owner rule, 23 Dec 2026: "definitely no test purchases"): production
(`SOCIALHUB_APPLE_ENVIRONMENT=Production`, fixed in the compose file) takes only real purchases.
Which one a purchase is comes from the environment inside Apple's signed transaction; a sandbox
(TestFlight) purchase is refused (`403 sandbox_purchase_refused`) and unlocks nothing. The only
exception is the server-side list `SOCIALHUB_BILLING` `apple.sandbox_accounts` (account ids),
empty; adding anyone, Apple's review account included, needs Marco's explicit yes. For now the
apps sell nothing (purchases off per platform, a separate app change); plans are sold on the web.
