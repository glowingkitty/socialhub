# Voice and video calls

Live on staging since 30 Nov 2026 (web and server; Apple archives build, TestFlight upload waits
for the App ID capabilities; the relay needs the host firewall opened, docs/specs/staging-deploy.md
"Calls relay").

Status: owner decision of 29 Nov 2026 (voice call): end-to-end encrypted calls in three phases,
(1) one-to-one voice, (2) one-to-one video, (3) group calls. Scope change the same day (Marco):
**phase 1 only** now; video and group calls are postponed by 7 days and planned in
[docs/plans/calls-video-groups.md](../plans/calls-video-groups.md). Phase 1 is implemented on the
server, the shared Rust core, web and Apple (iOS, iPadOS, macOS). Wherever this spec mentions
video or groups, that is the design for later phases, not implemented.

Code: `crates/socialhub-crypto/src/calls.rs` (key derivation, frame format reference, SAS),
`crates/socialhub-client-core/src/calls.rs` (call ops: start, encrypted signalling, keys),
`crates/socialhub-server/src/calls.rs` (rules, signal relay, TURN credentials, pushes),
migration `0027_calls.sql`, web `frontend/src/lib/calls/`, Apple
`apple/SocialHub/Sources/Features/Calls/` and `apple/SocialHubKit/Sources/SocialHubKit/Calls.swift`.

## What people can do

- **Call buttons** in a one-to-one chat's header: voice (phone) and video (camera). Phase 3 adds
  them to group chats.
- **Calling**: a full-screen call view with the person's avatar and name, "Calling…", then
  "Ringing…" once one of their devices has the call, then the running time. Controls: mute,
  camera on/off and switch camera (video), speaker (phones), hang up, and **minimise** to a
  floating picture-in-picture tile that stays above every section and returns to the call view
  on tap. The bottom tab bar is hidden while the call view is open.
- **Incoming call**: a sheet with the caller, "Voice call" or "Video call", **Decline** and
  **Accept** (video calls also **Accept without video**). Web rings (a generated tone, no media
  file) while the page is open; on Apple, CallKit shows the system call screen, also when the app
  is closed or the phone is locked.
- **Security code**: the call view shows four emoji (and their names for screen readers),
  derived from the call's keys. Both sides see the same four; "Compare these with Lena. If they
  match, nobody else can listen in." Different emoji mean the call is not the one the other side
  sees (end the call).
- **History** (owner correction, 30 Nov 2026): every call is a **system event** in the chat, one
  centred, muted line like the group events, in time order between the messages, never a button:
  a phone icon, "Voice call · 4 min" (under a minute "48 s", over an hour "1 h 2 min"), "Missed voice
  call", "Declined voice call", "Call cancelled", with the time. Several calls stack one below the
  other. A missed incoming call uses the accent colour. Tapping a line does nothing; new calls start
  from the header's call button. The line is an end-to-end encrypted chat message, so it shows on
  every device of both people; the apps build the text from its record.
- **Settings → Privacy → "Always relay calls to hide my IP address"**. Calls with people you
  have not met in person are always relayed (see Privacy).
- Accessibility: every control has a label, the timer is announced only on change of state
  (not every second), the incoming sheet is a dialog with focus on Accept, reduced motion turns
  the pulsing avatar and the PiP spring into plain fades.

## Who can call whom (limits)

