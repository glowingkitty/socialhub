# Plan: video calls and group calls (phases 2 and 3)

Status: phase 2 (one-to-one video) and screen sharing were built on 30 Nov 2026 (Marco expanded
the scope after voice worked); see [docs/specs/calls.md](../specs/calls.md). The phase 2 section
below is kept as the record of the plan; the spec describes what was built (camera and screen as
two fixed transceivers switched with `replaceTrack`, so no renegotiation). **Group calls (phase 3)
were built on 6–7 Dec 2026 as a peer-to-peer mesh** (Marco: no media server; 3 with video, 6 in a
call; every member may join), not with LiveKit; see docs/specs/calls.md "Group calls" and
"Server-routed mode" (the SFU switch point, evaluated on 14 Dec 2026). The phase 3 section below
is the earlier SFU plan, kept for that evaluation.

Open after the mesh (7 Dec 2026):
- **Hardware video encoding.** The frame format's clear header is defined for VP8 only, and VP8
  encodes in software on iPhone, iPad and Mac (VideoToolbox has H.264 and HEVC). Hardware
  encoding needs an H.264 mode of the frame format: the clear part must keep the NAL unit headers
  (and the first bytes of each slice) so the packetiser and the receiver's depacketiser still
  work, which the web frame worker, Apple's `RTCFrameCryptor` (it has an H.264 path that keeps NAL
  headers) and the Rust reference must agree on. Worth doing before raising the video seats.
- **Screen sharing and call transcription in group calls.**
- **Re-keying mid-call** when the group's epoch changes (members added during a call join the
  next call).

Still open from phase 2: **iPhone and iPad screen sharing** needs a ReplayKit Broadcast Upload
Extension (a second target in `apple/project.yml`, `RPBroadcastSampleHandler` that writes frames
into an App Group shared-memory ring buffer, the app reading them into its screencast source,
`RPSystemBroadcastPickerView` as the button). Blocked on Marco: an App ID for the extension and
the App Group capability on both App IDs.

## What phase 1 already provides (no rework needed)

- **Keys** (`crates/socialhub-crypto/src/calls.rs`): one call secret per call and MLS epoch,
  then key material per participant (`account:join`), frame keys derived by the platforms, and
  the security code. Video frames use the same material; groups add more participants and a
  key index per epoch.
- **Frame format**: one format for audio and video on web (`frontend/src/lib/calls/frame-worker.ts`,
  which already knows the VP8 header sizes: key frame 10 bytes, delta 3), Apple (`RTCFrameCryptor`)
  and LiveKit's E2EE. The worker keeps a key ring per participant (the last 4 indexes), so a
  re-key does not drop frames in flight.
- **Signalling** (`call_signal`, `call_poll`): kinds are generic, every signal names `from` and
  optionally `to`, and `media` already exists (used for mute today; camera on/off later).
- **Server** (`crates/socialhub-server/src/calls.rs`): `calls.media` accepts `video` (for guests
  too since 30 Nov 2026); `CallLimits.group_video` (8) and `group_audio` (16) exist;
  `/calls` refuses group chats with `group_calls_unavailable` until phase 3.
- **UI**: one call view with picture-in-picture, the incoming sheet, history lines with `media`,
  the relay setting. Apple: `CallEngine`/`CallMedia` in SocialHubKit, `WebRTCCallMedia`, CallKit
  (`supportsVideo` is false today).

## Phase 2: one-to-one video

1. **Server**: drop nothing; `POST /calls` with `media: video` already works for two accounts.
   Add `video` to the incoming push text ("Incoming video call" is already in the service
   worker).
2. **Core**: `call_line` already says "Video call · 0:48". No change.
3. **Web** (`frontend/src/lib/calls/engine.ts`):
   - `getUserMedia({audio, video: {width: 1280, height: 720, frameRate: 30, facingMode: "user"}})`;
     a camera track with the sender transform (`kind: "video"` already passed).
   - Codec preference **VP8 only** on both sides (`transceiver.setCodecPreferences`), so every
     client knows the clear header size; H.264 would need NAL unit parsing in the worker.
   - Signals: `media` `{camera: on|off}` when the camera is toggled; renegotiation is not
     needed for on/off (`track.enabled`), only for adding video to a voice call (an `offer` with
     `restart: false` from either side; handle glare by letting the caller win).
   - UI: the header's video button, the remote video full-screen with the own preview in a
     corner, camera on/off, switch camera (`facingMode` toggle / `enumerateDevices` on desktop),
     "Accept without video" on the incoming sheet, PiP with the remote video.
   - Tests: the same intercepting test with `kind: "video"` frames (key frames have a 10-byte
     clear header); a fake camera already exists in the Playwright config.
