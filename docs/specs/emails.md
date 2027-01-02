# Emails

Every email the server sends comes from one layout: `crates/socialhub-server/src/email/`.
Design approved by the owner on 24 Dec 2026.

- `brand.rs`: colours, font, logo, links. The product name is `SOCIALHUB_PRODUCT_NAME`, the sender
  `SOCIALHUB_SMTP_FROM`; the logo is the name's first letter. A rename changes every email.
- `mod.rs`: the blocks (text, code, one button, small line, commands), the HTML and plain-text
  versions made from them, and `deliver`, the only place that sends.
- `optional.rs`: emails people can turn off, the signed links and their pages.
- `samples.rs`: one example of each email. Words: `messages/<lang>/email.json`.

## Rules

- Few words, one action, German and English. Always HTML and plain text.
- Nothing is loaded from a server: no pictures, pixels or web fonts. The font is inside the email;
  mail apps that ignore it use the system font.
- No contact names, no message or post content, no location or IP address.
- No private name, no city and no reply address. The footer has a short note and "Imprint · Privacy".
- A code is shown in two groups and copies as six digits. The plain text starts with
  "Your login code: 482916".
- Text colours have a contrast of at least 4.5:1 (tested), text is at least 13 px.

## All emails

| Email | To | Sent from | Group |
|---|---|---|---|
| Sign-up code | new person | `api.rs` | necessary |
| Login code, code for an older account | user | `api.rs` (`login.rs`) | necessary |
| Recovery code | user | `api.rs` (`login.rs`) | necessary |
| Security code | user | `account_security.rs` | necessary |
| Account deletion code | user | `privacy.rs` | necessary |
| You already have an account | user | `api.rs` | necessary |
| Security alerts (12 kinds: new device, access released, password, passkeys, backup codes, recovery key, login protection) | user | `account_security.rs` | necessary |
| Account deleted | user | `privacy.rs` | necessary |
| Post hidden, comment hidden (with the strike and what it means) | author | `strikes.rs` | necessary |
| Removal request received | sender | `notices.rs` | necessary (DSA Art. 16) |
| Decision on a removal request | sender | `notices.rs` | necessary (DSA Art. 16) |
| New connection request | user | `invite_links.rs` | **optional** |
| Free month ends in 7 days | user | `billing/mod.rs` | **optional**, see below |
| Post waits for review, priority report, removal request, suspension, known-material match, beta media digest, check provider down or back, push problems | admin | `moderation_flow.rs`, `reports.rs`, `notices.rs`, `strikes.rs`, `csam.rs`, `beta_csam.rs`, `provider_health.rs`, `apns.rs` | operator |

Not sent by us: receipts, invoices and plan changes (Stripe, the seller of record, or Apple send
them), news, offers, chat or post notifications (push only), appeal results (shown in the app).

**Doubtful, for the owner:** the free-month reminder names the price of Plus (decided 14 Dec 2026).
A price or "choose a plan" can make it advertising, which needs consent first in Germany (UWG § 7).
Recommendation: leave out `email.promoEndingPrice` and keep the facts (the date, what stays, nothing
is charged). Asked on 26 Dec 2026; until then the price stays. Sent once, and it can be turned off.

A new kind of news or offer email needs its own setting that is **off** until the person turns it on.

## Turning emails off

Optional emails carry "Unsubscribe" and "Email settings" in the footer and the headers
`List-Unsubscribe` and `List-Unsubscribe-Post: List-Unsubscribe=One-Click` (RFC 8058).

- `GET /email/unsubscribe/<kind>/<token>` shows a page with one button and changes nothing, so a
  scanner that opens links unsubscribes nobody. `POST` turns the kind off at once; `on=1` turns it
  on again. No login.
- `GET|POST /email/settings/<token>`: every optional email with a switch.
- Kinds: `connection-requests`, `plan-reminders`; stored in `email_settings` (also
  `GET|PUT /settings/email`).
- The token is an HMAC of the account with the server's identifier key. It names no account; the
  database keeps its SHA-256 only (`link_hash`). It can change these switches and nothing else.
- The links lead straight to the server (`SOCIALHUB_EMAIL_LINKS_URL`, in production the API's own
  address), so the token doesn't pass through the web app's host. Without a valid address
  the server logs an error at the start and sends no optional email: nobody could unsubscribe.

## Pictures and examples

```sh
e2b-run -- 'SOCIALHUB_EMAIL_RENDER_DIR=$PWD/out/html cargo test -p socialhub-server --lib email:: \
  && cd frontend && node scripts/email-pictures.mjs ../out/html ../out/pictures'
```

`socialhub-server email-samples [--only code-signup]` sends one "[Test]" example of each to the admin
address, never to anyone else.

## Brevo and tracking (owner decision, 25 Dec 2026)

We stay with Brevo and accept its opening pixel. Measured with 36 real test emails on the free plan:

- Brevo adds the pixel and routes every link, also the unsubscribe link, through its own address
  `sendibt3.com`, which forwards to ours. Only its Enterprise plan is documented to switch the pixel off.
- `contactPixelTrackingConsent: false` on every recipient is free and works: opens then appear in
  Brevo's event list without the email address. An IP address is still listed.
- SocialHub never asks Brevo for opens or clicks, has no webhook for them and stores nothing about
  them. Keep it that way.
- Our texts must not promise emails without tracking. The privacy policy needs the owner's approval
  of its new sentences.
