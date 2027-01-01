# Push notifications

Status: server, web and Apple (6 Dec 2026); content notifications: server and shared core done,
web and Apple in progress. Covers which events push, how sends are logged and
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

New messages, calls, likes and comments push with sealed previews: see "Content notifications"
below. Not pushed (in-app only): mentions, reactions, edits, being added to a group, event
invites.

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

and redeploy the server (`scripts/staging-deploy.sh --parts server`).

An APNs token key belongs to the Apple Developer **team**, not to one app, so a key the team
already has works for SocialHub's bundle ids too (owner decision, 6 Dec 2026: staging reuses the
team's existing key). When Vault has no `apns_key`, the staging config
(`~/.config/socialhub-staging/staging.env`) can name a private env file instead:
`SOCIALHUB_APNS_ENV_FILE=<path>` with `APNS_TEAM_ID`, `APNS_KEY_ID` and `APNS_PRIVATE_KEY` (PEM,
`\n`-escaped or multi-line). `scripts/staging.sh` copies the values into that run's secrets file
only. The deploy token can only read Vault, so writing the key there needs an admin token.

Check after a change: `scripts/staging.sh ~/.config/socialhub-staging/staging.env push-test <account id>` sends
the test push to that account's Apple devices and prints each APNs answer (200, or the reason);
the server log shows `push: apns kind=test … -> 200`.

The topic is the bundle id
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
  above (`apple/scripts/push-samples/`).

## Content notifications (owner request, 6 Dec 2026)


On iPhone and iPad, the Notification Service Extension presents opened message previews as
communication notifications. The Apple message push carries the sender's opaque account ID
(`person`) alongside the conversation ID, the opaque `message_id`, and the existing per-device
sealed preview. The app
copies thumbnails it has already opened into the app group shared with its extension
(`group.dev.socialhub.app.notifications`). Entries use AES-GCM with a key derived from the
device-only notification key and are bound to the sender. The extension reads at most one 64 KiB
thumbnail plus authentication overhead, without making a network request. Missing or invalid
entries use initials from the opened preview. If the preview cannot be opened, the generic
notification contains no sender information. Sign-out and device wipe clear the cache.

A tapped message routes to the Chats tab before loading its history. The iOS extension can leave a
short, encrypted copy of the opened preview in its shared app group. The app binds that copy to the
conversation and message IDs, expires it after 30 minutes, and displays it while loading the
real message. Message actions use the synced history. The real message is scrolled into view and
highlighted. Notifications keep the conversation ID as their thread identifier. Message alerts
currently have only the default tap action.



Marco asked for pushes for new 1:1 and group messages, calls (CallKit on iPhone and iPad), likes
and comments, with content kept end to end, per-type switches and grouped likes. The server never
sees the text: the **sender's device seals a short preview to each recipient device**, and the
recipient device opens it (Apple: Notification Service Extension; web: service worker). A device
that can't open it shows a generic text; nothing is dropped.

### Notification keys (one per device)
- Each device makes an X25519 key pair for notifications only. The private key never leaves the
  device. Apple: Keychain, access group `$(AppIdentifierPrefix)dev.socialhub.shared`, readable by
  the app and the extension (`kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`). Web: IndexedDB
  `socialhub-notify`, a non-extractable WebCrypto X25519 key the service worker can use.
- `PUT /push/notification-key {"public_key": b64url(32 bytes)}` (core op
  `notification_key_register {public_key}`) stores it for the calling device
  (`notification_keys(device_id PK, account_id, public_key, created_at)`). Re-registering replaces it.
- `alert_tokens`, `voip_tokens` and `push_subscriptions` get a `device_id` (set from the calling
  device when registered), so each push carries the preview sealed to that device.
- `GET /push/recipient-keys?chat=<id>` → `{"devices":[{"device_id","public_key"}]}`: every
  active member's devices except the caller's own device (own other devices included). `?post=<id>`:
  the post's (root post's) author's devices. Callers must be a member / able to see the post.

### Sealed preview
- HPKE (RFC 9180) Base mode, KEM DHKEM(X25519, HKDF-SHA256) 0x0020, KDF HKDF-SHA256 0x0001, AEAD
  AES-128-GCM 0x0001, `info` = `"socialhub-notification-v1"`, empty AAD.
  Wire: `b64url(enc(32) || ciphertext)`.
- Plaintext JSON, at most 512 bytes before sealing:
  `{"v":1,"from":"Anna","group":"Climbing crew"|null,"text":"See you at 7?"|null,"post":"…"|null}`.
  `text` is cut to 140 characters (`…`); media messages use "Photo", "Video", "File", "Sticker";
  a voice message uses "🎤 0:07 · <transcript>", else "Voice message · 0:07"
  (voice-transcription.md "Previews"); likes and calls have no `text`; comments carry the comment text.
