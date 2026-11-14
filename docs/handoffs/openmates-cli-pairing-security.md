# OpenMates CLI pairing: investigate and fix server-decryptable key transfer

**Historical handoff; do not execute as a current fix instruction.** This document records findings against the 2026-09-27 v1 implementation. A 2026-10-11 read-only check of the local OpenMates tree found a new v2 PAKE pairing flow in `frontend/packages/pairing-crypto/src/index.ts` and `backend/core/api/app/routes/auth_routes/auth_pair_v2.py`; the old `auth_pair.py` rejects v1 with HTTP 426. The v2 source says the relay does not receive the PIN or clear account key. This is a source correction, not a deployed-system or security-audit result. Any new OpenMates review should inspect and test v2 afresh, including whether all clients/deployments have retired v1.

Copy the instruction below into a separate chat working in `/home/superdev/projects/OpenMates`. This is a security handoff from SocialHub architecture research, not a request to change OpenMates in the SocialHub chat.

## Task for the OpenMates chat

Investigate the current CLI/device-pairing flow and implement a properly reviewed fix for the apparent disclosure of account master-key decryption capability to the backend. Read the repository's current `AGENTS.md` and relevant architecture before editing. Recheck all findings against the current working tree; preserve unrelated work. Complete the focused implementation, relevant tests and a concrete reviewable change. Do not stop at an architecture proposal if the evidence confirms the defect.

Keep the familiar user flow: a CLI/new device displays a QR/browser link, the user authorizes it in an already unlocked OpenMates web session, and the new device can decrypt its authorized existing chats. Password login, passkey/PRF login, recovery and existing chat ciphertext must continue to work. Prefer a maintained reviewed cryptographic construction over a new protocol assembled ad hoc.

This task concerns the pairing transfer. OpenMates intentionally exposes selected plaintext to backend AI/media processing in other flows; that is separate and does not justify making the account master key recoverable from the pairing relay's inputs.

## Evidence already established

Read-only inspection on **2026-09-27**, local HEAD:

`f4882d4ab9ca7e4288201408729e895d8e5acf89`

The tree had an untracked `config.json`; it was not opened or changed. Recheck current status rather than assuming the same checkout. Line numbers below are navigation aids and may move.

1. `frontend/packages/openmates-cli/src/client.ts:4267–4324` starts `/v1/auth/pair/initiate`, displays `/#pair=TOKEN`, obtains the PIN and completes pairing. The matching CLI derivation is in `frontend/packages/openmates-cli/src/crypto.ts:579–619`.
2. `frontend/packages/ui/src/components/settings/security/SettingsSessionsConfirmPair.svelte:127–176` generates a six-character PIN, derives a wrapping key, encrypts the bundle, then POSTs **`encrypted_bundle`, `iv`, and the plaintext `pin`** to `/v1/auth/pair/authorize/{token}`.
3. The same component at `:264–289` derives AES-256-GCM using PBKDF2-SHA256, 100,000 iterations, with the PIN as input and the uppercase pairing token as salt. There is no additional client-only secret in this derivation.
4. The bundle at `:292–326` and `:356` contains `master_key_exported`: raw exported account master-key bytes encoded as base64, along with authentication identifiers.
5. `backend/core/api/app/routes/auth_routes/auth_pair.py:100–118` explicitly accepts the PIN. `/pair/authorize` at `:312–342` stores ciphertext, IV and plaintext PIN together in Redis. The server generated and knows the token used as salt (`:74–76`, `:180–206`).
6. `/pair/complete` at `:390–467` receives the PIN, compares it with the stored PIN, returns the encrypted bundle and deletes the pairing records. The bundle TTL is two minutes (`:61–63`).
7. The exported account master key unwraps ordinary chat keys in `frontend/packages/ui/src/services/encryption/MetadataEncryptor.ts:119–179`. Those keys decrypt the corresponding client-encrypted chats. Some hidden-chat or other-context data has additional protection; do not claim universal access to all account data without tracing those paths.

The capability follows directly:

```text
Inputs held by backend: token + PIN + IV + encrypted bundle

key = PBKDF2-SHA256(PIN, uppercase(token), 100000)
bundle = AES-256-GCM-decrypt(key, IV, encrypted_bundle)
master_key = bundle.master_key_exported
```

