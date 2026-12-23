# Handover: past events, width-based layouts, map fill (iPad TestFlight 13 feedback)

Branch `work/events-past-responsive`, worktree `/home/superdev/projects/socialhub-events-past`
(recreated on 23 Dec after the folder was removed; all work was committed, nothing lost).
`HANDOVER.md` in the repo is an unrelated older i18n note.

## Done
- `8998d5ee0` Past events, width-based layouts, full map pictures (web + iOS/iPadOS/macOS):
  - Upcoming / Past switch (shared `SegmentedSwitch` / `EventTimeSwitch`) on a profile's Events tab
    and in My events ("Show all (N)" under My upcoming events). Past is newest first, says "Went",
    no Join. Local-first history in the sealed feed record (web `event-history.ts`,
    `FeedSnapshot.history`; Apple `AppModel+EventHistory.swift`), max 200; demo `pastEvents`.
  - Card columns follow available width: 1 below 700, 2 from 700, 3 only past 640 per card
    (`CollectionLayout.css` container query, `CardList.tsx`, kit `CollectionLayoutRule`); also
    profile projects.
  - Chats split on iPad portrait 700-899 (`chat-split.ts`, AppShell, kit
    `LandscapeLayout.chatSplitBreakpoint`), bubbles capped at 560.
  - Map pictures fill/clip (web `object-fit: cover`, Apple `scaledToFill`).
  - AGENTS.md rule "Layouts follow the available width"; docs (events-projects spec, data
    inventory, apple/README section with parity notes); 3 TestFlight pending notes.
  - Tests: web events-past, chat-split, gathering-card map fill, shared-collections, joined unit;
    Apple JoinedTests, LandscapeLayoutTests, EventsPastUITests, ChatSplitUITests; reference
    states in `frontend/scripts/apple-reference.mjs`.
- `3b16d51ad` Tier 1: a whole-suite web selection (backend/shared change) gets 3600 s, not 1800.
- `e594b6939` Stale real-backend `ai-preview.spec.ts` updated to the 19 Dec "check only at Post"
  rule (it failed on dev too). `E2B web-core passed e594b6939a15`.
- Targeted web specs for this work passed in E2B (43 passed; chat-split and neighbours 60 passed).

## Not done
- Not integrated: Tier 1 failed for `e594b6939`; dev not advanced; nothing on main or TestFlight.
  - Web: 66 failures; 62 are in `scripts/ci/web-baseline.json` (known dev failures); 4 are load
    flakes (group-chats:71, people-map-met:80, telegram-import:8, chat-scroll:28) that pass 3/3
    alone on this branch (dev itself flaked chat-scroll).
  - Watch: WatchNavigationTests testGuestChat / testViewerShareAndGatheringShare /
    testViewerStatesAndExits fail; the same three fail in other chats' candidates (runs
    50972495519, 50953977032). No Watch code touched.
  - iOS and Mac jobs were cancelled (runner congestion): the Apple app code has never been
    compiled. That is the main unverified risk.
- Tier 2, promotion to main, `scripts/testflight-batch.sh request`, E2B proof recording, the done
  report and the 1-3 line report to Marco.

## Next step
1. Rebase onto origin/dev (now 13+ commits ahead, incl. CI changes such as `1eee98840`); check
   whether dev fixed the Watch tests or added Tier 1 known-failure handling.
2. Depending on Marco's answer (below): `scripts/ci-submit.sh` in the background; on green, the
   Tier 2 path to main, then `scripts/testflight-batch.sh request`.
3. Proof via E2B (`node frontend/scripts/proof-capture.mjs`) for My events, profile Past, iPad
   portrait columns, chat split. Report done through the owner helper named by the current hook
   rule (`/home/superdev/bin/notify-marco done --text ... --attach ...`, owner rule 22 Dec).

## Open decisions
- Asked Marco (question already sent): "Only old dev failures block it. Skip known ones in fast
  checks?" Recommendation: yes, the same known list as the full run. The runbook says "Tier 1
  remains strict", so do not change that without his answer.
- `3b16d51ad` is a small CI policy tweak (longer timeout); name it in the done report.

## References
- Candidate records: `/home/superdev/projects/socialhub/.local/ci/candidates/`.
- Apple run 50975341469 (e594b6939), Watch job 157390097772.
- `docs/runbooks/ci-pipeline.md` (baseline section), `scripts/ci/web-gate.mjs` (Tier 2 only),
  `scripts/ci/affected.mjs` (selection).
- Parity notes: `apple/README.md` "Past events and width-based layouts (22 Dec 2026)".
