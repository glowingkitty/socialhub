# Heavy work to E2B, auto-resume after low memory, the 16:12 UTC OOM (6 Dec 2026)

Owner request (Marco, 6 Dec 2026). Low dev-server memory kept killing staging deploys and
TestFlight runs, and chats then asked Marco whether to restart them. E2B credits are plentiful.

## Where staging runs

- **API, worker, Postgres, Dragonfly, Garage S3 and coturn** run in Docker on the dev server
  (Compose project `socialhub-staging`, `compose.staging.yaml`). They are reached at
  `socialhub-api.glowingkitty.com` (A record = the dev server) through the host's Caddy, which
  forwards `/api/*` to the web container on `127.0.0.1:18017`.
- **The web app `socialhub.glowingkitty.com`** is on Vercel (DNS points to Vercel, project
  `socialhub-staging`), uploaded prebuilt from the web image's `/srv`. The dev server's Caddy block
  for that hostname is unused for browsers.
- The dev server is **arm64** (aarch64); E2B sandboxes are x86_64.

## Staging builds in E2B

`scripts/staging-deploy.sh` replaces the per-chat `.local/staging/deploy-*.sh` scripts:

1. E2B (`scripts/e2b/fetch_run.py` + `scripts/e2b/staging-build.sh`): a fresh sandbox installs
   Docker and builds `infra/staging/Dockerfile` with BuildKit for `linux/arm64`. The Rust server is
   cross-compiled (gcc-aarch64-linux-gnu, arm64 OpenSSL). WASM, Vite and face models are
   architecture-independent. The arm64 runtime stages only COPY (CA certificates and libssl3 come
   from the build stage), so nothing runs emulated. `docker save | zstd` is downloaded.
2. The shared lock `.local/staging/deploy.lock` (the same file the old scripts used) is taken. Deploy
   order: a revision already contained in the deployed one is skipped; a diverged one needs `--force`.
   The state is in `.local/staging/deployed.env`.
3. The dev server only runs `docker load`, a start check of the new server image, migrations, and
   restarts of server, worker and web (`staging.sh deploy`, no build). It then runs the health
   checks, uploads to Vercel, promotes the deployment and checks the public alias. Rollback tags:
   `socialhub-staging-{server,web}:before-<sha12>`.

There is no registry push: the dev server has no registry credentials (the `gh` token lacks
`write:packages`), and staging runs on the same host. The downloaded archive is loaded directly.
That is the same as a pull. If staging moves off the dev server, a GHCR token with `write:packages`
would let the sandbox push instead.

The Bash guard (`.claude/hooks/test-guard.sh`) blocks `scripts/staging.sh … build|up`,
`docker build` / `docker compose build` and the old `.local/staging/deploy-*.sh` scripts.

## Runs that survive low memory, and auto-resume

