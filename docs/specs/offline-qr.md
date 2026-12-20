# Offline in-person QR

Owner request: Marco, 20 Dec 2026, high priority for Congress. Showing your connection QR works
**offline** and appears **instantly**. Web and native (iPhone, iPad, Mac, Watch), guests and
accounts alike. The "met in person" meaning of a QR connection is unchanged.

Before this change, the app asked the server for a new code for every slot
(`POST /connections/code`, table `connection_codes`). Without internet the share screen
showed no code at all.

Code: shared format `crates/socialhub-crypto/src/qr.rs`; server `crates/socialhub-server/src/qr_keys.rs`
(keys, tag lookup, verification) and `connection_codes.rs` (inspect, scan, preview, redeem for
both code kinds), migration `0133_offline_qr.sql`; core `crates/socialhub-client-core/src/qr_codes.rs`
and `private_profile.rs` (`qr_code_local`); ops `qr_code_local` and `qr_key_ensure` in
`crates/socialhub-web-core/src/lib.rs` (Apple uses the same ops). Web: `ShareProfile.tsx`,
`backend/real.ts` (`connectionCodes.local`), `connection-qr.ts`. Apple: `LiveSession.runConnectionCodes`,
`ConnectionQR.swift`; the Watch uses the same kit session.

## Design

- **A QR signing key per device.** The device makes an Ed25519 key itself. The private key
  stays in the core's encrypted journal, the same store as the device's identity keys: sealed
  with the account master key, which on Apple is held in the Keychain and on the web in the
  sealed browser store. The device registers the public key **once while online**
  (`POST /connections/qr-keys`), together with a *tag secret* derived from the private key
  (HKDF). The server assigns an **opaque key id** (a random UUID, not the account id or
  username). Registration happens after sign-up, sign-in, pairing and guest registration, and
  again whenever the core finds the key missing or due (`connection_code`, `peer_cards_sync`).
