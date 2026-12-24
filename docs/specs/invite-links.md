# Share screen, invite links and connection requests

Owner request: Marco, 30 Nov 2026. Web first, then Apple; parity.

Code: server `crates/socialhub-server/src/invite_links.rs` (+ `connection_codes.rs` scan intro,
`social.rs` request list/accept/re-send), migration `0029_invite_links.sql`; core
`crates/socialhub-client-core/src/invite_links.rs`; ops in `crates/socialhub-web-core/src/lib.rs`
(also used by the Apple bridge). Web: `ShareProfile.tsx`, `RequestCards.tsx`, `InviteSheet.tsx`,
`ConnectionSettings.tsx`, `lib/invite-link.ts`, `lib/accepted-contact.ts`, `lib/demo-requests.ts`,
`static/reminder-sw.js`. Apple: `ShareScreen`, `RequestCardsView`, `InviteSheet`,
`ConnectionSettingsView` (see `apple/README.md`).

## Share screen

- "Scan this code to connect" and the rotating, signed QR code stay. The code is made on the
  device, offline and at once ([offline QR](offline-qr.md)); it carries no username.
- No username under the QR code. The screen shows the **private** photo and **private** name
  (how you introduce yourself), never the public username.
- Signed-in accounts only: a pill button under the QR code, share icon, "Share profile link" (the
  system share sheet on phones, else copy), and a small "Copy profile link" button. Reset is in
  Settings → Privacy and security → Your profile link ([profile links](profile-links.md)). Guests
  and signed-out visitors see only the QR code.
- The screen fits the viewport at every size without scrolling: one centred column whose QR code
  and photo share the height left after the fixed parts (container-height units on web).
- The bottom circle appears only while requests are pending; it reads "N people say you've met"
  and opens People.

## Invite link (replaced 6 Dec 2026)

The personal invite link and its "invited you to connect / Sign up" sheet are gone. The share link
is now the **profile link** (`/u/<id>#c=<code>&f=<fingerprint>`, [profile links](profile-links.md)):
it opens the public profile straight away and anyone with it, guests included, can message at
once. The code is derived like the old token (same domain string), so old `/i/<token>` links open
the same profile. Requests made through the old link before then still show in People ("Through
your invite link") and can be accepted or rejected. Contact invites remain separate from profile links.

## Inviting a saved contact

- On an imported contact’s About tab, the WhatsApp, Signal and SMS icons open the saved
  chat. For an unlinked contact, the same tap also copies a short message with the invite link.
  For a profile that’s already connected, these icons open the chat directly.
- New links use `/i#f=<fingerprint>&a=1&t=<token>`. The random, 256-bit token stays in the fragment
  on the initial web request. The URL and message carry no names, account IDs or phone numbers.
  Older `/i/<token>#f=<fingerprint>&a=1` contact links continue to open.
- The API receives the token hash at creation. Its record contains the inviter, expiry and eventual
  claim. The originating device persists the token and contact association in its encrypted
  journal before sharing. New invites never upload the association. Older encrypted sync records
  remain readable so previously sent links can still be matched.
- A link is single-use and expires after 30 days. Messenger taps for the same contact reuse
  the outstanding link. The contact’s options menu offers **Revoke invite**. Revocation and redemption are serialized
  by the server, so a connection already made survives revocation.
- A guest signs up or signs in. Signed-in recipients see a confirmation with the inviter’s public
  name or username and public picture when available. **Connect** gives consent to tell the
  inviter who joined and exchange connection keys. The shared Rust core verifies
  the inviter's fingerprint before submitting the signed acceptance. Simply opening or cancelling
  leaves the invite usable. A forwarded link can only be claimed by an account that explicitly
  accepts. On sync the originating device links the original saved entry to the claimant’s profile.

## Requests and their introduction

- The requester's private name and private photo travel with the request, sealed (HPKE,
  `grant_wrap`) to the owner's receiving key, with the request id, sender and recipient as
  context, padded to 1 KiB steps (photo ≤ 48 KiB). Before sealing, the requester checks the
  owner identity the server returns against the fingerprint from the link (`verification_failed`
  otherwise). QR scans carry the same introduction.
