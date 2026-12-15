# Voice and video calls

Live on staging since 30 Nov 2026 (web and server; Apple archives build, TestFlight upload waits
for the App ID capabilities; the relay needs the host firewall opened, docs/specs/staging-deploy.md
"Calls relay").

Status: owner decision of 29 Nov 2026 (voice call): end-to-end encrypted calls in three phases,
(1) one-to-one voice, (2) one-to-one video, (3) group calls. Phase 1 (voice) shipped on 30 Nov
2026. Expansion the same day (Marco, voice call): **one-to-one video, screen sharing, the started
and ended history lines and the running-call indicators** (this spec). **Group calls** (Marco,
6 Dec 2026): a peer-to-peer mesh, up to 3 people with video and up to 6 in a call, see
"Group calls" below; a server-routed mode (SFU) is evaluated on 14 Dec 2026 and not built.

Code: `crates/socialhub-crypto/src/calls.rs` (key derivation, frame format reference, SAS),
`crates/socialhub-client-core/src/calls.rs` (call ops: start, encrypted signalling, keys, history
lines), `crates/socialhub-server/src/calls.rs` (rules, signal relay, TURN credentials, pushes,
`video_allowed`), migration `0027_calls.sql`, web `frontend/src/lib/calls/` and
`frontend/src/lib/components/Call*.tsx`, Apple `apple/SocialHub/Sources/Features/Calls/` and
`apple/SocialHubKit/Sources/SocialHubKit/Calls.swift`.

## What people can do

- **Call buttons** in a chat's header, one-to-one and group chats alike: tap for voice, press and
  hold for video. In a group chat it calls the whole group; while a group call runs that you're
  not in, the button becomes a green **Join** pill ("Join the voice call in Climbing crew, 3
  people in it").
- **Calling**: a full-screen call view with the person's avatar and name, "Calling…", then
  "Ringing…" once one of their devices has the call, then the running time. Controls: mute,
  camera on/off (any call: a voice call turns into video with the camera button), switch camera
  (front/back on phones, the next camera on computers), share screen (computers), hang up, and
  **minimise**. The bottom tab bar is hidden while the call view is open.
- **Video**: the other person's camera fills the screen, your own camera is a small mirrored
  preview at the top right ("Your camera"); the name, time and security code sit on soft scrims.
  When the network gets worse the camera trades resolution and frame rate for smoothness
  (1.2 Mbit/s full 720p at 30 fps → 450 kbit/s half size at 24 fps → 180 kbit/s quarter size at
  15 fps, chosen every 4 s from the connection's available outgoing bitrate); a shared screen keeps
  its resolution and lowers the frame rate first (15 → 8 → 4 fps). Same levels on web and Apple
  (`VIDEO_LEVELS`, `CallVideoLevels`).
- **Screen sharing**: desktop browsers (`getDisplayMedia`) and the Mac app (ScreenCaptureKit's
  system picker: a screen, a window or an app). While sharing, a red bar says "You are sharing your
  screen" with **Stop sharing**; the top pill shows "Sharing". The screen travels as its own video
  track, encrypted exactly like the camera. The other side sees it at full size and can zoom
  (pinch, trackpad or wheel, drag to pan, double-tap, and + / − / fit buttons; screen readers get
  "Lena's shared screen, 150 percent" and adjustable actions). Phones and tablets: mobile Safari
  can't share a screen, so the web hides the button and says "Screen sharing works from a
  computer."; iPhone and iPad would need a ReplayKit broadcast extension (an extra app target with
  an App Group, see the plan), so the iOS app shows the same note for now.
- **Guests** (owner, 30 Nov 2026): voice, video and screen sharing follow one rule. Anyone marked
  as met may call, guest or account, in either direction; everyone else is refused (see "Who can
  call whom"). The server still sends `video_allowed`, always `true`. (Until 30 Nov a call with a
  guest was voice only.)
- **Incoming call**: a sheet with the caller, "Incoming voice call" or "Incoming video call",
  **Decline** and **Accept** (video calls also **Answer without video**). Web rings (a generated
  tone, no media file) while the page is open; on Apple, CallKit shows the system call screen, also
  when the app is closed or the phone is locked.
- **A running call while you do other things** (owner, 30 Nov 2026): no floating window inside the
  app. Leaving the app during a video call on iPhone or iPad shrinks it to the system's Picture in
  Picture window (owner, 11 Dec 2026; "The system call screen" below).
  - In the call's chat, minimised (owner, 13 Dec 2026): the call button becomes one round green
    button in the same place and size, with a subtle pulsing ring and the running time just below
    it (tap: back to the full-screen call). No end button in the header: the call screen ends the
    call (and CallKit, the lock screen and Picture in Picture). The same in group chats and
    communities. Messages and files can be sent as usual during the call.
  - The keyboard never shows over the call screen: showing it (returning from the chat), starting
    a call and answering one end any text editing first (web: the focused field lets go).
  - Audio with CallKit (owner, 13 Dec 2026): the app sets the call's audio session (play and
    record, voice chat) in the start and answer actions and leaves activation to CallKit; WebRTC
    plays and records only between CallKit's didActivate and didDeactivate. A phone woken by the
    VoIP push used to keep the app's ambient launch category, so an answer on the lock screen had
    no microphone and no sound; nothing switches the session back to ambient while a call is
    being set up.
  - A video call without the other side's picture shows their photo in the free space above the
    controls, as large as fits (at most 160 pt), never behind the controls or the line under them.
  - Anywhere else: an animated pill centred at the top, between ••• and the share and profile
    buttons, with a pulsing dot, the running time and the person; tapping it opens the chat.
    Hidden while that chat is on screen. When a voice message is being recorded too, the call pill
    sits below the recording pill.
  - The chat list shows a pulsing green phone on the chat with the call (", call in progress" for
    screen readers).
