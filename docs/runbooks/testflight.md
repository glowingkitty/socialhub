# TestFlight batch and the build Mac

Moved word for word from `AGENTS.md` ("Apple releases and connected devices on the build Mac") on
20 Dec 2026 to keep `AGENTS.override.md` under its size limit. The rules are unchanged.

## Disk-space pre-flight

**Disk-space pre-flight**: the release agent owns disk recovery over Tailscale. Never ask Marco
to free disk space. Under the Xcode lock, the queue runs `apple/scripts/mac-free-space.sh` below
30 GiB free, aims for 40 GiB and requires at least 10 GiB to build. The cleanup can remove
DerivedData, Xcode's leftover export temp folders, tool caches, old archives (keep the newest per app and platform),
ignored build output and fully saved worktrees. Preserve Xcode, device support, simulator devices and
runtimes until both hosted Apple lanes are proven. Use
`apple/build/preflight/free-space.log` to diagnose and retry.

## Batched TestFlight scheduler

A chat ends its turn without polling. The dev-host timer `socialhub-testflight-batch.timer`
(every 10 min, `infra/dev-host/`) runs **at most one release per hour**, always from the latest
`origin/main` (runner worktree `.local/testflight/runner`), and only when a request is pending
**and** main differs from the last uploaded build; otherwise it does nothing. When the build is
uploaded and processed, every chat whose commit is contained is woken with the build number and
then sends its one Discord done push (name the build). If the build fails, the error is reported
once to the chat whose change most likely broke it (files named in the error, else the newest
Apple/core change); that chat fixes main, and the next hourly run retries. `scripts/testflight-batch.sh
status` shows the queue, the last build and the log (`.local/testflight/`). `scripts/apple-remote-release.sh`
refuses releases without `SOCIALHUB_TESTFLIGHT_BATCH=1` (set by the scheduler), and the Bash guard
blocks direct releases, `job.sh`-wrapped ones and the shared Mac queue for SocialHub.
`SOCIALHUB_TESTFLIGHT_DIRECT=1` only when Marco asks for an immediate build in that chat.
Build, archive and upload take about 30–60 min. On the Mac it runs `scripts/apple-testflight.sh`.
