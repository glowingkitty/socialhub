# Account security: devices, alerts, re-authentication, recovery-key rotation, app lock

Status: 7 December 2026, implemented (Marco's decision "FIX 5, account security" from
[the misuse threat assessment](../reports/misuse-threat-assessment.md), section 3.12). Related:
[account recovery](account-recovery.md), [security and privacy](security-privacy.md#identity-authentication-and-devices),
[push notifications](push-notifications.md).

Everything lives under **Settings → Security** on the web and in the Apple app, with the same
structure and copy. Server: `crates/socialhub-server/src/account_security.rs`; shared core:
`crates/socialhub-client-core/src/account_security.rs` and the ops in `socialhub-web-core`
(used by the web worker and, through the C bridge, by the Apple app).

## Devices and sessions

A **device** is one signed-in installation of an account (a browser profile, an iPhone app, a
CLI journal). The server keeps, per device, only:

| Field | Why |
|---|---|
| random id | to name it in the list and sign it out |
| platform label (`iphone`, `ipad`, `mac`, `watch`, `web` plus the browser's OS family, `cli`, `tui`) | so people recognise it ("iPhone", "Browser on Mac") |
| first sign-in time, last active time (updated at most hourly) | to spot a device that should not be there |
| SHA-256 of a random device secret the device holds in its encrypted journal | so a signed-out device can't silently come back |
| the device's MLS device id | to remove its push registrations and unused key packages when it is signed out |
| signed-out time, re-authentication deadline | see below |

No IP address, no location, no user agent string, no device model or name. Rows of signed-out
devices are deleted after 30 days, devices not seen for 90 days are deleted.

Every request of the shared core carries `X-SocialHub-Device: <mls device id>.<device secret>`
and `X-SocialHub-Platform: <platform>`. Each 1-day login session (`login_sessions`) points at its
device.

- `GET /me/devices` → `{devices:[{id, platform, label, created_at, last_seen_at, current}], reauth_until}`
  (devices not signed out, newest activity first).
- `POST /me/devices/{id}/sign-out` → `{signed_out: 1}`. Not for the current device (`422 current_device`;
  use Log out).
- `POST /me/devices/sign-out-others` → `{signed_out: n}`.
- `POST /auth/logout` also marks the current device signed out.

**Signing out a device** deletes its sessions, its web push subscriptions, Apple alert and VoIP
tokens, notification keys and unused MLS key packages (so it gets no new chat keys and no
notifications), and marks it signed out. Its next request fails; the core then answers
`device_signed_out`, and the web and Apple apps clear the device like after an account deletion.

**One device** (Guest and Plus, off: `SOCIALHUB_FREE_ONE_DEVICE`). Without a paid plan an account
is used on one device. `POST /me/devices/use-only {id?}` keeps the asking device (or the named one) and **pauses** the
others (`account_devices.paused_at`) → `{paused: n}`; 409 `all_devices_included` with a paid plan. A
paused device is not signed out: its session, keys and everything on it stay, its requests answer 403
`device_paused` and the app must clear nothing. It can still see plan and devices, subscribe, fetch its
history from the device in use (which approves), choose
itself the same way, export or delete the account, and ask about its data. It gets no notifications, and new chats don't
pick it; maintenance never forgets it (before switching this on, say so in "What we keep, and why": `keptDevicesUntil` promises 90 days). `GET /me/billing` says `device_choice`: `choose`, `paused` or null. A paid plan lets every device go on.

**Device gate.** After the first remote sign-out on an account (one device or all others), a
device can renew its daily session with only its stored keys (`/auth/challenge` +
`/auth/finish`) only if it is a known, active device. Any other device must sign in with a
strong method: an email code, an authenticator code, a passkey or a device link approved by a
signed-in device (`X-Pair-Id`/`X-Pair-Token` on `/auth/finish`). A signed-out device gets
`403 device_signed_out`, an unknown one `403 device_verification_required`. Before the first
remote sign-out, older clients without the device header keep working.

**What it does not do (follow-up).** A stolen, unlocked device holds the account's master key
and private keys. Signing it out stops its server access, notifications and future chat keys,
and the device gate stops it from signing in again with those keys alone. It cannot take back
data the device already has, and it does not rotate the archive key, the audience keys or the
identity keys. The full device-revocation design in
[security-privacy.md](security-privacy.md#identity-authentication-and-devices) (rotate the
archive-key generation, advance affected audience versions, new wrappers) is still to do; it is
the remaining part of this fix.

## Re-authentication

(Turning the second step on new devices off also needs it: [login.md](login.md).)

Changing the password, the recovery key or passkey wrappers (`PUT /me/bundle`) and starting a new
passkey (`POST /passkeys/register/options`) need a **recent re-authentication** of this device:
otherwise `403 reauthentication_required`. Adding a post-quantum identity to an older account (the
only automatic bundle change) is exempt.

- `POST /me/security/reauth/options` → `{methods, passkey, email}` (as for account deletion:
  `passkey` when the account has one, `authenticator` when enrolled, always `email`).
- `POST /me/security/reauth/email-code` → `{verification_id}` (the usual 6-digit, 10-minute code).
- `POST /me/security/reauth` `{method:"passkey", passkey:{challenge_id, credential}}`,
  `{method:"authenticator", code}` or `{method:"email", verification_id, code}` →
  `{reauth_until}`. Failures count in a per-account throttle (5 free, then doubling lockouts).

A successful re-authentication, a signup, and a strong sign-in (email code, authenticator,
passkey, device link) make the device "recently authenticated" for **10 minutes**. A plain
session renewal keeps the device's deadline; it never extends it.

## Recovery key rotation after use

`recover_with_key` (core; `socialhub recover` in the CLI) unlocks with the recovery key, then sets
the new password **and a new recovery key** in one bundle update sent with `reason:"recovery"`.
The server refuses that update unless the recovery wrapper changed
(`422 recovery_key_rotation_required`). The old key no longer unlocks the bundle the server hands
out; the new key is shown once ("Your new recovery key …"). Because the master key itself does not
change, anyone who copied the old wrapper earlier could still use the old key with it; full
protection needs a master-key rotation (same follow-up as above).

## Security alerts

Short email ([emails.md](emails.md)) plus a push to every device (web push and Apple alert), no IP and no
location:

| Event | Text |
|---|---|
| A new device signs in (not the signup device) | A new device signed in to your account: iPhone, 6 Dec 14:02 UTC. |
| Key material released (email code, authenticator, passkey, device link) | A new device got access to your account with an email code: Browser on Mac, 6 Dec 14:02 UTC. |
| Password changed | Your password was changed: iPhone, 6 Dec 14:02 UTC. |
| Passkey added | A passkey was added to your account: Mac, 6 Dec 14:02 UTC. |
| Recovery key created, replaced or removed | Your recovery key was changed: … / Your recovery key was removed: … |
| Recovery key used | Your recovery key was used to sign in: …. The old key no longer works. |

The table shows the push text; it ends with "Not you? Open Settings > Security." The email says the same with a button to the devices. Email subject: "<product>: security
alert". The new-device alert is skipped when the same device's key-release alert was just sent.

**Rate limits.** Every event is recorded in `security_events` (kind, platform label, method,
time; kept 90 days). Notifications for the same kind go out at most once per 10 minutes per
account, and at most 20 per account per day; later events in that window are recorded only.
Alerts can't be turned off.

## App lock (device only, off by default)

- **Apple:** Face ID or Touch ID with the device passcode as fallback (LocalAuthentication,
  `.deviceOwnerAuthentication`). Locks on launch and when the app was in the background longer
  than the chosen time.
- **Web:** a PIN of 6 to 12 digits, kept only in this browser as an Argon2id hash (core op
  `app_lock_pin_hash`). The page is covered after the chosen time without use or in the
  background. After 5 wrong PINs each further try waits 30 seconds longer (core
  `app_lock_retry_delay`). Honest limit shown in the UI: it hides SocialHub in this browser; it
  adds no encryption, and someone with this browser's developer tools can get past it.
- Choices: Immediately, After 1 minute, After 5 minutes, After 15 minutes, After 1 hour
  (default 5 minutes). "Log out" on the lock screen signs out (the PIN is forgotten with it).

## UI: Settings → Security (web and Apple, same copy)

Group "Security" (after "Privacy and security"). Sections, in order:

1. **Devices** — "Devices signed in to your account. Sign out any you don’t recognise." Each row:
   label, "This device" for the current one, "Signed in 6 Dec · Active today"; "Sign out" for the
   others. "Sign out of all other devices" when there are others. Confirmation: "Sign out
   {label}?" / "Sign out of all other devices?" with "It loses access at once, and its data is
   cleared the next time it connects. To use it again, sign in with an email code, a passkey or a
   device link." Buttons "Cancel" / "Sign out". Small print: "Signing out can’t take back data a
   device already downloaded."
2. **Password and passkeys** — "Change password" (new password and repeat, at least 12
   characters; "Password changed."), "Add a passkey".
3. **Recovery key** — "You have a recovery key." or "No recovery key yet. It lets you back in if
   you forget your password." Buttons "Create a recovery key" / "Replace recovery key" /
   "Remove recovery key". The new key is shown once: "Your new recovery key", "Store it offline.
   It is shown once. Anyone with it and your email address can unlock your account.", "Copy",
   "Done".
4. **Security alerts** — "We email you and send a notification when a new device signs in, when
   your password, passkeys or recovery key change, and when your recovery key is used. These
   alerts can’t be turned off."
5. **App lock** — switch "Lock SocialHub", choice "Lock after", the platform note (web: the
   limit above; Apple: "Unlock with Face ID, Touch ID or your device passcode.").

Guests and the fixture demo see App lock; the account sections show "Devices, password and
recovery key are for accounts." for guests. The fixture demo shows two sample devices.

**Confirm it’s you** (re-authentication dialog): "For your security, confirm it’s you before you
change this." Methods "Passkey", "Authenticator app", "Code by email" ("Send a code to …",
"Code from the email" / "Code from your authenticator app"), buttons "Cancel" / "Confirm".

Lock screen: "SocialHub is locked", "Unlock" (Apple: system prompt, "Unlock with Face ID, Touch
ID or your device passcode.", on failure "Couldn’t unlock. Try again."; web: PIN field "PIN",
"Wrong PIN. Try again.", after too many "Too many wrong PINs. Try again in N s."), "Log out".
"Lock after" is disabled while the lock is off. Web: turning it on asks for "PIN" and "Repeat PIN"
("Choose a PIN of 6 to 12 digits.", "The PINs don’t match.", button "Turn on"). Apple: turning
it on needs one successful system check ("Set a device passcode to use app lock." when there is
none).

Further shared copy: the device line reads "Signed in today|yesterday|6 Dec|6 Dec 2025 · Active
…" (en-GB day and short month, the year only when it isn't this year). The password dialog has
"New password" and "Repeat new password" ("Choose a password with at least 12 characters.",
"The passwords don’t match."). Status lines: "Signed out.", "Password changed.", "Recovery key
removed.", "Passkey added. You can log in with it now." Errors: "That code is wrong or expired.
Request a new one.", "That authenticator code is wrong. Try the next one.", "Passkey check
cancelled.", "Too many attempts. Please wait and try again.", "Use Log out for this device.",
"Something went wrong. Please try again." A device signed out remotely is cleared and then says
"This device was signed out from another device. It has been cleared." A tapped security alert
opens Settings → Security (web: `/?settings=security`; Apple: alert push `kind == "security"`).

## Core ops (web worker and Apple bridge)

| Op | Args | Result |
|---|---|---|
| `device_platform` | `{platform}` (`iphone`, `ipad`, `mac`, `watch`; web defaults to `web`) | `{}` |
| `security_devices` | — | `{devices:[{id,label,platform,created_at,last_seen_at,current}], reauth_until}` |
| `security_device_sign_out` | `{id}` | `{signed_out}` |
| `security_sign_out_others` | — | `{signed_out}` |
| `security_reauth_options` | — | `{methods, passkey, email}` |
| `security_reauth_email_code` | — | `{verification_id}` |
| `security_reauth` | `{method, code?, verification_id?, passkey?}` | `{reauth_until}` |
| `change_password` | `{password}` | `{revision}` |
| `recovery_status` | — | `{recovery_key, password, passkeys}` |
| `recovery_key_create` | — | `{recovery_key}` (shown once) |
| `recovery_key_remove` | — | recovery status |
| `app_lock_pin_hash` | `{pin}` | `{salt, hash}` (web) |
| `app_lock_pin_verify` | `{pin, salt, hash}` | `{ok}` (web) |
| `app_lock_retry_delay` | `{failures}` | `{seconds}` |

Errors keep the `"<status>: <code>"` form: `403: reauthentication_required`,
`403: device_signed_out`, `403: device_verification_required`, `422: current_device`,
`password_too_short_min_12`, `invalid_pin`.

## Tests

- Rust: `crates/socialhub-server/tests/account_security.rs` (device list, sign out one, sign out
  others, device gate, alerts and their rate limit, re-auth for bundle and passkey changes,
  recovery-key rotation).
- Web: `frontend/tests/flows/security-settings.spec.ts` (fixture demo),
  `frontend/tests/real/security-settings.spec.ts` (real backend).
- Apple: kit tests `SecurityTests.swift`, XCUITest `SecuritySettingsUITests.swift`.
