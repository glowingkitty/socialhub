#!/usr/bin/env bash
# The one command for the whole move, once the Hetzner account, VM, buckets and Vault secrets exist
# (docs/runbooks/hetzner-checklist.md). Run it on the dev host (or let a chat run it):
#
#   infra/hetzner/go.sh --vm 203.0.113.10 [--ssh-key FILE] [--rehearse-only] [--images build-on-vm --revision SHA] [--yes]
#
# 1. checks both buckets with the S3 smoke test (and, if that fails, probes region/addressing)
# 2. applies the bucket lifecycle rules
# 3. provisions the VM (provision.sh): hardening, Docker, Caddy, secrets from Vault, images, empty stack
# 4. rehearses the migration without downtime (migrate.sh rehearse)
# 5. asks for the go-ahead, then runs the maintenance-window cutover (migrate.sh cutover)
# Every step is idempotent: after a failure fix the cause and run the same command again.
set -euo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
root="$(cd "$here/../.." && pwd)"
# shellcheck source=lib/vault.sh
. "$here/lib/vault.sh"
env_name=production vm="" pass=() prov=() rehearse_only=0 dry=0
while [[ $# -gt 0 ]]; do
  case "$1" in
    --vm) vm="$2"; shift 2 ;;
    --env) env_name="$2"; shift 2 ;;
    --ssh-key) pass+=("$1" "$2"); prov+=("$1" "$2"); shift 2 ;;
    --images|--revision) prov+=("$1" "$2"); shift 2 ;;
    --rehearse-only) rehearse_only=1; shift ;;
    --dns-hook|--dns-timeout|--old-project) pass+=("$1" "$2"); shift 2 ;;
    --dry-run) dry=1; pass+=("$1"); prov+=("$1"); shift ;;
    --yes) pass+=("$1"); shift ;;
    -h|--help) sed -n '2,13p' "$0"; exit 0 ;;
    *) echo "unknown option $1" >&2; exit 2 ;;
  esac
done
[[ -n "$vm" ]] || { echo "--vm IP of the new server" >&2; exit 2; }
[[ "$env_name" == production ]] || { echo "the new VM uses Vault socialhub/production; socialhub/staging keeps the running stack's keys until the cutover is done" >&2; exit 2; }
step() { printf '\n##### %s\n' "$*"; }

data="$(vault_read "$env_name")"
s3() { # $1 prefix ("" or backup_), rest: extra smoke args
  local p="$1"; shift
  S3_ENDPOINT="$(jq -r ".${p}s3_endpoint" <<<"$data")" S3_REGION="$(jq -r ".${p}s3_region" <<<"$data")" \
  S3_ACCESS_KEY="$(jq -r ".${p}s3_access_key" <<<"$data")" S3_SECRET_KEY="$(jq -r ".${p}s3_secret_key" <<<"$data")" \
  S3_ADDRESSING="$(jq -r ".${p}s3_addressing // \"path\"" <<<"$data")" \
  S3_BUCKET="$(jq -r "if \"$p\" == \"\" then .s3_bucket else .backup_bucket end" <<<"$data")" "$@"
}
if (( ! dry )); then
  step "1/5 object storage: data bucket and backup bucket"
  if ! s3 "" "$root/scripts/s3/smoke.sh"; then
    echo "The data bucket failed the smoke test. Probing region and addressing:"
    s3 "" "$root/scripts/s3/smoke.sh" --probe || true
    echo "Store the working values as s3_region / s3_addressing in Vault socialhub/$env_name and run this again." >&2
    exit 1
  fi
  s3 backup_ "$root/scripts/s3/smoke.sh" || { echo "The backup bucket failed the smoke test (check backup_* values in Vault)." >&2; exit 1; }

  step "2/5 bucket rules (abort stale multipart uploads, expire tmp/)"
  s3 "" "$root/scripts/s3/apply-bucket-config.sh"
fi
step "3/5 provision the VM"
"$here/provision.sh" --env "$env_name" --host "$vm" "${prov[@]}"
step "4/5 rehearsal (no downtime)"
"$here/migrate.sh" --env "$env_name" --vm "$vm" "${pass[@]}" rehearse
if (( rehearse_only || dry )); then exit 0; fi
step "5/5 cutover (maintenance window)"
"$here/migrate.sh" --env "$env_name" --vm "$vm" "${pass[@]}" cutover
