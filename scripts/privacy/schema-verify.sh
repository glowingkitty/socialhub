#!/usr/bin/env bash
# Runs ON the production VM, piped in by production-deploy.sh through its own deploy session
# (Marco, 23 Dec 2026: "let the production deploy itself compare the schema locally with the
# expected fingerprint from the release and refuse on a difference, with no new access, user or
# key"). Prints only "match" or "differs"; no table or column name leaves the server.
# $1: the release's expected fingerprint; stdin: scripts/privacy/schema-query.sql.
set -euo pipefail
expected="$1"
container="$(docker ps -q -f name=socialhub-postgres)"
live="$(docker exec -i "$container" psql -U socialhub -d socialhub -qAt | sha256sum | cut -d' ' -f1)"
if [[ "$live" == "$expected" ]]; then echo match; else echo differs; exit 1; fi
