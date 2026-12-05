# Post-quantum readiness: research, audit and migration plan

Status: research and audit done 5 Dec 2026; implementation status in the last section.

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
     1,216-byte key. The match code covers the commitment.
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
   - Outbound (server and CLI): move rustls from `ring` to `aws-lc-rs`, which defaults to
     X25519MLKEM768 first. This covers CSAM and moderation uploads, SMTP, APNs and the CLI.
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

See the implementation section below for the measured handshake.

## 6. Implementation status

Filled in as Phase 2 lands.