- **Security code** (owner, 30 Nov 2026: hidden by default, like Signal and WhatsApp): the call's
  ••• menu ("Call options") has **Verify encryption**, which shows four emoji (their names for
  screen readers), derived from the call's keys, with one line: "Compare these with Lena: if you
  both see the same four, nobody else can listen in." **Done** or Escape hides them. Different
  emoji mean the call is not the one the other side sees (end the call).
- **History**: call bubbles appear in chronological order between messages. Each includes the
  call type, outcome, time and direction. Incoming bubbles appear on the left and outgoing ones
  on the right. The outcome shows "Voice call started" or "Video call started" when the call
  connects, "Call ended · 4 min 12 s" when it ends, or the reason if it never connected, such as
  "Missed voice call". A missed incoming call uses the accent colour. The caller's device writes
  the end-to-end encrypted record (`{"call": {media, outcome, seconds, caller}}`) for both people.
- **Settings → Privacy → "Always relay calls to hide my IP address"**. Calls with people you
  have not met in person are always relayed (see Privacy).
- Accessibility: every control has a label, the timer is announced only on change of state
  (not every second), the incoming sheet is a dialog with focus on Accept, reduced motion turns
  the pulsing dots and avatar into still ones.
- **Interruptions** (Apple): a phone call or another app's call puts this one on hold through
  CallKit (Hold & Accept): the microphone and camera pause and come back when you take it back
  (Swap on the system screen, or unmute in the app); End & Accept ends it. While Picture in
  Picture shows, the camera keeps filming (iOS 18 multitasking camera access); without it, the
  camera pauses while the app is in the background and resumes when it comes back (the other
  side sees the avatar meanwhile). The Mac keeps filming.

## Who can call whom (limits)

- **Only people marked as met** (owner, 6 Dec 2026; docs/reports/misuse-threat-assessment.md
  3.5): both people must have an active connection, which only a QR or NFC scan or an accepted
  "We've met" makes. People who chat through a profile link or an accepted message request can
  write but not call until one of them taps **We've met in person** and the other confirms.
  Removing a connection or blocking ends the ability to call at once. The server refuses every
  other call (`403 not_met`; before 6 Dec `not_connected`) and nothing rings.
- **The apps say it before anyone tries**: `GET /chats` and `GET /chats/{id}` carry `met`
  (true or false) for 1:1 chats, passed through the core's `group_info`/`chat_overview`. When it
  is false, the call button stays in the header but is dimmed and starts nothing; a tap (or a
  mouse hover on the web) explains: "Calls are for people you've met in person. Tap We've met in
  person in the chat first." (the owner of a profile link chat, who has that button) or "Calls
  are for people you've met in person. Once you're connected, you can call each other." (everyone
  else). Web `ChatCallButton` with `lib/calls/met.ts`; Apple `ChatCallButton` with `CallMet`
  (`Calls.swift`); same wording. A refused start still ends as "Calls are for people you've met
  in person." Message request chats waiting for an answer have no call button at all. The Watch
  has no call buttons.
- **No relay for everyone (postponed)**: the assessment proposed relaying every call to hide IP
  addresses; Marco chose met-only calls instead and postponed the TURN relay for everyone (6 Dec
  2026). The relay rules below are unchanged.
- **Blocks** (docs/specs/message-requests.md "Block"): a block ends the connection. A call from
  the blocked person still starts as usual for them but never rings the blocker (no push, no
  VoIP push, no poll entry, no signals) and rings out unanswered; the blocker calling the person
  they blocked gets `403 blocked`.
- **Guests** (account-free devices) call their connections like accounts do: voice and video,
  either direction.
- Suspended accounts cannot call (`403 account_suspended`, same as messages).
- **Rate limits** (`limits.rs` `calls`): accounts 6/min, 60/h, 200/day; guests 3/min, 20/h,
  60/day; guest traffic per IP 20/min, 120/h, 300/day. A caller has at most one ringing call at
  a time (`409 call_in_progress`); a call rings for at most 45 s.
- **Group calls** (Marco, 6 Dec 2026): **every member of the group** may start or join one; there
  is no per-pair "met in person" check (one-to-one calls stay restricted to connections). Up to
  **3 people with video** and **6 in a call** (`CallLimits` `group_video`, `group_audio`); the
  server keeps the seats. Removed members and people outside the group are refused; group
  signals are rate limited (600/min per call and account). Guests are not members of groups.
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
        AES-256-GCM(key, iv, aad = header, payload) (16-byte tag) ‖ iv (12) ‖ 0x0C ‖ key index
