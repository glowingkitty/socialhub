#!/usr/bin/env bash
# Post-deploy check of the staging call relay from outside the host (docs/specs/staging-deploy.md
# "Calls relay (coturn)"; Marco, 12 Dec 2026: calls rang and were answered, then never connected
# because the host dropped UDP to the relay). Runs in an E2B sandbox, i.e. on the public internet:
#
#   1. STUN: a binding request over UDP to <relay>:3478 gets an answer.
#   2. Full relay path: two TURN clients allocate on the relay over UDP and send 20 messages to
#      each other through it (turnutils_uclient -y -s), exactly the path a relayed call's media
#      takes. It uses send indications: the test client's channel bind between two allocations of
#      the same run gets 400 from coturn, which real calls don't hit (they work with either).
#   3. On a failure, the same STUN request from inside the relay container (host network) tells
#      a blocked port in front of the host (the Hetzner Cloud Firewall, or ufw) from a relay that
#      is down.
#
# The TURN credential is minted here from the running server's secret (REST scheme: user
# "<expiry>:check", password base64(HMAC-SHA1(secret, user))) and lasts 10 minutes; the secret
# never leaves the host. E2B proxies outgoing TCP, so only UDP (what calls use first) is checked.
#
#   scripts/staging-call-check.sh [--revision REV]
# Final line: "CALLS-CHECK passed <host> <time>" or "CALLS-CHECK failed(<step>) <host> <time>".
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
container="${SOCIALHUB_STAGING_SERVER_CONTAINER:-socialhub-staging-server-1}"
revision=origin/main
while [[ $# -gt 0 ]]; do
  case "$1" in
    --revision) revision="$2"; shift 2 ;;
    -h|--help) sed -n '2,15p' "$0"; exit 0 ;;
    *) echo "staging-call-check: unknown argument $1" >&2; exit 2 ;;
  esac
done
started=$(date +%s)
elapsed() { local s=$(( $(date +%s) - started )); printf '%dm%02ds' $((s / 60)) $((s % 60)); }

env_of() { docker inspect "$container" --format '{{range .Config.Env}}{{println .}}{{end}}' | sed -n "s/^$1=//p" | head -n 1; }
secret="$(env_of SOCIALHUB_TURN_SECRET)"
realm="$(env_of SOCIALHUB_RP_ID)"
calls="$(env_of SOCIALHUB_CALLS)"
host="$(printf '%s' "$calls" | grep -oE 'turn:[^:"?]+' | head -n 1 | cut -d: -f2)"
if [[ -z "$secret" || -z "$realm" || -z "$host" ]]; then
  echo "staging-call-check: the staging server has no TURN secret, RP id or relay URL (calls profile off?)" >&2
  echo "CALLS-CHECK failed(config) ${host:-unknown} $(elapsed)"; exit 1
fi
# A new name per run: coturn counts allocations per user (--user-quota) until they time out.
user="$(( $(date +%s) + 600 )):check$$"
pass="$(printf '%s' "$user" | openssl dgst -sha1 -hmac "$secret" -binary | base64)"
unset secret

probe=$(cat <<EOF
set -u
command -v turnutils_uclient >/dev/null || (sudo apt-get update -qq && sudo DEBIAN_FRONTEND=noninteractive apt-get install -y -qq --no-install-recommends coturn) >/dev/null 2>&1
stun=\$(timeout 15 turnutils_stunclient '$host' 2>&1 | grep -c 'UDP reflexive addr')
echo "check stun answers=\$stun"
[ "\$stun" -gt 0 ] || { echo "check result failed(stun)"; exit 0; }
relay=\$(timeout 60 turnutils_uclient -y -s -n 20 -m 1 -u '$user' -w '$pass' '$host' 2>&1)
lost=\$(printf '%s\n' "\$relay" | sed -n 's/.*Total lost packets \([0-9]*\).*/\1/p' | tail -n 1)
recv=\$(printf '%s\n' "\$relay" | grep -cE 'Total lost packets')
echo "check relay received=\${recv:-0} lost=\${lost:-?}"
[ "\${recv:-0}" -gt 0 ] && [ "\${lost:-1}" = 0 ] && echo "check result passed" || echo "check result failed(relay)"
EOF
)
out="$("$root/scripts/e2b.sh" --revision "$revision" shell -- bash -c "$probe" 2>&1)" || true
printf '%s\n' "$out" | grep -E '^check (stun|relay) ' || true
result="$(printf '%s\n' "$out" | sed -n 's/^check result //p' | tail -n 1)"
case "$result" in
  passed) echo "CALLS-CHECK passed $host $(elapsed)" ;;
  failed*) turn="${SOCIALHUB_STAGING_TURN_CONTAINER:-socialhub-staging-turn-1}"
           inside="$(docker exec "$turn" sh -c "timeout 10 turnutils_stunclient $host 2>&1" 2>/dev/null | grep -c 'UDP reflexive addr' || true)"
           if [[ "${inside:-0}" -gt 0 ]]; then
             echo "staging-call-check: the relay answers on the host but not from the internet: UDP is dropped in front of it. Open UDP 3478 and the relay ports 49160-49260 in the Hetzner Cloud Firewall (and ufw: ufw allow 3478/udp, ufw allow 49160:49260/udp); docs/specs/staging-deploy.md \"Calls relay (coturn)\"." >&2
           else
             echo "staging-call-check: the relay does not answer on the host either: check the $turn container (docker ps, its restart policy) and its config." >&2
           fi
           echo "CALLS-CHECK $result $host $(elapsed)"; exit 1 ;;
  *) echo "staging-call-check: E2B did not run the probe" >&2; printf '%s\n' "$out" | tail -n 5 >&2
     echo "CALLS-CHECK failed(e2b) $host $(elapsed)"; exit 1 ;;
esac
