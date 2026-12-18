#!/usr/bin/env bash
# Exact row count of every public table, sorted: "table count" per line. Compare two databases with
# diff. Needs a psql command that prints unaligned tuples only, e.g.
#   pg-manifest.sh --psql "psql postgres://u:p@host/socialhub -qAt"
#   pg-manifest.sh --psql "docker exec -i CONTAINER psql -U socialhub -d socialhub -qAt"
set -euo pipefail
[[ "${1:-}" == --psql && -n "${2:-}" ]] || { echo "usage: pg-manifest.sh --psql \"<psql command ending in -qAt>\"" >&2; exit 2; }
read -r -a psql <<<"$2"
while IFS= read -r table; do
  [[ -n "$table" ]] || continue
  printf '%s %s\n' "$table" "$("${psql[@]}" -c "SELECT count(*) FROM \"$table\"")"
done < <("${psql[@]}" -c "SELECT table_name FROM information_schema.tables WHERE table_schema='public' AND table_type='BASE TABLE' ORDER BY 1")