- The server stores the ciphertext (`connection_requests.intro`), `via` (`link`, `qr` or none)
  and the usual routing metadata. It never sees the name or photo.
- Link and QR requests need no paid plan.
- Rate limits: the requester's own `connection_requests` limit; contact invites per account
  `contact_invites` (10/min, 60/h, 200/day); opening one (`POST /contact-invites/inspect`)
  `lookups.contact_invite_inspects` (10/min, 60/h, 200/day per account, guests also per address);
  QR code inspects `lookups.code_inspects` (30/min, 300/h, 1000/day). See
  [rate limits](rate-limits.md).

## People: "Says you've met"

- At the top of People, above everything else, in the **one request stack** shared with message
  requests ([message requests](message-requests.md#one-request-stack)): one square card at a time
  in the People card style, labelled "Says you've met", with the private name and photo from the
  request (else the generated avatar of their key), "Through your invite link" / "Scanned your
  code", and under the card where and when they say you met ("Met at Mauerpark flea market ·
  2 days ago") when the request carries it.
- Buttons outside the card: left **X** (reject), right a green **check** with "We've met"
  (accept). Both are buttons with accessible names ("Reject Ari", "We've met: accept Ari").
- The card can be dragged: right accepts, left rejects, with a slight tilt (at most 14°) and a
  "We've met" / "Reject" stamp. It stays a card, not a full screen. Focused card: ← rejects,
  → accepts.
- "1 of N" under the card while more requests wait (the others peek out behind it); a "…" menu on
  the card has Report (as their profile) and Block, and right after a reject the stack offers Block
  and Report once more for that person.
- **Accept** runs the same connect as the QR flow (connections both ways, peer cards with the
  private profile key, chat keys and the met audience key), then opens "where you met": the
  contact form, prefilled with their private name and photo.
- **Reject is silent**: the card goes, nothing is sent; the requester keeps seeing "pending"
  (also in their data export) and sending again through a link or a direct request resolves to
  the same request until the owner undoes it. A rejected request can't be accepted until it is
  restored.
- Settings → Privacy and security → **Rejected requests** lists them with Undo; Undo puts the
  request back into People.
- The People tab badge counts pending requests. The earlier slim "N people want to connect" row
  is gone.

## Notifications

- In-app: a banner "Ari says you've met" when a new request arrives (open app).
- Push: web push and an APNs alert. Both name no one: web "New connection request · Someone says
  you've met. Open People to see who it is."; Apple "You have a new connection request".
- Email only when the account has **no native app installed**, meaning no Apple device token
  (VoIP or alert) is registered, and only while Settings → Notifications → **Email
  notifications → New connection requests** is on (default on). Subject: "You have a new
  connection request". The email never contains the requester's name, username or photo. At
  most one request email per hour.

## API

- `POST /connections/{id}/reject`, `POST /connections/{id}/restore` (recipient only).
- `GET|PUT /settings/email {"connection_requests", "message_requests", "plan_reminders"}` → plus `"native_app"`.
- `PUT|DELETE /push/apns-alert {"token","platform","environment"}`.
- Core ops: `connection_reject`, `connection_restore`,
  `connection_requests {rejected?}` (rows carry `intro`, `via`), `email_settings`,
  `email_settings_set`, `alert_token`.

## Tests

- Server: `crates/socialhub-server/tests/invite_links.rs` (reusable, expiry, reset, fingerprint,
  sign-up required, ciphertext only, accept connects like QR, silent reject/undo/re-send, QR
  intro, email only without an Apple device and with the setting on, neutral email).
- Core unit tests in both `invite_links.rs` modules.
- Web: `tests/components/request-cards.spec.ts`, `tests/flows/invite-links.spec.ts` (fit at
  390×664 and up, no username, invite link copy/reset, pending circle, accept → where you met,
  reject → Settings → undo, email setting), `tests/real/invite-links.spec.ts` (four browsers
  against the real server).
- Apple: see `apple/README.md` "Written but unrun".
