# Open-source preparation checklist

Status: **not public, not scheduled.** Marco decides when SocialHub goes public. Until then,
do not change the repo's visibility, publish a copy, or add a LICENSE file. Decisions from
23 Nov 2026: AGPL-3.0 (not Apache-2.0) and no third-party, licensed or AI-generated media.

Work through this list right before going public. Each item names its proof.

## 1. Licence
- [ ] Marco picks `AGPL-3.0-only` or `AGPL-3.0-or-later` ([licence report](reports/licence-agpl.md)).
- [ ] Add `LICENSE` with the full AGPL-3.0 text. Set `license = "AGPL-3.0-…"` in every workspace
      `Cargo.toml` and in `frontend/package.json`. Decide on SPDX headers per file.
- [ ] Re-run the dependency audit (`docs/reports/licence-audit.json`) and resolve anything new.
      Ship a third-party notices file covering Rust crates, web runtime deps (including the
      zxing-cpp/zint code inside `zxing-wasm`), fonts (OFL) and Leaflet.
- [ ] AGPL §13: the hosted server and the web app link to the source of the running commit.
- [ ] Decide on App Store distribution under AGPL (sole copyright holder publishing, a §7
      app-store exception, or dual licensing) and on CLA vs DCO, then add `CONTRIBUTING.md`.
- [ ] Server builds link OpenSSL 3 or later.

## 2. Media (owner rule: only media made by Marco or by this project's code)
- [ ] Review [the media inventory](reports/media-inventory.md). Every row is either
      original-by-Marco or generated-by-project-code, or it is listed for removal.
- [ ] `scripts/prepare-public.sh` (dry run) lists what it would remove. Check the list.
- [ ] `scripts/prepare-public.sh --apply` removes all non-original media, switches the demo to
      media-off mode and checks the tree. It must exit 0.
- [ ] After applying the removal manifest, regenerate the Apple fixture export with
      `node frontend/scripts/export-apple-fixtures.mjs` using the remaining assets.
- [ ] In E2B, web tests and screenshot baselines pass in media-off mode
      (`scripts/e2b.sh playwright`, `scripts/e2b.sh frontend`).
- [ ] On the Mac, Apple UI tests pass in media-off mode
      (`apple/scripts/mac-check.sh --media none`) and the Apple asset catalog carries only original assets.

## 3. Git history
The removed media, any secrets and the dev-server details are still in the existing history.
Deleting them in a new commit is not enough.
- [ ] Preferred: publish a **fresh public repo** with one squashed initial commit made from the
      cleaned tree. The private repo stays private as the archive.
- [ ] Alternative, only if Marco approves rewriting history: `git filter-repo` to drop the media
      paths and secrets from every commit. Then re-check with the scans below.
- [ ] Scan the tree and the history that will be published: `gitleaks detect` (or equivalent) for
      secrets, and the private patterns in `scripts/prepare-public.sh` (webhook URLs, dev-server
      paths and hostnames, tunnel names, private repo/account names, personal emails).

## 4. Secrets and dev-server details
- [ ] No `.env`, `.local/`, `.tools/`, `test-results/` or proof captures are tracked.
- [ ] Remove or neutralise dev-server specifics: `/home/superdev` paths, the zellij/Remote Control
      setup (`scripts/claude-remote.sh`), the lifecycle-marker bridge in `scripts/discord-notify.sh`
      (and the Discord fallback to a sibling checkout), and the E2B runner wrapper's default paths
      (`scripts/e2b.sh`). Also strip the agent instructions that only make sense on the dev server
      (`AGENTS.md`, `CLAUDE.md`, `AGENTS.override.md`, `.claude/`, `.codex/`). Rewrite them as
      contributor docs.
- [ ] Remove the Vercel team scope and project ids, and private account and repo names, from docs
      and scripts.
- [ ] Remove the internal name-research and domain reports in `docs/reports/` unless Marco wants
      them published.
- [ ] Remove the development-only credentials in `compose.yaml`, `.env.example` and
      `infra/garage.toml`, or keep them clearly marked as local-only.

## 5. CI for the public repo
- [ ] Decide whether the public repo uses GitHub Actions (free for public repos). If yes, Marco
      lifts the rule in AGENTS.md "Testing and CI", restores triggers, sets `SOCIALHUB_ACTIONS`
      and decides separately about macOS runners. Until then, tests run in E2B and on the Mac only.

## 6. Boundary check
- [ ] The OpenMates repo contains nothing about SocialHub (`git grep -i socialhub` there is
      empty; history commits that mention it are listed in the 23 Nov 2026 report and need Marco's
      decision).
