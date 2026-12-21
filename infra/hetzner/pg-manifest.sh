#!/usr/bin/env bash
# Exact row count of every public table, sorted: "table count" per line. Compare two databases with
# diff. Needs a psql command that prints unaligned tuples only, e.g.
#   pg-manifest.sh --psql "psql postgres://u:p@host/socialhub -qAt"
#   pg-manifest.sh --psql "docker exec -i CONTAINER psql -U socialhub -d socialhub -qAt"
set -euo pipefail
[[ "${1:-}" == --psql && -n "${2:-}" ]] || { echo "usage: pg-manifest.sh --psql \"<psql command ending in -qAt>\"" >&2; exit 2; }
read -r -a psql <<<"$2"

# Keep the listing and counts in one transaction. A second SSH or docker exec -i would
# otherwise inherit the table loop's stdin and consume the remaining table names.
manifest="$("${psql[@]}" -X -f - <<'SQL'
\set ON_ERROR_STOP on
BEGIN ISOLATION LEVEL REPEATABLE READ READ ONLY;
SELECT format('SELECT %L || chr(32) || count(*) FROM %I.%I;', table_name, table_schema, table_name)
FROM information_schema.tables
WHERE table_schema = 'public' AND table_type = 'BASE TABLE'
ORDER BY table_name
\gexec
COMMIT;
SQL
)"
[[ -n "$manifest" ]] || { echo "No public base tables found for the row-count manifest" >&2; exit 1; }
printf '%s\n' "$manifest"