- **Connections only**: both people must have an active connection (QR in person, or an
  accepted request). Removing a connection (the app's block) ends the ability to call at once,
  and the server refuses calls from anyone who is not a connection (`403 not_connected`).
- **Guests** (account-free devices) may call their connections, **voice only**
  (`403 guest_voice_only` for video); accounts may call guests.
- Suspended accounts cannot call (`403 account_suspended`, same as messages).
- **Rate limits** (`limits.rs` `calls`): accounts 6/min, 60/h, 200/day; guests 3/min, 20/h,
  60/day; guest traffic per IP 20/min, 120/h, 300/day. A caller has at most one ringing call at
  a time (`409 call_in_progress`); a call rings for at most 45 s.
- **Group calls (phase 3)**: up to 8 people with video, up to 16 audio-only (`limits.rs`
  `group_call_video`, `group_call_audio`); a group with a guest stays voice only.
- One device per person answers; the person's other devices stop ringing ("Answered on another
  device").

## Architecture

### Media: WebRTC with frame encryption on top of DTLS-SRTP

Web uses the browser's WebRTC; Apple uses LiveKit's WebRTC binary (`LiveKitWebRTC`, BSD
licence; the same one the LiveKit Swift SDK uses in phase 3). DTLS-SRTP protects each hop.
On top of it every encoded audio and video frame is encrypted end to end before it reaches
the network, so a TURN relay or the group server only forwards ciphertext:

- Web: WebRTC Encoded Transform (`RTCRtpScriptTransform` in Chrome, Safari and Firefox; the
  older `createEncodedStreams` in older Chromium) in a dedicated worker
  (`frontend/src/lib/calls/frame-worker.ts`, AES-GCM through WebCrypto).
- Apple: `RTCFrameCryptor` on every sender and receiver with a per-participant key provider.

**Frame format (decision, 29 Nov 2026).** Apple's WebRTC exposes no hook for app code to touch
encoded frames; its only frame encryption is the built-in frame cryptor, which LiveKit's SFU
E2EE also uses. For web, Apple and the phase 3 SFU to interoperate, all three use that one
format instead of RFC 9605 SFrame's header (building WebRTC from source for Apple is not
possible on the build Mac). The security property the owner asked for is the same: per-frame
AES-GCM with keys that only the call's members hold.

```
frame = header (clear: audio 1 byte, VP8 key frame 10, VP8 delta 3) ‖
        AES-128-GCM(key, iv, aad = header, payload) (16-byte tag) ‖ iv (12) ‖ 0x0C ‖ key index
iv    = ssrc (u32 BE) ‖ rtp timestamp (u32 BE) ‖ (timestamp − (counter mod 0xFFFF)) (u32 BE),
        counter random per sender, +1 per frame
```

Video uses VP8 only (codec preference on both sides) so every client knows the clear header
size. `crates/socialhub-crypto/src/calls.rs` holds the reference encoder and decoder that the
tests use to check what went over the wire.

### Keys from the chat's MLS group

Every chat is an MLS group; each epoch has an archive key, an MLS exporter secret shared by the
members of that epoch (docs/specs/group-chats.md).

```
call secret  = HKDF-SHA256(ikm = archive key of epoch E, salt = "socialhub-call-v1",
                           info = conversation id ‖ call id ‖ E)
signal key   = HKDF(call secret, info = "signal")                     (32 bytes, XChaCha20-Poly1305 seal)
media material for participant P = HKDF(call secret, info = "media" ‖ P)   (32 bytes)
frame key    = HKDF-SHA256(ikm = media material, salt = "SocialHubCallFrameKey",
                           info = 128 zero bytes, 16 bytes)        (what the frame cryptors derive)
security code = HKDF(call secret, info = "sas" ‖ sorted DTLS fingerprints) → 4 × 6 bits
                → 4 emoji from a fixed list of 64
```

`P` is `account id:join id` with a random join id per device and call, so two senders never
share a key and IVs cannot repeat across senders. Only members of epoch E can derive anything;
the server has no archive key. Group calls (phase 3) re-key whenever the group's MLS epoch
changes: the new epoch's key gets the next key index, and a removed member, who holds no grant
for the new epoch, cannot decrypt the media sent after it.

### Signalling inside the encrypted chat channel

Offer, answer, ICE candidates, ringing, accept, decline, busy and hang up are JSON signals,
sealed with the call's signal key and signed by the sender's account key (the chat's packet
signature), then posted as opaque envelopes:

- `POST /calls` `{id, conversation_id, media}`: the rules above; the server keeps the call
  record (ids and times only), sends content-free pushes to the callee's devices and returns
  `{ice_servers, relay_required}` (TURN credentials, below).
- `POST /calls/{id}/signals` `{envelope}` (≤ 32 KiB, 60 per call per minute per sender):
  stored for the other members for 2 minutes.
