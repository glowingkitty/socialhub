# Push notifications

Status: server, web and Apple (6 Dec 2026). Covers which events push, how sends are logged and
watched, "Send test notification", and the APNs key the server needs.

## Incident, 6 Dec 2026

An admin of a group was not told about a join request. Two causes:

1. **The server had no APNs key.** `SOCIALHUB_APNS_KEY`, `_KEY_ID` and `_TEAM_ID` were empty in
   staging (nothing in Vault, and `scripts/staging.sh` did not pass them), and the sender returned
   early without a log line. So **no Apple push was ever sent**: no VoIP calls while the app was
   closed, no connection or message request alerts. Request emails were also suppressed because
   an Apple app was registered ("pushes reach it").
2. **Group join requests notified no one.** `POST /group-links/join` stored the request and
   returned; no Web Push, no APNs alert, no email.

Also found: the Apple app only asked for notification permission when a chat reminder was set,
so alerts could not show even if they had been sent.

## Events that push

| Event | Web Push (browsers) | APNs (Apple) | Email |
| --- | --- | --- | --- |
| Connection request (QR, invite link) | `{"v":1,"request":true}` | alert, `kind: connection_request` | only without a reachable Apple app, setting on |
| Message request | `{"v":1,"message_request":true}` | alert, `kind: message_request` | same, own setting |
| Group join request (approval or not) | `{"v":1,"group_join_request":true,"chat"}` to every active admin | alert, `kind: group_join_request`, `chat` | none |
| Incoming call | `call` payload (ringing, missed) | VoIP push (CallKit) | none |
| Chat reminders | `{"v":1,"reply","remind"}` | none: local notifications on each device | none |
| Post or comment hidden | strikes payload | none (in-app) | none |
| Test (Settings) | `{"v":1,"test":true}` | alert, `kind: test` | none |

All texts are fixed and name no one ("Someone asked to join your group"); the apps load what it is
about themselves. Payloads carry opaque ids only (`chat`).

Not pushed (in-app only, by design so far): new messages, mentions, reactions, being added to a
group, event invites. New-message pushes need a Notification Service Extension that decrypts
the end-to-end encrypted payload with the shared core (keys in an App Group keychain) and a
per-chat mute and "active elsewhere" rule; that is a separate decision (apple/README.md
"Remote notifications").

## Logging and alerts

- Every send logs one line: `push: apns kind=… type=alert|voip platform=… env=… device=<hash>
  account=<prefix> -> <status> <reason>` or `push: web kind=… service=<host> device=<hash> ->
  <status>`. Device tokens and endpoints appear only as an 8-hex SHA-256 prefix.
- At startup the server logs `push: apns configured (topic …)` or a `WARNING apns not configured`.
  A push skipped for that reason logs `push: apns NOT CONFIGURED, skipped kind=… devices=N` and
  the first one per process emails the admin (`SOCIALHUB_ADMIN_EMAIL`).
- Each APNs token (`alert_tokens`, `voip_tokens`) and Web Push subscription keeps `failures` (in
  a row), `last_error`, `last_failure_at` and `last_success_at` (migration 0049). The third
  failure in a row logs `ALERT push: …` and emails the admin once; a delivery resets the count.
- APNs `410`, `BadDeviceToken`, `DeviceTokenNotForTopic` and `Unregistered` drop the token (the
  app registers again at its next launch); a push service `404/410` drops the subscription.
- Request emails count an Apple app as reachable only while an APNs key is configured.

## Send test notification

Settings → Notifications and reminders → **Send test notification** (web and Apple, signed-in
accounts). `POST /push/test {"apns_token"?, "endpoint"?}` (core op `push_test`) sends one push to
every Apple device and browser of the account and answers each device's result:

```json
{"apns_configured": true, "devices": [{"channel": "apns", "platform": "ios",
  "environment": "production", "this_device": true, "ok": true, "status": 200, "reason": null,
  "removed": false, "failures": 0, "last_success_at": "…"}]}
```

The apps list the devices ("This iPhone: delivered", "Mac: failed, BadDeviceToken", "Server: Apple
pushes are not set up"). The Apple app shows the test push even while it is open. Limit: 5 a
minute, 30 a day per account.

## APNs key (server)

The server signs APNs requests with a token-based auth key (`.p8`, ES256). Create it once in the
Apple Developer account: Certificates, Identifiers & Profiles → Keys → **+** → name it, tick
**Apple Push Notifications service (APNs)**, environment **Sandbox & Production**, Continue,
Register, Download (`AuthKey_<KEYID>.p8`; it can be downloaded only once). Then store it in Vault
KV `socialhub/staging`:

- `apns_key`: the file's contents (PEM; `scripts/staging.sh` passes it base64-encoded),
- `apns_key_id`: the 10-character Key ID,
- `apns_team_id`: the Team ID (Membership details).

and redeploy the server (`scripts/staging.sh … up`). The topic is the bundle id
`dev.socialhub.app` (VoIP: `dev.socialhub.app.voip`). Each Apple device registers its token with
its environment: TestFlight and App Store builds `production`, Xcode debug builds `sandbox`.

## Apple app

- `AlertPushes` registers for remote notifications on every launch and sends the token after each
  sign-in; a failed registration or upload is kept and shown in Settings.
- Permission is asked once after sign-in ("so you hear about requests and calls"), not only when
  a reminder is set.
- Taps: `connection_request` and `message_request` open People; `group_join_request` opens the
  group's join requests; `test` does nothing more.
- Simulator check: `xcrun simctl push <udid> dev.socialhub.app payload.apns` with the payloads
  above (`apple/SocialHub/Resources/PushSamples/`).
