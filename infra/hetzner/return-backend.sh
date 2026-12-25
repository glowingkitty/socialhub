#!/usr/bin/env bash
# Runs on the VM: puts an earlier server version back without touching the database
# (docs/runbooks/server-return.md).
#   return-backend.sh check OLD_SHA   is the way back open? changes nothing
#   return-backend.sh run OLD_SHA
# Exit 3: refused before anything changed, the current version still runs.
# Never `migrate` and never deploy-backend.sh: the old version refuses a database that already has
# a newer migration, while its server and worker run on it.
set -euo pipefail
{ # read as a whole: it arrives over stdin, which docker must not swallow
exec < /dev/null
action="${1:-}" old="${2:-}"
[[ $# == 2 && "$action" =~ ^(check|run)$ && "$old" =~ ^[0-9a-f]{40}$ ]] || { echo "usage: return-backend.sh check|run OLD_SHA" >&2; exit 2; }
image="socialhub-server:$old" config=/etc/socialhub/image.env
health="${SOCIALHUB_HEALTH_URL:-http://127.0.0.1:18017/api/health}"
label() { docker image inspect -f '{{index .Config.Labels "dev.socialhub.revision"}}' "$1" 2>/dev/null; }
[[ "$(label "$image")" == "$old" ]] || { echo "NO WAY BACK: $image is not on this server" >&2; exit 3; }
[[ -w "$config" ]] || { echo "$config is not writable" >&2; exit 3; }
if [[ "$action" == check ]]; then echo "way back open: $old"; exit; fi

exec 9>/run/socialhub-backend-deploy.lock
flock -w 60 9 || { echo "another deployment is running" >&2; exit 3; }
umask 077
temp="$(mktemp "$config.XXXXXX")"
sed '/^SOCIALHUB_BACKEND_IMAGE_TAG=/d' "$config" > "$temp"
printf 'SOCIALHUB_BACKEND_IMAGE_TAG=%s\n' "$old" >> "$temp"
mv "$temp" "$config"
socialhub-compose up -d --no-deps server worker

for service in server worker; do
  container="$(socialhub-compose ps -q "$service")"
  [[ -n "$container" && "$(label "$(docker inspect -f '{{.Image}}' "$container")")" == "$old" ]] \
    || { echo "$service does not run $old" >&2; exit 1; }
done
for _ in $(seq 1 30); do
  if curl -fsS --max-time 5 "$health" 2>/dev/null | grep -q '"status":"ok"'; then ok=1; break; fi
  sleep 2
done
[[ -n "${ok:-}" ]] || { echo "NOT HEALTHY after the return to $old" >&2; exit 1; }
# A worker that stops again keeps restarting: look twice.
sleep 8
for service in server worker; do
  [[ "$(docker inspect -f '{{.State.Running}} {{.State.Restarting}}' "$(socialhub-compose ps -q "$service")")" == "true false" ]] \
    || { echo "$service does not stay up" >&2; exit 1; }
done
echo "RETURNED to $old, healthy"
echo "Until a version with the newer migrations runs again: no app-secret, no switching payments, no plain 'up -d'. They run migrate and stop."
exit
}