4. **Apple**: a camera track (`LKRTCCameraVideoCapturer`), a frame cryptor on the video sender
   and receiver, VP8 preference, `supportsVideo = true` in CallKit, `RTCMTLVideoView` for the
   remote and local video, switch camera; macOS uses the built-in camera.
5. **Bandwidth**: about 1.3 Mbit/s per direction at 720p; see the cost table in the spec.

## Phase 3: group calls (LiveKit SFU)

### What LiveKit needs

- **Server**: `livekit-server` (Apache 2.0) as a container in `compose.staging.yaml` next to
  coturn, with its own TURN disabled (coturn already runs) or LiveKit's embedded TURN on 443/TLS
  for restrictive networks. Ports: 7880 (HTTP/WebSocket, behind Caddy at `/rtc`), 7881 (TCP
  fallback), a UDP range (e.g. 50000–50100) or a single UDP mux port 7882. Config:
  `keys: {<api key>: <secret>}` from Vault, `room.auto_create: true`, `room.empty_timeout: 60`,
  `logging.level: warn` (no participant details in logs).
- **SocialHub server**: `POST /calls` for group chats mints a LiveKit access token (JWT HS256 with
  the API secret): `video.room = call id`, `video.roomJoin = true`, `identity = account:join`
  (opaque), `ttl = 10 min`, `canPublish`, `canSubscribe`, no `name` or metadata. Members only;
  the cap from `limits.calls.group_video` / `group_audio` is checked against the room's
  participant count (`RoomService.ListParticipants`, server-to-server).
- **Encryption**: LiveKit E2EE with **per-participant keys** (not the shared-key mode): the core
  gives every member the key material for every participant (`call_keys` with the participant
  list from a `roster` signal), so each sender has its own key and IVs never collide.
- **Re-key on membership changes**: when the group's MLS epoch changes (someone added or
  removed), every device derives the call secret for the new epoch, sends `rekey {epoch_id,
  key_index}` (sealed with the new epoch's signal key, so a removed member cannot open it) and
  switches its sender to the new key index after 1 s; receivers keep the old index for a few
  seconds. A removed member has no archive key for the new epoch and hears nothing after that.
  A newly added member derives only the new epoch's keys (no earlier audio).
- **Security code** for groups: derived from the call secret of the current epoch only (no DTLS
  fingerprints: every client talks to the SFU); the UI says "Everyone in the call sees the same
  code".
- **Web**: `livekit-client` (Apache 2.0) with `ExternalE2EEKeyProvider`-compatible key handling
  fed from the core (`setKey(participant, material, index)`); its worker uses the same frame
  format (salt must be set to `SocialHubCallFrameKey` and HKDF derivation, matching
  `crates/socialhub-crypto/src/calls.rs`); verify against the Rust reference with the same tap test.
- **Apple**: the LiveKit Swift SDK (Apache 2.0) with `E2EEManager` and a custom key provider
  (`BaseKeyProvider(isSharedKey: false)`, ratchet salt `SocialHubCallFrameKey`, HKDF); it uses the
  same `LiveKitWebRTC` binary already in `project.yml`.
- **Signalling**: ringing a group goes through the same sealed signals (`ring` to every member,
  `join`/`leave`); the SFU handles SDP itself (LiveKit's own signalling over its WebSocket carries
  SDP and candidates for the SFU connection: no end-to-end content, but it is not inside the
  chat channel). Document this in the privacy policy (the SFU sees room membership, IP
  addresses and timing).
- **UI**: a call button in group chats (voice; video when ≤ 8), a grid of participants, active
  speaker highlight, "Join" on the group chat while a call is running, the participant cap error.
- **Tests**: three browser contexts in one call; a fourth "SFU tap" client joins without keys and
  checks that every received frame is ciphertext (decrypts only with the sender's key in the
  Rust reference); removal re-keys within N seconds and the removed browser decrypts nothing
  afterwards; caps.
- **Costs**: see the spec's table; LiveKit needs about one vCPU per ~100 forwarded video tracks.

## Open questions for Marco (decide when work resumes)

1. Default of "Always relay calls" for people met in person: proposed **off** (direct calls,
   better quality, no relay cost); people not met in person are always relayed.
2. Video for guests: decided **yes** (Marco, 30 Nov 2026): the same rules for voice, video and
   screen sharing; group calls follow that too.
3. Group call caps: proposed 8 with video, 16 audio only.
4. A separate VM for coturn and LiveKit once calls outgrow the staging VM (≈ €5–15/month).
