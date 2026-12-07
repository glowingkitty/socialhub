# Login, second step on new devices, account protection

Status: 7 December 2026, implemented (Marco's decisions of 7 Dec, 15:42–16:03). Web and Apple
alike. Related: [account recovery](account-recovery.md) (wrappers, recovery key),
[account security](account-security.md) (devices, re-authentication, alerts),
[test accounts](test-accounts.md) (review demo accounts).

## Login

1. **Passkey** ("Log in with a passkey", first on the form): discoverable, no email address.
   The browser or device picks the passkey; one assertion finds the account
   (`/passkeys/login/options {}` → `/passkeys/login/discover`), a second one returns the PRF
   output that unwraps the master key (`/passkeys/login/finish`). No second step.
2. **Email + password**: the password field is always shown.
   - `POST /auth/login/start {email}` → `{salt, kdf}`: the salt of the account's password
     wrapper, or for an unknown address a decoy salt keyed with the server's identifier key
     (stable per address, 16 random-looking bytes). Same status, fields and timing.
   - The client runs Argon2id (64 MiB, t=3, p=4) over the password with that salt, as for
     unwrapping, and derives the **login proof** with HKDF-SHA256 (`salt "socialhub login
     proof"`, `info "socialhub password login proof v1"`). It sends only the proof:
     `POST /auth/login/password {email, proof}`. The server stores `SHA-256(proof)`
     (`accounts.password_verifier`) and compares in constant time. The password never leaves
     the device, and the proof can't unwrap anything (one-way from the wrapping key). One
     Argon2id run per login: the same derived key then unwraps the master key.
   - Unknown address, wrong password, or a password that can't be valid (shorter than 12
     characters): the same `401 invalid_credentials` ("Wrong email or password.").
   - A correct password learns the account's second step:
     `{step:"email_code", ticket}` (a code is emailed now), `{step:"authenticator", ticket}`,
     or, with the second step off, the key material and a login challenge (`step:"done"`).
   - `POST /auth/login/second-factor {ticket, code}` → key material and a login challenge;
     `POST /auth/login/email-code {ticket}` sends a new code. Tickets: random, stored hashed,
     10 minutes, 5 attempts, single use.
   - The device unwraps the master key, signs the challenge (`/auth/finish`), and the login
     enrolls the new device. Password-only sign-in leaves sensitive settings locked until the
     user confirms with a passkey, email code or authenticator code.

### Why this order (anti-enumeration)

The form must not tell whether an address has an account (content, status or timing). Options
considered:

- *Ask the server for the second step as soon as the email looks valid*: reveals the account's
  setting, so reveals existence. Rejected.
- *Always show the same generic second step for every address*: hides existence, but an
  account with the second step off would need a fake step, and an authenticator account would
  be asked for an email code (or the reverse).
- **Chosen: password first, second step only after a correct password.** Before the password
  is right, every address gets the same salt shape, the same 401 and the same lockouts. After
  it is right, the caller has proven the password, so naming the account's second step reveals
  nothing they couldn't learn by logging in. The salt request is the only step that depends on
  the email alone, and it answers every address with a stable salt.

Other channels closed in the same change:

| Channel | Before | Now |
|---|---|---|
| `/auth/challenge` (session renewal) | public keys for any address, 401 for unknown | needs the account's `auth_public_key` (the device already has it); unknown address and wrong key → the same 401 |
| `/passkeys/login/options {email}` | credential ids for accounts with passkeys, 401 otherwise | the email is ignored; always a discoverable challenge |
| `/auth/email/request` (signup code) for a registered address | `409 email_already_registered` | the same answer as a new address; the address gets "You already have an account: log in instead" instead of a code |
| `/auth/recovery/email-code` | (new) | a code only when the account has a recovery key; same answer and a 2.5 s floor either way |
| `/auth/authenticator/key-material` (older apps) | same 403 for unknown/wrong | unchanged |

**Timing.** `/auth/login/start` and `/auth/login/password` take at least 350 ms
(`login::FLOOR`), so database work doesn't show. The comparison runs for unknown addresses too.

**Lockouts.** Wrong passwords count per address (keyed hash), the same way for unknown
addresses: 5 free failures, then 1, 2, 4 … minutes, at most a day (`429
too_many_attempts_retry_in_<n>s`). Second-step codes count per account. The salt request is
rate limited per address (20 a minute).