- **The code is computed on the device for each 25-second slot**, with no network:

  ```text
  https://<origin>/connect#c=v2.<slot>.<base64url(tag ‖ nonce ‖ commitment ‖ signature)>&k=<profile key>
  ```

  - `slot` = Unix time ÷ 25 s (with the server's clock offset measured at registration).
  - `tag` (16 bytes) = HMAC-SHA256(tag secret, slot), cut to 16 bytes: the server's lookup.
  - `nonce` (16 random bytes), new for every code.
  - `commitment` (16 bytes) = SHA-256(slot ‖ nonce ‖ identity fingerprint), cut to 16 bytes.
  - `signature` = Ed25519 over `socialhub/qr/v2`, the purpose `in-person connect`, the key id,
    the slot, the nonce and the commitment.
  - `k` is the existing private-profile key (docs/specs/private-profile.md), already local.

  The app asks the core for the current code and the next seven (`qr_code_local`, `upcoming`),
  each with the local times it is shown. It rotates through them by the clock. A slow network
  call in the core (background sync) never holds up the rotation.
- **Shown at once.** The share screen draws the local code first. Online work runs in the
  background: profile publishing, and key registration or rotation. It runs at most every 10
  minutes and only while the device is online. Measured time from opening to QR: see Tests.
- **On scan** the scanner's app sends the code to the server as before (`/connections/code/inspect`,
  `scan`, `preview`, `redeem`; `/profile/private?code=`). The server:
  1. parses the code; a code more than 240 slots (100 min) from the server's slot is `410 connection_code_expired`;
  2. finds the key by the tag of that slot (an in-memory table per slot for the current slot ±1,
     built from active keys; other slots are one pass over the active keys);
  3. reads the key from the database (not revoked, not expired) and verifies the signature;
     any failure is `404 unavailable` and reveals nothing;
  4. accepts the current slot ±1 (small clock skew). A signed code from further off is
     `409 qr_clock_skew` with `skew_seconds` (positive: the showing device's clock is ahead) and
     `server_time_ms`, so the scanner can say "their clock is off" instead of failing silently;
  5. records the code (key id + nonce) in `qr_redemptions` until its window has passed and
     counts uses as before: a guest's code connects one scanner, an account's code up to ten
     (a group around one screen); the same scanner repeating a scan gets the same request;
  6. creates the "met in person" request (scan) or connection (preview + redeem) exactly as
     before (`via = 'qr'`, the scanner's sealed intro, photo confirmation, notifications).
  The scanner checks the identity the server returns against the commitment
  (`qr_codes::code_names`), as it checked the fingerprint of the old codes.
- **Rate limits move to redemption.** `limits.<tier>.qr_codes` now counts QR connections,
  for whoever shows the code (by their tier) and whoever scans (by theirs), with the same
  numbers as before (guests 10/min and 200/h, accounts 20/min and 400/h). Issuing a code costs
  nothing. Repeated scans of the same code are not counted. See [rate limits](rate-limits.md).
- **Revocation and rotation.** Signing a device out (`/auth/logout`, Settings → Devices →
  sign out one or all others) revokes its keys at once; deleting the identity deletes them.
  `DELETE /connections/qr-keys/{id}` revokes one key, and the core calls it on sign-out. Keys are
  accepted for 90 days. The device registers a new key after 30 days (and revokes the old one),
  so a device that stays offline for weeks keeps working. At most three active keys per device.
- **Watch.** The Watch is its own paired device with its own core session. It makes **its own**
  QR key on the Watch and registers it during pairing, which already needs the phone and the
  network. From then on it shows its code without the phone and without the network. We
  deliberately do not copy a key from the iPhone: a private key that never leaves the device
  that uses it can't be taken from the transfer, and the Watch's key is revoked separately when
  the Watch is signed out. A Watch paired before this release registers its key the next time
  it is online (`peer_cards_sync`).
- **Guests** work the same: a guest registers its key when its device identity is registered
  with the server (`guest_connect`) and shows codes offline afterwards.
- **Old codes for one release.** The server still issues and accepts the old `v1.` codes
  (`POST /connections/code`, without the issuance limit). Clients use them only until their key
  is registered. Scanners of this release read both. The next release removes `v1`, the
  `connection_codes` table and `connection_code_v1`. That is pending in "Follow-ups" below.

## Security review

- **Screenshot or replay.** A code is accepted only while the server's slot is within one slot
  of the code's: at most about 75 seconds after it first appeared, 50 seconds after the next code
  replaced it. Inside that window a forwarded screenshot behaves like the old server-issued code:
  it is used up after one connection for a guest, ten for an account. The one scanner who already
  used it gets only its own request back. After the window the server refuses it
  (`qr_clock_skew`, then `connection_code_expired`). Nothing in the code can be reused to make
  another code: the signature covers the slot, the nonce and the commitment, and only the device
  has the private key. The server stores redeemed nonces per key until the window has passed
  (plus 10 minutes), so the same code can't be counted afresh.
- **What the QR reveals.** No account id, no username, no device id and no stable fingerprint.
  The key id is never in the code. The tag changes every slot and only the server, which knows
  the tag secret, can link it to a key. The nonce is random, and the commitment hides the
  fingerprint behind the nonce. Two codes of the same device are therefore unlinkable to anyone
  but the server. One exception remains: the **private-profile key** (`k`) is the same in every
  code until the owner rotates it (`profile_key_rotate`). Someone who collects codes can tell
  they came from the same person, but can't read the profile with the key alone: fetching needs a
  currently valid code. This is the trade-off of carrying the key in the QR (private-profile.md).
  It could be removed later by sending the key through the server after a verified scan, sealed
  to the scanner. Old `v1` codes still name the account id and fingerprint and, for accounts, the
  username. New clients no longer add the username to any code.
- **A lying server.** The scanner checks the identity the server returns against the code's
  commitment to the fingerprint. A server swapping in other keys is caught (`verification_failed`),
  as with the old codes. The server can link codes to keys (it must, to verify them), as it could
  before.
- **Clock manipulation.** Codes are timed by the device's clock plus the offset to the server
  measured at the last registration, so a device with a wrong clock still makes current codes
  once it has been online. A device whose clock is moved forward makes codes for future slots.
  They are refused until their slot comes (`qr_clock_skew`) and are then just ordinary codes for
  that slot: moving the clock can't make a code that lasts longer. A device moved back makes
  codes the server calls old. The scanner's clock plays no part; the server's clock decides.
  The `qr_clock_skew` answer is given only for correctly signed codes, so it is no oracle for
  forgeries. The codes for the next seven slots exist in memory ahead of time (the rotation
  batch). They are never shown or stored before their slot. Someone with access to that memory
  has the private key anyway.
- **A stolen or lost device.** Signing it out from another device revokes its QR keys
  immediately. Until then it can show codes, as it could before.
- **Brute force and abuse.** Tags and signatures are 128 and 512 bits. Unknown codes cost one
  in-memory lookup per current slot and a pass over the active keys for skewed slots. Inspects,
  previews and scans keep their per-device, per-address and per-IP limits. Key registration is
  limited to 5 a minute, 20 an hour and 50 a day per identity.
- **Storage.** `qr_signing_keys` (key id, account, device, public key, tag secret, times) and
  `qr_redemptions` (key id, nonce, issuer, window end, uses) are listed in the
  [data inventory](../legal/data-inventory.md), included in the data export (without the tag
  secret) and deleted with the identity. Expired and revoked keys are removed by the worker.

## API

- `POST /connections/qr-keys {public_key, tag_secret}` → `{key_id, expires_at, rotate_after, server_time_ms}`.
- `DELETE /connections/qr-keys/{key_id}` → `{revoked}`.
- Errors on codes: `404 unavailable`, `409 qr_clock_skew {skew_seconds, server_time_ms}`,
  `410 connection_code_expired`, `409 connection_code_used`, `429 qr_rate_limited`.
- Core ops: `qr_code_local {count?}` → `{token, slot, expires_at, refresh_in_ms, clock_offset_ms,
  profile_key, upcoming:[{token, starts_at_ms, ends_at_ms, …}]}`, or `qr_key_missing`;
  `qr_key_ensure` → `{key_id, registered}`. `connection_code` returns a v2 code once a key exists.

## Tests

- Format: `socialhub-crypto` `qr::tests` (signature coverage, per-slot unlinkability, parsing).
- Server: `tests/offline_qr.rs`: offline codes and time per code; signature, slot window and
  skew; use limits and replays; rotation, sign-out and device removal revoke keys, keys per device;
  v1 still works; the scanner refuses a swapped identity. `tests/rate_limits.rs`
  `qr_connections_are_limited_at_redemption_per_tier`. `tests/device_enrolment.rs`: the Watch's key
  at pairing. Existing QR tests (`account_free`, `private_profile`, `invite_links`, `peer_cards`, `cli`,
  …) now run on v2 codes.
- Web: `tests/real/offline-qr.spec.ts`. In airplane mode (API cut and browser offline after a
  restart) the QR shows in under 100 ms (`data-qr-ms`), rotates after a slot, and a friend's
  scan of the code made offline connects. A guest gets the same.
- Apple: kit tests `testTheQRIsMadeOnTheDeviceAtOnceWithoutTheNetwork` (under 100 ms, every
  server call failing), `testWithoutAQRKeyTheServerCodeIsUsedUntilOneIsRegistered`, `testV2CodesParse`.

## Follow-ups

- Next release: remove `v1` codes (`POST /connections/code`, `connection_codes`, the v1 branches in
  `connection_codes.rs`, `connection_code_v1`, the v1 token patterns on web and Apple).
- Optional: deliver the private-profile key through the server after a verified scan, sealed to
  the scanner, so the QR carries nothing stable at all.
