# Batched TestFlight releases (6 Dec 2026)

Owner request (Marco, 6 Dec 2026). About eight SocialHub chats each queued their own full TestFlight
release on the Mac, often from nearly the same main commit, and blocked each other for hours. The
Mac's Xcode lock was also held for hours by per-chat simulator checks while releases waited.

## The rule (AGENTS.md "Batched TestFlight", CLAUDE.md)

- Chats never start a TestFlight release or archive build. After pushing, a chat runs
  `scripts/testflight-batch.sh request [--commit <sha on main>]` and ends its turn. That registers
  the chat id and commit in `.local/testflight/requests.json` (main checkout), plus a handoff waiter
  in the dev host's chat lifecycle. A newer request of the same chat replaces its older one.
- The scheduler `socialhub-testflight-batch.timer` (every 10 min, `infra/dev-host/`) runs
  `infra/dev-host/testflight-batch-start.sh`. That script moves the runner worktree
  `.local/testflight/runner` to `origin/main` and runs `scripts/testflight-batch.sh run`. The run
  does nothing unless all of these hold:
  - at least one request is pending;
  - main differs from the last uploaded build (`.local/testflight/state.env`);
  - the last release started at least 60 minutes ago.
  It then runs `scripts/apple-remote-release.sh` with `SOCIALHUB_TESTFLIGHT_BATCH=1`. The log goes
  to `.local/testflight/build-<main>-<time>.log`, and `current.log` points to the newest one.
- **After the upload and App Store Connect processing**, every pending chat whose commit is
  contained is woken with the build number. It then sends its one Discord done push naming the build.
- **On failure**, the error is reported once per main commit, to the chat whose change most likely
  broke the build: the newest change since the last good build to a file named in the error, else
  the newest Apple/core change. That chat stays queued and fixes main, and the next hourly run
  retries. If no owner is found, the run only logs the error.
- **Signing or provisioning failures** (missing profiles, capabilities, cloud-signing rights,
  expired certificates) need Marco in the developer portal, not a code fix. They wake one chat: the
  newest one that changed `apple/project.yml` or entitlements, else the oldest pending request. That
  chat sends one `ask` push with the exact steps. Each distinct signing error is reported only once,
  even while main moves on.
- **Enforcement**:
  - `scripts/apple-remote-release.sh` refuses any non-`--tests-only` run without
    `SOCIALHUB_TESTFLIGHT_BATCH=1`. `SOCIALHUB_TESTFLIGHT_DIRECT=1` is only for when Marco asks for
    an immediate build.
  - The Bash guard blocks direct releases, `job.sh`-wrapped ones and the shared Mac queue's
    SocialHub app. Its working-tree copy in the main checkout was refreshed, because that checkout
    lags behind main.

## Simulator checks

Simulator checks (`--tests-only`) stay per chat. A batched release writes
`<Xcode lock>.release` on the Mac for its duration and removes it on exit.
- A new check waits while that marker exists and is younger than 4 hours.
- A check that is already running finishes first: a check's Mac step is capped at 90 minutes, a
  release's at 180.
- Checks that were already waiting on the lock with the old script don't know the marker yet. They
  race the release once, and their next run uses the new script.

## Conversion on 6 Dec 2026, 23:42 UTC

Five releases were waiting, none of them building; the Mac was running a chat's simulator check.
They were stopped:
- the job units `profilelink-testflight-42e4d2e1`, `testflight-watch2` and `tf-notify-137266e0`;
- the camera chat's direct `apple-remote-release.sh`;
- the shared Mac queue's SocialHub entry `c4ede9f6`.

Requests registered for the next shared build:

| Chat | Commit | Work |
|---|---|---|
| 6dc6c82a | 42e4d2e1 | Buffer |
| 24a2bd6f | 137266e0 | push notifications |
| 3dfdbfcf | 01385e49 (main) | chat info |
| 79930599 | 42e4d2e1 | Watch |
| a8f4bca2 | 42e4d2e1 | reply reminders |
| ca6618c1 | 42e4d2e1 | camera |
| d69f0deb | 42e4d2e1 | share link |
| 0ab3aaa5 | 01385e49 (main) | instant chats (chat not running; the waiter reopens it) |
| d2d25d63 | a4e71583 | mentions (registered itself) |

The first batched release started at 23:42 UTC from main `01385e49`. The chats were told by message.

## Checked

- A scratch clone ran the scheduler with a fake release script:
  - request, status and dedupe worked;
  - a failure blamed the chat whose commit touched the file in the error and woke it once; the same
    failure was not reported twice;
  - a second run within the hour was skipped;
  - a success woke both chats with the build and marked them included;
  - with nothing pending, the run did nothing.
- The Bash guard: direct and `job.sh` releases are blocked; `--tests-only`, `grep` mentions and
  the batch variable pass.
