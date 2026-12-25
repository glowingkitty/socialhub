# Privacy architecture: the server must not know who knows whom

Status: decided by Marco (23 Dec 2026), being built in stages. Owner chat: "Privacy architecture".
This file is the single source of the privacy requirements. Each requirement below has a number
(`PA-n`), a status and the test that proves it. **A requirement without a passing test is not
done**, whatever the code looks like, and no chat may report it as done
(`node scripts/privacy/spec-check.mjs` enforces the format; the CI guard runs it).

Related: [data inventory](../legal/data-inventory.md), [privacy policy](../legal/privacy-policy.md),
[allowlist](../../privacy/allowlist.json), [guard](../../scripts/privacy/README.md).

## Goal

Match, and where possible exceed, Signal's privacy standard while keeping the app fast. People
should not have to give up privacy to stay in touch with people they met in person or to meet new
people.

## Two layers

| Layer | What | Server may |
| --- | --- | --- |
| Public, by choice | Public profiles (visible by default, hideable in privacy settings), public posts, public events, spaces, people nearby | index, rank, filter, moderate; keep accountability |
| Private | Contacts, chats, private profiles, private posts, where and when people met, private events, who goes where | store ciphertext and the least routing data; never read content and never learn relationships |

The directory stays opt-out (visible by default), because meeting people nearby is the point.

## Threat model

Adversaries, each assumed to get everything stored and logged on the server side:

1. **Database or backup thief** (copy of Postgres, S3, a backup, the old dev-server stack).
2. **Curious or compelled operator** (reads the database, logs and live requests; can be served a
   legal order). Can not modify client code that has already shipped (code transparency is out of
   scope; see "What remains").
3. **Push services** (Apple APNs, browser push services): see every push payload and its timing.
4. **Processors** (moderation, email, CSAM hash matching, payments): see what is sent to them.
5. **Shoulder surfer** with a photo of a QR code.
6. **Network observer** between phone and server (TLS protects content; timing and sizes leak).

Out of scope for now: a compromised phone, a malicious app update, global traffic analysis.