**Older accounts.** Accounts created before password proofs return the same
`401 invalid_credentials` as an unknown address, regardless of the entered password. The
same “Sign in with an older account” option appears after that error for either address.
Users select the email or authenticator code they already use. The server returns an opaque
ticket for either result and releases key material only after the account's existing factor
is verified. The device then checks the password against the wrapper and stores its proof
so the next sign-in follows the regular flow. Accounts configured for an authenticator
cannot migrate with an email code.

Passkey login uses two assertions because the PRF salt is per passkey.

## Second step on a new device (password logins only)

Per account (`accounts.second_factor`):

| Setting | New device with the password | Change it |
|---|---|---|
| `email` (default) | 6-digit code by email (10 minutes, 5 attempts) | always |
| `authenticator` | TOTP (SHA-1, 6 digits, 30 s, ±1 step, no replay) | set up first: QR code and manual key, confirm with a code |
| `off` | password only | needs a recent re-authentication (passkey, email code or authenticator) **and** the password |

Passkey logins and device links never need a second step. Turning it back on is one tap.
Every change sends a security alert ("Your login protection on new devices was changed" /
"Login protection on new devices was turned off: your password alone now signs in").
Losing the authenticator app: the recovery key gets you back in (it is the backup).

`GET /me/second-factor` → `{method, authenticator_enrolled, password_verifier, created_at,
has_connections, passkeys}`; `PUT /me/second-factor {method, password_proof?}`. Turning it off stores the
proof of the password typed in the dialog (checked on the device against the wrapper first),
so a legacy account without a proof can't be switched to password-only.

## Key material

One wrapper per login method, as before: password (Argon2id), each passkey's PRF, the
recovery key. Outside development an email code alone (`/auth/key-material`) releases only the
recovery wrapper and the vault: the password and passkey wrappers reach a new device only after
the password proof plus the account's second step, a passkey, or a device link.

## Recovery

"Forgot your password?" on the login form: email → code (sent only when the account has a
recovery key) → recovery key + new password twice. The device unlocks with the recovery key,
signs in, sets the new password and **replaces the recovery key** in the same update; the new
key is shown once with the save flow below.

## Account protection (Settings → Security)

Top of Security: "Account protection" with one line ("Your account is protected." / "Add a
passkey or a recovery key so you never lose your chats." / "Anyone with your password can log
in. Turn on a second step.") and facts (passkeys, recovery key, "New devices: email code |
authenticator app | password only"). Section "Login on a new device" with the three choices.
Turning it off shows: "Anyone with your password can log in to your account and read your
messages. Not recommended." plus the password field and "Turn off".

**Saving a recovery key** (Security and the protect dialog): the key, then "Save to Passwords"
(web: Credential Management where the browser has it, as a separate "<email> (recovery key)"
entry; Apple: shared web credentials), "Download PDF" (one page, made on the device), "Copy",
and "Type the last 4 characters of the key" before "Done".

## "Protect your account" card

- No prompt at signup.
- Shown once the account has something to lose (a connection) or is 7 days old, while it has
  neither a passkey nor a recovery key: "Protect your account so you never lose your chats."
- The dialog offers a passkey first on Apple and in Chrome/Safari (synced by iCloud Keychain or
  Google Password Manager), the recovery key second (first elsewhere).
- "Not now": one reminder after 7 days, then no more cards. Signing out of an unprotected
  account asks first ("Before you sign out" / "Sign out anyway"). The status stays in Settings →
  Security. The dismissal is kept per account on the device (web `localStorage`, Apple
  `UserDefaults`), so another device may show its own card once.

## Tests

- Rust: `crates/socialhub-server/tests/login.rs` (response and timing equality for real and
  unknown addresses, same lockouts, email code default, authenticator, off with re-auth and
  password, proof replaced on password change, legacy accounts, recovery-only release and key
  rotation); `key_release.rs` and `parity.rs` for the renewal change.
- Web: `frontend/tests/flows/security-settings.spec.ts` (fixture demo),
  `frontend/tests/real/login.spec.ts` and `security-settings.spec.ts` (real backend).
- Apple: kit `ProtectAccountPolicy` tests, XCUITests listed in `apple/README.md`.