iv    = ssrc (u32 BE) ‖ rtp timestamp (u32 BE) ‖ (timestamp − (counter mod 0xFFFF)) (u32 BE),
        counter random per sender, +1 per frame
```

Video uses VP8 only (codec preference on both sides) so every client knows the clear header
size. `crates/socialhub-crypto/src/calls.rs` holds the reference encoder and decoder that the
tests use to check what went over the wire.

### Keys from the chat's MLS group

Every chat is an MLS group; each epoch has an archive key, an MLS exporter secret shared by the
members of that epoch (docs/specs/group-chats.md).

Post-quantum (5 Dec 2026, docs/reports/post-quantum.md): call keys only come from chats whose MLS
group uses the hybrid suite (`openmls-pq`, X-Wing key agreement), and whose archive keys are
granted to X-Wing keys. Each device checks its own group state, not the server's answer. Starting
a call in a classical chat first re-establishes the chat on the hybrid suite when the caller owns
it and every member device has a hybrid key package; otherwise the call is refused
(`call_needs_update`, "Calls need everyone in this chat on the current app version"). The
answering side refuses keys of a classical chat the same way. Frame keys are AES-256 (call
secret salt `socialhub-call-v2`); a v1 client and a v2 client cannot connect a call.

```
call secret  = HKDF-SHA256(ikm = archive key of epoch E, salt = "socialhub-call-v2",
                           info = conversation id ‖ call id ‖ E)
signal key   = HKDF(call secret, info = "signal")                     (32 bytes, XChaCha20-Poly1305 seal)
media material for participant P = HKDF(call secret, info = "media" ‖ P)   (32 bytes)
frame key    = HKDF-SHA256(ikm = media material, salt = "SocialHubCallFrameKey",
                           info = 128 zero bytes, 32 bytes)        (what the frame cryptors derive)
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

When both peers select a direct ICE candidate pair, voice and video travel between the
devices. The API still handles ringing, call state, encrypted signaling and recovery.
The real-backend call test selects a direct route after a QR connection and verifies that
both devices keep receiving audio and video packets with application API requests blocked.

- Self-hosted **coturn** (`infra/staging/turnserver.conf`) with the REST credential scheme:
  `username = expiry:opaque random`, `credential = base64(HMAC-SHA1(secret, username))`,
  valid for 10 minutes (`SOCIALHUB_TURN_SECRET`, from Vault). The server returns
  `turn:`/`turns:` URLs from `SOCIALHUB_CALLS` (`turn_urls`). Credentials carry no account id.
- **Privacy rule**: a direct connection reveals both IP addresses to each other. A device
  sets `iceTransportPolicy: "relay"` (only relay candidates leave it, so the other side never
  learns its address) when
  - the other person is a connection you have **not met in person** (a remote request or an old
    invite link; the server tells it with `relay_required`). Met in person means a QR or NFC scan
    or, since 6 Dec 2026, "We've met in person" from a profile link chat confirmed by the other
    person (`via = 'chat'`). Without a relay configured such calls are refused
    (`503 relay_unavailable`), or
  - the setting **"Always relay calls to hide my IP address"** is on.
- **Default of the setting (proposal)**: off for people met in person (QR, NFC). They already
  met face to face, direct calls sound better and cost nothing; the setting turns relaying on
  for everyone. Non-met connections are always relayed regardless of the setting.

### Group calls: a peer-to-peer mesh (Marco, 6 Dec 2026)

Every device in a group call has one WebRTC connection to every other device; the server rings,
keeps the seats and relays sealed signals, and **never carries media** (no media server).

- **Seats.** `POST /calls` with the group's chat starts a group call (`kind: "group"`, migration
  `0065_group_calls.sql`, table `call_participants`); `POST /calls/{id}/join` `{participant,
  media}` takes a seat and is the heartbeat (every 10 s; a device unseen for 40 s is dropped);
  `POST /calls/{id}/leave` gives it back and says whether this was the last one out. Up to **3
  video seats** (a device with a video seat sends and receives video, so it encodes at most two
  video streams) and **6 participants**. A full call answers `409 call_full`; a video join while
  the video seats are taken answers `409 video_full` with `audio_available`, and the app offers
  **Join with audio**. One seat per account: joining on another device moves it there
  ("Answered on another device" on the first). Only one group call runs per group at a time
  (`409 group_call_running`, the app joins it instead).
- **Who offers.** For each pair, the device with the smaller participant id. A newcomer sends
  `join` to everyone; each device already in the call answers with an `offer` (smaller id) or
  `hello` (then the newcomer offers). Offers, answers, candidates and `media` (muted, camera) are
  addressed to one account (`to_account`) and one participant (`to`); every signal is still sealed
  with the call key, so the server sees only who talks to whom. `leave` goes to everyone.
- **Media per connection**: two transceivers (audio, camera; VP8 only), the frame encryption on
  every sender and receiver: each device encrypts with its own key `P`, each receiver decrypts
  with the key of the one device on the other end. Video goes to a device only while both hold a
  video seat and the camera is on (`replaceTrack`, no renegotiation).
