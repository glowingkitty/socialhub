# Handover (paused for priority switch, 23 Dec)

## State
- Branch `work/events-past-responsive`, worktree `/home/superdev/projects/socialhub-events-past`, rebased on dev `1955b55ed`; 4 local commits, nothing pushed, nothing on dev or main.
- Commits: past events, width layouts and map fill (web + Apple); real-backend AI spec fix; first handover note; Apple UI tests for past events now scroll to cards below the first screen and retry the Past switch.
- Tier 1 history: Apple code compiles. Watch/Mac failures also occur on other chats' candidates. iPhone failures were mostly cards pushed below the fold by a demo message-request banner; six EventsUITests also fail on another chat's candidate. Last two runs failed for CI reasons only (Apple queue HTTP 403, fixed by the CI chat; web run timed out at 30 min because shared files selected all 290 specs).
- CI chat (SocialHub CI recovery plan) is landing a change so Tier 1 selects only touched platforms and area tests (candidate 9fc8de8e5). It will tell the chat when it is on dev.

## Next step
1. Wait until 9fc8de8e5 is an ancestor of origin/dev (`git fetch; git merge-base --is-ancestor 9fc8de8e5 origin/dev`).
2. Rebase on origin/dev, run `scripts/ci-submit.sh` in the background, read the Apple xcresult failures (artifact tier1-ios, read the TestIssues table with python sqlite3).
3. Fix what is mine; ignore tests that fail on other chats' candidates only if Marco agrees (see question). On green and on dev: proof via E2B (`frontend/scripts/proof-capture.mjs`: My events, profile Past, iPad portrait columns, chat split), `scripts/testflight-batch.sh` is registered by Tier 1, then one done push via `/home/superdev/bin/notify-marco done`.

## Open waits
- A watcher on origin/dev for 9fc8de8e5 (background job, may need restarting).
- No CI run is open for this branch.

## Open questions to Marco
- Already sent (held until 11:00 Berlin): may the change pass despite UI tests that are also red on dev for other chats? Recommendation: yes, block only on tests that pass on dev. No answer yet.
