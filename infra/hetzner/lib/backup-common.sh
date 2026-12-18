# Shared by backup.sh and restore-test.sh (source it). Configures rclone's remote "bk" (the backup
# Object Storage bucket) from BACKUP_* variables, without any config file on disk.
backup_need() { local v; for v in "$@"; do [[ -n "${!v:-}" ]] || { echo "missing $v" >&2; return 1; }; done; }
backup_remote() {
  export RCLONE_CONFIG="${RCLONE_CONFIG:-/dev/null}"
  backup_need BACKUP_S3_ENDPOINT BACKUP_S3_ACCESS_KEY BACKUP_S3_SECRET_KEY BACKUP_BUCKET || return 1
  export RCLONE_CONFIG_BK_TYPE=s3 RCLONE_CONFIG_BK_PROVIDER=Other
  export RCLONE_CONFIG_BK_ENDPOINT="$BACKUP_S3_ENDPOINT" RCLONE_CONFIG_BK_REGION="${BACKUP_S3_REGION:-}"
  export RCLONE_CONFIG_BK_ACCESS_KEY_ID="$BACKUP_S3_ACCESS_KEY" RCLONE_CONFIG_BK_SECRET_ACCESS_KEY="$BACKUP_S3_SECRET_KEY"
  export RCLONE_CONFIG_BK_FORCE_PATH_STYLE="$([[ "${BACKUP_S3_ADDRESSING:-path}" == virtual ]] && echo false || echo true)"
  # The bucket is created in the console; the keys need not be allowed to create buckets.
  export RCLONE_CONFIG_BK_NO_CHECK_BUCKET=true
  # Unattended: a flaky night must retry, not fail.
  export RCLONE_RETRIES=5 RCLONE_LOW_LEVEL_RETRIES=10 RCLONE_CONTIMEOUT=30s
}
backup_prefix() { printf 'bk:%s/pg/' "$BACKUP_BUCKET"; }
# newest backup object name (lexicographic = chronological because of the UTC stamp)
backup_newest() { rclone lsf --files-only "$(backup_prefix)" 2>/dev/null | grep -E '^socialhub-[0-9]{8}T[0-9]{6}Z\.dump\.age$' | sort | tail -n1; }