- `GET /calls/signals?after=N&wait=25`: a long poll per device; returns envelopes addressed to
  the account, newest cursor. Pages stay open on this channel only while signed in and
  visible, or while a call is active.
- `POST /calls/{id}/state` `{state: answered|ended, reason?}`: the server marks the call
  answered (stops the other devices' pushes, sends "answered elsewhere") or ended.
- `GET /calls/turn`: fresh relay credentials for a running call (ICE restart).
- `PUT /devices/voip-token` `{token, platform: ios|macos, environment}`: Apple PushKit tokens.

The server sees the envelope sizes and times and the opaque ids of caller, callee, call and
chat; never SDP, candidates, IP addresses from candidates, or keys. The call history line is a
normal end-to-end encrypted chat message (`{"text":"Voice call · 4 min","call":{...}}`) that
the caller's device sends when the call ends.

### One-to-one: peer to peer with a TURN relay

- Self-hosted **coturn** (`infra/staging/turnserver.conf`) with the REST credential scheme:
  `username = expiry:opaque random`, `credential = base64(HMAC-SHA1(secret, username))`,
  valid for 10 minutes (`SOCIALHUB_TURN_SECRET`, from Vault). The server returns
  `turn:`/`turns:` URLs from `SOCIALHUB_CALLS` (`turn_urls`). Credentials carry no account id.
- **Privacy rule**: a direct connection reveals both IP addresses to each other. A device
  sets `iceTransportPolicy: "relay"` (only relay candidates leave it, so the other side never
  learns its address) when
  - the other person is a connection you have **not met in person** (a remote request; the
    server tells it with `relay_required`), or
  - the setting **"Always relay calls to hide my IP address"** is on.
- **Default of the setting (proposal)**: off for people met in person (QR, NFC). They already
  met face to face, direct calls sound better and cost nothing; the setting turns relaying on
  for everyone. Non-met connections are always relayed regardless of the setting.

### Groups (phase 3): LiveKit SFU

Self-hosted LiveKit server (Apache 2.0) in the staging compose project; the SocialHub server
mints LiveKit access tokens (room = call id, identity = `P`, short-lived) for members only;
LiveKit sees ciphertext frames (its E2EE mode with our per-participant keys from the group's
epoch), room membership and timing. Web uses `livekit-client` (Apache 2.0) with a custom key
provider fed from the core; Apple uses the LiveKit Swift SDK (Apache 2.0).

### Incoming calls when the app is not open

- **Apple**: PushKit VoIP push with an empty payload except opaque ids (`{"c": call id,
  "k": chat id}`). iOS requires reporting a CallKit call for every VoIP push; the app reports
  "SocialHub call", then fetches and decrypts the signals and updates the caller's name from the
  device's own chat list. The server sends with APNs token auth (`SOCIALHUB_APNS_*`, ES256 JWT;
  disabled when unset). macOS uses the same push when the app runs and a local notification
  otherwise.
- **Web**: the existing Web Push subscription (reminders, docs/specs/chat-reminders.md) gets
  `{"v":1,"call":{"id":…,"chat":…,"state":"ringing"|"missed"}}`; the service worker shows
  "Incoming call from Lena" or "Missed call from Lena" using the encrypted chat title snapshot
  already on the device (generic text otherwise). Clicking opens the chat. No PWA install needed.

## Privacy

What the server keeps (`calls` table, 30 days like delivered messages, then deleted): call id,
chat id, caller and callee account ids (opaque), voice or video, when it started, was answered
and ended, and how it ended. Signals: opaque ciphertext for at most 2 minutes. The TURN relay
sees the IP addresses of the two devices it relays for (not their accounts) and only encrypted
media; coturn is run without traffic logs. Plain-language text: `docs/legal/privacy-policy.md`
"Calls".

## Costs (estimate, 29 Nov 2026)

Assumptions: Opus voice about 50 kbit/s per direction including packet overhead; one-to-one
video (VP8, 720p, adaptive) about 1.3 Mbit/s per direction; half the users active on a day;
an active user spends 6 minutes in voice and 2 in video calls a day; a relayed call costs the
relay its two streams in and out. "Relayed share" 30% (non-met connections, people who turn
the setting on, and the 10–20% of networks where direct paths fail) and a worst case of 100%.