- **Relay.** Each connection relays (TURN only) unless the two members have met in person (the
  server lists them in `direct`) and "Always relay calls" is off; the call view says "Relayed for
  people you haven't met · your IP address is hidden from them".
- **Security code.** Each device uses one DTLS certificate for all its connections; the code is
  derived from every connected participant's fingerprint, sorted (`call_keys` with
  `fingerprints`), so **everyone in the call sees the same four** and compares them with the
  others.
- **Encryption label.** Calls use the group's suite: a hybrid (post-quantum) group says
  "Post-quantum end-to-end encrypted", a group still on the classical suite (some member's device
  not updated) says "End-to-end encrypted". One-to-one calls still need the hybrid suite.
- **Epochs.** A call is bound to the group's MLS epoch at its start (`epoch_changed` if it moved
  while starting). Members added later cannot join a call from an older epoch (they hold no key
  for it); a removed member is dropped from the seats at once and gets no key for a new epoch.
- **Adaptive video** (`group-levels.ts`, Apple `GroupVideoLevels`, same numbers): capture
  640×360 at 24 fps; per connection 360p/450 kbit/s/24 fps → 240p/250/20 → 180p/140/15 →
  120p/70/10, chosen every 4 s from the uplink shared by the video streams this device sends, a
  CPU the encoder reports as limiting, device pressure (web: Compute Pressure; Apple: thermal
  state) and a low battery (web: Battery API under 20 % and not charging; Apple: Low Power Mode or
  the battery under 20 % unplugged). The worst wins.
- **Ringing and notifications.** Starting rings every other member (web push, VoIP push with
  `"g": 1`, the poll): "Lena is calling Climbing crew" / "End-to-end encrypted group voice call.
  Open SocialHub to join." A member who is already in a call isn't rung. The sheet shows who is
  in the call, **Join**, **Join with camera off** (video calls) or **Join with audio** (video
  full). If nobody joins within the ring time plus 15 s the starter leaves ("Nobody joined") and
  members get "Missed group voice call in Climbing crew".
- **History lines.** The starter's device writes "Group voice call started" once someone is
  connected; the last device out writes "Group voice call · 12 min" (or "Missed group voice
  call"), as ordinary end-to-end encrypted messages with `call.group: true`. Lines of calls you
  didn't start name who started them ("Lena · 14:05"). Alone for 3 minutes after the others left,
  a device leaves by itself.
- **Not in group calls (yet)**: screen sharing and the guest daily minutes (guests are not group
  members). Call transcription works in group calls since 12 Dec 2026: one elected device hears
  every participant's stream (voice-transcription.md "Which device transcribes").

### Server-routed mode (later; not built)

Marco evaluates a server-routed mode (an SFU such as LiveKit, Apache 2.0) on 14 Dec 2026 as the
possible default for one-to-one and group calls, with the mesh kept as an optional privacy
preference. The switch point is the server's **`transport`** field: `CallSettings.group_transport`
(`crates/socialhub-server/src/calls.rs`, today always `"mesh"`) is returned with every group call.
A later `"sfu"` transport gets its own client module next to the mesh (web
`frontend/src/lib/calls/group.ts`, Apple `GroupCalls.swift`) with the same surface (start, join,
leave, camera, mute) and the same per-participant frame keys, picked by that field; the server would
mint short-lived access tokens (room = call id, identity = `P`) for members only, and the SFU would
see only ciphertext frames, room membership and timing. A user preference "Calls peer to peer only"
would keep `mesh`. With an SFU, each device sends one stream (simulcast) whatever the size, so the
limits could grow (for example 8 with video, 16 audio only).

### Incoming calls when the app is not open

- **Apple**: PushKit VoIP push in which Apple sees only the call id and ciphertext:
  `{"c": call id, "r": routing, "s": preview}`. `r` = `{"v":1,"k": chat id,"m":"voice"|"video","g":0|1}`
  sealed by the server to the device's notification key (the same HPKE as previews, so Apple can't
  link calls to a chat or tell video from voice); `s` = the caller's name (and the group's) sealed
  by the caller's device. A device without a notification key gets `k`/`m`/`g` in the clear. iOS
  requires reporting a CallKit call for every VoIP push; the app reports it at once with the opened
  name (else "SocialHub call") and voice or video, then fetches and decrypts the signals. The server sends with APNs token auth (`SOCIALHUB_APNS_*`, ES256 JWT;
  disabled when unset). macOS uses the same push when the app runs and a local notification
  otherwise.
- **Web**: the existing Web Push subscription (reminders, docs/specs/chat-reminders.md) gets
  `{"v":1,"call":{"id":…,"chat":…,"state":"ringing"|"missed"}}`; the service worker shows
  "Incoming call from Lena" or "Missed call from Lena" using the encrypted chat title snapshot
  already on the device (generic text otherwise). Clicking opens the chat. No PWA install needed.

## The system call screen (iPhone and iPad, owner 11 Dec 2026)

