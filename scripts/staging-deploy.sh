#!/usr/bin/env bash
# Deploy one committed revision to staging. The images are BUILT IN E2B, never on the dev server
# (owner rule, 6 Dec 2026: low dev-server memory kept killing staging builds).
#
#   scripts/staging-deploy.sh [--revision REV] [--parts server,web] [--expect TEXT] [--no-vercel] [--force]
#
# 1. E2B: a fresh sandbox gets the revision (git archive), installs Docker and builds
#    infra/staging/Dockerfile (targets server and/or web, the same stages as before), then saves
#    the images to one zstd archive that is downloaded (scripts/e2b/fetch_run.py). Builds run
#    outside the lock, so several chats can build at once.
# 2. Staging lock (.local/staging/deploy.lock in the main checkout, shared by every worktree and
#    chat): wait for it, then check the deploy order. A revision that is older than (an ancestor of)
#    what staging already runs is skipped, because a newer deploy already contains it; a revision
#    that diverged from it needs --force.
# 3. Under the lock the dev server only installs: `docker load`, migrate, restart server and worker
#    and/or web (`scripts/staging.sh … deploy`, no build), health checks, then the web bundle is
#    copied out of the web image and uploaded prebuilt to Vercel (project socialhub-staging) and
#    promoted; the public alias must serve the new bundle.
#
# Default revision: origin/main (fetched). Default parts: server,web. --expect TEXT: the web
# bundle must contain TEXT (a guard that the change is in it). Rollback: the images that ran
# before are tagged socialhub-staging-{server,web}:before-<sha12>.
# After a server deploy, scripts/staging-call-check.sh checks the call relay from outside (CALLS-CHECK line).
# Final line: "STAGING deployed <parts> <sha12> <time>" (or "STAGING skipped …" / "STAGING failed …").
# Exit 75: E2B was unavailable after retries; rerun later (auto-resume rule, AGENTS.md).
# Start it with Bash run_in_background; it takes about 20–30 minutes.
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
main_root="$(cd "$(git -C "$root" rev-parse --git-common-dir)/.." && pwd)"
state="$main_root/.local/staging"
config_dir="${SOCIALHUB_STAGING_CONFIG_DIR:-$HOME/.config/socialhub-staging}"
env_file="${SOCIALHUB_STAGING_ENV:-$config_dir/staging.env}"
export SOCIALHUB_VAULT_TOKEN_FILE="${SOCIALHUB_VAULT_TOKEN_FILE:-$config_dir/vault-token}"
python="${SOCIALHUB_E2B_PYTHON:-$HOME/.cache/openmates/heavy-remote/venv/bin/python}"
vercel_scope="${SOCIALHUB_VERCEL_SCOPE:-marcos-projects-e740a395}"
export PATH="$HOME/.npm-global/bin:$PATH"

revision=origin/main parts=server,web expect="" vercel=1 force=0
while [[ $# -gt 0 ]]; do
  case "$1" in
    --revision) revision="$2"; shift 2 ;;
    --parts) parts="$2"; shift 2 ;;
    --expect) expect="$2"; shift 2 ;;
    --no-vercel) vercel=0; shift ;;
    --force) force=1; shift ;;
    -h|--help) sed -n '2,28p' "$0"; exit 0 ;;
    *) echo "staging-deploy: unknown argument $1 (see --help)" >&2; exit 2 ;;
  esac
done
[[ "$parts" =~ ^(server|web|server,web|web,server)$ ]] || { echo "staging-deploy: --parts must be server, web or server,web" >&2; exit 2; }
has() { [[ ",$parts," == *",$1,"* ]]; }
[[ -f "$env_file" && -s "$SOCIALHUB_VAULT_TOKEN_FILE" ]] || { echo "staging-deploy: staging env or Vault token missing in $config_dir" >&2; exit 2; }
mkdir -p "$state"
started=$(date +%s)
elapsed() { local s=$(( $(date +%s) - started )); printf '%dm%02ds' $((s / 60)) $((s % 60)); }
finish() { printf 'STAGING %s %s %s %s\n' "$1" "$parts" "${sha:0:12}" "$(elapsed)"; }

git -C "$root" fetch -q origin
sha="$(git -C "$root" rev-parse --verify "$revision^{commit}")"
short="${sha:0:12}"
echo "staging-deploy: $parts at $short ($(git -C "$root" log -1 --format=%s "$sha" | cut -c1-80))"
git -C "$root" merge-base --is-ancestor "$sha" origin/main \
  || { echo "staging-deploy: $short must be promoted to origin/main first" >&2; exit 1; }

