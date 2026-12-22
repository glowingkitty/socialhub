#!/usr/bin/env bash
# Migrate SocialHub from the dev host (Garage + Postgres in Docker) to the Hetzner VM + Object Storage.
# Run it on the dev host, after provision.sh. Phases:
#
#   migrate.sh --env production --vm IP rehearse     # no downtime: copy objects, dump/restore into a SCRATCH
#                                                     # database on the VM, compare, health-check. Changes nothing live.
#   migrate.sh --env production --vm IP cutover      # the maintenance window (about 10-20 minutes)
#   migrate.sh --env production --vm IP rollback [--carry-back]
#   migrate.sh --env production --vm IP status
#
# Options: --ssh-key FILE  --old-project socialhub-staging
#    --dns-hook CMD (called as CMD vm|old with the target; otherwise you flip DNS by
#   hand and the script waits)  --dns-timeout SECONDS (1800)  --yes  --dry-run
#
# The old stack is only ever STOPPED, never deleted: its volumes stay untouched for the rollback.
# Dragonfly (cache and rate-limit counters) is rebuilt empty; objects are already client-encrypted
# and are copied byte for byte.
set -euo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
root="$(cd "$here/../.." && pwd)"
# shellcheck source=lib/vault.sh
. "$here/lib/vault.sh"

env_name="" vm_host="" key="" old_project="${SOCIALHUB_OLD_PROJECT:-socialhub-staging}"
dns_hook="" dns_timeout=1800 yes=0 dry=0 carry=0 phase=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --env) env_name="$2"; shift 2 ;;
    --vm) vm_host="$2"; shift 2 ;;
    --ssh-key) key="$2"; shift 2 ;;
    --old-project) old_project="$2"; shift 2 ;;
    --dns-hook) dns_hook="$2"; shift 2 ;;
    --dns-timeout) dns_timeout="$2"; shift 2 ;;
    --carry-back) carry=1; shift ;;
    --yes) yes=1; shift ;;
    --dry-run) dry=1; shift ;;
    rehearse|cutover|rollback|status) phase="$1"; shift ;;
    -h|--help) sed -n '2,20p' "$0"; exit 0 ;;
    *) echo "unknown option $1" >&2; exit 2 ;;
  esac
done
[[ -n "$phase" && -n "$env_name" && -n "$vm_host" ]] || { echo "usage: migrate.sh --env staging|production --vm IP rehearse|cutover|rollback|status" >&2; exit 2; }

[[ "$env_name" == production ]] || { echo "use --env production: socialhub/staging holds the running stack's Garage keys, which the migration reads as the source" >&2; exit 2; }
state_dir="$root/.local/hetzner-migration"; mkdir -p "$state_dir"
state="$state_dir/$env_name.state"; log="$state_dir/$env_name.log"
say() { printf '%s %s\n' "$(date -u +%H:%M:%SZ)" "$*" | tee -a "$log"; }
step() { printf '\n=== %s ===\n' "$*" | tee -a "$log"; }
die() { say "FAILED: $*"; exit 1; }
mark() { if (( dry )); then return; fi; printf '%s %s\n' "$(date -u +%FT%TZ)" "$1" >> "$state"; }
marked() { [[ -f "$state" ]] && awk -v marker="$1" '$2 == marker { found = 1 } END { exit !found }' "$state"; }
confirm() { (( yes )) && return 0; read -r -p "$1 [type yes] " a; [[ "$a" == yes ]]; }
ssh_opts=(-o BatchMode=yes -o StrictHostKeyChecking=accept-new -o ConnectTimeout=15); [[ -n "$key" ]] && ssh_opts+=(-i "$key")
# One multiplexed connection: the VM rate-limits new SSH connections (ufw limit 22/tcp), and the
# health loop alone opens dozens. A tripped limit stopped the 22 Dec cutover at 5/7.
ssh_opts+=(-o ControlMaster=auto -o "ControlPath=$state_dir/ssh-%C" -o ControlPersist=10m)
vm() { ssh "${ssh_opts[@]}" "root@$vm_host" "$@"; }
old_container() {
  local id
  id="$(docker ps -aq --filter "label=com.docker.compose.project=$old_project" \
    --filter "label=com.docker.compose.service=$1" --filter "label=com.docker.compose.oneoff=False")"
  [[ -n "$id" && "$id" != *$'\n'* ]] || die "expected one $1 container in $old_project"
  printf '%s\n' "$id"
}
old_pg() {
  local id
  id="$(old_container postgres)" || return
  docker exec -i "$id" "$@"
}
old_app() {
  local web worker server
  web="$(old_container web)" && worker="$(old_container worker)" && server="$(old_container server)" || return
  docker "$1" "$server" "$worker" "$web" >/dev/null
}
vm_compose() { vm "socialhub-compose $*"; }
vm_pg() { vm "docker exec -i \$(socialhub-compose ps -q postgres) $*"; }
act() { if (( dry )); then printf '[dry-run] %s\n' "$*" | tee -a "$log"; else "$@"; fi; }