- Claude Code stops idle background shells when the host is critically low on memory ("stopped
  because the system is running low on memory … do not start it again"). Chats then asked Marco.
- `scripts/job.sh start <name> [--min-mem-gib N] [--mac-testflight-idle] -- <cmd>` runs the command
  as a systemd user unit. The reaper cannot stop it. It starts only when MemAvailable ≥ N GiB and
  memory PSI ≤ 10 %, and, with the flag, when no TestFlight build runs on the Mac.
  `scripts/job.sh wait <name>` (background) is a tiny waiter; if it is reaped, start it again.
- Rule (AGENTS.md "Heavy work runs in E2B; low memory resumes by itself", CLAUDE.md, and
  OpenMates CLAUDE.md/AGENTS.md on dev `2582c1c`): such runs restart automatically, in the same
  chat, never asked about. This overrides the notice's "do not start it again".

## The 16:12 UTC outage

- At 16:10:39 UTC the host had 1.3 GiB available and memory PSI 31. The top users were:
  - Vite dev servers: 8.4 GiB, 24 processes, most of them 1–7 days old and idle.
  - Claude chats: 5.5 GiB.
  - OpenMates celery: 4.6 GiB.
  - The `socialhub` zellij server: 3.0 GiB, the largest single process. It was over the guard's
    2 GiB limit and had been growing since 16:05.
  - An aarch64 `ld` link: 2.2 GiB.
  - dockerd: 1.2 GiB.
- At 16:12:53 the kernel OOM killer killed a process in `devmcp-socialhub-moved-1795871535.scope`,
  the scope holding the whole SocialHub zellij session (memory peak 17.6 GiB). The scope had
  `OOMPolicy=stop`, so systemd stopped the entire scope: every SocialHub chat, its Vite servers and
  its builds at once. Available memory jumped from 1.4 to 16.8 GiB. The `resources_recovered zellij`
  event at 16:12:56 indicates the zellij server itself was the victim.
- The kernel log is not readable without root. The evidence is the user journal (`oom-kill` on
  that scope) and `host_load_guard` samples (`events.jsonl`, `top`).

### What stops it from recurring

1. **`OOMPolicy=continue` on every user scope** (`~/.config/systemd/user/scope.d/10-oom-continue.conf`,
   copy in `infra/dev-host/systemd/`). Applied live with `daemon-reload`: the running SocialHub and
   OpenMates zellij scopes now show `OOMPolicy=continue`, so an OOM kill takes only its victim. The
   dev connector (`openmates-dev-mcp`, `broker/projects.py`) also passes
   `--property=OOMPolicy=continue` for new scopes (its test passes; it takes effect at the next
   broker restart).
2. **Vite dev servers stop by themselves** after 60 minutes without a request
   (`frontend/vite.config.ts`, `SOCIALHUB_VITE_IDLE_MINUTES`, 0 keeps one running). Checked in E2B: with 1 idle minute the server stopped itself after 60 s; `E2B frontend passed fa8e56ce1cb7 1m31s`.
3. **OOM victim preference**: `infra/dev-host/oom-prefer.sh` gives compilers, linkers, dev servers
   and browsers `oom_score_adj` 800, so a spike kills a rebuildable process, not zellij or a chat.
   The timer `socialhub-oom-prefer.timer` (every 30 s) was installed with Marco's approval
   (`infra/dev-host/install.sh`). The same timer runs `reap-orphan-vite.sh`. It stops a Vite dev
   server only when it is older than 2 h, has no open connection, and its chat has no live process.
   Marco approved stopping those.
4. **Chats keep their background runs**: SocialHub chats (`scripts/claude-remote.sh`, launcher and
   bridge) and OpenMates chats (`scripts/claude_dispatch.py`, dev `1e0114e`) start with
   `CLAUDE_CODE_DISABLE_BG_SHELL_PRESSURE_REAP=1`. Claude Code no longer stops their deploy,
   TestFlight and E2B waiters under memory pressure; points 1–3 protect the host. Chats that
   are already running keep the reaper until they are restarted. The rule to restart anything
   stopped for low memory without asking stays in both projects' instructions.
5. **Local cargo**: the dev host caps cargo at 6 parallel jobs (`~/.cargo/config.toml` and
   `.tools/rust/cargo/config.toml`, `[build] jobs = 6`). The guard sends workspace-wide
   build/check/clippy, `--release` builds and `scripts/build-{web-core,face,crypto,signal-import}.sh`
   to E2B, including `rtk`-prefixed forms. `-p <crate>` checks and tests stay local.
6. **Proof recordings, PDFs and images in E2B**: `scripts/e2b.sh --proof-dir DIR proof <proof-capture args>`
   records in the sandbox. `scripts/e2b.sh --proof-dir DIR shell -- <cmd>` brings back what `<cmd>`
   writes to `$SOCIALHUB_OUT`. Checked with a Chromium-rendered PDF (`E2B shell passed d969625c5b8f 0m43s`) and a
   People proof recording, phone and laptop screenshots and videos (`E2B proof passed dd40dc1a098e 1m41s`).
7. Heavy compiles go to E2B (staging images now; suites already), and the guard blocks local image
   builds.

## Staging deploy from E2B images, end to end

`STAGING deployed server,web fb6e2dbaaabb 14m16s` (first run with E2B images): arm64 images labelled
`dev.socialhub.revision=fb6e2dba…`, migrations at 0052, API health ok, Vercel deployment
`dpl_6FGqhjSaJS7ghGbZw2n2EVMpq4dH` promoted, and `socialhub.glowingkitty.com` serves `index-D7PjNwt4.js`.
The WASM builds (web core, Signal import, face) ran inside that E2B image build.

## Measured cost per job type (E2B sandbox, 8 vCPU / 8 GB, extra memory over idle)

| Job | Time | Peak extra memory |
|---|---|---|
| `cargo check --workspace --all-targets` (cold) | 72 s | 1.6 GiB |
| `cargo clippy --workspace --all-targets` (warm) | 20 s | 1.4 GiB |
| `cargo build --release -p socialhub-server` (cold) | 172 s | 2.0 GiB |
| `scripts/build-web-core.sh` (WASM) | 65 s | 1.3 GiB |
| `scripts/build-signal-import.sh` (WASM) | 6 s | 0.3 GiB |
| `scripts/build-face.sh` (WASM + model pack) | 357 s | 3.2 GiB |
| `pnpm check` (tsc) | 14 s | 0.9 GiB |
| Vite dev server, first 30 s | 30 s | 0.8 GiB (0.2–1.2 GiB resident each on the dev host, days if forgotten) |
| Staging image build (both images) | ~20 min | was on the dev host until today |

On the 16-core dev host cargo runs 16 parallel rustc jobs, so the peaks there are higher than in the
8-vCPU sandbox. Each worktree also has its own `target/` (cold builds every time).

## Open points for OpenMates (not changed here)

- OpenMates already routes cargo, vitest, svelte-check and Playwright to E2B (`heavy_slot.py`).
  Left on the dev host are the Apple bindings cross-build (`build-xcframework.sh`, the 2.2 GiB
  `ld`) and long-lived Vite dev servers (port 5263, 1.2 GiB, 6 days old).
- `scripts/claude_dispatch.py` creates the OpenMates zellij scope without `OOMPolicy=continue`.
  The user drop-in covers it.

## Gap found at 18:20 UTC: the main checkout's hooks are stale

Chats that start in the main checkout (`/home/superdev/projects/socialhub`, still at `c80e85b3` with
other chats' staged changes) ran the old Bash guard. One of them started a local staging image build
with an old `.local/staging/deploy-*.sh` script (left to finish, since it held the lock). The main
checkout's `.claude/hooks/test-guard.sh` was replaced in the working tree with origin/main's copy, and
the index was left alone. Whoever next updates the main checkout keeps that file as it is.