# Build arguments (public values; the team id is not printed).
envval() { sed -n "s/^$1=//p" "$env_file" | tail -1 | sed "s/^['\"]//; s/['\"]$//"; }
export SOCIALHUB_BUILD_REV="$sha"
# The staging host's platform (the dev server is arm64; E2B sandboxes are x86_64).
export SOCIALHUB_TARGET_PLATFORM="linux/$(docker version -f '{{.Server.Arch}}')"
export SOCIALHUB_ORIGIN="$(envval SOCIALHUB_ORIGIN)" SOCIALHUB_PUBLIC_API_URL="$(envval SOCIALHUB_PUBLIC_API_URL)"
team="$(set -a; source "$HOME/.config/socialhub/apple-remote.env" >/dev/null 2>&1; printf %s "${DEVELOPMENT_TEAM:-}")"
export SOCIALHUB_APPLE_APP_IDS="${team:+$team.dev.socialhub.app}"
[[ -n "$SOCIALHUB_APPLE_APP_IDS" ]] || echo "staging-deploy: warning: no Apple team id, the web build has no apple-app-site-association" >&2

# 1. Build in E2B (outside the lock). Unavailable E2B (exit 75) is retried, never run locally.
archive="$state/images-$short-${parts/,/-}.tar.zst"
build_log="$state/build-$short.log"
if [[ ! -s "$archive" ]]; then
  for attempt in 1 2 3 4 5 6; do
    echo "staging-deploy: E2B build (attempt $attempt), log $build_log"
    set +e
    "$python" "$root/scripts/e2b/fetch_run.py" --repo "$root" --revision "$sha" --label "staging-build" \
      --sandbox-root /home/user/src --timeout 3000 \
      --env SOCIALHUB_BUILD_REV --env SOCIALHUB_TARGET_PLATFORM --env SOCIALHUB_ORIGIN --env SOCIALHUB_PUBLIC_API_URL --env SOCIALHUB_APPLE_APP_IDS \
      --fetch "/home/user/out/images.tar.zst=$archive" \
      -- bash -c "$(cat "$root/scripts/e2b/staging-build.sh")" staging-build "$parts" /home/user/out/images.tar.zst \
      > "$build_log" 2>&1
    status=$?
    set -e
    [[ $status -eq 0 && -s "$archive" ]] && break
    tail -25 "$build_log" >&2
    if [[ $status -ne 75 ]]; then finish "failed(build)"; exit 1; fi
    [[ $attempt -lt 6 ]] && { echo "staging-deploy: E2B unavailable, retrying in 5 min" >&2; sleep 300; }
  done
  [[ -s "$archive" ]] || { finish "failed(e2b-unavailable)"; exit 75; }
fi
echo "staging-deploy: images built in E2B ($(du -h "$archive" | cut -f1))"