step "load settings (Vault socialhub/$env_name and socialhub/staging)"
new="$(vault_read "$env_name")" || die "Vault socialhub/$env_name"
old="$(vault_read staging)" || die "Vault socialhub/staging (the running stack's S3 keys)"
origin="$(jq -r .origin <<<"$new")"
host="$(jq -er --arg host "${origin#https://}" '(.api_host // $host) | select(type == "string" and test("^[a-z0-9.-]+$"))' <<<"$new")" ||
  die "Vault api_host must be a DNS hostname"
export DST_S3_ENDPOINT="$(jq -r .s3_endpoint <<<"$new")" DST_S3_REGION="$(jq -r .s3_region <<<"$new")" DST_BUCKET="$(jq -r .s3_bucket <<<"$new")"
export DST_S3_ACCESS_KEY="$(jq -r .s3_access_key <<<"$new")" DST_S3_SECRET_KEY="$(jq -r .s3_secret_key <<<"$new")" DST_S3_ADDRESSING="$(jq -r '.s3_addressing // "path"' <<<"$new")"
export SRC_S3_ENDPOINT="${SRC_S3_ENDPOINT:-http://s3:3900}" SRC_S3_REGION=garage SRC_BUCKET="${SRC_BUCKET:-socialhub-encrypted}"
export SRC_S3_ACCESS_KEY="$(jq -r .s3_access_key <<<"$old")" SRC_S3_SECRET_KEY="$(jq -r .s3_secret_key <<<"$old")" SRC_S3_ADDRESSING=path
export RCLONE_DOCKER_NETWORK="${RCLONE_DOCKER_NETWORK:-${old_project}_default}"

objects_copy() { act "$here/copy-objects.sh" --mode "$1"; }
objects_verify() { act "$here/verify-objects.sh"; }
pg_manifest_old() {
  local id
  id="$(old_container postgres)" || return
  "$here/pg-manifest.sh" --psql "docker exec -i $id psql -U socialhub -d socialhub -qAt"
}
pg_manifest_new() { local c; c="$(vm "docker ps -q -f name=socialhub-postgres")"; "$here/pg-manifest.sh" --psql "ssh ${ssh_opts[*]} root@$vm_host docker exec -i $c psql -U socialhub -d ${1:-socialhub} -qAt"; }
health_vm() { vm "curl -fsS -H 'Host: $host' http://127.0.0.1:18017/api/health" >/dev/null; }

case "$phase" in
status)
  echo "state file: $state"; cat "$state" 2>/dev/null || echo "(nothing recorded yet)"
  echo "DNS $host -> $(dig +short A "$host" @1.1.1.1 | tr '\n' ' ') (new VM: $vm_host)"
  vm "socialhub-compose ps --format 'table {{.Service}}\t{{.Status}}'" || true ;;

rehearse)
  step "rehearsal: nothing live is changed"
  act health_vm || die "the new VM is not healthy (run provision.sh first)"
  say "1/4 objects: copy Garage -> Hetzner (the old site keeps running)"
  objects_copy copy
  say "2/4 verify object counts, bytes and hashes"
  objects_verify
  say "3/4 database: dump the live Postgres, restore into a scratch database on the VM"
  scratch="rehearsal_$(date -u +%Y%m%d%H%M)"
  act vm_pg "createdb -U socialhub $scratch"
  if (( ! dry )); then
    old_pg pg_dump -U socialhub -Fc --no-owner socialhub | vm "docker exec -i \$(socialhub-compose ps -q postgres) pg_restore -U socialhub --no-owner --exit-on-error -d $scratch"
    # The live database kept changing while we dumped: the counts only have to be close.
    pg_manifest_old > "$state_dir/old.manifest"; pg_manifest_new "$scratch" > "$state_dir/new.manifest"
    diff "$state_dir/old.manifest" "$state_dir/new.manifest" > "$state_dir/manifest.diff" && say "row counts identical" \
      || say "row counts differ slightly (expected while the site is live): $(wc -l < "$state_dir/manifest.diff") lines in $state_dir/manifest.diff"
    vm_pg "dropdb -U socialhub $scratch"
  fi
  say "4/4 the new stack answers /api/health on loopback and its adapter can use the bucket"
  act health_vm
  act vm_compose "run --rm --no-deps server storage-check"
  if (( dry )); then
    say "dry run complete. Run a live rehearsal before cutover."
  else
    mark "rehearsal-ok:$vm_host"
    say "rehearsal ok. Get approval for the maintenance window before running cutover."
  fi ;;