- Shared test vectors: `frontend/tests/unit/notification-seal.vectors.json` (made by the Rust
  core, opened by the Rust core, the web service worker code and the Apple extension code).

### Requests carry the previews
Optional `"previews": {"<device_id>": "<sealed>"}` (at most 100 entries, 1 KiB each) on:
`POST /chats/{id}/messages` (application messages only; a sibling of `packet`, outside the
signature), `POST /posts/{id}/like`, `POST /posts` for a comment, and `POST /calls` (call start).
The core fills them; a missing preview means the generic text for that device.

### Who gets what
| Event | Switch (`notification_settings`) | Apple | Web Push payload |
| --- | --- | --- | --- |
| Message, 1:1 | `messages` | alert, `mutable-content`, `thread-id` chat, collapse per message | `{"v":1,"message":{"chat","group":false,"sealed"}}` |
| Message, group | `groups` | same, `"group":true` | same, `"group":true` |
| Call ringing | `calls` | iPhone/iPad VoIP push `{"c","r":sealed routing,"s":sealed}` (no notification key: `{"c","k","m","g","s"}`); Mac: time-sensitive alert `kind: call` | existing `call` payload + `sealed` |
| Call missed or cancelled before answer | `calls` | alert `kind: missed_call` `{call, chat, media, sealed}` | existing `missed` + `sealed` |
| Like on your post | `likes` | alert `kind: like` `{post, count, sealed}`, collapse `like:<post>` | `{"v":1,"like":{"post","count","sealed"}}` |
| Comment on your post | `comments` | alert `kind: comment` `{post, comment, sealed}` | `{"v":1,"comment":{"post","comment","sealed"}}` |

- No push to the sender, blocked pairs, removed members, own actions (liking your own post), or a
  chat muted by the recipient. Commits, welcomes and resets never push.
- Mutes: `PUT /chats/{id}/mute {"until": ISO|"always"|null}` (core op `chat_mute`), stored
  server-side (`chat_mutes(account_id, conversation_id, until)`), listed in `GET /chats` rows as
  `muted_until`, so every device and the push sender agree. Muted chats get no push.
- `GET|PUT /settings/notifications {"messages","groups","calls","likes","comments"}` (all default
  true; core ops `notification_settings`, `notification_settings_set`).
- Grouped likes: the first like on a post pushes at once; more likes within the next 10 minutes
  are counted and one push follows when the window ends (worker), `count` = likes since the last
  push, `sealed` = the latest liker's preview. Text: "Anna liked your post" /
  "Anna and 3 others liked your post". Same collapse id, so it replaces the earlier one.

### Texts (both apps)
- 1:1: title "Anna", body text. Group: title "Climbing crew", body "Anna: text".
- Likes: title "Anna liked your post", body the post's excerpt in quotes (“Sunset at the lake”)
  when the liker's device could read the post. Comments: title "Anna commented on your post",
  body the comment text, then a line `On “<post excerpt>”`. The excerpt (`post`, cut to 80
  characters) is the post's text, an event's or project's title, or "Photo"/"Video".