| | 100 users | 1,000 users |
|---|---|---|
| Call minutes per day (voice / video) | 150 / 50 | 1,500 / 500 |
| TURN egress per month, 30% relayed | ≈ 10 GB | ≈ 100 GB |
| TURN egress per month, all relayed | ≈ 33 GB | ≈ 330 GB |
| Peak concurrent relayed video calls | 1–2 | 5–10 (≈ 15–30 Mbit/s) |
| Group calls (SFU, phase 3), 20% of call minutes, 5 people | ≈ 40 GB | ≈ 400 GB |
| Server | coturn and LiveKit fit on the staging VM (2 vCPU) | a separate 2–4 vCPU VM for coturn + LiveKit |

Bandwidth is the main cost. EU VPS offers usually include 20 TB of traffic a month (about €1 per
further TB at Hetzner; check current prices), so even the worst case at 1,000 users stays inside
the included traffic; the extra cost is the 2–4 vCPU VM (≈ €5–15 a month) once calls outgrow the
staging VM. CPU: coturn relays hundreds of Mbit/s on 2 vCPU; LiveKit needs about one vCPU per
~100 forwarded video tracks.

## Tests

Per phase (`crates/socialhub-server/tests/calls.rs`, `crates/socialhub-crypto` unit tests,
`frontend/tests/real/calls.spec.ts`, `frontend/tests/flows/calls.spec.ts`, Apple kit and UI
tests written but not run on the Mac):

- Frame encryption end to end: a tap in the receiving worker records the frames exactly as they
  arrived from the relay (before decryption); the test checks with the Rust reference that every
  frame has the trailer, decrypts only with the derived key, never with a wrong one, and that
  the clear part is only the codec header.
- The connection uses the TURN-only path (both sides `relay`, selected candidate pair `relay`
  in `getStats`), with coturn started in the E2B sandbox.
- Force-relay for a connection not met in person: only relay candidates are sent.
- Signalling is never plaintext on the server: after a call, every row of `calls` and
  `call_signals` and the server log contain no SDP or candidate markers (`v=0`,
  `a=fingerprint`, `candidate:`, `a=ice-ufrag`).
- Ringing, accept, decline, missed and answered-elsewhere in two and three browser contexts with
  fake media devices; call history lines; the security code matches on both sides.
- Rules: not connected, guest video, rate limits, one ringing call per caller.

## Apple (phase 1)

- Kit: `apple/SocialHubKit/Sources/SocialHubKit/Calls.swift`: `CallEngine` (the web engine's logic,
  same core ops), `DemoCallEngine` (the demo), models and texts; tests `CallsTests.swift`.
- App: `apple/SocialHub/Sources/Features/Calls/`: `WebRTCCallMedia` (LiveKitWebRTC 150.7871.06,
  `RTCFrameCryptor` with a per-participant key provider: HKDF, salt `SocialHubCallFrameKey`, no
  ratchet, frames without a key dropped), `CallKitController` (iOS: CallKit and PushKit VoIP;
  calls are not added to the phone's recents), `CallViews` (call screen, incoming sheet, PiP tile,
  header button, history line, relay setting), `AppModel+Calls`. UI test `CallsUITests.swift`.
- macOS: no CallKit or VoIP push (Apple supports neither for this on the Mac); the app rings
  while it runs, like the web page.

## Web and Apple differences (allowed)

- Ringtone: web synthesises its ring in Web Audio while the page is open; iOS uses CallKit's
  system ringtone and call screen (also locked or closed); macOS shows the in-app sheet.
- Incoming calls while closed: iOS VoIP push + CallKit; web a Web Push notification (when allowed);
  macOS none while the app is closed (local notification is not possible without a push).
- Speaker/earpiece: iOS routes audio through CallKit's system controls; the web has no speaker
  toggle (the browser and OS choose the output).
- Icons: web draws original inline SVG icons; Apple uses SF Symbols for the same controls.
