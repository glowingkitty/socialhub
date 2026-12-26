# Open-source preparation checklist

Status: **not public, not scheduled.** Marco decides when SocialHub goes public. Until then,
do not change the repo's visibility or publish a copy. `LICENSE` (AGPL-3.0-only) was added on 23 Dec 2026. Decisions from
23 Nov 2026: AGPL-3.0 (not Apache-2.0) and no third-party, licensed or AI-generated media.

Use this checklist to prepare the publication candidate. Keep audit reports, backup mirrors
and rescue bundles in private storage outside Git.

## Completed on private main

- [x] Rewrote private `main` at `aa2c7450` to remove the original set of demo media, proof frames
      and recordings from reachable history. The one authorized force-push completed.
- [x] Reduced the private remote to `main` only. Private mirrors and verified rescue bundles
      preserve the old history and unmerged work.
- [x] Removed 12 private Watch wireframes and three internal PDFs from the current tree at
      `07100062`, and replaced hard-coded dev-host locations in affected docs.
- [x] Passed the tree preflight (`scripts/prepare-public.sh --apply`) on private `main` at
      `aea0f012`. This check covered the files in that revision's tree.

## 1. Licence
- [x] Marco picks `AGPL-3.0-only` or `AGPL-3.0-or-later` (23 Dec 2026: `-only`) ([licence report](reports/licence-agpl.md)).
- [x] Add `LICENSE` with the full AGPL-3.0 text (done 23 Dec 2026, no per-file headers). Set `license = "AGPL-3.0-…"` in every workspace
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
- [ ] Run `scripts/prepare-public.sh --apply` on the publication candidate. Confirm the
      listed removals and a zero exit status.
- [ ] After applying the removal manifest, regenerate the Apple fixture export with
      `node frontend/scripts/export-apple-fixtures.mjs` using the remaining assets.
- [ ] In E2B, web tests and screenshot baselines pass in media-off mode
      (`scripts/e2b.sh --media none playwright`, `scripts/e2b.sh --media none frontend`).
- [ ] Confirm the Apple asset catalog carries only original assets. Once the public repo is
      enabled, verify Apple UI tests in media-off mode through the GitHub Apple queue.

## 3. Remaining history exposure

The 12 Watch wireframes and three internal PDFs removed from the current tree are still
reachable in private `main` history. The audit also found old dev-host references in historical
changes to 10 paths. Resolve these findings before publishing any history.

- [ ] Prepare a publication history that excludes the 15 assets and old dev-host references.
      Keep a fresh, squashed publication candidate as the preferred option. Keep the existing
      repository private while reviewing the candidate. A further remote history rewrite
      requires a separate owner decision.
- [ ] From a fresh clone of the exact publication candidate, confirm the flagged assets and
      dev-host references are absent. Scan the tree and all reachable history with Gitleaks or
      an equivalent tool. Check for webhook URLs, hostnames, tunnel names, private account and
      repo names, personal emails and other credentials. Keep scan output private.

## 4. Secrets and dev-server details
- [ ] No `.env`, `.local/`, `.tools/`, `test-results/` or proof captures are tracked.
- [ ] Remove or neutralise dev-server specifics: `<dev-home>` paths, the zellij/Remote Control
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

## 5. CI and Apple verification

- [ ] While SocialHub is private, use web and E2B checks. Skip simulator and macOS app checks.
- [ ] After Marco approves public visibility and enables GitHub Actions for the public repo,
      restore the approved triggers and set `SOCIALHUB_ACTIONS`. Submit Apple simulator and macOS
      app checks through the shared GitHub Apple queue and record the result for the tested revision.
- [ ] Use the build Mac for queued TestFlight or App Store releases and expressly requested
      checks on connected physical devices.

## 6. Boundary check
- [ ] The OpenMates repo contains nothing about SocialHub (`git grep -i socialhub` there is
      empty; history commits that mention it are listed in the 23 Nov 2026 report and need Marco's
      decision).