**Promise:** none of 1–4 can read private content or recover who is connected to whom, who
messages whom, or who goes to which private event. 5 learns nothing after first use or expiry.
Accepted residual for 5 (Marco's decision B, 23 Dec): a shoulder surfer who redeems a code
*first*, within its validity (about 25 s plus grace), becomes the contact and sees the private
profile once; the owner is told at once and can remove and block (see "QR codes: one-time key").

## Before and after, per data type

| Data | Before (main 4879de0e9) | After (target) | Stage |
| --- | --- | --- | --- |
| Contacts | `connections`, `connection_requests` (both ids, via, times), kept after ending | encrypted contact record on the user's own devices (`encrypted_records`, padded); no server row links two accounts | b |
| Ended contacts | kept until account deletion | deleted at once (interim, before stage b removes the tables) | a |
| Met in person | derived on server (`calls.rs` `met_in_person`) | known only to the two devices; relay-vs-direct decided on device | b |
| Private profile | key in QR; server returns packet on scan | profile key only inside an end-to-end channel after both confirm; blob addressed by a verifier; rotated when a contact is removed | a (QR), b |
| QR code | long-lived profile key | one-time token + ephemeral public key + identity fingerprint; worthless after first use or 5 min | a |
| 1:1 messages | `chat_messages.sender_id`, chat, time, size, 30 days even if delivered | sealed sender (sender inside the envelope); server checks a recipient delivery token; deleted when all recipient devices acked; undelivered gone after 30 days; padded to size buckets | a (delete), c |
| Groups | `conversation_members` plaintext | sender-side fan-out to each member's mailbox with per-member delivery tokens; no member list on the server | c |
| Message requests | both parties stored | sealed; spam limits by unlinkable per-day tokens (VOPRF) | c |
| Calls | `calls` row with caller, chat, answered by, 30 days | signalling inside sealed messages; no call row; relay credentials by unlinkable token | c |
| Delivery acks | `chat_deliveries` per message and device | deleted with the message; acks never outlive the message | a |
| Message push | sender account id, chat id, message id, `thread-id` = chat id in clear | generic "New message" wake-up with no ids; extension fetches and decrypts, groups by chat locally | a |
| Call push (VoIP) | call id + chat id (sealed) | fixed-size sealed blob only, no ids in clear | a |
| Web push | encrypted to the browser (RFC 8291), ids inside | same, ids removed from the payload, generic fallback | a |
| Private event RSVPs, check-ins | `event_rsvps`, `event_checkins` per account | encrypted per event with one event key; addressed by an event mailbox id; counts computed on device | d |
| Public event RSVPs | per account | public count only; duplicate-proof nullifier, no account id | d |
| Reminders, Live Activities | per-event state on server | opaque device-registered timed wake-ups (`reminder_wakes` reused) | d |
| Private posts | per-audience grants on server | encrypted once with the author's sender key, delivered to inboxes like a message; feed built on device; one key per media item | d |
| Likes on private posts | `post_likes` per account | sealed reaction to the author | d |
| Key backup | vault key wrapped by Argon2id(password) on server | wrapped only by a random 256-bit recovery key (plus passkey PRF and other devices, both high entropy); password wrap deleted and the master rotated in an upgrade step | e |
| Contact verification | QR only | safety number for remote contacts; QR contacts verified automatically | e |
| Server logs | ~120 `eprintln!`, some with account ids | no log line with two person identifiers; any person identifier needs an allowlist entry | 0 |
| Every new field | no check | allowlist check in commit hook and required CI | 0 |

## What the server still learns (honest list)

Even Signal's server knows some of these. After all stages SocialHub's server still learns:

- That an account exists, its email (for sign-in and recovery), creation time, plan, devices and
  their push tokens.
- The whole public layer (by choice): public profile, posts, public events, spaces, location for
  people nearby while visible.
- IP addresses while connected (no access log is kept; rate limits use a keyed hash of the IP for at
  most 24 h; Caddy error logs are checked to hold no client address).
- For each delivery: the **recipient** mailbox, time and padded size, not the sender. A sender's
  IP and timing can still be correlated by an operator who logs live traffic.
- For a group send: that one connection posted to N mailboxes at the same moment (like Signal's
  multi-recipient sealed sender).
- How many delivery tokens a mailbox has, padded with decoys to a bucket (roughly the size of the
  contact list, not who).
- Coarse activity (a device fetched mail at about this hour).
- Quota usage per account for paid features, unless unlinkable tokens are used for that feature.
- What a user explicitly sends to moderation in a report (the report dialog says so).
- Payments: Stripe / Apple know the paying account.
- Ordinary privacy settings of an account: directory and people nearby, message requests from
  people it hasn't met, last seen, check-ins, event attendance. Lockdown turns all of them off
  through the usual calls, spaced at random. No field says "lockdown", and anyone can turn them off
  by hand, but an operator who sees them all go off within a short time can **guess** it.

## Design decisions and why

1. **Per-contact delivery tokens instead of one access key per account (Signal).** A block rotates
   one token; rate limits and abuse controls attach to a token, not an account. Cost: the server
   sees the number of tokens, so they are padded to buckets of 16 with decoys.
2. **Unauthenticated, separate HTTP client for sealed sends and profile-blob fetches.** If these
   requests carried the session cookie, the server would learn "account A fetched B's profile". The
   apps use a cookie-less client for them (`Transport::request_anonymous`): natively a separate
   HTTP client with its own warm connection, never shared with the session's (like Signal's
   unidentified websocket: sealed requests share it with each other only), no TLS session
   resumption, no credentials; it closes after 75 s idle and is replaced after 10 minutes even
   when busy, which bounds how long anonymous sends are linkable to each other. On the web the
   worker's credential-free request function, sent to `VITE_SOCIALHUB_ANONYMOUS_API_URL` when the
   deployment has a second API host name (browsers pool connections per origin, HTTP/2 shares
   one), else to the API origin. Background anonymous writes (profile, card rounds) wait up to
   90 ms at random first; chat sends do not. Anonymous tokens are kept in stock and refilled in
   the background (at app start, later at random times after the stock runs low), never fetched
   right before the send that spends one; the issuer key is pinned per epoch.
3. **Fixed-size sealed blob for VoIP pushes, generic wake-up for message pushes.** CallKit must show
   the caller at once, so a fetch would delay calls; a fixed-size ciphertext tells Apple nothing.
   Message pushes follow Marco's design: generic alert, the extension fetches and decrypts.