# 2. Staging lock and deploy order.
exec 9>"$state/deploy.lock"
echo "staging-deploy: waiting for the staging deploy lock"
flock 9
echo "staging-deploy: lock taken $(date -u +%H:%M:%S)"
deployed_file="$state/deployed.env"
for part in ${parts//,/ }; do
  previous=""
  [[ -f "$deployed_file" ]] && previous="$(sed -n "s/^${part^^}_REV=//p" "$deployed_file" | tail -1)"
  [[ -z "$previous" || "$previous" == "$sha" ]] && continue
  git -C "$root" cat-file -e "$previous^{commit}" 2>/dev/null || continue
  if git -C "$root" merge-base --is-ancestor "$sha" "$previous"; then
    echo "staging-deploy: staging $part already runs ${previous:0:12}, which contains $short; nothing to do"
    finish skipped; exit 0
  fi
  if ! git -C "$root" merge-base --is-ancestor "$previous" "$sha" && [[ $force -ne 1 ]]; then
    echo "staging-deploy: $short diverged from the deployed $part ${previous:0:12}; rerun with --force if intended" >&2
    finish "failed(order)"; exit 1
  fi
done

# 3. Install: load, keep rollback tags, migrate, restart, check.
for part in ${parts//,/ }; do
  container="socialhub-staging-$part-1"
  docker inspect "$container" >/dev/null 2>&1 \
    && docker image tag "$(docker inspect -f '{{.Image}}' "$container")" "socialhub-staging-$part:before-$short"
done
zstd -dc "$archive" | docker load
for part in ${parts//,/ }; do docker image tag "socialhub-staging-$part:latest" "socialhub-staging-$part:$short"; done
# The images were cross-built elsewhere: prove they run here before anything restarts.
if has server && ! docker run --rm "socialhub-staging-server:$short" --help >/dev/null 2>&1; then
  echo "staging-deploy: the new server image does not start on this host; nothing restarted" >&2
  for part in ${parts//,/ }; do docker image tag "socialhub-staging-$part:before-$short" "socialhub-staging-$part:latest" 2>/dev/null || true; done
  finish "failed(image)"; exit 1
fi
staging() { "$root/scripts/staging.sh" "$env_file" "$@"; }
host="$(envval SOCIALHUB_RP_ID)" port="$(envval SOCIALHUB_STAGING_WEB_PORT)"; port="${port:-18017}"
health() {
  for _ in $(seq 1 40); do
    curl -fsS --max-time 10 -H "Host: $host" "http://127.0.0.1:$port/api/health" | jq -e '.status=="ok"' >/dev/null 2>&1 && return 0
    sleep 3
  done
  return 1
}
record() { # $1 part
  touch "$deployed_file"
  sed -i "/^${1^^}_REV=/d" "$deployed_file"
  echo "${1^^}_REV=$sha" >> "$deployed_file"
}
if has server; then
  staging check
  staging migrate
  staging deploy server worker
  health || { echo "staging-deploy: API health failed after the server restart (rollback tag before-$short)" >&2; finish "failed(health)"; exit 1; }
  record server
  echo "staging-deploy: server and worker run $short"
  # Calls: the relay must answer from the internet (UDP 3478) and relay between two outside
  # clients. A firewall that drops it lets calls ring and never connect (12 Dec 2026). It warns
  # loudly but does not fail the deploy: the cause is the host, not this revision.
  "$root/scripts/staging-call-check.sh" --revision "$sha" \
    || echo "staging-deploy: WARNING calls relay check failed: calls will not connect until the relay is reachable" >&2
fi
if has web; then
  staging deploy web
  health || { echo "staging-deploy: health failed through the web container" >&2; finish "failed(health)"; exit 1; }
  record web
  echo "staging-deploy: web container runs $short"
  if [[ $vercel -eq 1 ]]; then
    dest="$state/vercel-$short"
    rm -rf -- "$dest"; mkdir -p "$dest/.vercel/output/static"
    cp -- "$config_dir/vercel-project.json" "$dest/.vercel/project.json"
    cp -- "$root/infra/staging/vercel-output-config.json" "$dest/.vercel/output/config.json"
    printf '.vercel\n' > "$dest/.gitignore"
    tmp="$(docker create "socialhub-staging-web:$short")"
    docker cp "$tmp:/srv/." "$dest/.vercel/output/static"; docker rm "$tmp" >/dev/null
    # Keep one previous release's hashed assets for open tabs that lazy-load views.
    # Redeploy a prior revision for a rollback so its clients get the same protection.
    if docker image inspect "socialhub-staging-web:before-$short" >/dev/null 2>&1; then
      previous_assets="$(mktemp -d "$dest/previous-assets.XXXXXXXX")"
      tmp="$(docker create "socialhub-staging-web:before-$short")"
      docker cp "$tmp:/srv/assets/." "$previous_assets"
      docker rm "$tmp" >/dev/null
      for file in "$previous_assets"/*; do
        if [[ -f "$file" && "${file##*/}" =~ -[A-Za-z0-9_-]{8}\.[^.]+$ ]]; then
          mkdir -p "$dest/.vercel/output/static/assets"
          cp -an -- "$file" "$dest/.vercel/output/static/assets/"
        fi
      done
      rm -rf -- "$previous_assets"
    fi
    if [[ -n "$expect" ]] && ! grep -rqF -- "$expect" "$dest/.vercel/output/static"; then
      echo "staging-deploy: the web bundle lacks the expected text" >&2; finish "failed(expect)"; exit 1
    fi
    (
      cd "$dest"
      url="$(vercel deploy --prebuilt --prod --skip-domain --yes --scope "$vercel_scope")"
      [[ "$url" =~ ^https://socialhub-staging-[[:alnum:]-]+\.vercel\.app$ ]] || { echo "unexpected Vercel URL: $url" >&2; exit 1; }
      vercel promote "$url" --yes --scope "$vercel_scope"
    ) || { finish "failed(vercel)"; exit 1; }
    asset="$(grep -Eo 'assets/index-[[:alnum:]_-]*\.js' "$dest/.vercel/output/static/index.html" | head -1)"
    served=0
    for _ in $(seq 1 36); do
      if curl -fs --max-time 10 "$SOCIALHUB_ORIGIN/" | grep -q "$asset"; then
        echo "staging-deploy: $SOCIALHUB_ORIGIN serves $asset (web $short)"; served=1; break
      fi
      sleep 5
    done
    # One confirmed fetch is the check; a second request could fail on its own (a network blip).
    (( served )) || { echo "staging-deploy: the public alias does not serve $asset" >&2; finish "failed(alias)"; exit 1; }
    if [[ -f "$dest/.vercel/output/static/pwa/version.json" ]]; then
      node "$root/frontend/scripts/check-pwa-release.mjs" "$SOCIALHUB_ORIGIN" "$dest/.vercel/output/static" \
        || { finish "failed(pwa-headers)"; exit 1; }
    fi
  fi
fi

# Keep the two newest image archives and Vercel folders; old rollback tags stay (docker prune policy).
ls -1t "$state"/images-*.tar.zst 2>/dev/null | tail -n +3 | xargs -r rm -f --
ls -1dt "$state"/vercel-*/ 2>/dev/null | tail -n +4 | xargs -r rm -rf --
finish deployed
