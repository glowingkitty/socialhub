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

- "Scan this code to connect" and the rotating, signed QR code stay.
- No username under the QR code. The screen shows the **private** photo and **private** name
  (how you introduce yourself), never the public username.
- Signed-in accounts only: a pill button under the QR code, share icon, "Share invite link" (the
  system share sheet on phones, else copy). A small reset button next to it opens "Reset your
  invite link?". Guests and signed-out visitors see only the QR code.
- The screen fits the viewport at every size without scrolling: one centred column whose QR code
  and photo share the height left after the fixed parts (container-height units on web).
- The bottom circle appears only while requests are pending; it reads "N people say you've met"
  and opens People.

## Invite link

`<web>/i/<token>#f=<fingerprint>&n=<private name>`

- One personal, reusable link per account. It works for **7 days** after it is created; opening
  Share after that makes a new one. **Reset link** replaces it at once; the old one stops working.
- `token` = base64url(SHA-256("socialhub/invite-link/v1" ‖ master key ‖ version)). Every device
  of the account computes the same link; the server stores only SHA-256(token), the version and
  the expiry, and cannot produce the link. Reset stores the next version (the server accepts
  only "current + 1", so two devices cannot both win a race).
- The fragment (never sent to a server) carries the owner's identity fingerprint (the same one
  the QR code carries) and their private name, so the visitor sees who invited them. The private
  profile key is **not** in the link.
- The web app reads the link at startup, keeps it in memory (and this tab's sessionStorage while
  signing up) and replaces the address with People, so it doesn't stay in the address bar or
  history.
- **Only accounts** can send a request through a link. A signed-out visitor or a guest gets "Sign
  up to send them a connection request" (with Log in) and no request; in person they can still
  scan the QR code. After signing up, the same sheet offers to send the request.
- Every request needs the owner's approval.

## Requests and their introduction

- The requester's private name and private photo travel with the request, sealed (HPKE,
  `grant_wrap`) to the owner's receiving key, with the request id, sender and recipient as
  context, padded to 1 KiB steps (photo ≤ 48 KiB). Before sealing, the requester checks the
  owner identity the server returns against the fingerprint from the link (`verification_failed`
  otherwise). QR scans carry the same introduction.
- The server stores the ciphertext (`connection_requests.intro`), `via` (`link`, `qr` or none)
  and the usual routing metadata. It never sees the name or photo.
- Link and QR requests need no paid plan.
- Rate limits: the requester's own `connection_requests` limit, plus `invite_link_requests` per
  link owner (10/min, 60/h, 200/day) and `invite_link_resets` per account (5/min, 20/h, 50/day).

## People: "These people say you've met"

- At the top of People, above everything else: one square card at a time in the People card
  style, with the private name and photo from the request (else the generated avatar of their
  key) and "Through your invite link" / "Scanned your code".
- Buttons outside the card: left **X** (reject), right a green **check** with "We've met"
  (accept). Both are buttons with accessible names ("Reject Ari", "We've met: accept Ari").
- The card can be dragged: right accepts, left rejects, with a slight tilt (at most 14°) and a
  "We've met" / "Reject" stamp. It stays a card, not a full screen. Focused card: ← rejects,
  → accepts.
- "N more requests" under the card.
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

- `GET /invite-link` → `{"link":{"version","expires_at","active"}|null}` (accounts).
- `POST /invite-link {"version","token_hash"}` → creates, renews or resets (`409
  invite_link_version` if not current + 1).
- `POST /invite-links/inspect {"token"}` → `{"peer","connected","pending"}`; `403
  signup_required` for guests, `404 invite_link_unavailable`, `409 own_invite_link`.
- `POST /invite-links/request {"token","request","intro"}` → `{"id","state":"pending"}`.
- `POST /connections/{id}/reject`, `POST /connections/{id}/restore` (recipient only).
- `GET|PUT /settings/email {"connection_requests"}` → plus `"native_app"`.
- `PUT|DELETE /push/apns-alert {"token","platform","environment"}`.
- Core ops: `invite_link {reset}`, `invite_link_inspect {token,fingerprint}`,
  `invite_link_request {token,fingerprint}`, `connection_reject`, `connection_restore`,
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
