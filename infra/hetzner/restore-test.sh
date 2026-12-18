#!/usr/bin/env bash
# Restore test: fetch the newest encrypted backup, verify its hash, decrypt, restore into a SCRATCH
# database and sanity-check it. Never touches the live database.
#
#   restore-test.sh --env production                    # on the dev host (Vault, Docker scratch Postgres)
#   restore-test.sh --identity-file KEY --target-url postgres://superuser@host:5432/postgres
#                   [--key socialhub-....dump.age] [--log FILE] [--expect-manifest FILE]
#   restore-test.sh --freshness-only                    # on the VM: newest backup exists, < 36 h old
# Prints one "RESTORE TEST ok|FAILED" line; --log appends it with a timestamp (the monthly record).
set -euo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
[[ -f "$here/lib/backup-common.sh" ]] && . "$here/lib/backup-common.sh" || . /usr/local/lib/socialhub/backup-common.sh

env_name="" identity_file="" target_url="" key="" log="" expect="" fresh_only=0
while [[ $# -gt 0 ]]; do
  case "$1" in
    --env) env_name="$2"; shift 2 ;;
    --identity-file) identity_file="$2"; shift 2 ;;
    --target-url) target_url="$2"; shift 2 ;;
    --key) key="$2"; shift 2 ;;
    --log) log="$2"; shift 2 ;;
    --expect-manifest) expect="$2"; shift 2 ;;
    --freshness-only) fresh_only=1; shift ;;
    -h|--help) sed -n '2,12p' "$0"; exit 0 ;;
    *) echo "unknown option $1" >&2; exit 2 ;;
  esac
