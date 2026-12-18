#!/usr/bin/env bash
# Nightly encrypted Postgres backup to a SEPARATE Object Storage bucket (own project/keys, ideally
# another location). The dump is encrypted with age on the VM using only the PUBLIC key, so a
# compromised VM cannot read old backups; the private key lives in Vault (socialhub/backup-identity).
#
#   socialhub-backup            (systemd timer, 02:30 UTC)
# Test/CI hooks: PG_DUMP_CMD overrides the dump command; BACKUP_ENV_FILE the env file.
set -euo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
[[ -f "$here/lib/backup-common.sh" ]] && . "$here/lib/backup-common.sh" || . /usr/local/lib/socialhub/backup-common.sh
env_file="${BACKUP_ENV_FILE:-/etc/socialhub/stack.env}"
if [[ -f "$env_file" ]]; then set -a; . "$env_file"; set +a; fi
backup_remote
backup_need BACKUP_AGE_RECIPIENT
retention_days="${BACKUP_RETENTION_DAYS:-14}"
(( retention_days >= 1 )) || { echo "BACKUP_RETENTION_DAYS must be at least 1" >&2; exit 2; }
pg_dump_cmd="${PG_DUMP_CMD:-socialhub-compose exec -T postgres pg_dump -U socialhub -Fc --no-owner socialhub}"

stamp="$(date -u +%Y%m%dT%H%M%SZ)"
name="socialhub-$stamp.dump.age"
tmp="$(mktemp -d)"; trap 'rm -rf -- "$tmp"' EXIT
echo "backup: dumping to $(backup_prefix)$name"
# dump | encrypt | upload, hashing the ciphertext on the way (the hash is stored beside it)
# shellcheck disable=SC2086
{ $pg_dump_cmd | age -r "$BACKUP_AGE_RECIPIENT" | tee >(sha256sum | cut -d' ' -f1 > "$tmp/sha") | rclone rcat "$(backup_prefix)$name"; }
sleep 1
size="$(rclone size --json "$(backup_prefix)$name" | jq -r .bytes)"
(( size > 1024 )) || { echo "backup: $name is only $size bytes: failing" >&2; rclone deletefile "$(backup_prefix)$name" || true; exit 1; }
cp "$tmp/sha" "$tmp/$name.sha256"
rclone copyto "$tmp/$name.sha256" "$(backup_prefix)$name.sha256"
echo "backup: ok $name $size bytes sha256=$(cat "$tmp/sha")"
# Retention: delete dumps (and their hashes) older than N days; the newest is never removed.
rclone delete --min-age "${retention_days}d" "$(backup_prefix)" --include 'socialhub-*.dump.age' --include 'socialhub-*.dump.age.sha256' || true
