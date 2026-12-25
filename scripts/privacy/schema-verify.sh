#!/usr/bin/env bash
# Runs ON the production VM, piped in by production-deploy.sh through its own deploy session
# (Marco, 23 Dec 2026: compare locally during the deploy, refuse on a difference, no new access,
# user or key). Every table and column of the migrated database must be in the release's
# allowlist. Prints only "match" or "differs"; no table or column name leaves the server.
# $1: the release's allowed `table.column` lines, base64; stdin: scripts/privacy/schema-query.sql.
set -euo pipefail
expected="$(mktemp)"; live="$(mktemp)"
trap 'rm -f "$expected" "$live"' EXIT
base64 -d <<<"$1" | LC_ALL=C sort -u > "$expected"
container="$(docker ps -q -f name=socialhub-postgres)"
docker exec -i "$container" psql -U socialhub -d socialhub -qAt | LC_ALL=C sort -u > "$live"
if [[ -z "$(LC_ALL=C comm -13 "$expected" "$live")" ]]; then echo match; else echo differs; exit 1; fi