cutover)
  marked "rehearsal-ok:$vm_host" || die "run the rehearsal first"
  ttl="$(dig +noall +answer A "$host" @1.1.1.1 | awk 'NR==1{print $2}')"
  [[ -z "$ttl" || "$ttl" -le 600 ]] || say "WARNING: DNS TTL is ${ttl}s; rollback by DNS will take that long (lower it to 300 first)"
  confirm "Start the maintenance window now? The site at $origin goes down until the new host answers." || die "cancelled"
  step "cutover"; mark cutover-started
  say "1/7 pre-sync objects while the site is still up"; objects_copy copy
  say "2/7 MAINTENANCE: stop web, server and worker on the old host (Postgres and Garage stay up, read-only in effect)"
  act old_app stop
  say "3/7 final object sync (also deletes what expired meanwhile) and verification"
  objects_copy sync; objects_verify
  say "4/7 database: dump the old Postgres into the new one (replaces the empty schema)"
  act vm_compose "stop worker server web"
  if (( ! dry )); then
    old_pg pg_dump -U socialhub -Fc --no-owner socialhub | vm "docker exec -i \$(socialhub-compose ps -q postgres) pg_restore -U socialhub --no-owner --clean --if-exists --exit-on-error -d socialhub"
    pg_manifest_old > "$state_dir/old.manifest"; pg_manifest_new socialhub > "$state_dir/new.manifest"
    diff "$state_dir/old.manifest" "$state_dir/new.manifest" || die "row counts differ after restore: rolling back is safe (migrate.sh rollback)"
    say "row counts identical across $(wc -l < "$state_dir/old.manifest") tables"
  fi
  say "5/7 start the new stack and check it on loopback"
  act vm_compose "up -d"
  if (( ! dry )); then for _ in $(seq 1 24); do health_vm && break; sleep 5; done; health_vm || die "new stack unhealthy; rollback"; fi
  act vm_compose "run --rm --no-deps server storage-check"
  say "6/7 start Caddy and the backup timers (bootstrap leaves them off until the cutover), then DNS"
  act vm "systemctl enable --now caddy socialhub-backup.timer socialhub-restore-test.timer"
  say "6/7 DNS: point $host at $vm_host"
  if [[ -n "$dns_hook" ]]; then act $dns_hook vm "$vm_host"; else
    say "ACTION: set the A record of $host to $vm_host (and remove or replace any AAAA record). Waiting up to ${dns_timeout}s ..."
  fi
  if (( ! dry )); then
    end=$(( $(date +%s) + dns_timeout ))
    until dig +short A "$host" @1.1.1.1 | grep -qx "$vm_host"; do
      (( $(date +%s) < end )) || die "DNS still does not point at $vm_host; run 'rollback' or flip it and re-run verification"
      sleep 10
    done
    say "DNS answers $vm_host"
  fi
  say "7/7 verify through the public name: TLS, health, two-account sync"
  if (( ! dry )); then
    for _ in $(seq 1 18); do curl -fsS "https://$host/api/health" >/dev/null 2>&1 && break; sleep 10; done   # Caddy fetches the certificate on first contact
    curl -fsS "https://$host/api/health" >/dev/null || die "https://$host/api/health fails; rollback"
    SOCIALHUB_CLI="${SOCIALHUB_CLI:-$root/target/release/socialhub}" "$here/two-account-sync.sh" "https://$host/api" | tee -a "$log" | tail -n 1 | grep -q "TWO-ACCOUNT SYNC ok" || die "two-account sync failed; rollback"
  fi
  mark cutover-ok
  say "cutover complete. The old stack stays stopped but intact for 14 days (keep its volumes). Then run: infra/hetzner/restore-test.sh --env $env_name" ;;

rollback)
  step "rollback"; confirm "Restart the OLD stack and stop the new one?" || die "cancelled"
  mark rollback-started
  act vm_compose "stop worker server web" || true
  if (( carry )); then
    say "carry back: copy changes made on the new host to the old stack (objects, then database)"
    ( export SRC_S3_ENDPOINT="$DST_S3_ENDPOINT" SRC_S3_REGION="$DST_S3_REGION" SRC_BUCKET="$DST_BUCKET" SRC_S3_ACCESS_KEY="$DST_S3_ACCESS_KEY" SRC_S3_SECRET_KEY="$DST_S3_SECRET_KEY" SRC_S3_ADDRESSING="$DST_S3_ADDRESSING"
      export DST_S3_ENDPOINT="http://s3:3900" DST_S3_REGION=garage DST_BUCKET="${DST_BUCKET_OLD:-socialhub-encrypted}" DST_S3_ACCESS_KEY="$(jq -r .s3_access_key <<<"$old")" DST_S3_SECRET_KEY="$(jq -r .s3_secret_key <<<"$old")" DST_S3_ADDRESSING=path
      act "$here/copy-objects.sh" --mode copy )
    if (( ! dry )); then
      vm_pg "pg_dump -U socialhub -Fc --no-owner socialhub" | old_pg pg_restore -U socialhub --no-owner --clean --if-exists --exit-on-error -d socialhub
    fi
  else
    say "without --carry-back, anything written on the new host since the cutover is NOT in the old database"
  fi
  act old_app start
  if (( ! dry )); then for _ in $(seq 1 24); do curl -fsS -H "Host: $host" http://127.0.0.1:18017/api/health >/dev/null 2>&1 && break; sleep 5; done; fi
  if [[ -n "$dns_hook" ]]; then act $dns_hook old "$vm_host"; else say "ACTION: set the A record of $host back to the OLD host's address"; fi
  mark rollback; say "rollback done" ;;
esac
