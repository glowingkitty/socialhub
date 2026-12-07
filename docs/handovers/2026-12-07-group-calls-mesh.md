# Handover: group calls as a peer-to-peer mesh (7 Dec 2026)

Paused for the weekly usage reserve. Branch `group-calls-mesh` (worktree `.local/wt-group-calls`),
rebased on `origin/main` of 7 Dec, **not merged or pushed to main**.

## Done
- Server and core (seats 3 video / 6 total, join/leave/heartbeat, addressed sealed signals, group
  pushes, PQ flag from the group's suite), migration `0062_group_calls.sql`.
- Web: mesh engine `frontend/src/lib/calls/group.ts`, adaptive levels, demo, grid, incoming sheet,
  Join button, push texts, tests (unit, flows, real backend).
- Apple: kit `GroupCalls.swift` + `GroupCallsTests`, app `WebRTCGroupMedia.swift`,
  `GroupCallViews.swift`, CallKit/VoIP `g` flag, notification texts, `GroupCallsUITests` (unrun).
  Kit compiled on Linux (`swift build --build-tests`), app files `swiftc -parse` only.
- Docs: `docs/specs/calls.md` "Group calls" and "Server-routed mode" (SFU switch point:
  `CallSettings.group_transport`), plan, privacy policy (draft for lawyer review), apple/README.md,
  TestFlight notes.

## Verified (before the rebase)
- `E2B frontend passed f248e88d22dc`, `E2B rust-lint passed f248e88d22dc`
- `E2B shell passed 92994c4bfdcf` (server group tests)
- `E2B playwright passed f7182c5c72af 2m08s` (calls + group-calls flow specs)
- `E2B proof passed 25d66f7e4867` (proof in `.local/proof/group-calls/`)
- Real backend: `E2B web-core failed(1) f248e88d22dc 19m54s`: 4 passed, the three-browser group
  call test failed at the relay text (see Open 1).

## Open, in order
1. The failing real-backend test is ours: `tests/real/group-calls.spec.ts:147` waits for the
   text "Relayed · your IP address is hidden", but the group call view shows "Relayed for people
   you haven't met · your IP address is hidden from them" (likely just this text; everything
   before line 147 passed: three browsers in a relayed mesh). Check the view's text in
   `GroupCallScreen.tsx`, align the test (or the text), rerun `web-core`.
2. After the rebase main added the "met" rule for 1:1 calls (`403 not_met`, `calls/met.ts`,
   Apple `CallMet`). Check that the server's group path skips it (every member may call) and the
   Apple header doesn't lock group chats; web already passes `lockedReason` undefined for groups.
3. Rerun at the new HEAD: `scripts/e2b.sh rust-lint`, `scripts/e2b.sh frontend`,
   `scripts/e2b.sh playwright tests/flows/calls.spec.ts tests/flows/group-calls.spec.ts`,
   `scripts/e2b.sh web-core tests/real/group-calls.spec.ts tests/real/calls.spec.ts`, server
   tests `group_calls` and `calls`; kit `swift build --build-tests`.
4. Push to main, `scripts/testflight-batch.sh request`, then on the build wake one
   `scripts/discord-notify.sh done` with the proof from `.local/proof/group-calls/group-calls/`.

## Findings for Marco
- Battery/thermal can't be measured in the simulator; numbers need a real device.
- VP8 encodes in software on Apple; hardware encoding needs an H.264 mode of the frame format
  (recommended before raising the video seats).
- Not in group calls yet: screen sharing, transcription, mid-call re-key on epoch change.