Increasing PBKDF2 iterations, shortening the TTL, or encrypting Redis with a server-held key does not repair this boundary: the relay already possesses the required inputs. Deletion later cannot revoke a key retained earlier.

**What has and has not been shown:** static source establishes backend decryption capability during pairing. No backend code executing that decryption was found, and no production exploit, key extraction, user-data access, or incident was observed. Comments saying the relay cannot decrypt conflict with the code. Do not represent an inference about capability as evidence that anyone used it.

## Investigation and safe reproduction

- Trace the full reachable route through CLI, authorizing browser, request models, Redis/cache writes, completion and history decryption. Search for other consumers of `/pair/*` before changing the wire format.
- Inspect route/deployment history to determine when this construction was introduced and whether it is active in deployed versions, using available non-secret evidence. Do not assume local HEAD matches production.
- Build a focused local regression demonstrating the flaw **only with a randomly generated test master key and synthetic bundle**. Reconstruct the key from exactly the inputs visible to the backend and assert the synthetic master key can be recovered. Never print or use a real user's PIN, credentials, token, master key or chat contents.
- Check request/debug/access logs, traces, monitoring and caches for whether sensitive pairing fields are logged or retained. Inspect code/configuration and synthetic test output; do not indiscriminately dump production secrets or cache contents.
- Identify whether the transferred login fields are reusable credentials or broadly scoped bearer material. A master-key fix must not accidentally leave an equivalent account takeover capability in the relay payload.
- Determine the intended threat model explicitly: the pairing relay/cache and its ordinary logs must not obtain content-decryption authority. Browser code and endpoint integrity remain trust boundaries; a compromised web host serving malicious JavaScript is a separate stronger attack.

## Requirements for the replacement

1. **The initiating device generates its own fresh private key locally.** Neither that private key nor an equivalent decryption secret goes to the server. The server may relay public keys and ciphertext.
2. **Authenticate the initiating public key through the pairing channel.** Put the exact key or its cryptographic commitment in the QR/browser-link payload produced by the initiating device, together with protocol version and request identity. The authorizing client must compare that commitment with any server response. Merely fetching a public key from the relay and encrypting to it permits a malicious relay to substitute its own key. If a typed-token/manual flow remains, give it an authenticated equivalent such as a reviewed transcript-derived comparison on both devices; do not silently weaken that route. Preserve explicit user approval of the intended device and account.
3. **Use a reviewed compatible encryption/provisioning construction.** Evaluate a maintained implementation suitable for browser and Node/CLI, for example a reviewed HPKE-based or authenticated key-agreement provisioning design. Do not assume bare ECDH alone authenticates identities, binds consent, or prevents replay. Document selected algorithms, library/version, transcript binding and key lifecycle.
4. **Bind the encrypted grant to its purpose.** Authenticate protocol version, request ID, initiating public key, authorized account/device, expiry and granted scopes using the selected construction's transcript/AAD and authenticated grant format. Prevent mixing fields from separate requests. Validate malformed keys and unsupported versions before acting.
5. **A PIN may confirm the human interaction, but is not a server-known wrapping secret.** Avoid relying on a short PIN as the sole confidentiality secret even if removed from one endpoint: another endpoint, log or offline ciphertext attack may expose it. A high-entropy URL-fragment secret is a possible alternative only after reviewing leakage and bootstrap authenticity; fragments are readable by page scripts and copied links.
6. **Use single-use, expiring, replay-resistant grants.** Define atomic completion/consumption and retry semantics. Expiry, cancellation, concurrent approvals and duplicate completion must have deterministic outcomes. If a network response is lost after consume, allow a safe authenticated retry or clear restart without creating an unrecoverable ambiguous session.
7. **Keep privileges and persistence explicit.** Prefer a narrowly scoped device authorization over reusable password-equivalent login material. Transfer only the key material needed by the current OpenMates model, encrypted for that device; document any remaining necessity to export its master key. Never store private keys, decrypted bundles or wrapping secrets in logs, URLs or plaintext fallback storage. Clean transient secrets after completion/cancellation where the runtime permits.
8. **No silent compatibility downgrade.** Version the flow and prevent a client/relay from negotiating back into server-decryptable pairing. Inventory supported older clients and choose a concrete staged rollout or explicit update-required response. Invalidate incompatible in-flight old requests; bound mixed-version behavior with tests.
9. **Durable setup before success.** Preserve awaited key storage and successful chat decryption before reporting completed usable pairing. Interrupted enrollment must recover without overwriting the user's existing master key or generating a replacement empty vault.

