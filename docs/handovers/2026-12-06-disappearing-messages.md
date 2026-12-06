# Handover: disappearing messages for whole chats (6 Dec 2026)

Spec: [docs/specs/disappearing-messages.md](../specs/disappearing-messages.md) (Marco's decisions,
the protocol and the core ops).

## Landed (origin/main)
- `e5d7f6d6` spec; `f950c7c4` web (chat info row + `DisappearingPicker`, the line at the top of the
  chat, system lines, timer glyph, 1 s expiry tick, demo stamping); `e090c275` server hints
  (`expires_in` on messages, attachments and media) + core timer, projection, pruning and the ops
  `chat_disappearing` / `set_chat_disappearing`; `653e836b`, `033e62f4`, `5d392af5` real-backend
  test and fixes; `cf3f6938` Apple (kit `Disappearing.swift`, `DisappearingPickerView`, chat info
  row, top line, glyph, tick, live ops).
- E2B: `rust-test passed 5d392af549ec`, `web-core passed 5d392af549ec` (two accounts: set, system
  line on both, message vanishes on both, server row deleted), `rust-lint passed e090c2759276`,
  `frontend passed f950c7c46ec7`; Playwright shards on f950c7c4 failed only on specs that already
  failed on main before this work (list in docs/handovers/chat-info-block-share.md).
- Staging: live since f6ed4286 (deployed by another chat); the bundle has the new code.

## Open / notes
- TestFlight and the simulator check (`DisappearingMessagesUITests`, `ChatInfoUITests`) were queued
  on the Mac's Xcode lock behind other chats' runs; see `.local/jobs/testflight-disappear.log` and
  `.local/jobs/sim-disappear.log`.
- Timer counts from sending (not reading). Group authority uses the admins last seen on the device.
- Attachments get one extra hour (upload happens before the message's timer starts).
- Watch: timer lines show; no picker there (no chat info on the Watch).