Like Signal: every call, voice or video, outgoing or incoming, 1:1 or group, is a CallKit call
(`CallKitController`).
- The system screen says "SocialHub Audio" or "SocialHub Video" with the app's symbol, on the
  lock screen and while the app is closed (VoIP push above). Calls keep running in the
  background; AirPods, Bluetooth, CarPlay and the Watch answer, end and mute; the in-app mute and
  the system's stay in step. Answering from the system screen fetches the call first when the
  push came before the app had it.
- Other calls: hold, swap and End & Accept (Interruptions above). Focus and Do Not Disturb are
  applied by iOS; a call iOS refuses (Focus, blocked) doesn't ring in the app either.
- **Recents**: Settings → Privacy and security → "Show calls in iPhone Recents" (iPad: "iPad
  Recents"), **off by default**, per device. The note says iOS syncs that history to iCloud. The
  CallKit handle is the chat id (never a name or number); the name is the chat's title on the
  device. Calling back from Recents (`INStartCallIntent`) opens that chat and calls.
- **Picture in Picture** (video calls, 1:1 and group): leaving the app shrinks the call to a
  floating window like FaceTime (`AVPictureInPictureController` with a video call content source,
  `CallPictureInPicture.swift`). It shows the other side's camera or shared screen (a group call:
  the first camera that is on), or the name while it is off; tapping it opens the call screen;
  it closes when the call ends. Frames go through an `AVSampleBufferDisplayLayer` (I420 copied to
  NV12). The own camera keeps filming via `AVCaptureSession.isMultitaskingCameraAccessEnabled`:
  since iOS 18, apps with the `voip` background mode need no entitlement for it (the app's minimum
  is iOS 18), so nothing has to be requested from Apple. If Apple ever asks for the
  `com.apple.developer.avfoundation.multitasking-camera-access` entitlement, the request text is in
  `docs/reports/multitasking-camera-request.md`; until then a device without the support pauses
  the camera in the background as before.
- macOS: no CallKit, VoIP push or call Picture in Picture (the call window stays open beside
  other windows). The web is unchanged.

## Leave a message (owner, 12 Dec 2026)

Like FaceTime: when you call and nobody answers, the call screen offers to leave a message.
- **When**: an outgoing call that is still ringing after **5 seconds**; at once when it was
  declined, busy, missed or couldn't connect. A group call only while **nobody has joined** (and
  when it ended with nobody joining). Never on an answered call, an incoming one or one you ended.
  Such an unanswered call **stays on screen** with the button and Close until you choose; every
  other ended call shows "Call ended" and closes itself after 1.5 seconds, also while the history line and the summary are still being written (owner, 12 Dec 2026; web `ENDED_SCREEN_MS`, Apple `CallEndedScreen`) (`keepsEndedScreen`, web and Apple).
- **Voice calls**: "Leave a voice message". Tapping it ends the call attempt (history: cancelled),
  opens the chat and starts the voice recorder at once with the call's already open microphone
  (pause, resume, cancel, send). It goes out as a normal end-to-end encrypted voice message with
  its transcript.
- **Video calls**: "Leave a video message". The camera opens full-screen in Video mode,
  using the front camera where available. Switch cameras before recording, tap Record to begin,
  and tap Stop or wait for the **60-second** limit. Review, retake or cancel the clip, or use it
  and tap Send in the chat's encrypted media composer. Guests see the same sign-up prompt as for
  chat attachments.
- Web: `lib/calls/leave-message.ts` (the rules), `CallScreen`/`GroupCallScreen` (the button),
  `ChatCamera` (`message` mode), the engine's `leaveMessage()` hands over the live tracks. Apple:
  SocialHubKit `LeaveMessage` (the same rules), `LeaveMessageButton` in `CallViews.swift`,
  `AppModel.leaveMessage`, `ChatCameraRequest.messageSeconds`.
- Demo: the simulated person answers unless `?callAnswer=never|decline|busy` (Apple
  `-SHCallAnswer never|decline|busy`). Tests: `tests/flows/call-leave-message.spec.ts`,
  `CallTonesTests` (kit), `CallLeaveMessageUITests`.
- Apple differences (allowed): iPhone and iPad open the system camera for the video message (front
  camera, Video mode, 60-second limit; you start the recording there, an OS-owned flow). The voice
  recorder and the Mac's camera open their own microphone and camera right after the call's are
  released (already allowed, so no prompt): WebRTC's audio unit and capturer can't be handed to
  AVAudioRecorder or AVCaptureSession.

## When a call can't connect (owner, 12 Dec 2026)

Marco's call on 12 Dec rang, was answered and then sat on "Connecting…" until someone hung up
("Call cancelled"). Cause: the Hetzner Cloud Firewall in front of staging dropped UDP to the relay
on 3478 (ufw already allowed it; rules in `docs/specs/staging-deploy.md` "Calls relay"), so neither
relay-only browser nor app gathered a relay route (STUN from outside got no answer, and 4,000
probe packets never reached the host's UDP stack, while public STUN servers answered the same
sandbox). Now:

- **Connect timeout**: an answered call has `CONNECT_SECONDS` (20 s, web `engine.ts`; Apple
  `CallConnect.seconds`) to reach "connected". Otherwise it ends with a network reason.