- Generic texts are titles (web and Apple alike; the server's APNs fallback too).
- Generic (can't open): "New message" / "New message in a group", "Incoming call",
  "Missed call", "Someone liked your post", "New comment on your post".
- Missed call: "Missed voice call from Anna" / "Missed video call from Anna".

### Wire details (server and core, 6 Dec 2026)
Clarifications made while implementing; they refine the contract above.
- **Which device is calling**: sessions don't know their device, so requests name it.
  `PUT /push/notification-key {"public_key", "device_id"}` (a device id registered by another
  account is refused, `409 device_id_taken`; an account keeps its newest 20 keys).
  `PUT /push/apns-alert`, `PUT /devices/voip-token` and `PUT /push/subscriptions/{id}` take an
  optional `device_id` (the core ops `alert_token`, `voip_token`, `push_subscribe` fill it in).
  `GET /push/recipient-keys?chat=…|post=…&device=<own id>`; each entry also has `account_id`
  (the core skips its own account's devices: the server never pushes the sender).
- **Which messages push**: a send with `previews` (even `{}`) pushes; one without pushes nothing.
  The core leaves it out for edits, reactions and other controls, group events, call records and
  call transcripts, and for empty text. So the server learns only "this message notifies".
- **Previews**: keys are device ids (UUID v4), values base64url (`=` tolerated), ≤ 1 KiB, ≤ 100;
  anything else is `400 invalid_previews` / `too_many_previews`. They are outside the message
  signature and the idempotency hash (a retry may seal again) and are never stored, except a
  ringing call's (`calls.push_previews`, dropped when it is answered or ends, or after the missed
  push) and the latest liker's while likes are grouped (`like_pushes.previews`, dropped when sent).
- **`sealed` is left out** of a push when the sender had no preview for that device. Web call
  payloads carry it inside `call`: `{"v":1,"call":{"id","chat","media","state","sealed"}}`.
- **Preview text**: the core sends `from` = own private name to connections and to the
  members of a private group; everyone else (a community's members, a public post's author, someone who
  gets a message request) gets the username; `group` = the
  group's name; `post` is `null` for now (likes and comments don't decrypt the post).
- **Apple payloads** (all alerts: `sound: default`, `mutable-content: 1`, generic text in
  `aps.alert.title`, the device's preview in `sealed`):
  - message: `kind: message`, `chat`, `group`; `thread-id` = chat, collapse id = message id.
  - like: `kind: like`, `post`, `count`; `thread-id` = post, collapse `like:<post>`.
  - comment: `kind: comment`, `post` (root), `comment`; `thread-id` = post, collapse = comment id.
  - Mac ringing: `kind: call`, `call`, `chat`, `media` (`audio`|`video`), `interruption-level:
    time-sensitive`, expiring after the ring time, collapse `call:<id>`; only `macos` alert
    tokens. VoIP pushes go to `ios` VoIP tokens only: Apple sees only the call id `"c"` and
    ciphertext. `"r"` is `{"v":1,"k": chat,"m":"voice"|"video","g":0|1}` sealed by the server to
    that device's notification key (same HPKE and info as previews; `apns::voip_routing`), `"s"`
    the caller's preview. A device without a notification key gets `"k"`, `"m"` and `"g"` in the
    clear instead of `"r"`.
  - missed or cancelled: `kind: missed_call`, `call`, `chat`, `media`, collapse `call:<id>` (it
    replaces the Mac's ringing alert), every alert token.
- **Mutes and switches** are checked when each push is sent; a muted chat also gets no call
  pushes (ringing or missed). `PUT /settings/notifications` changes only the switches it names.
  `PUT /chats/{id}/mute` answers `{"muted_until": "always"|ISO|null}`; a time in the past unmutes.
- **Grouped likes**: the window is `limits.like_push_window_seconds` (`SOCIALHUB_LIMITS`, default
  600). The worker (`worker::maintain`) sends due groups (`"likes": {"grouped_likes": n}`).
- **Core ops** (web worker and Apple bridge): `notification_key_register {public_key}`,
  `notification_settings`, `notification_settings_set {messages?, groups?, calls?, likes?,
  comments?}`, `chat_mute {id, until}`. Recipient keys are cached for 60 s per chat/post.
- **Test vectors**: `frontend/tests/unit/notification-seal.vectors.json` has `suite`, and `cases`
  with `name`, `private_key` and `public_key` (raw 32-byte X25519, base64url), `sealed`,
  `plaintext` (the exact UTF-8 JSON to compare) and `preview` (the same, parsed). Regenerate with
  `SOCIALHUB_WRITE_VECTORS=1 cargo test -p socialhub-crypto --test notification_vectors`.

## Clearing read chats (bug report, 16 Dec 2026)

A chat that is open and visible (or answered by quick reply or 👍) has no delivered
notifications: the app removes those of that chat only, matched by the push's `chat` id or
`thread-id` (`NotificationCleanup`; web `notification-cleanup.ts`). On Apple the icon badge is
the number of unread messages: per chat the larger of the app's unread count and the message
notifications still delivered. The Notification Service Extension sets it when a message push
arrives. A thumbs-up now marks the chat read up to the reaction.

Not covered: reading on **another** device does not clear this one. Read position is per device
(`receipts_read`), and read receipts are sealed and off by default, so the server has nothing to
forward. Doing it needs a new signal that tells the server when a chat was read (chat id and
message id only), sent on as a background push to the account's other devices. That is a privacy
trade-off and needs the owner's decision; iOS also delivers background pushes only best-effort.

## Taps always open the chat (bug report, 16 Dec 2026)

The app has **one** `UNUserNotificationCenterDelegate` (`AlertPushes`); moderation links go through
it. A second delegate installed after launch dropped every push tap and quick action. A tap closes
every sheet, dialog and menu (`dismissPresentations`), opens the chat on the Chats tab and shows the
first unread message under its divider (the pushed message only when nothing is unread). A tap
before the app model exists is held until `AlertPushes.start`.
