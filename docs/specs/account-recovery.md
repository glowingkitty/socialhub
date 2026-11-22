# Authentication review and account recovery proposal

Status: 2026-11-22. The review findings and the opt-in recovery key are **implemented**. The
recovery *policy* (what the default flow offers and what happens when everything is lost) is
a **proposal awaiting Marco's decision**. Related: [security](security-privacy.md#question-6-discussion-history-recovery-and-verification),
[contact sync](contact-sync.md), [staging hosting](staging-hosting.md).

## How unlocking works today

Signup generates one random account **master key** on the client. The master never reaches the
server in plaintext. It unlocks the account vault (signing, auth and receiving keys), the contact
book, audience keys and the chat archive. The server stores a bundle of *wrappers*, each of
which can unwrap the master locally:

| Wrapper | Unlocks with | Implemented |
| --- | --- | --- |
| `master_wrapper` | account password (Argon2id 64 MiB, t=3, p=4) | yes |
| `prf_wrappers` | an enrolled passkey with the WebAuthn PRF extension (browser) | yes (Chromium virtual authenticator tested) |
| `recovery_wrapper` | user-held 256-bit recovery key | **new, opt-in** |
| device pairing | an already unlocked device encrypts the master to a new device's one-time key | yes (`socialhub pair`) |

Login proves possession of the vault's auth key by signing a single-use, two-minute server
challenge; the session token is random, stored hashed, and lasts one day. A token is never a
decryption secret.

## Review findings (signup, login, pairing, passkeys)

Fixed in this milestone:

- **Password minimum:** 12 characters, enforced in the shared core for signup, password change,
  recovery and the local pairing password (`password_too_short_min_12`). The wrapper is handed
  to anyone who knows the email address, so it must resist offline guessing.
- **Configurable identity:** the product name (`SOCIALHUB_PRODUCT_NAME`, used in email subject,
  body and the passkey RP name), the web URL used in pairing/connection links
  (`SOCIALHUB_WEB_URL`, published in `GET /client-config`), the CLI API URL
  (`SOCIALHUB_API_URL` or `--api-url`) and the email sender (`SOCIALHUB_SMTP_FROM`). No domain is
  hard-coded.
- **SMTP:** implicit TLS (`SOCIALHUB_SMTP_TLS=tls`, port 465) besides STARTTLS. The email states
  the 10-minute expiry.
- **A new device restores contacts immediately** after password login, pairing or recovery.

Checked and kept: email codes are 6 digits, single-use, expire after 10 minutes and allow 5
attempts, with per-email rate limits (5/min via Dragonfly, at most 5 live codes in PostgreSQL).
Signup checks the code before account conflicts. Login challenges are single-use and expire
after 2 minutes, with at most 20 live per account. Pairing is bound to the new device's key,
expires after 5 minutes, polling needs a secret token, approval is single-use, and the browser
shows a matching code. The passkey verifier checks origin, RP ID hash, user verification, sign
count and replay.

Open before production (not fixed here; each needs a design or product decision):

1. **Offline guessing of the password wrapper.** `POST /auth/challenge` returns the bundle to
   anyone with the email address. Argon2id slows guessing but does not stop it for weak
   passwords. Options: OPAQUE (RFC 9807; the password never leaves the client in usable form),
   or release the wrapper only after an email code or passkey. **Recommendation:** release the
   wrapper only after email OTP on a new device (cheap, compatible), and evaluate OPAQUE before
   launch.
2. **Account enumeration.** Unknown emails get `401` from `/auth/challenge` and the passkey login,
   which differs from a wrong password. Fix together with item 1 (a deterministic decoy bundle,
   or OTP first).
3. **Email-code verifier** is `SHA-256(id‖code)`. A database leak lets someone brute-force the
   live codes. Use an HMAC with a server secret (needs a secret-management decision for staging).
4. **Sessions and devices.** No device list or revocation, and tokens are not bound to a device.
   The device-revocation design is in the security spec (it rotates the archive key); it is
   planned for the web Security settings.
5. **OTP second factor** for password-only users (confirmed direction, not designed).

## What happens when the password is forgotten

| Situation | Outcome today |
| --- | --- |
| A device is still signed in (CLI, browser) | Set a new password from that device (`socialhub change-password`). Nothing is lost. |
| No device, but a PRF passkey (browser) | Log in with the passkey, then set a new password. Nothing is lost. |
| No device, no passkey, **recovery key saved** | `socialhub recover EMAIL` on a fresh device: the recovery key unwraps the master, the device signs in with the account's own key and sets a new password. Contacts, posts, grants and the 30-day chat archive are restored. Old devices must log in again. |
| Nothing left (no device, passkey or recovery key) | The data is end-to-end encrypted and **cannot be recovered**. An email-verified *account reset* (new master, empty contact book and archive, same username/email, peers see an identity change) is **not implemented** and needs a decision. |

The recovery key stays valid after use; `recovery-key create` replaces it. Removing it
(`recovery-key remove`) disables that route. Anyone holding both the recovery key and the
email address can unlock the account, so it must be stored offline.

## Proposal and recommendation

1. **Default, no extra step at signup:** password + automatic device pairing, as today. Nudge
   users to add a PRF passkey when the browser supports it.
2. **Recovery key: offer it, do not force it.** Show it once after signup with "Save it now" /
   "Skip", and keep it in Security settings. A forced recovery-key export was rejected earlier in
   the security spec. *Recommended.*
3. **Device-to-device recovery:** keep pairing as the main "new phone" path. Any signed-in device
   can approve a new one and then set a new password.
4. **Account reset when everything is lost:** email OTP plus a waiting period (e.g. 72 hours with
   an email to the address) creates a fresh identity. Contacts and the archive are lost,
   connections must re-verify, and posts are kept but unreadable. *Needs decision.*
5. **Social recovery** (trusted contacts holding shares) is later, not v1.

**Decisions for Marco:** (a) offer the recovery key during signup, or only in settings? (b)
implement account reset (item 4), and with which waiting period? (c) gate wrapper release behind
email OTP for new devices (finding 1)? (d) OTP second factor scope.

## CLI

```text
socialhub recovery-key create     # prints the key once (stdout); warning on stderr
socialhub recovery-key status     # {recovery_key, password, passkeys}
socialhub recovery-key remove
socialhub recover EMAIL           # fresh device: prompts recovery key, then a new password twice
```

Tested end to end in `tests/contacts_sync.rs` (`cli_recovery_key_restores_account_after_forgotten_password`):
wrong key, typed variants (lower case, spaces), restored contacts, old password rejected,
the old device asked to log in again, removal, and the password minimum.