## Essential regression tests

Use synthetic secrets and actual browser/CLI-compatible crypto implementations; a mocked successful decrypt is insufficient.

- Happy path: QR/link approval, correctly scoped account/device login, durable key import, and decryption of a fixture chat on the CLI. Existing password and passkey login remain functional.
- Confidentiality boundary: capture every modeled backend request, response, cache field and log in the new flow. They must contain no initiating private key, usable wrapping secret, plaintext exported master key, or equivalent password material. The old derivation/recovery path must be unavailable. Such tests support the reviewed design; inability of one test script to decrypt is not itself a cryptographic proof.
- Adversarial relay: replace the initiating public key, swap the QR commitment, replay another account's approval, change grant account/scopes/expiry, and substitute ciphertext across requests. Approval or decryption must fail without granting access.
- Integrity: corrupt ciphertext/tag/nonce/transcript; submit malformed public keys and unsupported algorithms/versions. Fail closed without exposing secrets or crashing the service.
- Lifecycle: expired/cancelled request, concurrent approvals, duplicate complete requests, lost completion response, client restart, browser reload, Redis eviction and replay after success. Verify atomic state transitions and safe recovery.
- Persistence: interrupt or fail local key storage between decrypt and success, then retry/restart. Do not acknowledge a fully usable session before required state is durable; do not replace existing valid keys.
- Compatibility: old CLI/new server and new CLI/old server either follow the intentionally supported secure path or fail with an actionable upgrade message. No fallback to legacy PIN-derived encryption.
- Logging: synthetic secret markers never appear in application logs, traces, error reports or URLs. Check both successful and failed paths.

Relevant existing starting points:

- `frontend/packages/openmates-cli/tests/client.test.ts:183–249`
- `frontend/apps/web_app/tests/cli-pair-login.spec.ts:245–339` — locate with `rg --files` if the path moved.
- `frontend/packages/ui/src/services/cryptoKeyStorage.ts:120–153` — waits for IndexedDB transaction completion.
- `frontend/packages/ui/src/services/encryption/__tests__/ChatKeyManager.test.ts` — existing key-readiness/corruption tests; reuse fixtures where appropriate, without expanding this into a general synchronization rewrite.

## Rollout and retrospective exposure

Fixing future pairings cannot make an already disclosed master key secret again. Determine whether any deployed version used this path, which accounts could be affected, and what evidence exists, without assuming compromise occurred. Scope the exposure to users who used the affected transfer path unless evidence establishes more.

Prepare a concrete remediation recommendation proportionate to findings. Revoking sessions, deleting Redis records or changing a password may not invalidate a retained account master key or previously downloaded ciphertext. If master-key/content-key rotation is needed, design and test its effects on existing chats, credential wrappers, synced devices, shared/hidden chats and recovery before applying it. Avoid automatic destructive resets. Separate a verified protocol fix from any deployment-specific incident-response decision requiring additional facts.

Update inaccurate security comments and architecture documentation. State the exact guarantee achieved and residual trust assumptions. Do not label the entire application E2EE merely because this pairing path becomes opaque to its relay.

## Expected deliverables

- Confirmed exploitability assessment with source paths and a synthetic reproducer.
- Concise replacement-design rationale addressing active relay substitution, credential scope, replay and platform compatibility.
- Focused implementation and regression tests, including real crypto and end-to-end CLI pairing.
- Version/rollout plan and a separate, evidence-based assessment of possible historical exposure.
- Review summary: what changed, why the backend can no longer derive the transferred key, tests executed/results, remaining limitations and any genuinely blocked work.

Do not claim an independent security audit based on these tests. Obtain a second focused review of the cryptographic composition before treating the fix as production-ready.