4. **No server table for contacts at all**, rather than encrypting the existing rows with a server
   key: a server key protects against a database thief but not the operator.
5. **Recovery key instead of an enclave service.** Simple, offline-proof; passkey PRF and device
   approval keep it usable.
6. **Reviewed building blocks only:** OpenMLS (RFC 9420) for groups, HPKE (RFC 9180, X-Wing hybrid
   already in use) for sealing, VOPRF (RFC 9497, already in use for contact discovery) for
   unlinkable tokens, Ed25519, Signal's published safety-number construction. No new cryptography.

## Requirements

Format: `PA-n` · status (`done` only with a passing test) · stage · requirement · `Test:` path.

| Id | Status | Stage | Requirement | Test |
| --- | --- | --- | --- | --- |
| PA-1 | not done | b | No server table, column or log line links two accounts for contacts (new, existing or ended). | `crates/socialhub-server/tests/privacy_contacts.rs::no_contact_pairs` |
| PA-2 | not done | a | Ending a connection deletes its rows at once; nothing about an ended contact remains on the server: connections, requests, peer cards, the audience grants and link keys between the two, profile-link chats, invites to each other's private items with their RSVPs, likes and notices, key packages one claimed from the other, and accepted message requests. Residual (kept on purpose): their 1:1 chat until stage c (today's apps list chats from the server and a new device restores the history from it, so deleting it would lose messages); blocks (`account_blocks`, so the block keeps working); pending and declined message requests (an undelivered message; a declined one must still look pending to its sender); every group and community channel (other members' data); comments (the commenter's own content); photo-confirmation questions. | `crates/socialhub-server/tests/privacy_ended.rs::ended_contact_keeps_the_chat_and_leaves_no_pair_rows` |
| PA-3 | not done | b | Private profiles are encrypted with a profile key only contacts hold; the server cannot tell who holds it; removing a contact rotates it. | `crates/socialhub-client-core/tests/private_profile_key.rs` |
| PA-4 | not done | a | The QR code never carries the long-lived profile key. Each code carries its own fresh random one-time key (Marco's decision B, 23 Dec: see "QR codes: one-time key"); without a copy for that code (owner offline, lockdown) the profile opens only after both confirmed, with the key from the owner's peer card. | `crates/socialhub-server/tests/privacy_qr.rs::code_opens_no_private_profile` |
| PA-5 | not done | c | 1:1 messages use sealed sender: the server never authenticates or stores the sender; it checks a recipient delivery token. | `crates/socialhub-server/tests/privacy_sealed.rs::no_message_senders` |
| PA-6 | not done | a | A message and its delivery acks are deleted once all the recipient's devices have it; undelivered messages expire after 30 days. | `crates/socialhub-server/tests/privacy_retention.rs::delivered_messages_deleted` |
| PA-7 | not done | c | Message envelopes are padded to fixed size buckets. | `crates/socialhub-crypto/tests/padding.rs` |
| PA-8 | not done | c | Groups have no readable member list on the server. | `crates/socialhub-server/tests/privacy_sealed.rs::no_group_members` |
| PA-9 | not done | c | Calls and message requests leak no caller/callee or requester pair. | `crates/socialhub-server/tests/privacy_sealed.rs::no_call_pairs` |
| PA-10 | not done | a | Push payloads to APNs and web push carry no account, chat, sender, message or call identifier in clear. | `crates/socialhub-server/tests/privacy_dump.rs::pushes_name_nobody_with_sealed_ids` |
| PA-11 | not done | d | Private-event RSVPs and check-ins are encrypted with one key per event; public events expose counts only. With the switch the old per-account check-in (`event_checkins`) is refused for every event (`410 public_checkin_moved`) until a count-only check-in exists; rows from before expire with their event. Residual (accepted 23 Dec): open public events count "going" by a nullifier hash without an account, duplicate-proof per account only once PA-17 tokens exist (per-address limits until then); events where the host approves sign-ups keep per-account RSVPs; box and post writes are sessionless and rate-limited per address until PA-17; the server sees the slot count of a box. | `crates/socialhub-server/tests/privacy_dump_d.rs::no_private_attendance` |
| PA-12 | not done | d | Reminders and event Live Activities use opaque device-registered wake-ups. Residual: the wake row keeps the owner's account (needed to push), never the event; Apple schedules locally and gets no wake push. | `crates/socialhub-server/tests/privacy_dump_d.rs::opaque_wakes` |
| PA-13 | not done | d | Private posts are encrypted once, delivered to inboxes, assembled on device; one key per media item. Residual: pointers and likes travel by stage c mailboxes (out of band until then); an operator logging live traffic can correlate upload and fetch IPs. | `crates/socialhub-server/tests/privacy_dump_d.rs::no_private_post_audience` |
| PA-14 | not done | e | The key backup is wrapped only by high-entropy secrets (random recovery key, passkey PRF, other device); no password-derived wrap is stored. The upgrade rotates the master in one transaction (vault, contact list blob and message backup re-sealed, passkey PRF wraps and backup codes of the old master dropped, login proof re-salted), so a database copy from before it plus the password opens nothing stored after it; an interruption leaves the old or the new account. With the switch on, signups and bundle updates store no new password wrap and existing accounts are asked to upgrade at the next password sign-in. Residual: values that must stay stable (event box slots, RSVP nullifiers, profile link codes, write keys of profiles published before per-profile keys) and the identity key pairs in the vault stay derivable from the first master; other master-sealed records written before the upgrade stay under the old master until rewritten. | `crates/socialhub-server/tests/recovery_rotation.rs::a_backup_from_before_the_upgrade_opens_nothing_stored_after_it` |
| PA-15 | not done | e | Contacts added remotely show a safety number; QR contacts are marked verified. | `crates/socialhub-crypto/tests/safety_number.rs` |
| PA-16 | not done | — | Face photos never go to an outside service; CSAM checks use hashes only. | `scripts/privacy/guard.test.mjs::blocks a new third-party host and analytics SDKs (PA-16)` |
| PA-17 | not done | c | Blocking, bans, spam limits and quotas work without a readable graph (token rate limits, rotation on block, unlinkable quota tokens). | `crates/socialhub-server/tests/privacy_abuse.rs` |
| PA-18 | not done | 0 | No server log line carries two person identifiers; any person identifier in a log line is allowlisted with a reason. | `scripts/privacy/guard.test.mjs::blocks a log line with two account ids (Marco's proof 3)` |
| PA-19 | not done | 0 | Every server table and column, push field, log line with a person identifier and third-party host is in the reviewed allowlist; the commit hook and the required CI check block anything else. | `scripts/privacy/guard.test.mjs` |
| PA-20 | not done | 0 | Allowlist, guard, hook and workflow changes need Marco's recorded, signed approval; temporary exceptions can only shrink. | `scripts/privacy/guard.test.mjs::the approved state passes` |
| PA-21 | not done | 0 | A dump of database, logs and push payloads after a realistic scenario recovers no relationship, sender, private RSVP or check-in beyond the listed temporary exceptions. Runs before every production release. | `crates/socialhub-server/tests/privacy_dump.rs::nothing_private_can_be_recovered_from_database_or_pushes` |
| PA-22 | not done | 0 | Production's schema is checked through releases only (Marco, 23 Dec: no access to production for it): CI builds an empty database from every migration and compares each table and column with the allowlist (an unlisted one blocks the merge); the deploy checks on the server that every table and column of the migrated schema is in the release's allowlist and refuses otherwise (only match or differs comes back). Allowlisted entries that no migration builds yet only warn. | `scripts/privacy/schema.test.mjs::CI builds the schema from the migrations and the deploy refuses a different one` |
| PA-23 | not done | 0 | The data inventory and privacy policy match the allowlist and the code. | `scripts/privacy/guard.test.mjs::docs_match` |
| PA-24 | not done | d | Lockdown mode (Marco, 23 Dec; [lockdown.md](lockdown.md), built by the chat "Lockdown mode and face photo flow") sends the server no lockdown field, and no request has another shape or size because of it. Residual: the ordinary settings it turns off are visible as settings, and all of them going off together allows a guess (honest list above). | `crates/socialhub-server/tests/privacy_dump.rs::lockdown_is_invisible` |
| PA-25 | not done | d | Anyone can hide their event attendance and directory listing as ordinary settings; hidden attendance is left out of public counts and lists the same way for every reason. Residual: hidden answers to a public event are sealed to the host, who sees them. | `crates/socialhub-server/tests/privacy_events.rs::hidden_attendance` |
| PA-26 | not done | b | "Where we met" is asked only if both people have it on; the setting travels end-to-end encrypted in the contact exchange, never to the server. | `crates/socialhub-client-core/tests/met_place.rs::either_off_asks_neither` |
| PA-27 | not done | d | Community member lists show a member who hides them only to people they have met (decided on the device from the encrypted contact list); others see a count; admins see only the public username and picture. Residual: admins also get the account id (ban and role actions need it); the record count equals the hidden count. | `crates/socialhub-server/tests/privacy_communities.rs::hidden_members` |
| PA-28 | not done | a | A QR code works exactly once: the first successful redemption uses it up atomically; a second scan (concurrent, from a photo, a replay, or after expiry) gets nothing: no profile, no name, no hint whose code it was. | `crates/socialhub-server/tests/privacy_qr.rs::one_time_code_works_once` |
| PA-29 | not done | a | Each code's one-time key is fresh random (never reused, never derived from the profile key), stays in the QR text only (never sent to the server, never logged); the server's sealed copy for a code lives only in memory, is handed out only in the redemption that uses the code and is deleted then or at expiry, so an old photo stays worthless even with a copy of the server's data. | `crates/socialhub-server/tests/privacy_qr.rs::once_keys_are_fresh_and_stay_in_the_qr` |
| PA-30 | not done | a | The owner is told at once that someone connected through their code (push without content; name and picture in the app) with one tap to remove and block; removing rotates the profile key, and the text says honestly that what was already seen can't be taken back. | `crates/socialhub-server/tests/privacy_dump.rs::owner_is_told_and_can_remove` |
| PA-31 | not done | a | Lockdown mode keeps the strict variant (no one-time copy is published). | `crates/socialhub-server/tests/privacy_qr.rs::lockdown_publishes_no_once_copy` |
| PA-32 | not done | a | Offline: without a published copy (the owner's device was offline when the code was made) the scan falls back to the strict path; one-time use is always checked by the server at redemption, which needs the scanner online. | `crates/socialhub-server/tests/privacy_qr.rs::offline_code_falls_back_to_strict` |
| PA-33 | not done | a | Speed after a scan (Marco, 23 Dec): a "connecting" state with haptic within 0.3 s; the full result (scanner: About me and picture; owner: who connected, name and picture) under 1.5 s median and under 3 s for the slowest 5 % on a mobile connection (sampled round trips, median 120 ms). One combined redeem answer, a long-poll instead of polling, guest preparation while the camera opens, everything else in the background; no PA requirement dropped for it. | `crates/socialhub-server/tests/connect_timing.rs::scan_shows_the_full_result_fast_on_both_phones` |
| PA-34 | not done | d | A non-public project's link to a space is only in its sealed body and sealed pointers; the space page finds such projects on the device. No row, request, log or push in the server data links a non-public project (or its author) to a space or an event, including through lookups per space or event. A project at a private event is visible only to people who can open both. Built by the "Projects at a space" chat on this format. | `crates/socialhub-server/tests/privacy_projects.rs::no_private_project_space` |
| PA-35 | not done | d | The same for a project's link to an event (PA-34): only in the sealed body and pointer for non-public projects; a public project may not point to a non-public event; someone who can open the project but not a private event learns nothing about the event. | `crates/socialhub-server/tests/privacy_projects.rs::no_private_project_event` |
| PA-36 | not done | a | With one-time codes every path (preview, inspect, scan, redeem) uses a code once: the first account holds it, everyone else gets the same answer as for an unknown code, and the owner's open QR screen learns at once. The sealed copy expires with the code's time slot (plus 30 s, two minutes after the winning preview) and is not uploaded while stage b refuses the old redeem. Residual: web push keeps ids inside the RFC 8291 payload, encrypted to the browser; the push service sees only size and timing. | `crates/socialhub-server/tests/privacy_qr.rs::every_path_uses_a_code_once` |
| PA-37 | not done | d | With every switch on, no old request writes a row naming two accounts: profile-link chats (b, `410 upgrade_required`); schedules and their release, group joins, chat files and chat media (c, `410 sealed_sender_required`); audience versions, grants and link keys, a change to a private audience, edits of old private items (d, `410 private_posts_moved` / `private_event_moved`). A sweep of every route that takes a body finds no such row (blocks and reports excepted). | `crates/socialhub-server/tests/privacy_routes.rs::legacy_routes_write_no_pairs` |

## QR codes: one-time key (Marco's decision B, 23 Dec 2026)

Recorded decision (receipt 73fc23f165bbe094, by voice): About me opens at once after a scan, with
a one-time key in each code, because the code changes every few seconds, works only once, and the
owner is told immediately who connected. His conditions: truly one-time, and user privacy
protected (PA-28..PA-32).

- **Per code**, the owner's device makes a fresh random 32-byte key `o` (OS randomness, not
  derived from anything) and puts it in the QR text only: `…#c=v2.<slot>.<…>&o=<o>`. While the
  QR is shown and the device is online, it uploads for each upcoming code one *copy*:
  `seal(o, profile_key, {"purpose":"qr-once","nonce":<code nonce>})`, addressed by the code's
  key id and nonce (`PUT /connections/qr-copies`). The server keeps copies only in Dragonfly
  (memory, TTL = the code's validity plus grace), never in Postgres or backups.
- **Redemption** (`/connections/redeem`) uses the code up in the same transaction as today
  (`qr_redemptions`, `FOR UPDATE`; with this switch every code is single-use, accounts too).
  Only the winning redemption takes the copy (`GETDEL`) and returns it; the scanner opens it
  with `o` and reads the profile at once. Any other attempt fails as for an unknown code.
- **The owner** gets a contentless push and, in the app, the new contact's name and picture with
  Remove and block (rotates the profile key). The QR on screen moves to the next code at once.
- **Lockdown** publishes no copies: strict variant. **Offline** owner: no copy exists, strict
  variant (the profile opens after the owner's card).
- **Remaining risk (accepted by Marco):** whoever redeems a code first within its validity
  (about 25 s plus grace), for example from a photo taken at a distance, becomes the contact and
  sees the private profile once. The owner is told at once and can remove and block; what was
  seen can't be taken back. The server still learns nothing new about who scanned whom.

## Shared formats for stages b, c, d (frozen 23 Dec 2026)

Helpers build against these; a change needs the integrator (owner chat) and a note here.
Established building blocks only: HPKE (RFC 9180, X-Wing), MLS (RFC 9420, OpenMLS), Ed25519,
HKDF-SHA256, XChaCha20-Poly1305 `seal` from `socialhub-crypto`, VOPRF (RFC 9497) tokens.

- **Encodings.** Keys and ids: base64url without padding. Keys 32 bytes, ids 16 random bytes.
  Every record is JSON `{"v":1,"kind":…}`; readers reject unknown `v`. Derivations:
  `HKDF-SHA256(ikm=key, salt="", info="socialhub/<purpose>/v1")`.
- **Padding.** Every sealed envelope is padded before sealing to the next bucket of
  1, 2, 4, 8, 16, 32, 64 KiB, then 64 KiB steps (`socialhub_crypto::pad`, PA-7).
- **Mailbox (c).** Each device gets a random `mailbox_id` (registered by the device, rotatable,
  not the account id). `POST /v2/mailbox/{mailbox_id}` with header
  `SocialHub-Delivery: <delivery token>` and no session: body = padded HPKE envelope to that
  device's mailbox key; inside: `{v, kind, sender_cert, body}`. `sender_cert` = the sender's
  account id and identity key signed by the sender's device key and checked by the recipient
  only (sealed sender; the server never learns the sender). Server stores
  `(mailbox_id, received_at day, padded size, ciphertext)` and deletes on ack by the mailbox
  owner's device; unacked after 30 days. Kinds: `message`, `mls` (welcome/commit/application),
  `contact_request`, `contact_accept`, `call_signal`, `post_pointer`, `event_invite`,
  `card` (peer card), `receipt`.
- **Delivery token (c).** Recipient account secret `delivery_secret` (32 bytes, in the
  master-sealed account state); `delivery_token = HKDF(delivery_secret, "delivery")`; the server
  stores only `SHA-256(delivery_token)` per mailbox. Contacts get the token in the peer card.
  Strangers (message requests, first contact by QR) use a one-time token from the QR or from an
  anonymous VOPRF-issued request token (rate-limited per account at issuance, unlinkable at use,
  PA-17). Rotating `delivery_secret` (block) cuts a contact off.
- **Contact list (b).** Contacts live on devices and in one master-sealed blob
  `PUT/GET /v2/blobs/contacts` (versioned, padded); the server stores owner, version, size.
  A contact = `{v, peer_id, identity_key, mailbox_ids, delivery_token, profile_key,
  profile_locator, mailbox_keys?: {mailbox_id: X-Wing public key, base64url} (stage b), met: {at, place?}, met_prompt?: bool (missing = on), verified: "qr"|"safety_number"|null}`.
  QR connect: the scanner seals a `contact_request` to the issuer's mailbox using the one-time
  token in the QR; the issuer's device answers `contact_accept` with its card. No server row.
  The request carries `invite = HKDF(token, "contact-invite-proof")`; only a request with the
  proof of a code this device showed is `verified: "qr"`, any other (message requests) is
  `null` until the safety numbers are compared (PA-15). A request or card that names a known
  contact with another identity key is refused; a remote request is checked against the
  directory's published signing key where there is one.
- **Profile blob and verifier (b).** A private profile is stored at
  `profile_locator = HKDF(profile_key, "locator")` (not the account id). Writes carry an Ed25519
  signature by `profile_write_key = HKDF(master_key, "profile-write")`; the server stores
  `locator → write public key`, nothing about the account. Reads are by locator, without a
  session. Rotation writes a new locator and deletes the old one.
- **Groups (c).** MLS group state lives on devices; the server keeps no member list. Group
  traffic is sent as `mls` envelopes to each member device's mailbox (client fan-out, known
  residual: one connection posting N envelopes at once).
- **Event mailbox (d).** Each private event has `event_key` (shared in `event_invite`).
  `event_box = HKDF(event_key, "box")`; RSVPs, check-ins and hidden-attendance flags
  (PA-25) are sealed records posted to `POST /v2/events/box/{event_box}` with
  `SocialHub-Event: HKDF(event_key, "write")` (server stores its SHA-256). Host and guests
  read the box. Public events keep public RSVPs; members who hide attendance (PA-25) post to
  the box instead and are left out of public lists and counts for every reason alike.
- **Private posts (d).** A post body is sealed once with a random post key and stored under a
  random `post_id`; each media item has its own key. Recipients get a `post_pointer`
  `{post_id, post_key, author}` in their mailbox. Likes and comments are sealed to the author's
  mailbox.
- **Projects at a space (Marco, 23 Dec 2026; added before the freeze, PA-34).** A public project
  carries `space` or `event` and `mentions` in its public payload (public by the author's choice;
  `GET /public/projects?space=` and `?event=` read only public posts, no new column). A project for people met or
  close friends is a private post (above): the server stores only the sealed body under a random
  `post_id` (`v2_posts.kind` stays `post`, so the server can't tell it is a project). The link
  to the space lives only inside the sealed body:
  `{v:1, kind:"project", space?:{id, name?}, event?:{id, name?}, title, body, media?, audience:"met"|"close", status?}`
  (at most one of `space` and `event`; an event's own space is read from the event, never stored here).
  The `post_pointer` (sealed in the mailbox) gets two optional fields,
  `{post_id, post_key, author, kind?:"project", space?:<space id>, event?:<event id>}`, so each device keeps a local
  index `space or event id → projects` from the pointers it receives and from the bodies it has opened.
  The space page combines the public projects from the server with this local index; it never
  asks the server for the private projects of a space (no per-space lookup, no space id in any
  private request, fetch or push). Changing the space or the audience means sealing a new
  version with a new post key and sending new pointers (a removed person gets no new pointer).
  A long-lived project renews its `v2_posts` expiry from the author's device. Residual: the
  server sees the author's device fetch and renew sealed posts, but not which space they belong to.
- **Communities (d, PA-27).** Member lists are sealed to members; the server keeps public
  username and picture for admins only; hidden members are filtered on the device by the
  local contact list.
- **Wakes (a/d).** Pushes carry only `kind` and ciphertext (PA-10); reminders and Live
  Activities are scheduled by the device from decrypted data, with an opaque server wake at
  most.
- **Versions and switch-over.** New endpoints live under `/v2/`; old ones keep working
  until the forced update. A stage switch turns old writes off; a migration copies nothing
  readable across: devices re-publish into the new formats on first launch, then the old rows
  are deleted after Marco's yes.

## Stages (each shippable alone, behind a switch, staging first)

- **0 Guard rails** (first, before the rebuild): allowlist with today's violations as shrink-only
  exceptions, commit hook, required CI check, approval signatures, dump test, schema check from the migrations (CI) and at deploy.
- **a** Generic push content; QR one-time token; delete ended connections; delete delivered messages
  and their acks.
- **b** Contacts and private profiles on devices; drop `connections`/`connection_requests`.
- **c** Sealed sender for messages, groups, calls, message requests; padding; token abuse controls.
- **d** Private events, check-ins, reminders, private posts and likes.
- **e** Recovery key upgrade; safety numbers.

Switches (server settings, default off, staging first, then production with Marco's yes):

| Stage | Setting (env) | Effect |
| --- | --- | --- |
| a | `privacy_push_sealed` (`SOCIALHUB_PRIVACY_PUSH_SEALED`) | APNs alerts and VoIP pushes carry only `kind`, the generic text and ciphertext; every id is sealed to the device's notification key as `"r"`. A device without a notification key gets no VoIP push and an id-less alert. Needs the build that opens `"r"` v2 (forced update). |
| a | `privacy_qr_strict` (`SOCIALHUB_PRIVACY_QR_STRICT`) | A scan returns the public card only; the app stops putting the profile key into its QR codes (it learns the switch as `qr_private` with its contact list; while the switch is off codes carry the key as before); `GET /profile/private?code=` is refused; the private profile opens for active connections only (not pending or declined requests). |
| a | `privacy_delete_ended` (`SOCIALHUB_PRIVACY_DELETE_ENDED`) | Disconnect and block delete both connection rows, the requests and peer cards between the two and the other pair rows of PA-2 (their 1:1 chat stays until stage c; groups stay); the owners' devices rebuild their list when `active_digest` (a hash of the active peer ids, computed per request, never stored) differs. |
| a | `chat_relay_early_delete` (`SOCIALHUB_CHAT_RELAY_EARLY_DELETE`, exists) | A message is deleted once every recipient device acked and has a native copy or backup. |

Clients made by this stage never put the profile key in a QR (`k`), and rotate it on disconnect.
Old clients keep working until the forced update (few testers, Marco allows it).

## Performance

Same script before and after, on E2B against a real backend (web app and CLI), never on the dev
host. Data sets and screens as in Marco's brief (50/500/2,000 contacts; 100/1,000/10,000 private
posts; events of 20/500/5,000; chats of 10,000 messages; max-size groups; 100,000 public items).
Targets: warm screens < 100 ms p95, private feed first content < 500 ms warm, nothing > 10 % or
100 ms slower than before, message delivery p95 < 1 s. A missed target is fixed with incremental
sync, local indexes, paging, batching or background decryption, never by weakening privacy.
Results: `docs/reports/privacy-performance.md`.

## Why the code drifted from the decided architecture

- The plaintext `connections` and `connection_requests` tables were in the very first commit
  (16f5d6dc4, 14 Nov), while the specs still called the question open: "No decision has been made
  about whether the server may observe the social graph" (`security-privacy.md`) and "do not
  assume that a server-readable social graph … is acceptable until the privacy boundary is agreed"
  (`architecture.md`).
- On 28 Nov (d326e048e, a commit titled "Owner decisions") the data inventory recorded
  "Connections → kept readable (chosen)", because moving the graph to devices "is a protocol
  redesign, not a storage change", with "Revisit with the planned redesign of audience grants".
  The record does not show that Marco chose that line himself.
- Nothing tied the code to a target: no numbered requirement, no test, no schema check. Each later
  feature (calls `met_in_person`, audiences, peer cards, mutual hints, events, push payloads)
  reasonably built on the readable graph, so the gap grew without any check failing.
- The guard rails in stage 0 close exactly that gap: numbered requirements with tests, an allowlist
  every table, log line and push field must pass, and approvals only Marco can sign.
