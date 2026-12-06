# Post-quantum readiness: research, audit and migration plan

Status: research and audit done 5 Dec 2026; implementation status in §6; follow-up assessment,
AES-256 calls and cheaper audience rotations in §7.

## 1. What actually happened ("encryption has been broken")

Short answer: **no encryption in use today was broken.** Nothing that SocialHub (or anyone) uses was
shown to be breakable in practice. Three related events from 30 Nov to 3 Dec 2026 caused the headlines:

1. **Anthropic's lattice papers (published 30 Nov / 1 Dec).** Four papers ([repository](https://github.com/anthropics/formal-math/tree/main/lattices))
   describe a **quantum**, quasi-polynomial-time algorithm for certain structured (Ring- and
   Module-) lattice problems, the problem family under **ML-KEM (FIPS 203)** and **ML-DSA (FIPS 204)**.
   - It is a **theoretical, asymptotic** result, not a demonstrated break. In the repository's own words, "the
     algorithms are not practical for the parameter sets of ML-KEM and ML-DSA".
   - The cost for the real parameter sets is "galactic": the [CIRG statement](https://cirg.org/statements/1/)
     says even about 2^1000 quantum operations would be below its cost for the smallest sets.
   - It needs a large quantum computer. Anthropic found **no improvement in classical attacks**
     on mainstream lattice schemes.
   - Anthropic said it "lowers our long-term confidence in structured lattices". Outside
     cryptographers agree: Peikert says our uncertainty about future algorithms has grown, and
     Micciancio and Stehlé say not to panic or slow the transition. CIRG recommends the highest
     security level each application can bear, **hybrids that combine different mathematical
     foundations**, and crypto-agility.
   - Sources: [Nextgov](https://www.nextgov.com/cybersecurity/2026/12/anthropic-research-raises-questions-about-security-post-quantum-encryption/417476/), [Al Jazeera](https://www.aljazeera.com/economy/2026/12/1/anthropic-unveils-algorithm-that-could-theoretically-break-post-quantum-enc), [CNBC](https://www.cnbc.com/2026/12/01/anthropic-ai-math-security-shortcut.html).
2. **NSA advisory PP-26-4956, "Immediate Actions to Push Toward Post-Quantum" (2 Dec).**
   - It tells national-security-system operators to speed up the PQC move: inventory crypto,
     TLS 1.3 with PQ or hybrid key exchange (hybrid per RFC 10024, X25519MLKEM768), PQ PKI,
     and firmware updates.
   - It names ML-KEM-1024 and ML-DSA-87 (CNSA 2.0) and gives the harvest-now-decrypt-later risk as the reason.
   - It names no broken algorithm. The companion statement says recent AI advances "do not present an
     immediate and widespread threat".
   - Sources: [summary](https://postquantum.com/security-pqc/nsa-post-quantum-advisory/), [Breaking Defense](https://breakingdefense.com/2026/12/nsa-urges-immediate-shift-to-post-quantum-encryption-for-national-security-systems/).
     The NSA PDF itself refused automated fetching.
3. **Joint industry statement (2–3 Dec).** Amazon, Anthropic, Apple, Cloudflare, Google,
   Microsoft, OpenAI and Oracle (Meta in some lists) "strongly support the guidance ... to move to
   the algorithms in the NIST PQC standards and to accelerate the migration as soon as possible"
   ([Anthropic](https://www.anthropic.com/news/joint-statement-post-quantum-cryptography),
   [Fortune](https://fortune.com/2026/12/03/amazon-apple-openai-anthropic-and-other-top-ai-and-tech-companies-urge-moving-to-stronger-encryption-as-soon-as-possible-in-rare-joint-statement/)).

**RSA / elliptic curves:** no public break, by quantum computer or by AI.
- As of November 2026 the public record of RSA keys broken by a quantum computer is zero
  ([fact check](https://iotdigitaltwinplm.com/factcheck-quantum-broke-rsa-2048-viral-claims-2026/)).
- Resource estimates keep falling: under 1 million physical qubits for RSA-2048 (Gidney 2025),
  and under 1,200 logical qubits for 256-bit curves (2026). A Sandia/Quantinuum measurement in
  September 2026 still put today's machines more than 100,000× short of RSA-2048.
- Some practitioners now assume 256-bit curves are weaker than thought, for planning only. Nobody has
  shown it publicly.
- NIST IR 8547 (final, Oct 2026) deprecates RSA, ECDH and EdDSA after 2030 and disallows them after 2035.

**What it means for SocialHub.**
- Nothing is broken today. But every X25519 key exchange we run can be **recorded now and decrypted once a
  large quantum computer exists** ("harvest now, decrypt later").
- An end-to-end encrypted social app keeps private posts, chats, address books and the account master key
  for years, so the move to post-quantum key exchange is due now.
- Because the new doubt is about lattices, the right move is **hybrid**: X25519 plus ML-KEM. That is
  never weaker than today, and stays safe if either half falls.

## 2. Inventory: every place SocialHub uses cryptography

Almost all cryptography runs in one Rust crate, `crates/socialhub-crypto`.
- It has a JSON op dispatcher (`request`) plus byte APIs for media chunks and call frames.
- The shared client core (`socialhub-client-core`) calls it for the CLI/TUI, for web (compiled to WASM in
  `socialhub-web-core`) and for Apple (UniFFI in `socialhub-apple-core`).
- So web and Apple run the same Rust crypto. Native crypto on the platforms is limited to local
  storage keys, call frames and TLS.

Quantum risk legend:
- **Shor (H)** = asymmetric primitive whose recorded traffic a future quantum computer can decrypt (harvest risk).
- **Shor (live)** = signature or auth, forgeable only while a quantum computer is running, so there is no harvest risk.
- **OK** = symmetric 256-bit or hash; Grover halves the strength to 128 bits, which is fine.
- **128** = 128-bit symmetric; Grover leaves about 64 bits of quantum work, which NIST still rates
  category 1, but it deserves a look.

| # | Where (code) | Purpose | Algorithm, key size | Quantum risk |
|---|---|---|---|---|
| 1 | `socialhub-crypto` `seal`/`open` (`lib.rs`) | Generic envelope for every stored secret: vault, records, post bodies, profiles, contact records, transcripts, stickers, recovery | XChaCha20-Poly1305, 256-bit key, HKDF-SHA256 over a canonical context | OK |
| 2 | `password_wrap` | Master key wrapped by the password | Argon2id (64 MiB, t=3, p=4) → 256-bit key → #1 | OK (offline guessing depends on the password) |
| 3 | `prf_wrap` (`client-core/passkeys.rs`) | Master key wrapped by the passkey PRF output | WebAuthn PRF (HMAC-SHA256 in the authenticator, 32 bytes) → HKDF-SHA256 → #1 | OK |
| 4 | WebAuthn assertions (`server/passkeys.rs`) | Passkey login | P-256 ECDSA / Ed25519 (authenticator's choice) | Shor (live) |
| 5 | Recovery key (`client-core/recovery.rs`) | Optional user-held unlock | Random 256-bit key → #1 | OK |
| 6 | Account `auth` key (`create_bundle`, `sign`) | Login challenge signature | Ed25519 | Shor (live) |
| 7 | Account `signing` key (`packet`, `verify_packet`) | Signs every packet: posts, audience manifests, grants, met requests, peer cards, key packages, chat messages, profile ciphertexts | Ed25519 | Shor (live), plus long-term authenticity of old posts |
| 8 | Account `receiving` key + `grant_wrap`/`grant_open` (HPKE RFC 9180 Base, DHKEM(X25519, HKDF-SHA256), ChaCha20-Poly1305) | Seals keys to a person: **audience keys** (met + close friends; real or decoy), self-grants for posts, **met requests and message requests**, **invite-link introductions**, **peer cards** (private names) | X25519 | **Shor (H)**: everything behind these grants (all private posts, names, first messages) |
| 9 | Device pairing (`client-core/pairing.rs`, `approve_pairing`) | **Sends the account master key and bundle** to a new device | Ephemeral X25519 HPKE (#8), match code = SHA-256 of the request | **Shor (H), highest impact**: a recorded pairing gives the whole account |
| 10 | Audience rotation (`audience.rs`) | New audience version per removal or close-friends change; packets to every met person | Random 256-bit key, delivered via #8; key check SHA-256; chain sealed with #1 | OK itself, but delivery is #8 |
| 11 | Per-post and per-file media keys (`stream` module, `media_chunk`) | Chunked AEAD for photos, videos, voice, files | Random 256-bit file key, HKDF-SHA256, XChaCha20-Poly1305 STREAM, 1 MiB chunks | OK (keys travel via #1/#8/#12) |
| 12 | MLS, OpenMLS 0.9 (`socialhub-crypto/src/mls.rs`, default adapter `openmls`) | 1:1 and group chats, chat archive exporter, call keys | Suite 0x0001 `MLS_128_DHKEMX25519_AES128GCM_SHA256_Ed25519`: X25519 HPKE, AES-128-GCM, SHA-256, Ed25519 | **Shor (H)** on welcomes/commits; AES-128 is "128" |
| 13 | MLS, mls-rs 0.56 (`rs_request`, adapter `mls-rs`) | Alternative adapter (tests and comparison; no production client selects it) | `CURVE25519_AES128` (same as #12) | Shor (H) |
| 14 | Chat archive (`archive_epoch`) | 30-day server recovery of chat history | MLS exporter (#12) → 256-bit key → #1 | Inherits #12 |
| 15 | Calls (`socialhub-crypto/src/calls.rs`, web `calls/frame-worker.ts`, Apple `WebRTCCallMedia.swift`) | Call secret from the MLS archive key; SFrame-style frame cryptor; emoji security code | HKDF-SHA256 → **AES-128-GCM** frame keys (format of LiveKit/Apple `RTCFrameCryptor`) | Key exchange inherits #12; frames are "128" |
| 16 | Share links (`server/share_links.rs`) | Link to one post; post key in the URL fragment | 256-bit key in the `#` fragment, signed ciphertext, server stores SHA-256 of the token | OK |
| 17 | Invite links (`client-core/invite_links.rs`) | `/i/<token>#f=<fingerprint>&n=…`; token = SHA-256(master ‖ version), introduction sealed with #8 | SHA-256, HPKE X25519 | Fingerprint OK; introduction Shor (H) |
| 18 | Rotating connection QR codes (`server/connection_codes.rs`) | 25 s server-signed tokens | HMAC-SHA256 | OK |
| 19 | Private profile behind the QR (`client-core/private_profile.rs`) | Profile sealed with a 32-byte profile key carried in the QR code; to contacts via peer card (#8) | #1 with a 256-bit key | OK in the QR; peer-card delivery Shor (H) |
| 20 | Contact records and sync (`contact_sync.rs`, `contact_model.rs`) | Owner-only encrypted contact book | Account-data key under the master → #1 | OK |
| 21 | Sticker packs (`stickers.rs`) | Custom packs, keys in the owner's records | #1 / #11 | OK |
| 22 | Voice messages and transcripts (`transcripts.rs`) | Audio as chat media (#11), transcripts as padded records | #1 / #11 | OK |
| 23 | Identity fingerprint, pinning (`identity_fields`, `pin`) | Detect key changes; invite-link and verification fingerprint | SHA-256 over the canonical public keys | OK, but must cover any new PQ keys |
| 24 | Server-side keyed hashes (`server/security.rs`) | Email, IP and follower pseudonyms | HMAC-SHA256 with a server key | OK |
| 25 | Device registration proof of work | Anti-abuse | SHA-256 work target | OK |
| 26 | Web device storage (`backend/core.worker.ts`) | Master key at rest in IndexedDB | Non-extractable AES-256-GCM WebCrypto key | OK |
| 27 | Apple device storage (Keychain, `ContactSupport.swift`, `WatchStore.swift`) | Master key and caches at rest | Keychain + AES-256 / HKDF-SHA256 (CryptoKit) | OK |
| 28 | Web Push (`server/webpush.rs`) | Reminder notifications | RFC 8291: P-256 ECDH + AES-128-GCM; VAPID ES256 | Shor (H), but the payload is only random ids |
| 29 | APNs VoIP push (`server/apns.rs`) | Incoming calls | TLS to Apple + ES256 JWT; payload only ids | Shor (live) / TLS |
| 30 | Inbound TLS (host Caddy 2.10, Go 1.26, `infra/staging/site.caddy.example`) | API and web | TLS 1.3, Go defaults | Go 1.24+ offers **X25519MLKEM768** by default; see §5 |
| 31 | Outbound TLS from server and CLI (reqwest/lettre/sqlx on rustls 0.23 **with `ring`**) | CSAM and moderation provider uploads, SMTP, APNs, web push, CLI → API | X25519 / P-256 ECDHE | **Shor (H)**: the CSAM/moderation transport carries **plaintext images**; `ring` has no ML-KEM |
| 32 | CSAM and moderation transport (`server/csam.rs`, `moderation*.rs`, `ai_detect.rs`) | Scanning before storage | Outbound TLS (#31) | See #31 |
| 33 | Apple app TLS (URLSession) and browsers | Clients → API | iOS/macOS 26 and current Chrome/Firefox/Safari offer X25519MLKEM768 | Hybrid whenever the server side agrees |

## 3. Standards and what the libraries support today

**Standards.**
- NIST FIPS 203 (ML-KEM), 204 (ML-DSA) and 205 (SLH-DSA, hash-based) are final (Aug 2024).
- Hybrid key exchange is the deployed norm:
  - TLS X25519MLKEM768 (RFC 10024; default in Chrome, Firefox, Safari on iOS 26, Cloudflare, Go ≥ 1.24, OpenSSL ≥ 3.5)
  - Signal PQXDH and SPQR (triple ratchet, ML-KEM-768)
  - Apple iMessage PQ3 (Kyber-1024 + P-256)
  - HPKE with X-Wing (X25519 + ML-KEM-768, `draft-connolly-cfrg-xwing-kem-11`; HPKE KEM id **0x647a** in `draft-ietf-hpke-pq-05`)
- MLS: `draft-ietf-mls-pq-ciphersuites-08` (18 Nov 2026) defines hybrid suites:
  - 0x0010 / 0x0011: MLKEM768X25519 with AES-128/SHA-256 or AES-256/SHA-384, Ed25519
  - 0x0020: + ML-DSA-44
  - 0x0021 / 0x0022: pure ML-KEM with ML-DSA

**Rust libraries (checked in source).**
- **OpenMLS 0.9 + `openmls_rust_crypto` 0.6** (our versions), with feature `draft-ietf-mls-pq-ciphersuites`:
  - Supports `MLS_128_MLKEM768X25519_AES256GCM_SHA384_Ed25519` (OpenMLS **provisional** code point
    0x004E; the draft's 0x0011), plus ML-DSA and pure-ML-KEM suites.
  - The code points differ from draft -08, so they are wire-stable only between OpenMLS clients.
    All SocialHub clients run the same core, so that is acceptable, but a later code-point change
    needs a versioned migration (see §4).
  - KEMs come from `hpke-rs-rust-crypto` (RustCrypto `ml-kem` 0.3 / `x-wing` 0.1; FIPS 203 final,
    **not independently audited**).
  - `openmls_libcrux_crypto` 0.4 (formally verified libcrux ML-KEM) offers only the X-Wing/ChaCha
    suite 0x004D and no ML-DSA.
  - Checked: builds for `wasm32-unknown-unknown`.
- **mls-rs 0.56 / `mls-rs-crypto-rustcrypto`**: no PQ suites. `ML_KEM_768_X25519` (private code
  point 65100) exists only with the aws-lc (C) provider, which does not build for the browser.
- **HPKE:** `hpke-rs` 0.7 (Cryspen; what OpenMLS uses) supports X-Wing (0x647a), ML-KEM-768 and
  ML-KEM-1024 with either the RustCrypto or the libcrux backend. rozbb `hpke` 0.15 adds the same
  (we use 0.13, X25519 only).
- **Signatures:** RustCrypto `ml-dsa` 0.1 (unaudited), `libcrux-ml-dsa` (partly verified).
- **TLS:** rustls 0.23 with the `aws-lc-rs` provider puts **X25519MLKEM768 first by default**; the
  `ring` provider we use has no PQ groups.

**Platforms.**
- **Apple CryptoKit (iOS/macOS 26):** `MLKEM768`, `MLKEM1024`, `XWingMLKEM768X25519` (draft -06),
  `MLDSA65`, `MLDSA87` (no ML-DSA-44), and HPKE `XWingMLKEM768X25519_SHA256_AES_GCM_256`. URLSession
  negotiates X25519MLKEM768.
- **WebCrypto:** ML-KEM / ML-DSA are only a Chrome dev trial behind a flag, and Safari and Firefox
  have not shipped them. The browser must use our Rust core in WASM, which it already does.

## 4. Recommendation and migration plan

Principle: **hybrid everywhere a key is exchanged or wrapped** (classical + ML-KEM, never weaker
than today), **versioned formats** (crypto-agility), **downgrade resistance** (a peer or server
cannot strip the PQ part), and **migration on unlock** (no user action).

1. **Hybrid receiving key (X-Wing) and grant v2.**
   - Every account gets a second receiving key, X-Wing (X25519 + ML-KEM-768), next to the old X25519 key.
   - `grant_wrap` produces format **v2**: HPKE (draft-ietf-hpke-pq) with KEM X-Wing 0x647a,
     HKDF-SHA256 and ChaCha20-Poly1305, via `hpke-rs` (same backend as OpenMLS).
   - v1 grants keep opening forever, so stored data stays readable.
   - Covers audience keys, self-grants, met and message requests, invite introductions and peer
     cards in one place.
   - Why ML-KEM-768 inside X-Wing and not 1024:
     - X-Wing is the only standardised hybrid with X25519, and has a security proof and test vectors.
     - The X25519 half is the hedge against lattice doubts.
     - It matches TLS, MLS drafts, Signal and CryptoKit.
     - The format carries the KEM id, so moving to an ML-KEM-1024 hybrid later is a new KEM id,
       not a redesign.
2. **Hybrid identity signature key (ML-DSA-65) and a signed PQ binding.** The account publishes
   `pq` = {X-Wing public key, ML-DSA-65 public key}, signed by the existing Ed25519 signing key
   **and** by the new ML-DSA-65 key.
   - Peers pin it like the other identity keys.
   - A pinned identity without `pq` may gain one only if the binding verifies against the
     **already pinned** Ed25519 key.
   - A pinned identity that has `pq` and loses it is rejected as `identity_changed`
     (downgrade).
   - The identity fingerprint (invite links, verification) covers `pq`. Old fingerprints still
     match through the same signed-upgrade rule.
3. **Downgrade rule for grants.** When the recipient's pinned identity has `pq`, the core
   wraps **only** v2 (`require_pq`); a v1 grant to such a recipient is refused.
4. **Pairing v2.**
   - The new device creates an **X-Wing** pairing key. The server stores it.
   - To keep the QR short, the URL fragment carries only a SHA-256 commitment to it instead of the
     1,216-byte key. The match code covers the full key (unchanged formula), so the approving
     device can only show a matching code after fetching and checking the real key.
   - The approving device fetches the key, checks the commitment and wraps the master key with grant v2.
5. **MLS.**
   - New adapter `openmls-pq` with `MLS_128_MLKEM768X25519_AES256GCM_SHA384_Ed25519`. This is
     hybrid key exchange, and it also moves the chat AEAD and exporter from AES-128/SHA-256 to
     AES-256/SHA-384.
   - New devices publish key packages for it.
   - New chats use it when every member device has a PQ key package. When a pinned member has `pq`
     but no PQ package, the chat waits (`peer_key_package_pending`) instead of falling back.
   - Existing chats keep working, because OpenMLS reads the suite from the group state.
   - mls-rs stays classical. Its PQ suite exists only with the aws-lc C provider, which does not
     build for the browser. It is used only in tests and comparisons; this is documented as a gap.
6. **Calls.**
   - Key exchange becomes hybrid through MLS (5), and frame keys derive from the AES-256/SHA-384
     MLS exporter.
   - The frame cipher stays **AES-128-GCM**. That is the format of Apple's `RTCFrameCryptor` and
     LiveKit's E2EE.
   - Grover against AES-128 needs about 2^64 *sequential* quantum operations, which NIST rates
     category 1. Calls are not stored.
   - Revisit when the frame cryptors offer 256-bit keys.
7. **Signatures.** Per-post and per-packet signatures stay **Ed25519** for now.
   - Forging needs a quantum computer that is *running*; recorded traffic gives an attacker nothing to forge.
   - Hybrid packet signatures would add 3.3 KB to every post, grant and message (about 17 MB for the
     5,050-post benchmark).
   - The ML-DSA key is pinned **now** through (2), so a later "packet v2" with a hybrid signature
     can be switched on without a trust gap.
   - SLH-DSA (hash-based, no lattice assumption) is the candidate for rare, long-lived
     signatures (identity binding) if lattice confidence drops further.
8. **TLS.**
   - Inbound: Caddy 2.10 with Go 1.26 negotiates X25519MLKEM768 by default; verify, and pin it in
     the Caddy example.
   - Outbound (server, CLI and the Apple app's Rust transport): offer X25519MLKEM768 first.
     rustls ships it only on `aws-lc-rs`, whose C sources carry OpenSSL/SSLeay licence terms
     (incompatible with AGPL-3.0, see `licence-agpl.md`), so SocialHub composes the standard
     group itself from rustls's `ring` X25519 and libcrux ML-KEM-768 (§5). This covers object
     storage, CSAM and moderation uploads, APNs, link previews and the CLI. SMTP (lettre) keeps
     its own rustls config for now (gap, §6).
   - Web Push payload encryption (RFC 8291, P-256) cannot be changed by us. It only carries
     random ids; that is documented and accepted.
9. **Migration of existing keys and data.**
   - On unlock, a classical account generates its PQ keys, adds them to the vault (sealed with the
     master), signs the binding and uploads it.
   - Audience versions remember whether every grant was v2 (`pq` flag in the signed manifest).
   - As soon as all current audience members have PQ keys, the author rotates that audience once
     ("PQ catch-up rotation"), so new posts no longer depend on a recorded X25519 grant.
   - Old posts and recorded old grants cannot be protected after the fact, and nothing can recall
     harvested data. That is why to ship now.
   - Existing chats move to the PQ suite when they are next re-established. New chats are PQ from
     the start.
10. **Size and performance.**
    - X-Wing: public key 1,216 B, ciphertext 1,120 B.
    - ML-DSA-65: public key 1,952 B, signature 3,309 B.
    - A grant grows from about 80 B to about 1.2 KB raw (about 1.6 KB in JSON).
    - Audience rotation at 5,000 people uploads about 9–10 MiB instead of 2.2 MiB, and costs
      roughly 0.1–0.2 ms of X-Wing per grant natively, more in WASM. Measured numbers are in §6.
    - The identity record grows by about 7 KB, once per contact.
    - QR codes and share or invite links do **not** grow: they carry symmetric keys and digests,
      and pairing uses a commitment.
    - MLS key packages grow by about 1.2 KB, and welcomes and commits by about 1.1 KB per recipient leaf.

### Decisions for Marco (defaults chosen; nothing blocks)

- **ML-KEM level:** X-Wing (ML-KEM-768 + X25519) as above. The alternative is a non-standard
  X25519 + ML-KEM-1024 hybrid, which follows NSA CNSA 2.0 more literally but costs about 40% more
  bytes and needs a custom combiner. Default: 768 hybrid, revisit if lattice results improve.
- **Post signatures:** stay Ed25519 for now (above); hybrid packet signatures can be switched on later.
- **Existing chats:** stay classical until re-established (no forced reset of test chats).

## 5. Server TLS check

**Inbound (measured, 5 Dec 2026).** Staging's Caddy (Go TLS) negotiates **X25519MLKEM768**.
The check used `cargo run -p socialhub-crypto --features tls --example tls-probe -- <host>`, a
rustls client that offers *only* the hybrid group, so a completed handshake proves both that the
server supports it and that SocialHub's own implementation interoperates. Results:

| Server | Negotiated group |
|---|---|
| Staging API (Caddy, Go) | X25519MLKEM768 |
| cloudflare.com | X25519MLKEM768 |
| www.google.com | X25519MLKEM768 |

Browsers (Chrome 131+, Firefox 132+, Safari 26) and Apple's URLSession on iOS 26 already offer
the hybrid by default, so web and system traffic to Caddy is hybrid with no configuration. Caddy
needs no setting: Go 1.24+ prefers X25519MLKEM768. `infra/staging/site.caddy.example` keeps
Caddy's defaults on purpose, because listing `curves` there would *replace* the default list.

**Outbound and native clients.** `socialhub_crypto::tls` adds a rustls key-exchange group for
X25519MLKEM768 (draft-ietf-tls-ecdhe-mlkem, group 0x11EC):

- client share: ML-KEM-768 encapsulation key ‖ X25519 key (1,216 bytes)
- server share: ciphertext ‖ X25519 key (1,120 bytes)
- secret: ML-KEM secret ‖ X25519 secret

The X25519 half is rustls's own `ring` group, which keeps its all-zero check. ML-KEM is libcrux,
which is formally verified. The group also offers a plain X25519 share from the same key
(`hybrid_component`), so a classical-only server costs no extra round trip. The provider lists it
first and keeps X25519 and the NIST curves as fallbacks. It is used by:

- the native transport of the shared core (CLI and the iOS/macOS app);
- link previews;
- every outbound `reqwest` client of the server (`socialhub-server/src/http.rs`).

## 6. Implementation status

Landed on `main` (commits "Crypto: X-Wing hybrid grants…" and "Post-quantum: hybrid identities,
grants, pairing, MLS migration and TLS"). All crypto lives in the shared Rust core, so the web
(WASM), the iOS/macOS app (UniFFI) and the CLI get the same behaviour from one implementation.
There is no separate CryptoKit path to keep in sync.

| Plan item | Status |
|---|---|
| 1. X-Wing receiving key, grant v2 | Done. `grant_wrap` seals v2 for a 1,216-byte key; v1 still opens. Every grant site goes through `wrap_for`/`open_grant`. |
| 2. ML-DSA-65 key, signed PQ identity | Done. `bundle.pq`/`person.pq`, signed by Ed25519 and ML-DSA-65 over account id + all keys; verified by client and server; stored immutably (`accounts.pq_identity`, migration 0041). |
| 3. Downgrade rule | Done. A pinned or verified PQ identity forces `require_pq`; a later response without `pq` is filled from the pin, and a different one is `identity_changed`. The server refuses to drop or replace a stored PQ identity. |
| 4. Pairing v2 | Done. X-Wing pairing key, `sha256:` commitment in the link (the link stays QR-sized, under 200 characters), key fetched by pair id and checked, grant v2 for the master key, `require_pq` on open. Legacy 32-byte pairing keys still work. |
| 5. MLS | Done. New chats use `openmls-pq` (0x004E); devices publish packages for both suites; `recover_chat` moves a classical chat to the hybrid suite (one-way, owner-only server step) once every member device has a hybrid package, otherwise it keeps the suite so recovery never fails. **Gap:** mls-rs stays classical (test/comparison adapter only). |
| 6. Calls | Done, revised in §7: frames are AES-256-GCM, and call keys come only from hybrid MLS chats. |
| 7. Signatures | As decided: packet and post signatures stay Ed25519; the ML-DSA key is pinned now. |
| 8. TLS | Done (§5). **Gap:** SMTP via lettre still uses its own classical rustls config. Email carries no end-to-end secrets. Web Push (P-256, RFC 8291) is fixed by the standard. |
| 9. Migration | Done. Accounts migrate at their next sign-in (`ensure_pq_identity`; a race with another device adopts that device's keys). Audiences track whether every grant is v2 (`pq` in the signed manifest) and rotate once when every connection has a PQ identity. |
| 10. Sizes/performance | Measured below. |

Tests:

- `crates/socialhub-crypto/tests/pq.rs`: X-Wing draft test vectors; interop with an independent
  X-Wing HPKE (RustCrypto); sizes, context binding and tampering; `require_pq` downgrade guard;
  ML-DSA-65; the hybrid MLS suite in use and not mixable with the classical one.
- `crates/socialhub-crypto/src/tls.rs`: the hybrid TLS group, including tampering and the
  all-zero X25519 share.
- `crates/socialhub-server/tests/post_quantum.rs`: end to end against the real server and
  database. Covers identity publishing and immutability, hybrid audience grants, a server
  hiding a PQ identity (no downgrade), migration of a pre-PQ account at sign-in, pairing
  commitments, a tampered link, an X25519 envelope swap, hybrid chats and the one-way upgrade of
  old chats on recovery.
- The web-core end-to-end suite (WASM core, server and CLI) and the Apple core tests run the same
  core. Interop between web, Apple and the CLI therefore runs one implementation on three
  transports.

Results and benchmarks: see "Measurements" below.

### Independent review (5 Dec 2026)

A separate review agent read the full diff against the threat model (malicious server, recording
attacker, malicious peer) without seeing this report's conclusions. It confirmed the following
as correct:

- the TLS group (share order, sizes, secret order, validation);
- the grant v1/v2 dispatch and `require_pq`;
- the pinning rules and the identity message;
- the server-side immutability of `pq_identity`;
- the pairing commitment;
- the vault check and the additive migration.

Its findings and what was done:

| # | Finding | Outcome |
|---|---|---|
| 1 | Existing connections never re-fetched a peer that migrated, so they kept sealing X25519 grants to it | Fixed: adding a PQ identity bumps every connection row showing the account (same pattern as interests), so peers re-pin it at their next sync. Test `connections_learn_a_migrated_peers_pq_identity`. |
| 2 | A server could report `openmls` for a hybrid chat and steer recovery back to classical | Fixed: the device remembers hybrid chats (`chat_suites`) and corrects such a report instead of following it. A device that never saw the chat (all devices lost) still trusts the server's suite; that is classical-strength only for an active attacker. |
| 3 | Classical fallback packages could fill the 64-package pool and block hybrid ones | Fixed: the server keeps at most two unclaimed classical packages per device; extra ones are answered `stored:false` and dropped by the client. Tested. |
| 4 | The catch-up rotation trusted an unsigned or stale `pq` flag; flag stripping could cause endless rotation | Fixed: only a manifest signed by the account counts (an edited one is ignored, so no churn). The server refuses an X25519 grant into the current version of a flagged kind (`409 pq_audience_version`), and the client rotates that kind instead. |
| 5 | Older clients: fingerprints now cover `pq`; new chats required hybrid packages | Chats: fixed (a chat with someone without a PQ identity uses the classical suite; tested). Fingerprints: kept covering `pq` (a hash binding is stronger than the Ed25519 binding). New clients still accept old classical fingerprints. Only TestFlight builds from before this change fail to verify a migrated person's code, so updating the app is required. |
| 6 | Pairing by typed code approved whatever key the server returned | Fixed: the core recomputes the match code over the returned key, requires an X-Wing key (older devices must use the link: `pairing_needs_link`, with a message on web and Apple) and returns the commitment. Tested. |
| 7 | Possible endless recursion on repeated `409` | Not a bug: `unlock` does not call `ensure_pq_identity` (only sign-in does), and the retry is bounded to two attempts. |
| 8 | The adapter upgrade is recorded before the group is rebuilt | Accepted: the chat was being recovered anyway, and a retry continues on the hybrid suite (item 2). |
| 9 | Zeroization gaps in the TLS group | Fixed: the ML-KEM private key is moved out of the key pair and wiped on drop, and the server-side secret is wiped. The by-value seed arrays libcrux takes remain short-lived stack copies. |
| 10 | Informational: first-sight pins bind PQ keys through Ed25519 only; `x-wing` names no draft; guests registered before PQ don't migrate while anonymous | Documented. X-Wing draft-06 and the final draft are wire-identical (verified with the -11 test vectors), and a later change would get a new `kem` value. Guests get PQ keys when they create an account. |

The review also uncovered a functional gap that the first E2B run confirmed: the server's
envelope checks accepted only v1 grants. They now accept exactly the v2 shape (`kem`
`x-wing`, 1,120-byte `enc`), and audience creation allows 40 MiB (10,000 hybrid grants are
about 24 MB).

### Test results (E2B, 5 Dec 2026)

- `E2B rust-test passed 4fcbb5de51fc 26m31s` (all workspace tests, including
  `post_quantum.rs`, the CLI and the browser parity harness).
- `E2B rust-lint passed 33bd569dc768 1m49s`.
- `E2B web-core failed(1) 33bd569dc768 35m37s`: 64 passed, 19 failed. The same suite on the
  commit before this work (49986f5e) had 60 passed and 23 failed; none of the 19 is new, and four
  of those older failures now pass. They are guest, demo-sample, tab and feed-seeding specs
  unrelated to encryption, left to their owners.
- `E2B bench passed 5d566f379fd7 14m11s` (below).

### Measurements

`scripts/e2b.sh bench` on 5d566f37 (E2B, 8 vCPU, release build; `E2B bench passed 5d566f379fd7
14m11s`). Each audience scenario runs twice on fresh servers: readers with a PQ identity (every
grant hybrid, as for current accounts) and readers from before PQ identities (X25519 grants),
with the same client code.

Primitives (native, per operation):

| | Classical | Hybrid | Factor |
|---|---|---|---|
| Grant wrap per recipient | 104 µs (X25519 HPKE) | 134 µs (X-Wing) | 1.3× |
| Grant open | 78 µs | 159 µs | 2.0× |
| Grant as stored (JSON) | 140 B | 1,607 B | 11.5× |
| Identity signature | Ed25519 sign 40 µs, verify 49 µs | ML-DSA-65 sign 746 µs, verify 231 µs | once per account / pin |

Audience keys (time is end to end against the server; upload is what the author's device sends):

| Scenario | Readers | Pre-PQ readers | PQ readers |
|---|---|---|---|
| Initial grants (met + close) | 1,000 | 238 ms, 450 KiB | 325 ms, 1.84 MiB |
| | 5,000 | 1.24 s, 2.19 MiB | 1.75 s, 9.19 MiB |
| Rotation after a removal (met), eager | 1,000 | 468 ms, 0.88 MiB | 655 ms, 3.67 MiB |
| | 5,000 | 2.35 s, 4.39 MiB | 3.41 s, 18.4 MiB |
| Close-friend demotion (close rotation) | 5,000 | 1.40 s, 2.22 MiB | 1.95 s, 9.21 MiB |
| Grant keys to one newly met person | 5,000 | 132 ms, 3.6 KiB | 172 ms, 13.6 KiB |
| Post without rotation | 5,000 | 26 ms | 31 ms |

What this means:

- Posting, reading and adding one connection barely change: one hybrid grant is 1.5 KiB.
- Whole-audience operations (initial share, rotation after removing someone) cost about 1.4×
  the time and 4.2× the upload. At 5,000 readers a rotation uploads 18.4 MiB and takes 3.4 s on
  this machine (2.3 s classically). The 2 s target for a 5,000-reader rotation was already
  missed by the classical run and is missed by more now. The upload fits the 40 MiB audience
  limit up to about 10,000 readers.
- The grant is 11.5× larger than the classical one only because of the 1,088-byte ML-KEM
  ciphertext (plus the X25519 share); the base64 JSON adds a third. A binary encoding would save
  about 25 % and is not worth a format change now.
- Possible later work if large audiences become common: send rotations in parallel batches
  (the time is mostly upload and server inserts, not crypto: 0.19 ms per recipient on the
  client).

## 7. Follow-up (5 Dec 2026): is hybrid still right, AES-256 calls, cheaper rotations

### 7.1 Assessment of the news since §1

What was checked (news from the last weeks, up to 5 Dec 2026):

- **Reported breaks.** No deployed encryption was broken. No quantum computer has factored any
  RSA key of a deployed size; the 2026 factoring records are classical. The "RSA broken"
  headlines of late November were misreadings of Anthropic's lattice papers (§1).
- **The lattice papers** ([The Hacker News](https://thehackernews.com/2026/12/anthropics-ai-discovers-new-attack-on.html)):
  a quasi-polynomial *quantum* algorithm for some Ring/Module-LWE problems. CIRG (21
  cryptographers) and the UK NCSC say it is no threat to ML-KEM or ML-DSA at real parameter
  sizes ("galactic" cost); brute force would be faster. It does lower long-term confidence in
  structured lattices, which is the reason to keep a non-lattice partner (X25519) in the hybrid.
- **Quantum hardware.** IBM reported 70 error-corrected logical qubits in an unreviewed preprint
  ([ScienceDaily](https://www.sciencedaily.com/releases/2026/11/261123231244.htm)); reviewers note
  these are error-*detected* qubits, not fault-tolerant ones. Resource estimates for RSA-2048 keep
  falling (about 100,000 physical qubits in a March 2026 vendor estimate,
  [report](https://www.fanaticalfuturist.com/2026/03/using-quantum-computers-to-break-global-encryption-just-got-10-times-easier/)),
  but today's machines are orders of magnitude short. "Harvest now, decrypt later" remains the
  real risk for stored data.
- **NIST.** IR 8547 is final (October 2026,
  [summary](https://quantumcomputingreport.com/nist-releases-final-ir-8547-establishing-definitive-post-quantum-cryptography-transition-timeline-and-deprecation-schedules/)):
  quantum-vulnerable algorithms (RSA, ECDH, EdDSA) are deprecated after 2030 and disallowed after
  2035; ML-KEM-768 is the recommended default; HQC is still being standardised. No change to
  ML-KEM.
- **BSI.** TR-02102-1 version 2026-01
  ([summary](https://postquantum.com/security-pqc/bsi-tr-02102-cryptographic-guideline-update/))
  recommends **hybrid** key establishment (classical plus PQ KEM), classical-only key agreement
  only until the end of 2031, and AES with 256-bit keys where long-term protection matters.
- **NSA.** CNSA 2.0 ([FAQ](https://media.defense.gov/2022/Sep/07/2003071836/-1/-1/0/CSI_CNSA_2.0_FAQ_.PDF))
  and the 2 Dec advisory (§1) name ML-KEM-1024, ML-DSA-87 and AES-256 for national-security
  systems and ask for faster migration; hybrid TLS (X25519MLKEM768) is accepted on the way.
- **X-Wing** is at draft-11 in the CFRG ([datatracker](https://datatracker.ietf.org/doc/draft-connolly-cfrg-xwing-kem/));
  no change to the construction we use.

**Verdict: the hybrid approach is still correct and proportionate.**

- Correct: every body now agrees on hybrid (BSI explicitly, CIRG after the lattice papers, NSA for
  the transition). X-Wing keeps X25519 next to ML-KEM-768, so a lattice surprise leaves us no
  worse than classical, and a quantum computer leaves us no worse than ML-KEM.
- Proportionate: ML-KEM-768 is NIST's default and BSI-compliant. ML-KEM-1024 (CNSA 2.0) is for
  national-security systems; for a social app it would add 30 % to every grant for no
  practical gain, so we stay at 768. Signatures stay Ed25519 with the ML-DSA-65 identity pinned
  (forgery needs a *running* quantum computer; recording traffic gives nothing to forge).
- The one place where we were below current guidance was the call frame cipher (AES-128): BSI
  and CNSA 2.0 prefer AES-256, and LiveKit's Apple frame cryptor now takes 256-bit keys. Fixed in
  7.2. The remaining cost problem (rotation size at 5,000 readers) is fixed in 7.3.

### 7.2 Calls

- Frames are **AES-256-GCM** on all platforms: `socialhub-crypto/src/calls.rs` (32-byte frame
  keys, call-secret salt `socialhub-call-v2`), web `calls/frame-worker.ts`
  (`{name: "AES-GCM", length: 256}`) and Apple `WebRTCCallMedia.swift`
  (`LKRTCFrameCryptorKeyProvider(..., keySize: 256)`). An AES-128 frame from an older build does
  not open (tested); calls are live only, so there is nothing to migrate.
- **Call keys come only from the hybrid exchange.** The call secret is derived from the MLS
  archive exporter of the chat's epoch. Before this change a chat still on the classical suite
  (0x0001) produced call keys too. Now `call_archive_key` refuses (`call_needs_update`) unless the
  local MLS group runs the hybrid suite `openmls-pq` (0x004E, X-Wing). Starting a call in a
  classical chat first upgrades it when the caller owns it and every member device has a hybrid
  package (the one-way `recover_chat` upgrade from §6); otherwise the caller sees "Calls need
  everyone in this chat on the current app version." Test:
  `calls_only_use_keys_of_hybrid_chats_and_a_classical_chat_moves_up_first`.
- Existing chats: classical chats move to the hybrid suite automatically at their next recovery
  or the first call by their owner; no data is wiped.

### 7.3 Cheaper audience rotations: link keys

Before, every audience version sent each reader its own X-Wing grant plus an Ed25519 signature:
about 1.9 KB and one KEM encapsulation per reader per rotation.

Now each connection gets one **link key** (32 random bytes), sent once in a signed hybrid grant
(`/audiences/links`, migration 0048) and kept by the author sealed with the master key, so other
devices of the author load it. Each new version seals its key per reader under that reader's link
(grant v3: XChaCha20-Poly1305, context bound to author, reader and version; about 400 bytes as
stored, no KEM and no signature).

Why this does not weaken protection:

- Only the author and that reader ever hold the link key; it went out in a hybrid grant, so a
  recording attacker still has to break X-Wing once per reader, as before.
- A removed reader gets no grant for later versions, so they cannot open new posts (tested).
- Whoever can open a reader's link could already open every grant to that reader; nothing new
  is exposed.
- Forgery: the server accepts a v3 grant only with the author's own link to exactly that
  recipient and without a signature; readers accept it only if it opens under their link with the
  exact context. The server counts a version as post-quantum only when every link it uses is
  hybrid. A classical link (a reader without a PQ identity yet) is replaced once they have one.
- Close friends: real keys and decoys are sealed the same way and are the same size.

Migration: automatic. The next rotation or key share creates the links (one hybrid grant per
connection, once) and switches to v3 grants. Old grants and posts stay readable.

Test: `rotations_reuse_one_hybrid_link_per_reader_and_the_server_checks_every_link_grant`.

Measured with `scripts/e2b.sh bench` (E2B, 8 vCPU, release build), 5,000 readers with PQ
identities. Before: 5d566f37 (`E2B bench passed 5d566f379fd7 14m11s`). After: c4d06024
(`E2B bench passed c4d06024fd9c 11m20s`). Time is end to end against the server; upload is what
the author's device sends.

| Scenario (5,000 PQ readers) | Before | After | Change |
|---|---|---|---|
| Rotation after a removal (met + close), eager | 3.41 s, 18.4 MiB | 0.52 s, 3.89 MiB | 6.5× faster, 4.7× less upload |
| Next post with a lazy rotation | not measured separately | 0.60 s, 3.89 MiB | |
| Close-friend demotion (close rotation) | 1.95 s, 9.21 MiB | 0.55 s, 1.97 MiB | 3.6× faster, 4.7× less upload |
| Initial grants (met + close) | 1.75 s, 9.19 MiB | 0.30 s, 1.95 MiB | 5.8× faster, 4.7× less upload |
| One-time link setup (first rotation after the update) | n/a | 4.81 s, 12.4 MiB | once per author |
| Client crypto per reader and rotation | 155–205 µs (X-Wing + Ed25519) | 4.6 µs (XChaCha20-Poly1305) | about 40× less |
| Grant keys to one newly met person | 172 ms, 42 KiB down | 175 ms, 42 KiB down | unchanged |
| Post without rotation | 31 ms | 24 ms | unchanged path |

- A rotation for 5,000 readers is now well under the 2 s target (it was 3.4 s), and a PQ
  rotation costs the same as a classical one did: the size no longer depends on the KEM.
- The expensive hybrid grant is paid once per connection (the link), not once per rotation.
  The first rotation after the update makes all links at once (4.8 s, 12.4 MiB at 5,000
  readers); every later one is cheap.
- Readers open one extra grant (the link) once per author; after that a v3 grant opens with one
  symmetric decryption.

## 8. Showing the state (6 Dec 2026)

Owner request: wherever a chat or call says it is end-to-end encrypted, it describes its real state.

| State | Short label | Sentence |
|---|---|---|
| Hybrid suite for every member | Post-quantum end-to-end encrypted | This chat (call) is post-quantum end-to-end encrypted. |
| Classical (someone on an outdated app) or unknown | End-to-end encrypted | This chat is end-to-end encrypted. + "It becomes post-quantum end-to-end encrypted automatically once everyone in it has updated the app." |

- **Source of truth.** The core's `chat_list` adds `post_quantum` to each chat (`chat_post_quantum`, `pq.rs`):
  1. True when this device created, recovered or upgraded the chat as hybrid (`chat_suites`; the upgrade is one-way).
  2. Otherwise true when its own MLS group reports the `openmls-pq` suite. One MLS group has one ciphersuite, so this means every member device joined with a hybrid X25519 + ML-KEM-768 key package.
  3. A device without the group yet (enrolment pending; it can't read the chat either) follows the server's one-way adapter, as for calls.
  4. A server that claims `openmls-pq` for a classical chat doesn't change the label of a device holding the group (`tests/post_quantum.rs`).
- **Calls.** `call_keys` answers `post_quantum: true`, because `call_archive_key` only hands out keys of hybrid chats, and frames use AES-256-GCM. The call screen starts from the chat's flag and then follows the answer.
- **Where it shows.** Each place exists on web, iOS, iPadOS and macOS; the Watch shows the chat line.
  - The line at the top of each chat.
  - Chat info.
  - Group info (the member count and the privacy note).
  - The call screen and the incoming call.
  - Verify encryption, in the call's ••• menu.
- **Not changed.**
  - The group invite sheet (before joining) keeps "end-to-end encrypted": the device has no group to check yet.
  - Demo chats and the demo call aren't account-encrypted and show no post-quantum claim.
- **Wording.**
  - The label never says "Post-quantum end-to-end encryption" or "quantum-proof".
  - The privacy policy ("Post-quantum encryption") lists what is covered.
  - It also lists the gaps: Web Push and APNs wake-ups (random ids only), emails, chats with older apps, and server TLS.
