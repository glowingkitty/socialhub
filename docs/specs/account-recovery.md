# Authentication review and account recovery proposal

> **Update 7 Dec 2026:** the login flow, the per-account second step (email code, authenticator
> app or off), the account-enumeration fixes and the recovery UI are in [login.md](login.md).
> Outside development an email code alone now releases only the recovery wrapper.

Status: 2026-11-23. The review findings, the opt-in recovery key and the **email-code gate for
key material** (Marco agreed to the safer default) are **implemented**. The remaining recovery
*policy* decisions are listed at the end, awaiting Marco. Related: [security](security-privacy.md#question-6-discussion-history-recovery-and-verification),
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

## Key material on a new device (implemented 2026-11-23)

`POST /auth/challenge` returns only the account's **public** keys (`account_id`, auth, signing
and receiving public keys) plus `"key_material":"verification_required"`. That is enough for
a device that already holds the vault to refresh its session, and nothing to guess a password
against. The wrappers and the encrypted vault reach a new device only after one of:

| Route | How | Email code? |
| --- | --- | --- |
| Email code | `POST /auth/email/request`, then `POST /auth/key-material {email, verification_id, code}` returns the full bundle and a login challenge | yes |
| Passkey | `POST /passkeys/login/finish` after a verified WebAuthn assertion (PRF) | no |
| Pairing | a signed-in device approves (`socialhub pair` + web approval); the bundle travels encrypted from that device | no |

Codes are the signup codes: 6 digits, single use, 10 minutes, 5 attempts each, at most 5 live
(unused) per address and 5 requests per minute. A code for an unknown address returns
`404 account_not_found` only to someone who received the code, so it reveals nothing new.

**Throttling.** Failed code attempts count per email address, bad login signatures per account
(`auth_throttle`). Five failures are free; each further failure locks the key for 1, 2, 4, …
minutes, at most one day (`429 too_many_attempts_retry_in_<n>s`). Counters reset on success
or a day after the last failure. Across codes an attacker gets 5 free guesses, then roughly
one guess per doubling lockout, instead of 25 per minute. A lockout also blocks the real user's
email-code login for that time; pairing and passkeys keep working.

**Audit log.** Every release (`email_code`, `passkey`, `pairing`) and every refused or locked
email-code attempt is stored with time and the client's user agent (`key_material_audit`).
The account sees it with `GET /me/key-releases` or `socialhub key-releases`.

**Clients.** The core has `request_email_code`, `fetch_key_material` and
`login_with_material` (a mistyped password retries on the fetched material without a new
code); `login` and `recover_with_key` take the code. `socialhub login EMAIL` and
`socialhub recover EMAIL` email a code themselves (or take `--verification-id` from
`socialhub email-code`) and prompt for it; `recover` checks the recovery key format and the
new password before sending a code. The TUI login asks for the code, and so does the browser
test client (`web/`). Tests: `tests/key_release.rs`, the CLI recovery test in
`tests/contacts_sync.rs`, the browser parity cases.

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

1. **Offline guessing of the password wrapper: fixed** for anyone who only knows the email
   address (see "Key material on a new device"). Someone who controls the mailbox, or holds a
   session token (`GET /me` returns the bundle), can still guess offline; OPAQUE (RFC 9807)
   would close that too and is still worth evaluating before launch.
2. **Account enumeration: fixed 7 Dec 2026** ([login.md](login.md#why-this-order-anti-enumeration)).
3. **Email-code verifier** is `SHA-256(id‖code)`. A database leak lets someone brute-force the
   live codes. Use an HMAC with a server secret (needs a secret-management decision for staging).
4. **Sessions and devices: implemented 2026-12-07** (docs/specs/account-security.md). Sessions
   belong to a device; Settings > Security lists devices and signs one or all others out, and
   after a remote sign-out a copied vault can no longer renew with its keys alone. Still open:
   rotating the archive key, audience keys and master after a sign-out (follow-up in that spec).
5. **OTP second factor: implemented 7 Dec 2026** (authenticator app instead of the email code,
   or off after a warning; [login.md](login.md)).

## What happens when the password is forgotten

| Situation | Outcome today |
| --- | --- |
| A device is still signed in (CLI, browser) | Set a new password from that device (`socialhub change-password`). Nothing is lost. |
| No device, but a PRF passkey (browser) | Log in with the passkey, then set a new password. Nothing is lost. |
| No device, no passkey, **recovery key saved** | `socialhub recover EMAIL` on a fresh device: after the email code, the recovery key unwraps the master, the device signs in with the account's own key and sets a new password. Contacts, posts, grants and the 30-day chat archive are restored. Old devices must log in again. |
| Nothing left (no device, passkey or recovery key) | The data is end-to-end encrypted and **cannot be recovered**. An email-verified *account reset* (new master, empty contact book and archive, same username/email, peers see an identity change) is **not implemented** and needs a decision. |

A used recovery key is replaced at once (2026-12-07): the recovery sets the new password and a
new recovery key in one update, shows the new key once, and the old one stops working. The
server refuses a recovery update that keeps the old key, and emails the owner. `recovery-key create` also replaces it. Removing it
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

**Decided:** (c) the key material is released to a new device only after an email code, a
passkey or a pairing approval (implemented 2026-11-23).

**Still open for Marco:**

- (a) **Recovery key at signup:** offer it right after signup ("Save it now" / "Skip"), or only
  in Security settings? *Recommendation: offer it, skippable.*
- (b) **Account reset policy** when everything is lost: implement the email-verified reset
  (item 4), and with which waiting period (e.g. 72 hours) and notification? *Not implemented.*
- (d) **Second factor scope:** a TOTP/OTP factor for password-only users: required for every
  login, only on new devices (the email code already covers that), or optional?
- Smaller follow-ups: HMAC
  for code verifiers and an enumeration decoy (findings 2–3, both need a server secret);
  IP-based limits once a trusted proxy header exists.

## CLI

```text
socialhub recovery-key create     # prints the key once (stdout); warning on stderr
socialhub recovery-key status     # {recovery_key, password, passkeys}
socialhub recovery-key remove
socialhub login EMAIL             # fresh device: emails a code, prompts code, then password
socialhub recover EMAIL           # fresh device: recovery key, new password twice, then the code
socialhub key-releases            # where and when the key material went to new devices
# both take --verification-id ID from `socialhub email-code EMAIL` instead of sending a code
```

Tested end to end in `tests/contacts_sync.rs` (`cli_recovery_key_restores_account_after_forgotten_password`):
wrong key, typed variants (lower case, spaces), restored contacts, old password rejected and a
retry with the same code, the old device asked to log in again, removal, the password minimum,
and the audit log. `tests/key_release.rs` covers the public-only challenge, single-use codes,
lockout and backoff for codes and login signatures, and pairing without a code.
