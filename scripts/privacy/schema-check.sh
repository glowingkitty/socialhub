#!/usr/bin/env bash
# PA-19/PA-22: build an empty database from every migration and require its tables and columns to
# match privacy/allowlist.json exactly. Runs in the Tier 1 web lane (scripts/e2b/suite.sh), so an
# unlisted table or column blocks the merge to dev. Needs the E2B Postgres (scripts/e2b/services.sh).
set -euo pipefail
root="$(cd "$(dirname "$0")/../.." && pwd)"
port="${SOCIALHUB_SCHEMA_PG_PORT:-5457}"
db="privacy_schema_$$"
pg() { sudo -u postgres env PGOPTIONS="-c client_min_messages=warning" psql -p "$port" -v ON_ERROR_STOP=1 -qAt "$@"; }
pg -c "CREATE DATABASE $db OWNER socialhub"
trap 'pg -c "DROP DATABASE IF EXISTS $db" >/dev/null 2>&1 || true' EXIT
for file in "$root"/crates/socialhub-server/migrations/*.sql; do
  pg -d "$db" -1 -f "$file" >/dev/null
done
actual="$(mktemp)"; expected="$(mktemp)"
pg -d "$db" -f "$root/scripts/privacy/schema-query.sql" > "$actual"
node "$root/scripts/privacy/schema-list.mjs" > "$expected"
if ! diff -u "$expected" "$actual" > "$actual.diff"; then
  echo "privacy schema: the migrations build tables or columns the allowlist doesn't list (+), or the allowlist lists ones they don't (-):"
  grep -E '^[+-][^+-]' "$actual.diff" || true
  echo "→ add a reviewed entry to privacy/allowlist.json and ask Marco to approve it (scripts/privacy/README.md)"
  exit 1
fi
echo "privacy schema: $(wc -l < "$actual") columns match the allowlist ($(node "$root/scripts/privacy/schema-list.mjs" --fingerprint | cut -c1-12))"
