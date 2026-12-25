#!/usr/bin/env bash
# Queue or verify one promoted production backend revision after the Hetzner cutover.
set -euo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$root"
main="${SOCIALHUB_MAIN_CHECKOUT:-$HOME/projects/socialhub}"
state="$main/.local/production-deploy"
approval="${SOCIALHUB_PRODUCTION_CUTOVER_CONFIG:-$HOME/.config/socialhub-production/cutover-host}"
migration="$main/.local/hetzner-migration/production.state"
api=socialhub-api.glowingkitty.com
action="${1:-}" revision="${2:-}"
die() { printf 'production-deploy: %s\n' "$*" >&2; exit 1; }
[[ $# == 2 && "$action" =~ ^(request|run|verify)$ && "$revision" =~ ^[0-9a-f]{40}$ ]] \
  || die 'usage: production-deploy.sh request|run|verify FULL_SHA'

cutover_host() {
  [[ -f "$approval" && -r "$migration" ]] || return 1
  local host
  read -r host < "$approval"
  [[ "$host" =~ ^([0-9]{1,3}\.){3}[0-9]{1,3}$ ]] || return 1
  [[ "$(awk '$2 ~ /^(cutover-started|cutover-ok|rollback-started|rollback)$/ { last=$2 } END {print last}' "$migration")" == cutover-ok ]] || return 1
  printf '%s\n' "$host"
}
if ! host="$(cutover_host)"; then
  [[ "$action" == request ]] && { echo 'production-deploy: cutover approval absent; skipped'; exit 0; }
  die 'cutover approval absent or the migration is incomplete'
fi

require_promoted_tip() {
  [[ "$(git -C "$root" ls-remote --heads origin refs/heads/main | cut -f1)" == "$revision" ]] \
    || die 'revision must equal the current origin/main tip'
  gh api "repos/glowingkitty/socialhub/commits/$revision/status" | jq -e --arg sha "$revision" '
    .sha == $sha and
    (.statuses | any(.context == "socialhub/tier-1" and .state == "success")) and
    (.statuses | any(.context == "socialhub/promotion" and .state == "success"))
  ' >/dev/null || die 'exact Tier 1 and promotion success are required'
}

ssh_vm=(ssh -o BatchMode=yes -o StrictHostKeyChecking=yes -o ConnectTimeout=15 "root@$host")
verify_live() {
  "${ssh_vm[@]}" bash -s -- "$revision" < "$root/infra/hetzner/verify-backend.sh"
  for _ in {1..12}; do
    if api_ready; then
      printf 'PRODUCTION BACKEND VERIFIED %s https://%s/api/health\n' "$revision" "$api"
      return
    fi
    sleep 5
  done
  die 'public API did not become healthy on the approved host'
}
api_ready() {
  local connected
  curl -4 --noproxy '*' --resolve "$api:443:$host" -fs --max-time 10 "https://$api/api/health" >/dev/null || return 1
  connected="$(curl -4 --noproxy '*' -fs --max-time 10 -o /dev/null -w '%{remote_ip}' "https://$api/api/health")" || return 1
  [[ "$connected" == "$host" ]]
}
if [[ "$action" == verify ]]; then verify_live; exit; fi

require_promoted_tip
mkdir -p -m 700 "$state"
source_checkout="$state/source-$revision"
if [[ "$action" == request ]]; then
  [[ -f "$state/$revision.verified" ]] && exit 0
  exec 8>"$state/requests.lock"
  flock 8
  if [[ ! -e "$source_checkout/.git" ]]; then
    git -C "$root" worktree add --quiet --detach "$source_checkout" "$revision"
  fi
  [[ "$(git -C "$source_checkout" rev-parse HEAD)" == "$revision" ]] || die 'release worktree moved'
  "$source_checkout/scripts/job.sh" start "production-${revision:0:12}" -- \
    env SOCIALHUB_MAIN_CHECKOUT="$main" SOCIALHUB_PRODUCTION_CUTOVER_CONFIG="$approval" \
    "$source_checkout/scripts/production-deploy.sh" run "$revision"
  exit
fi
[[ "$root" == "$source_checkout" && "$(git rev-parse HEAD)" == "$revision" ]] \
  || die 'deployment must run from the exact release worktree'
git diff --quiet "$revision" -- scripts infra/hetzner || die 'release scripts have local changes'

exec 9>"$state/lock"
flock 9
require_promoted_tip
[[ "$(cutover_host)" == "$host" ]] || die 'cutover approval changed'
[[ -f "$state/$revision.verified" ]] && { verify_live; exit; }
api_ready || die 'public API is not healthy on the approved host'
# Privacy (AGENTS.md "Privacy"): required check and dump test on this exact revision.
"$root/scripts/privacy/release-gate.sh" "$revision" || die 'privacy release gate failed'
arch="$("${ssh_vm[@]}" docker version -f '{{.Server.Arch}}')"
[[ "$arch" =~ ^(amd64|arm64)$ ]] || die 'unsupported production architecture'
export SOCIALHUB_BUILD_REV="$revision" SOCIALHUB_TARGET_PLATFORM="linux/$arch"
export SOCIALHUB_SERVER_IMAGE="socialhub-server:$revision"
archive="$state/$revision.tar.zst"
python="${SOCIALHUB_E2B_PYTHON:-$HOME/.cache/openmates/heavy-remote/venv/bin/python}"
"$python" "$root/scripts/e2b/fetch_run.py" --repo "$root" --revision "$revision" \
  --label "production-backend" --sandbox-root /home/user/src --timeout 3000 \
  --env SOCIALHUB_BUILD_REV --env SOCIALHUB_TARGET_PLATFORM --env SOCIALHUB_SERVER_IMAGE \
  --fetch "/home/user/out/images.tar.zst=$archive" \
  -- bash -c "$(git -C "$root" show "$revision:scripts/e2b/staging-build.sh")" production-build server /home/user/out/images.tar.zst

require_promoted_tip
[[ "$(cutover_host)" == "$host" ]] || die 'cutover approval changed during build'
zstd -dc -- "$archive" | "${ssh_vm[@]}" docker load
require_promoted_tip
[[ "$(cutover_host)" == "$host" ]] || die 'cutover approval changed during upload'
"${ssh_vm[@]}" bash -s -- "$revision" < "$root/infra/hetzner/deploy-backend.sh"
verify_live
# Every table and column of the migrated schema must be in this release's allowlist. The comparison
# runs on the server (scripts/privacy/schema-verify.sh through the deploy's own session); only
# "match" or "differs" comes back (Marco, 23 Dec: compare locally, no new access, user or key).
release_allowlist="$(mktemp)"
git -C "$root" show "$revision:privacy/allowlist.json" > "$release_allowlist"
allowed_schema="$(node "$root/scripts/privacy/schema-list.mjs" --allowlist="$release_allowlist" | base64 -w0)"
rm -f "$release_allowlist"
"${ssh_vm[@]}" bash -c "$(printf '%q ' "$(cat "$root/scripts/privacy/schema-verify.sh")")" -- "$allowed_schema" \
  < "$root/scripts/privacy/schema-query.sql" >/dev/null || die "production schema has a table or column the release's privacy allowlist doesn't list"
umask 077
printf '%s\n' "$(date -u +%FT%TZ)" > "$state/$revision.verified.tmp"
mv "$state/$revision.verified.tmp" "$state/$revision.verified"