- **Early end**: a relay-only call whose candidate gathering finished without a single relay
  candidate ends at once when answered (the relay can't be reached from this device).
- **Two plain reasons**, no codes, addresses or protocol names: `network_server` "Couldn't reach
  the call server: network. Check your connection and try again." (no relay route here, or no relay
  details from the API) and `network_peer` "Couldn't reach the other person's device: network.
  Try again in a moment." (this side reached the relay, the other didn't, or ICE failed).
- **The other side is told**: the hang up carries `reason: "network"` (an optional field older
  apps ignore), so the other screen shows `network_peer` instead of "Call cancelled", unless
  that device itself never found a relay route: then it shows `network_server` (the callee's
  timer starts first, so its hang up can arrive before the caller's own timeout).
- The server records `failed`, the caller's history line says "Voice call failed", the screen stays
  until closed, and an unanswered-looking outgoing call offers "Leave a voice message".
- A call that drops after it was connected still ends as "Call failed. Check your connection…".
- **Post-deploy check**: `scripts/staging-call-check.sh` (run by `scripts/staging-deploy.sh` after
  a server deploy) checks from an E2B sandbox that the relay answers STUN on UDP 3478 and relays
  20 messages between two outside TURN clients with none lost: the media path of a relayed call.
  On a failure it says whether the relay answers on the host (then the Hetzner Cloud Firewall or
  ufw blocks it) or is down.
- Tests: `tests/flows/call-network-failure.spec.ts` (demo `?callAnswer=unreachable`),
  `tests/real/calls.spec.ts` "a relay this device cannot reach" (real server, WASM core, one side
  given a dead relay address), kit `CallNetworkTests`, UI test `CallNetworkFailureUITests`
  (`-SHCallAnswer unreachable`), previews `CallScreen?variant=networkPeer|networkServer`.

## Call sounds (owner, 12 Dec 2026)

Generated in code on every platform (no audio files, no copyrighted tones; web
`lib/calls/ringtone.ts`, Apple SocialHubKit `CallTones.swift` and the app's `CallTonePlayer`).
- **Ringback** while your call rings: the familiar European ringing tone, 425 Hz, 1 second on and
  4 seconds off, through dialing and while the outgoing call connects. It stops when the call
  connects, ends or times out.
- **Connect**: a soft rising two-note chime when the call connects or the local camera is enabled
  during an active call. Starting a call and enabling the camera also give an impact haptic on
  supported iPhones. During video calls, Flip switches between the front and back cameras when
  both are available.
- **Ends**: busy is three 425 Hz pulses (0.5 s on, 0.5 s off); declined and failed three short
  falling notes; anything else a short falling pair.
- **Incoming**: iPhone and iPad ring with the system ringtone through CallKit, which follows the
  silent switch, Focus and Do Not Disturb like any call. The web rings in the page (two short
  chords) along with the notification; the Mac (no CallKit) rings in the app the same way.
- **Route**: on iPhone and iPad the tones play through the call's audio session, which CallKit
  activates (earpiece, speaker, Bluetooth, CarPlay); a tone asked for earlier waits for it. The
  demo there uses ambient audio, which honours the silent switch. The web uses Web Audio, unlocked
  in the tap that starts or answers the call (autoplay rules); until a page has had a tap, an
  incoming call shows its sheet and notification without sound.

## Privacy

What the server keeps (`calls` table, 30 days like delivered messages, then deleted): call id,
chat id, caller and callee account ids (opaque), voice or video, when it started, was answered
and ended, and how it ended. Signals: opaque ciphertext for at most 2 minutes. The TURN relay
sees the IP addresses of the two devices it relays for (not their accounts) and only encrypted
media; coturn is run without traffic logs. Plain-language text: `docs/legal/privacy-policy.md`
"Calls".

## Costs (estimate, 29 Nov 2026; video and screen sharing 30 Nov 2026)

Assumptions: Opus voice about 50 kbit/s per direction including packet overhead; one-to-one
video (VP8, 720p, adaptive) about 1.3 Mbit/s per direction at the top level, so **a minute of
video costs the relay about 26 times a minute of voice** (≈ 19.5 MB against ≈ 0.75 MB of relay egress
per relayed minute, both directions); a shared screen about 0.5–1.5 Mbit/s (mostly still pictures, 15 fps at
most). Half the users active on a day; an active user spends 6 minutes in voice and 2 in video
calls a day; a relayed call costs the relay its two streams in and out. "Relayed share" 30%
(non-met connections, people who turn the setting on, and the 10–20% of networks where direct
paths fail) and a worst case of 100%.

| | 100 users | 1,000 users |
|---|---|---|
| Call minutes per day (voice / video) | 150 / 50 | 1,500 / 500 |
| Voice only: TURN egress per month, 30% / all relayed | ≈ 1 / 3.4 GB | ≈ 10 / 34 GB |
| Video: TURN egress per month, 30% / all relayed | ≈ 9 / 29 GB | ≈ 88 / 293 GB |
| With video, total, 30% relayed | ≈ 10 GB | ≈ 100 GB |
| With video, total, all relayed | ≈ 33 GB | ≈ 330 GB |
| Peak concurrent relayed video calls | 1–2 | 5–10 (≈ 15–30 Mbit/s) |
| Group calls (SFU, phase 3), 20% of call minutes, 5 people | ≈ 40 GB | ≈ 400 GB |
| Server | coturn and LiveKit fit on the staging VM (2 vCPU) | a separate 2–4 vCPU VM for coturn + LiveKit |


Video multiplies the relay traffic about 9× over voice alone at these habits (2 video minutes ×
26 against 6 voice minutes); bad networks use less (the adaptation drops to 180 kbit/s).

Bandwidth is the main cost. EU VPS offers usually include 20 TB of traffic a month (about €1 per
further TB at Hetzner; check current prices), so even the worst case at 1,000 users stays inside
the included traffic: video adds no cost at these sizes. The extra cost is the 2–4 vCPU VM
(≈ €5–15 a month) once calls outgrow the staging VM. CPU: coturn relays hundreds of Mbit/s on
2 vCPU; LiveKit needs about one vCPU per ~100 forwarded video tracks.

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
- Rules: not connected (voice and video), rate limits, one ringing call per caller; a connected
  guest and account start voice and video calls in both directions (server test and the real
  browser test).
- Met only (6 Dec 2026): `only_people_marked_as_met_call_each_other` (server: a profile link chat
  writes but both calls get `not_met` and nothing is stored; `met` is false in the list and the
  chat; after "We've met in person" is confirmed, `met` is true and the call rings, direct);
  `frontend/tests/components/chat-call-locked.spec.ts` (the dimmed button, both wordings, tap and
  hover), `frontend/tests/flows/calls-met-only.spec.ts` (demo: an accepted message request chat
  writes but its call button explains; Lena is called as before) and
  `frontend/tests/real/profile-links.spec.ts` (both sides locked before, the owner's button calls
  after the confirmation). Apple: `CallMetTests` (kit) and `ChatCallLockedUITests` (written, not
  run on the Mac).
- Video (real backend, fake camera): every VP8 frame from the relay has the trailer, decrypts
  only with the sender's key and keeps only the VP8 header (10 bytes key frames, 3 delta) in
  the clear; camera off and on; bandwidth adaptation (`adapt(200_000)` → 180 kbit/s, quarter
  size); a shared screen (an injected canvas in the test build) at full size with zoom; "Video
  call started" and "Call ended" lines.
- Demo flows: voice with the header control, the top pill and the list indicator; video; voice
  → video; incoming video with the remote screen zoom; stacked lines; iPhone (WebKit): no Share
  button, the note instead.
- Group calls: `crates/socialhub-server/tests/group_calls.rs` (seats 3/6, `video_full` and
  `call_full`, one seat per account, addressed signals, outsiders and removed members, stale
  devices, missed and completed lines, a classical group's `post_quantum: false`);
  `frontend/tests/real/group-calls.spec.ts` (three browsers, a relayed mesh, two connections per
  device, every received frame opens only with its sender's key, the same code for all three,
  leave and the last-out line, no SDP or candidates in any request);
  `frontend/tests/flows/group-calls.spec.ts` (demo: members joining, video seats, incoming sheet,
  Join button); `frontend/tests/unit/group-call-levels.spec.ts` and `notification-seal.spec.ts`;
  Apple `GroupCallsTests` (kit) and `GroupCallsUITests` (written, not run on the Mac).

## Apple

- Kit: `apple/SocialHubKit/Sources/SocialHubKit/Calls.swift`: `CallEngine` (the web engine's logic,
  same core ops and signals, including `media` signals, the started line, bandwidth levels and the
  background camera pause), `DemoCallEngine` (the demo, with generated video), models and texts;
  tests `CallsTests.swift`.
- App: `apple/SocialHub/Sources/Features/Calls/`: `WebRTCCallMedia` (LiveKitWebRTC 150.7871.06,
  three transceivers in the web's order, VP8 only, `RTCFrameCryptor` on every sender and receiver
  with a per-participant key provider: HKDF, salt `SocialHubCallFrameKey`, `keySize: 256`, no ratchet, frames
  without a key dropped; `RTCCameraVideoCapturer`; macOS screen sharing through
  `SCContentSharingPicker` and `SCStream` into a screencast video source), `CallKitController`
  (iOS: CallKit with video, hold and mute, PushKit VoIP, Recents only when the setting is on),
  `CallPictureInPicture` (iOS: video call Picture in Picture),
  `CallViews` (call screen, video, zoomable shared screen, incoming sheet, header buttons and
  compact control, top pill, list indicator, history line, relay setting), `AppModel+Calls`. UI
  test `CallsUITests.swift`.
- Group calls: kit `GroupCalls.swift` (the mesh engine as a `CallEngine` extension, the web's
  `group.ts` step for step; `DemoGroupCalls`; models, texts, `GroupVideoLevels`; tests
  `GroupCallsTests.swift`), app `WebRTCGroupMedia.swift` (one connection per other device, two
  transceivers, one certificate, the shared microphone and a 640×360 camera, per-connection
  encoder levels, stats) and `GroupCallViews.swift` (grid, incoming sheet, Join button); CallKit
  reports joins as connected at once. UI test `GroupCallsUITests.swift`.
- macOS: no CallKit or VoIP push (Apple supports neither for this on the Mac); the app rings
  while it runs, like the web page.
- iOS screen sharing (assessed 30 Nov 2026): possible only with a ReplayKit **Broadcast Upload
  Extension** (a second app target running in its own process, 50 MB memory limit) that hands
  frames to the app through an App Group (shared memory or a socket), plus the system broadcast
  picker. It needs a new App ID and provisioning profile for the extension and the App Group
  capability on both, which only Marco can add in the developer account (like the Push and
  Associated Domains capabilities still pending). Not built yet; the iPhone and iPad apps show
  "Screen sharing works from a computer." like mobile Safari. Plan: docs/plans/calls-video-groups.md.

## Web and Apple differences (allowed)

- Ringtone: web synthesises its ring in Web Audio while the page is open; iOS uses CallKit's
  system ringtone and call screen (also locked or closed); macOS shows the in-app sheet.
- Incoming calls while closed: iOS VoIP push + CallKit; web a Web Push notification (when allowed);
  macOS none while the app is closed (local notification is not possible without a push).
- Speaker/earpiece: iOS routes audio through CallKit's system controls; the web has no speaker
  toggle (the browser and OS choose the output).
- Icons: web draws original inline SVG icons; Apple uses SF Symbols for the same controls.
- Screen picker: the browser's own sharing dialog on the web; the macOS system picker on the Mac
  (both OS-owned flows).
- Camera in the background: iOS keeps filming while Picture in Picture shows and pauses it
  otherwise; the web keeps sending while the tab is hidden, as browsers allow.
- Hold: iOS uses CallKit's hold for interruptions by other calls; browsers have no such signal.
- System call screen, Recents setting and Picture in Picture: iPhone and iPad only (CallKit and
  AVKit are OS-owned flows); the web and the Mac keep their in-app call view and have no Recents
  setting.
- Demo video: the web demo draws generated canvases; the Apple demo draws the same idea with
  SwiftUI gradients and initials (no camera or media files on either).
- Group calls, device signals for the video level: the web reads Compute Pressure ("cpu") and the
  Battery API where the browser has them; Apple reads the thermal state, Low Power Mode and (iOS)
  the battery level. The rule and the levels are the same.
- Group calls, incoming: iOS shows CallKit's system screen with the group's name (Join is
  CallKit's answer); the web and macOS show the in-app sheet with the faces, Join with camera off
  and Join with audio. Opening the app from CallKit shows the same in-app call view.

## Ringing, ending, video and the Mac (owner, 12 Dec 2026)

Four reports from Marco's TestFlight calls on 12 Dec:

- **Incoming calls didn't ring** on a phone that had installed the TestFlight app: no CallKit
  screen and no notification until the app was opened. Staging held an alert token for that
  phone but no VoIP token: PushKit hands the token over at launch, before a new install has
  signed in, and that first upload failed silently. The app now sends the VoIP token again after
  every sign-in (`CallKitController.syncToken`, with the alert token in `SocialHubApp`), and the
  server sends the time-sensitive call alert to every iPhone or iPad whose VoIP push APNs didn't
  accept (no VoIP token, or a refused one), besides Macs (`notifications::call_apple`,
  `fallback_wanted`). A phone CallKit rings gets no second alert. VoIP pushes use the
  `dev.socialhub.app.voip` topic, push type `voip`, priority 10, `apns-expiration: 0`, and the
  production host for TestFlight tokens (`apns::apns_host`); tests:
  `tests/push_notifications.rs` "calls_ring_iphones…" and "a_phone_the_voip_push_cannot_ring…",
  `apns::tests::production_tokens_go_to_the_production_host`.
- **The screen stayed after a hang up** until Close: the close timer started only after the
  history line (and on Apple the on-device call summary) was written. It now starts when the call
  ends: "Call ended" for 1.5 s, then the screen closes on both sides and CallKit's call ends
  (web `ENDED_SCREEN_MS`, Apple `CallEndedScreen`; group calls too). Calls that offer something
  (a network reason, "Leave a voice message") still stay until closed.
- **Video**: on Apple an outgoing video call turned the camera on before the offer had made its
  transceivers, so the camera stayed off and the other side never saw video; the caller's
  transceivers are now made first (`WebRTCCallMedia.outgoingTransceivers`). Turning the camera on
  mid-call crashed the app (`-[AVCaptureSession addConnection:]` in LiveKit's capturer, build
  202612072339, iPhone 13, iOS 26.6.1): its capturers share one multi-camera session and a camera
  switch left the old connection behind. `CallCamera` gives each capturer its own session, stops
  before switching cameras and runs camera changes one at a time.
- **Calls answered on a Mac failed at once**: the sandboxed Mac app lacked
  `com.apple.security.network.server`, which WebRTC's UDP sockets need. Added; the TestFlight
  script now refuses a Mac build without it, `network.client`, the camera and the microphone.
