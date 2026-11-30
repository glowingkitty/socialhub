# Handover: Apple catch-up and TestFlight (chat 3b9d0fca, 28–30 Nov 2026)

## TestFlight status
- No new build uploaded. Last uploaded build: 0.2.0 (202611272213); Marco answered its export compliance
  on 30 Nov (standard encryption, not in France).
- Queue entry de863d77 (7a534d0, 28 Nov): failed at the iOS export ("Cloud signing permission error";
  Xcode's managed profile lacks Associated Domains and Push Notifications). Its wake-up was lost because
  it was enqueued with a chat name instead of the session id.
- Queue entry 9f67e2fb (4fe351d, 30 Nov): failed in step 1 (prerequisites). The Mac had 2.9 GB free;
  the cleanup ran but stopped before its "free after" line, and the release needs at least 10 GB.
  Log: `~/.local/state/mac-testflight-queue/9f67e2fb.log` on the dev server.

## Done (on main)
- Parity hard rule and the Mac pipeline in CLAUDE.md, AGENTS.md and apple/AGENTS.md. Standing rule:
  no Apple tests on the Mac; the release skips them by default (7a534d0).
- Apple live catch-up: guest public preview, live comments, passkeys (log in, add, confirm
  deletion). The web serves the AASA.
- Release fixes (4fe351d): when automatic export fails, the script refreshes our own App Store
  profiles through the API (`apple/scripts/asc-release-profiles.swift`) and exports with the local
  Apple Distribution and installer certificates. The Mac step times out after 180 min.
  The API key can create profiles: tested 30 Nov, both profiles were installed on the Mac.
- Cleanup also removes old `apple/build/testflight-*` / `mac-check-*` folders (8bbd8a9).

## Known Apple gaps
- UI tests at 5e7867d (28 Nov, last Mac test run): iPhone 40 and iPad 70 failures, plus one kit
  failure (`ReminderPlanTests`). Details are in `apple/README.md`. Since then the ••• menu scrolls,
  in 452e707 from another chat. Tests are no longer run on the Mac.
- Passkeys and the public preview have not been tried on a device.
- Export compliance: no Info.plist key. YES needs a compliance code (an upload without one was
  refused on 27 Nov), and NO would declare exempt encryption. Each build gets "Missing Compliance"
  until Marco adds an encryption declaration in App Store Connect and it shows a code; then set
  `ITSAppUsesNonExemptEncryption` = YES and `ITSEncryptionExportComplianceCode` in apple/project.yml.
- Shared queue (OpenMates `mac_testflight_queue.py`, owner: chat 47267d9b; not reachable from here):
  `--chat` isn't validated, so wake-ups get lost, and `run_entry` has no timeout.

## Next steps
1. Free space on the Mac. The biggest items are CoreSimulator (20 GB; simulators are no longer
   needed now that tests are off the Mac, but deleting them is Marco's decision), `.local`
   worktrees from other chats (5.7 GB, with unsaved changes) and `apple/build/core` (3.3 GB).
   Find out why `mac-free-space.sh` stopped early (run it with `--dry-run` on the Mac).
2. Enqueue the newest main:
   `python3 …/mac_testflight_queue.py enqueue --app socialhub --commit <sha> --chat <session id>`.
   The export should succeed through the manual-profile fallback. Then confirm processing, and
   check the build's export compliance state.
3. Send the done push with version, build and What to Test (`apple/TESTFLIGHT_NOTES.md`).
