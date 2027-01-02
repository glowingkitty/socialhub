# Rate limits, payload caps and peer cards

Status: implemented 2026-11-27. Code: `crates/socialhub-server/src/limits.rs` (every number,
the counter and the client address), callers in `chat.rs`, `social.rs`, `gatherings.rs` (events and projects), `connection_codes.rs`,
`anonymous.rs` and `api.rs`. Tests: `crates/socialhub-server/tests/rate_limits.rs`,
`tests/peer_cards.rs`, and the unit tests in `limits.rs`.

## Numbers

Guests are device accounts without email (`docs/specs/account-free.md`). Accounts have email.

| What is counted | Guest | Account | Guest traffic per client IP | 429 detail |
| --- | --- | --- | --- | --- |
| Chat messages (kind `application`) | 30/min, 300/h, 1,000/day | 60/min, 1,500/h, 5,000/day | 120/min, 1,200/h, 5,000/day | `message_rate_limited` |
| New connection requests (QR scan and `POST /connections/request`) | 20/day | 100/day | 1,000/day | `connection_rate_limited` |
| QR connections, counted at redemption for the person showing the code and for the scanner ([offline QR](offline-qr.md)) | 10/min, 200/h | 20/min, 400/h | — | `qr_rate_limited` |
| Guest device registration (registration-challenge and register, each) | — | — | 200/h, 1,000/day | `registration_rate_limited` |
| Accounts created (`POST /auth/signup`, `POST /auth/device/upgrade`; after the email code checks out; not with the test-account secret) | — | — | 20/min, 100/h, 300/day (`signups_per_ip`, everyone) | `signup_rate_limited` |
| Connection code inspects (`POST /connections/code/inspect`) | 30/min, 300/h, 1,000/day | 30/min, 300/h, 1,000/day | 30/min, 300/h, 1,000/day | `rate_limited` |
| Contact invites opened or redeemed (`POST /contact-invites/inspect`, `/redeem`, each) | — | 10/min, 60/h, 200/day | — | `rate_limited` |
| Device pairing started (`POST /pairing`, no session) | — | — | 10/min, 60/h, 200/day (everyone) | `rate_limited` |
| Device pairing looked up (`POST /pairing/lookup`) | — | 10/min, 60/h, 200/day | — | `rate_limited` |
| Username availability (`GET /auth/username`, unauthenticated) | — | — | 30/min (everyone) | `rate_limited` |
| Private profile fetches (`GET /profile/private?code=…` and `/profile/private/{owner_id}`) | 10/min, 100/h, 500/day | 20/min, 200/h, 1,000/day | 60/min, 600/h, 3,000/day | `profile_rate_limited` |
| Private profile versions published (`PUT /profile/private`) | 5/min, 60/h, 200/day | 10/min, 120/h, 500/day | — | `profile_rate_limited` |
| Custom interest tags checked (`POST /interests/check`; curated matches not counted) | 10/min, 30/h, 100/day | 20/min, 60/h, 200/day | — | `interest_check_rate_limited` |
| Events created (`POST /posts` with `kind: event`, any audience) | not allowed | 3/min, 10/h, 20/day | — | `event_rate_limited` |
| Projects created (`POST /posts` with `kind: project`, any audience) | not allowed | 3/min, 10/h, 20/day | — | `project_rate_limited` |
| Event and project edits (`PUT /items/{id}`; each public edit is checked again) | not allowed | 10/min, 60/h, 200/day | — | `item_edit_rate_limited` |
| RSVP changes (`PUT /events/{id}/rsvp`) | 10/min, 60/h, 200/day | 30/min, 300/h, 1,000/day | 30/min, 300/h, 1,000/day | `rsvp_rate_limited` |
| New public events a guest joins (`PUT /events/{id}/rsvp`) | 3 in 7 days | — | — | `guest_event_limit` |
| New guests joining one event ([rush guard](events-projects.md#who-can-join-and-the-rush-guard)) | 20/h per event, then they wait for the host | — | — | — |
| Group chats created (`POST /chats` with `kind: group`) | not allowed | 3/min, 10/h, 20/day | — | `group_rate_limited` |
| Group names checked (`POST /chats/group-name/check`) | not allowed | 10/min, 60/h, 200/day | — | `group_check_rate_limited` |
| Group invite links: writes (make, reset, settings, turn off) | not allowed | 10/min, 30/h, 100/day | — | `group_link_rate_limited` |
| Group invite links opened (`POST /group-links/inspect`, unauthenticated) | — | — | 30/min, 300/h, 1,000/day (everyone) | `group_link_rate_limited` |
| Groups joined by link (`POST /group-links/join`; per link also 20/min, 60/h, 300/day, `group_link_busy`) | 3/min, 10/h, 20/day | 5/min, 20/h, 50/day | 10/min, 30/h, 100/day | `group_join_rate_limited` |
| Communities joined or asked to join (`POST /communities/{id}/join`; a repeat is free; at most 500 open requests per community, `community_requests_busy`) | not allowed | 5/min, 20/h, 50/day | — | `community_join_rate_limited` |
| Communities created (`POST /communities`) | not allowed | 3/min, 10/h, 20/day | — | `community_rate_limited` |
| Profile link codes reset (`POST /profile-link`, [profile links](profile-links.md)) | not allowed | 5/min, 20/h, 50/day | — | `profile_link_rate_limited` |
| Profile links opened (`POST /profile-links/inspect`, unauthenticated) | — | — | 30/min, 300/h, 1,000/day (everyone) | `profile_link_rate_limited` |
| New chats through a profile link (`POST /profile-links/chat`; per link owner also 5/min, 20/h, 60/day, `profile_link_busy`) | 2/min, 5/h, 10/day | 3/min, 10/h, 30/day | 5/min, 15/h, 40/day | `profile_link_rate_limited` |
| Calls started (`POST /calls`, [calls](calls.md)) | 3/min, 20/h, 60/day | 6/min, 60/h, 200/day | 20/min, 120/h, 300/day | `call_rate_limited` |
| Call signals per sender and call (`POST /calls/{id}/signals`, ≤ 32 KiB each) | 240/min | 240/min | — | `signal_rate_limited` |

Members per chat (`group_members`): 20, the creator and guests included (409 `group_full`, "Group
is full (20/20)"; [group invite links](group-invite-links.md)). See [group chats](group-chats.md).

Payload caps: a guest's `mls_message` is at most 16 KiB (accounts: 256,000 bytes), so files
cannot travel inline; larger messages get 413 `message_too_large`. Where guests may send files
(`chat_files_by_plan`, off) they get the accounts' size. A signed peer card is at
most 8 KiB (413 `card_too_large`; room for the largest mutual-connection hint list). A signed
private profile packet is at most 112 KiB (413 `private_profile_too_large`; a padded plaintext
of up to 72 KiB with a 48 KiB photo, docs/specs/private-profile.md). The durable PostgreSQL cap on connections a guest takes part
in per UTC day (`anonymous_daily_usage`, 429 `daily_connection_limit`) is 20, the same as the
guest's daily connection requests.

Every 429 from these limits carries `Retry-After` with the seconds until the exceeded window
resets.

## Rationale

- **Guests comfortably above everyday use.** A fast conversation is a few messages a minute;
  30/min and 1,000/day leave room for a busy evening of chatting. Meeting 20 new people in a day
  covers an event. QR codes are made on the device (offline, docs/specs/offline-qr.md) and cost
  nothing; the QR limit counts connections made through them, far above what one person meets.
- **Accounts noticeably higher.** Accounts are tied to a verified email and are the way to more
  capacity; their numbers are two to five times the guest ones.
- **Per IP, only for guests.** Creating guests is cheap (a proof of work), so per-device limits
  alone can be multiplied by registering more devices. The per-IP numbers are several guests'
  worth, so a household or a venue's shared Wi-Fi still works, while one machine cycling
  through guest identities hits the address limit. Accounts are not limited per IP.
- **A full room can sign up (owner, 27 Dec 2026).** At a conference hundreds of people share one
  address. New guests, new accounts and guests' connection requests per address allow for that;
  the limits per person, the email code and the guest proof of work stay as they were.
- **Only new things count.** Idempotent retries (the same message id, the same request, the
  same QR slot) are not counted, nor are MLS commits and welcomes, and a refused attempt is not
  counted in any window.

## How it works

`limits::check` keeps one fixed-window counter per scope, identity and window in Dragonfly
(`socialhub:limit:<namespace>:<scope>:<who>:<window>:<index>`), incremented atomically for all
windows of all subjects of one action; if any is over its limit the increments are undone.
Like `security::rate`, it fails open when Dragonfly is unavailable, except for the abuse-prone
actions (owner, 6 Dec 2026): signup (per email and per address), guest registration, reports and
message requests use `limits::check_strict` / `security::rate_strict`. When Dragonfly errors or
takes over 600 ms, those count the same windows in an in-process fixed-window map
(`limits::Fallback`, per server process, at most 50,000 keys, each forgotten when its window
ends; when it is full of live windows it refuses new subjects rather than grow). Messaging stays
fail-open. The numbers live in
`Settings.limits` (`Limits::default()`); tests set small numbers, and `SOCIALHUB_LIMITS` (JSON)
can override them on a server (for example a development server seeded with
`socialhub-tui seed` and more than 100 members, which needs a larger account connection-request
allowance). `per_ip` in that JSON must be complete, and a window that leaves out `minute`, `hour`
or `day` has no limit for it.

QR connections count when a scan creates a new request or a preview is redeemed, for both the
showing and the scanning identity; repeating a scan of the same code is not counted. Showing a code
never reaches the server. Registering a QR key is limited separately (5/min, 20/h, 50/day per
identity).

Clients that exceed a limit or the guest size cap lose that one message: the shared core drops
the refused message from its outbox (advancing the MLS ratchet so the refused ciphertext's key is
never reused) and returns the error to the app; a guest's oversized message is refused locally
before anything is queued.

### Guest proof-of-work during a spike

`limits::PowSpike` (`limits.guest_pow`): every registration challenge counts in this server's
current minute. A minute with more than `per_minute` (120) challenges raises the difficulty by
`step_bits` (2) bits, at most once a minute and at most to `max_bits` (24, never above 24);
after `calm_minutes` (10) quiet minutes it falls one step a minute back to `anonymous_pow_bits`
(18). The challenge carries `bits` and clients already solve whatever it asks; each extra bit
doubles a guest phone's work, only during an attack. In process, so it also works without
Dragonfly.

### Client address

`limits::ClientIp` takes the rightmost `X-Forwarded-For` entry that is not a loopback, private,
link-local, carrier-grade NAT or unique-local address (each proxy appends the address it saw, so
entries further left can be forged); otherwise the rightmost entry; otherwise the TCP peer
(`axum::serve` runs with connect info); otherwise `unknown`. On staging the host's proxy forwards
to the container Caddy from a private address; `infra/staging/Caddyfile` trusts private ranges
(`trusted_proxies` on its `reverse_proxy`, listed as CIDRs so older Caddy releases accept it) so the client address the host proxy saw survives.

### What is stored

Only counters: keyed by scope, the account/device id or a SHA-256 hash of the client address
(`socialhub/client-ip/v1/<ip>`, truncated to 128 bits, so raw addresses are not stored), and the
window index. Each counter expires a few seconds after its window ends, at most about 24 hours.

## Guests and files

Guests can send text. Voice messages, images, videos, files and stickers with uploaded artwork require an account. Uploads through `/attachments` and `/media` return 403 `account_required` to guests
for every purpose, and the core's `send_chat_file`, `prepare_media` and `upload_media` refuse
early with `account_required`. Guests still download files and media that accounts send in
their chats. See [chat attachments](chat-attachments.md).

## Declining requests

`POST /connections/{id}/decline` (recipient only, otherwise 404) moves a pending request to
`declined` and is idempotent; an accepted request gives 409 `not_pending`. The sender sees
`declined` in `GET /connections/requests` and can scan a later code again.

## Peer cards (names without a server username)

Guests have no username on the server. People who met exchange the name they chose end to end:

- The local profile lives in the encrypted device state (`state.profile = {username, version}`);
  names follow the server's username rule (3–40 characters, a–z first, then a–z, 0–9 or `_`)
  but need not be unique. The version only grows (at least the wall clock in milliseconds), so a
  restored device still replaces older cards. On signup, login and guest upgrade the profile
  takes the account username.
- Card: plaintext `{"v":1,"username","version"}`, sealed with HPKE (`grant_wrap`) to the peer's
  `receiving_public_key` with context `{"purpose":"peer-card","from","to"}`, inside a packet
  signed with the sender's signing key:
  `{"message":{"v":1,"purpose":"peer-card","from","to","version","grant"},"signature"}`.
- `PUT /connections/cards/{peer_id}` checks the signature, `from` = caller, `to` = path, the size
  and that a request is pending between the two (either direction) or they are connected (403
  `card_not_allowed`); it upserts and refuses a lower version or a different card at the same
  version (409 `card_version_regression`). `GET /connections/cards` returns
  `{"cards":[{"from","packet"}]}` addressed to the caller from people it still has such a
  relationship with. The server never sees a guest's name.
- `sync_peer_cards()` in the core publishes the own card to every active connection and pending
  request peer that has not seen the current version (`state.cards_sent`), then verifies each
  incoming card against the pinned peer identity, opens it, checks the name and stores
  `state.peer_names`. The web app also publishes right after a scan, after accepting and when the
  profile changes.
- Cards to active connections also carry `profile_key` (unpadded base64url), the key of the
  sender's private profile, so connections can refresh it and get a rotated key
  (docs/specs/private-profile.md). The receiver keeps it in `state.peer_profile_keys`. A new or
  rotated key bumps the card version.

## Mutual connections (hints inside peer cards)

A profile's "You've both met" section shows only people both the viewer and the profile owner
are actively connected with. Close friends and met people count alike; close status is never
part of a card.

- Only a card to an **active** connection carries `"mutual":{"salt","hints"}` inside the sealed
  plaintext (still `v:1`; older readers ignore the field). Cards to pending-request peers have
  no `mutual`. The server's exact-field check covers only the outer signed message, which is
  unchanged.
- `salt` is 16 random bytes (base64), fresh for every publication. Each hint is the first 8
  bytes of SHA-256(`"socialhub-mutual-v1"` ‖ salt ‖ account_id), base64, for every active
  connection of the sender except the recipient. At most 224 real hints are sent (the first by
  account id); the list is padded with random 8-byte values to the next multiple of 32 (at
  least 32) and sorted, so neither order nor exact count shows. The hint list is about 5.5 KiB
  at most; with the picture manifests, where we met and the padded home address field
  (docs/specs/private-profile.md) `peer_card_bytes` is 16 KiB.
- Republishing: the device state keeps `profile_connections_digest`, a digest of the sorted
  active connection ids. When `sync_peer_cards()` finds it changed, the profile version grows
  (`max(previous + 1, wall clock ms)`), so every peer receives a new card with fresh hints. A
  growing version never hits `card_version_regression`.
- Receiving: an opened card's checked `{salt, hints}` is kept in `state.peer_mutuals` per
  sender (removed when a newer card has none). `mutual_connections()` returns
  `{peer_id: [account_id, …]}` for each active connection with stored hints: the viewer's own
  other active connections whose hint is in the set (sorted; `[]` when none).
- Shared ops: `peer_cards_sync` (web and Apple) returns
  `{"names":{peer_id: username},"mutuals":{peer_id: [account_id]}}`; `mutual_connections`
  returns the `mutuals` object from the cards already received, without network.
- Privacy: see docs/specs/security-privacy.md, "Mutual-connection hints".

## Username availability

`GET /auth/username?name=…` returns `{"valid","available","suggestions"}` with up to three
available variants (`name_2` … `name_9`, `name42`, …, shortened to 40 characters) when the name
is taken. Signup and guest upgrade return 409 `username_taken` for a taken name, checked before
the email code; 409 `account_conflict` remains for an email that already has an account.