done
tmp="$(mktemp -d)"; scratch_container=""; scratch_db=""
cleanup() {
  [[ -n "$scratch_container" ]] && docker rm -f "$scratch_container" >/dev/null 2>&1 || true
  [[ -n "$scratch_db" && -n "$target_url" ]] && psql "$target_url" -qc "DROP DATABASE IF EXISTS \"$scratch_db\"" >/dev/null 2>&1 || true
  rm -rf -- "$tmp"
}
trap cleanup EXIT
result() { # $1 ok|FAILED, rest message
  local line="RESTORE TEST $*"
  echo "$line"
  [[ -n "$log" ]] && { mkdir -p "$(dirname "$log")"; printf '%s %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$line" >> "$log"; }
  [[ "$1" == ok ]]
}
fail() { result FAILED "$*" || true; exit 1; }

if (( fresh_only )); then
  [[ -f /etc/socialhub/stack.env ]] && { set -a; . /etc/socialhub/stack.env; set +a; }
  backup_remote || fail "backup settings missing"
  newest="$(backup_newest)"; [[ -n "$newest" ]] || fail "no backup in $(backup_prefix)"
  stamp="${newest#socialhub-}"; stamp="${stamp%.dump.age}"
  then_s="$(date -u -d "${stamp:0:4}-${stamp:4:2}-${stamp:6:2} ${stamp:9:2}:${stamp:11:2}:${stamp:13:2}" +%s)"
  age_h=$(( ($(date -u +%s) - then_s) / 3600 ))
  (( age_h < 36 )) || fail "newest backup $newest is ${age_h} h old"
  size="$(rclone size --json "$(backup_prefix)$newest" | jq -r .bytes)"; (( size > 1024 )) || fail "$newest is $size bytes"
  result ok "freshness $newest ${age_h}h $size bytes"; exit 0
fi

if [[ -n "$env_name" ]]; then
  # shellcheck source=lib/vault.sh
  . "$here/lib/vault.sh"
  data="$(vault_read "$env_name")" || fail "cannot read Vault socialhub/$env_name"
  eval "$(jq -r '@sh "BACKUP_S3_ENDPOINT=\(.backup_s3_endpoint) BACKUP_S3_REGION=\(.backup_s3_region) BACKUP_S3_ACCESS_KEY=\(.backup_s3_access_key) BACKUP_S3_SECRET_KEY=\(.backup_s3_secret_key) BACKUP_BUCKET=\(.backup_bucket) BACKUP_S3_ADDRESSING=\(.backup_s3_addressing // "path")"' <<<"$data")"
  export BACKUP_S3_ENDPOINT BACKUP_S3_REGION BACKUP_S3_ACCESS_KEY BACKUP_S3_SECRET_KEY BACKUP_BUCKET BACKUP_S3_ADDRESSING
  identity_file="$tmp/identity"; ( umask 077; vault_read backup-identity | jq -er .age_identity > "$identity_file" ) || fail "cannot read Vault socialhub/backup-identity (field age_identity)"
fi
[[ -n "$identity_file" && -r "$identity_file" ]] || fail "need --identity-file or --env"
backup_remote || fail "backup settings missing"
[[ -n "$key" ]] || key="$(backup_newest)"
[[ -n "$key" ]] || fail "no backup found in $(backup_prefix)"

rclone copyto "$(backup_prefix)$key" "$tmp/dump.age" || fail "download $key"
rclone copyto "$(backup_prefix)$key.sha256" "$tmp/sha" || fail "download hash for $key"
[[ "$(sha256sum "$tmp/dump.age" | cut -d' ' -f1)" == "$(tr -d '[:space:]' < "$tmp/sha")" ]] || fail "hash mismatch for $key (corrupt or tampered)"
age -d -i "$identity_file" -o "$tmp/dump" "$tmp/dump.age" || fail "decrypt $key"

scratch_db="restore_test_$(date -u +%Y%m%d%H%M%S)_$RANDOM"
if [[ -n "$target_url" ]]; then
  psql_run() { psql "$target_url" -qAt "$@"; }
  psql -qc "CREATE DATABASE \"$scratch_db\"" "$target_url" || fail "cannot create scratch database"
  db_url="$(sed -E "s#/[^/?]*(\\?|\$)#/$scratch_db\\1#" <<<"$target_url")"
  restore() { pg_restore --no-owner --exit-on-error -d "$db_url" "$tmp/dump"; }
  query() { psql "$db_url" -qAt "$@"; }
  psql_cmd="psql $db_url -qAt"
else
  scratch_container="socialhub-restore-test-$RANDOM"
  docker run -d --rm --name "$scratch_container" --tmpfs /var/lib/postgresql/data -e POSTGRES_PASSWORD=scratch -e POSTGRES_USER=socialhub postgres:16-alpine >/dev/null
  for _ in $(seq 1 60); do docker exec "$scratch_container" pg_isready -U socialhub >/dev/null 2>&1 && break; sleep 1; done
  docker exec "$scratch_container" createdb -U socialhub socialhub
  restore() { docker exec -i "$scratch_container" pg_restore -U socialhub --no-owner --exit-on-error -d socialhub < "$tmp/dump"; }
  query() { docker exec -i "$scratch_container" psql -U socialhub -d socialhub -qAt "$@"; }
  psql_cmd="docker exec -i $scratch_container psql -U socialhub -d socialhub -qAt"
fi
restore || fail "pg_restore of $key failed"
migrations="$(query -c 'SELECT count(*) FROM _sqlx_migrations' 2>/dev/null || echo 0)"
(( migrations > 0 )) || fail "restored database has no applied migrations"
tables="$(query -c "SELECT count(*) FROM information_schema.tables WHERE table_schema='public' AND table_type='BASE TABLE'")"
pgm="$here/pg-manifest.sh"; [[ -x "$pgm" ]] || pgm=/usr/local/lib/socialhub/pg-manifest.sh
"$pgm" --psql "$psql_cmd" > "$tmp/manifest" || fail "could not count rows"
if [[ -n "$expect" ]]; then
  diff -u "$expect" "$tmp/manifest" >/dev/null || fail "row counts differ from $expect"
fi
rows="$(awk '{n+=$2} END {print n+0}' "$tmp/manifest")"
result ok "$key migrations=$migrations tables=$tables rows=$rows"
