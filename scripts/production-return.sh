#!/usr/bin/env bash
# The way back after a server release (docs/runbooks/server-return.md):
#   scripts/production-return.sh check OLD_SHA            before the release: is the old image there?
#   scripts/production-return.sh run OLD_SHA FAILED_SHA   put it back
set -euo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
state="${SOCIALHUB_MAIN_CHECKOUT:-$HOME/projects/socialhub}/.local/production-deploy"
approval="${SOCIALHUB_PRODUCTION_CUTOVER_CONFIG:-$HOME/.config/socialhub-production/cutover-host}"
api=socialhub-api.glowingkitty.com
action="${1:-}" old="${2:-}" failed="${3:-}" sha='^[0-9a-f]{40}$'
die() { printf 'production-return: %s\n' "$*" >&2; exit 1; }
[[ "$old" =~ $sha ]] && { [[ "$action" == check && $# == 2 ]] || [[ "$action" == run && $# == 3 && "$failed" =~ $sha && "$failed" != "$old" ]]; } \
  || die 'usage: production-return.sh check OLD_SHA | run OLD_SHA FAILED_SHA'
read -r host < "$approval" || die 'no production host'
[[ "$host" =~ ^([0-9]{1,3}\.){3}[0-9]{1,3}$ ]] || die 'no production host'
vm() { ssh -o BatchMode=yes -o StrictHostKeyChecking=yes -o ConnectTimeout=15 "root@$host" bash -s -- "$@" < "$root/infra/hetzner/return-backend.sh"; }
[[ "$action" == run ]] || { vm check "$old"; exit; }

# The record first: whatever happens next, the server no longer counts as the failed version.
[[ ! -e "$state/$failed.verified" ]] || mv "$state/$failed.verified" "$state/$failed.returned"
vm run "$old" && code=0 || code=$?
case $code in
  0) ;;
  3) die "NOT RETURNED: nothing changed on the server, the failed version $failed is STILL RUNNING (its record is .returned only so that no web release relies on it)" ;;
  *) die "RETURN NOT CONFIRMED (exit $code): the failed version $failed may STILL BE RUNNING; look at the server (its record is .returned only so that no web release relies on it)" ;;
esac
curl -4 --noproxy '*' --resolve "$api:443:$host" -fsS --max-time 10 "https://$api/api/health" | grep -q '"status":"ok"' || die 'the public address is not healthy'
printf 'PRODUCTION RETURNED to %s. Now: request a sign-in code to see that emails go out, and tell the CI chat.\n' "$old"
