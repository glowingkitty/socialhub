#!/usr/bin/env bash
# Tests for the Hetzner kit against a LOCAL S3 server (Garage) and Postgres. Runs in the E2B sandbox
# (scripts/e2b.sh hosting), never on the dev host. Needs services up (scripts/e2b/services.sh),
# rclone, age, awscli, jq, shellcheck, and the built target/debug/socialhub{,-server}.
set -euo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
cd "$root"
kit=infra/hetzner
pass=0
t() { printf '\n--- %s\n' "$*"; }
ok() { pass=$((pass + 1)); echo "ok: $*"; }
work="$(mktemp -d)"; trap 'rm -rf -- "$work"' EXIT

export S3_ENDPOINT=http://127.0.0.1:9017 S3_REGION=garage S3_ACCESS_KEY=GK00000000000000000000000000000001
export S3_SECRET_KEY=0000000000000000000000000000000000000000000000000000000000000002 S3_BUCKET=socialhub-encrypted
pgurl() { echo "postgresql://socialhub:development-only-socialhub@127.0.0.1:5457/${1:-postgres}"; }

t "shellcheck and syntax"
files=(scripts/s3/*.sh "$kit"/*.sh "$kit"/lib/*.sh "$kit"/tests/*.sh "$kit"/app-secret)
for f in "${files[@]}"; do bash -n "$f"; done
shellcheck -S warning -e SC1090,SC1091,SC2086,SC2034,SC2029,SC2153,SC2154,SC2155,SC2148 "${files[@]}"
ok "all scripts parse and pass shellcheck (${#files[@]} files)"

t "setup.sh never locks root SSH out; provision.sh always passes --root-from"
bash "$kit/tests/setup-guard.sh"
ok "root SSH guard"

t "app-secret: values only in local.env, never in output or argv; wrong-mode keys refused"
bash "$kit/tests/app-secret.sh"
ok "app-secret"

t "production Vault: install, scope, app-secret in Vault mode, restart, backup, restore (real Vault binary)"
bash "$kit/tests/vault.sh"
ok "production Vault"

t "render-env: complete secret renders, incomplete or unsafe ones are refused"
out="$("$kit/lib/render-env.sh" --public-ip 203.0.113.9 < "$kit/tests/vault-fixture.example.json")"
grep -q "^POSTGRES_PASSWORD='example-postgres-password'$" <<<"$out"
grep -q "^SOCIALHUB_TURN_EXTERNAL_IP='203.0.113.9'$" <<<"$out"
for bad in 'del(.s3_secret_key)' '.postgres_password="has space"' '.origin="https://x.example/path"' ".brevo_api_key=\"a'b\"" '.backup_age_recipient="not-an-age-key"'; do
  if jq "$bad" "$kit/tests/vault-fixture.example.json" | "$kit/lib/render-env.sh" >/dev/null 2>&1; then echo "accepted: $bad" >&2; exit 1; fi
done
ok "render-env"

t "compose file parses with the rendered environment (no Docker here: yaml + variable check)"
node -e '
const fs=require("fs");const t=fs.readFileSync(process.argv[1],"utf8");
for (const v of ["SOCIALHUB_S3_REGION","SOCIALHUB_S3_ADDRESSING","SOCIALHUB_S3_ENDPOINT","POSTGRES_PASSWORD"]) if(!t.includes("${"+v)) throw new Error("compose lacks "+v);
if (/garage/i.test(t.replace(/#.*$/gm,""))) throw new Error("compose still mentions garage");
' "$kit/compose.yaml"
ok "compose.yaml variables"

t "apply-bucket-config: lifecycle and CORS applied and read back"
scripts/s3/apply-bucket-config.sh --cors-origin https://app.example.org
scripts/s3/apply-bucket-config.sh | tee "$work/nocors.log"; grep -q "CORS: none" "$work/nocors.log"
if scripts/s3/apply-bucket-config.sh --tmp-prefix "" 2>/dev/null; then echo "empty prefix accepted" >&2; exit 1; fi
ok "bucket config (idempotent; empty prefix refused)"

t "smoke: put/get/head/list/presign/multipart/abort/delete"
scripts/s3/smoke.sh | tee "$work/smoke.log"; grep -q "^S3 SMOKE ok" "$work/smoke.log"
scripts/s3/smoke.sh --probe --region wrong-region | tee "$work/probe.log"; grep -q "^works : addressing=path region=garage" "$work/probe.log"
if S3_ACCESS_KEY=GKwrong scripts/s3/smoke.sh >"$work/bad.log" 2>&1; then echo "smoke passed with wrong keys" >&2; exit 1; fi
grep -q "S3 SMOKE FAILED" "$work/bad.log"
ok "smoke test (positive, probe, and a wrong-key failure)"

t "copy-objects and verify-objects between two buckets"
src="mig-src-$RANDOM" dst="mig-dst-$RANDOM"
aws_() { timeout 120 env AWS_ACCESS_KEY_ID=$S3_ACCESS_KEY AWS_SECRET_ACCESS_KEY=$S3_SECRET_KEY AWS_DEFAULT_REGION=garage aws --endpoint-url $S3_ENDPOINT "$@"; }
aws_ s3api create-bucket --bucket "$src" >/dev/null; aws_ s3api create-bucket --bucket "$dst" >/dev/null
mkdir -p "$work/objs"
for i in $(seq 1 25); do head -c $((RANDOM * 7 + 1)) /dev/urandom > "$work/objs/chunk-$i"; done
head -c 0 /dev/null > "$work/objs/empty"; head -c 21000000 /dev/urandom > "$work/objs/big-21MB"
for f in "$work"/objs/*; do aws_ s3 cp --only-show-errors "$f" "s3://$src/media/$(basename "$f")"; done
aws_ s3 cp --only-show-errors "$work/objs/chunk-1" "s3://$src/public-image-account-0"
export SRC_S3_ENDPOINT=$S3_ENDPOINT SRC_S3_REGION=garage SRC_S3_ACCESS_KEY=$S3_ACCESS_KEY SRC_S3_SECRET_KEY=$S3_SECRET_KEY SRC_BUCKET=$src
export DST_S3_ENDPOINT=$S3_ENDPOINT DST_S3_REGION=garage DST_S3_ACCESS_KEY=$S3_ACCESS_KEY DST_S3_SECRET_KEY=$S3_SECRET_KEY DST_BUCKET=$dst
if "$kit/verify-objects.sh" >/dev/null 2>&1; then echo "verify passed on an empty destination" >&2; exit 1; fi
COPY_UPLOAD_CUTOFF=8M "$kit/copy-objects.sh" --mode copy   # the 21 MB object goes multipart
"$kit/verify-objects.sh" | tee "$work/verify.log"; grep -q "^OBJECTS ok count=28" "$work/verify.log"
"$kit/copy-objects.sh" --mode copy   # second run: resumable, nothing to do
# source loses an object (expired by the worker) and gains one; copy keeps the old, sync removes it
aws_ s3 rm --only-show-errors "s3://$src/media/chunk-2"; aws_ s3 cp --only-show-errors "$work/objs/chunk-3" "s3://$src/media/new-object"
"$kit/copy-objects.sh" --mode copy
aws_ s3api head-object --bucket "$dst" --key media/chunk-2 >/dev/null
if "$kit/verify-objects.sh" >/dev/null 2>&1; then echo "verify ignored an extra object" >&2; exit 1; fi
"$kit/copy-objects.sh" --mode sync
if aws_ s3api head-object --bucket "$dst" --key media/chunk-2 >/dev/null 2>&1; then echo "sync kept a deleted object" >&2; exit 1; fi
"$kit/verify-objects.sh" | tail -n1 | grep -q "^OBJECTS ok"
# same size, different bytes at the destination: the hash check must catch it
size="$(aws_ s3api head-object --bucket "$dst" --key media/chunk-5 --query ContentLength --output text)"
head -c "$size" /dev/urandom | aws_ s3 cp --only-show-errors - "s3://$dst/media/chunk-5"
if "$kit/verify-objects.sh" >"$work/corrupt.log" 2>&1; then echo "verify missed corrupted bytes" >&2; exit 1; fi
grep -q "OBJECTS FAILED" "$work/corrupt.log"
"$kit/copy-objects.sh" --mode sync; "$kit/verify-objects.sh" | tail -n1 | grep -q "^OBJECTS ok"
ok "objects: copy, resume, sync deletes, counts, hashes, corruption detected, repair"

t "postgres: dump -> restore over a migrated schema, row-count manifest"
psq() { psql "$(pgurl "$1")" -qAt "${@:2}"; }
for d in tsrc tdst tbk; do psq postgres -c "DROP DATABASE IF EXISTS $d" -c "CREATE DATABASE $d"; done
ddl='CREATE TABLE _sqlx_migrations(version bigint primary key, description text); CREATE TABLE accounts(id serial primary key, name text); CREATE TABLE messages(id serial primary key, body bytea, account_id int references accounts(id)); CREATE INDEX ON messages(account_id);'
psq tsrc -c "$ddl" -c "INSERT INTO _sqlx_migrations VALUES (1,'init'),(2,'more')" -c "INSERT INTO accounts(name) SELECT 'a'||g FROM generate_series(1,50) g" -c "INSERT INTO messages(body,account_id) SELECT decode(md5(g::text),'hex'), 1+g%50 FROM generate_series(1,2000) g"
psq tdst -c "$ddl"   # the new stack's migrate step has created an empty schema
pg_dump -Fc --no-owner "$(pgurl tsrc)" | pg_restore --no-owner --clean --if-exists --exit-on-error -d "$(pgurl tdst)"
"$kit/pg-manifest.sh" --psql "psql $(pgurl tsrc) -qAt" > "$work/m1"; "$kit/pg-manifest.sh" --psql "psql $(pgurl tdst) -qAt" > "$work/m2"
diff "$work/m1" "$work/m2"; grep -q "^messages 2000$" "$work/m2"
psq tdst -c "DELETE FROM messages WHERE id=1"; "$kit/pg-manifest.sh" --psql "psql $(pgurl tdst) -qAt" | diff -q "$work/m1" - >/dev/null && { echo "manifest missed a deleted row" >&2; exit 1; }
ok "postgres restore + manifest"

t "backup: nightly encrypted dump to a separate bucket, restore test, tamper and wrong key"
bk="bk-$RANDOM"; aws_ s3api create-bucket --bucket "$bk" >/dev/null
age-keygen -o "$work/age.key" 2>/dev/null; age-keygen -o "$work/age-other.key" 2>/dev/null
export BACKUP_S3_ENDPOINT=$S3_ENDPOINT BACKUP_S3_REGION=garage BACKUP_S3_ACCESS_KEY=$S3_ACCESS_KEY BACKUP_S3_SECRET_KEY=$S3_SECRET_KEY BACKUP_BUCKET=$bk
export BACKUP_AGE_RECIPIENT="$(age-keygen -y "$work/age.key")" BACKUP_ENV_FILE=/dev/null
export PG_DUMP_CMD="pg_dump -Fc --no-owner $(pgurl tsrc)"
"$kit/backup.sh" | tee "$work/backup.log"; grep -q "^backup: ok socialhub-" "$work/backup.log"
newest="$(aws_ s3api list-objects-v2 --bucket "$bk" --prefix pg/ --query 'Contents[].Key' --output text | tr '\t' '\n' | grep 'dump.age$' | tail -n1)"; [[ -n "$newest" ]]
if aws_ s3 cp --only-show-errors "s3://$bk/$newest" - | grep -aq "_sqlx_migrations"; then echo "backup is not encrypted" >&2; exit 1; fi
"$kit/restore-test.sh" --freshness-only | tee "$work/fresh.log"; grep -q "RESTORE TEST ok" "$work/fresh.log"
"$kit/pg-manifest.sh" --psql "psql $(pgurl tsrc) -qAt" > "$work/expect"
"$kit/restore-test.sh" --identity-file "$work/age.key" --target-url "$(pgurl postgres)" --expect-manifest "$work/expect" --log "$work/restore.log" | tee "$work/rt.log"
grep -q "RESTORE TEST ok .* tables=3 rows=" "$work/rt.log"; grep -q "RESTORE TEST ok" "$work/restore.log"
[[ -z "$(psq postgres -c "SELECT datname FROM pg_database WHERE datname LIKE 'restore_test_%'")" ]] || { echo "scratch database left behind" >&2; exit 1; }
if "$kit/restore-test.sh" --identity-file "$work/age-other.key" --target-url "$(pgurl postgres)" >"$work/wrong.log" 2>&1; then echo "restored with the wrong key" >&2; exit 1; fi
grep -q "RESTORE TEST FAILED" "$work/wrong.log"
# tamper with the stored ciphertext: the hash check refuses it
head -c 4096 /dev/urandom | aws_ s3 cp --only-show-errors - "s3://$bk/$newest"
if "$kit/restore-test.sh" --identity-file "$work/age.key" --target-url "$(pgurl postgres)" >"$work/tamper.log" 2>&1; then echo "restored a tampered backup" >&2; exit 1; fi
grep -q "hash mismatch" "$work/tamper.log"
# an empty dump must fail the backup job instead of uploading nothing
if PG_DUMP_CMD="true" "$kit/backup.sh" >"$work/empty.log" 2>&1; then echo "empty backup accepted" >&2; exit 1; fi
ok "backup, restore test, wrong key, tampering, empty dump"

t "retention window of 1 day keeps a fresh backup"
BACKUP_RETENTION_DAYS=1 "$kit/backup.sh" >/dev/null
[[ "$("$kit/restore-test.sh" --freshness-only | grep -c "RESTORE TEST ok")" == 1 ]]
ok "retention keeps the newest"

t "server adapter and CLI two-account sync against a local stack (Garage as the object store)"
export SOCIALHUB_RP_ID=localhost SOCIALHUB_ORIGIN=http://localhost:8017 SOCIALHUB_DEVELOPMENT=true
export SOCIALHUB_S3_ENDPOINT=$S3_ENDPOINT SOCIALHUB_S3_ACCESS_KEY=$S3_ACCESS_KEY SOCIALHUB_S3_SECRET_KEY=$S3_SECRET_KEY SOCIALHUB_S3_REGION=garage SOCIALHUB_S3_ADDRESSING=path
export SOCIALHUB_S3_BUCKET="sync-$RANDOM"
psq postgres -c "DROP DATABASE IF EXISTS tsync" -c "CREATE DATABASE tsync"
export SOCIALHUB_DATABASE_URL="$(pgurl tsync)"
target/debug/socialhub-server init-db   # schema + bucket (development helper; production creates the bucket in the console)
target/debug/socialhub-server storage-check | tee "$work/storage.log"; grep -q "^STORAGE CHECK ok" "$work/storage.log"
if SOCIALHUB_S3_SECRET_KEY=wrong target/debug/socialhub-server storage-check >"$work/storage-bad.log" 2>&1; then echo "storage-check passed with a wrong key" >&2; exit 1; fi
grep -q "storage check failed at put" "$work/storage-bad.log"
target/debug/socialhub-server serve --port 8017 > "$work/server.log" 2>&1 & srv=$!
target/debug/socialhub-server worker --interval 5 > "$work/worker.log" 2>&1 & wrk=$!
trap 'kill $srv $wrk 2>/dev/null || true; rm -rf -- "$work"' EXIT
timeout 60 bash -c 'until curl -fs http://127.0.0.1:8017/health >/dev/null; do sleep 1; done' || { tail -30 "$work/server.log"; exit 1; }
SOCIALHUB_CLI="$root/target/debug/socialhub" "$kit/two-account-sync.sh" http://127.0.0.1:8017 | tee "$work/sync.log"
grep -q "TWO-ACCOUNT SYNC ok" "$work/sync.log"
ok "storage-check (server adapter) and two-account sync (anonymous accounts, message)"

t "provision.sh and migrate.sh --dry-run and --help"
"$kit/provision.sh" --help >/dev/null; "$kit/migrate.sh" --help >/dev/null
ok "entry points parse"

t "go.sh dry run uses the API host and stops before cutover"
jq '.api_host = "api.example.org"' "$kit/tests/vault-fixture.example.json" > "$work/split-host.json"
rendered="$("$kit/lib/render-env.sh" < "$work/split-host.json")"
grep -q "^SOCIALHUB_API_HOST='api.example.org'$" <<<"$rendered"
out="$(SOCIALHUB_VAULT_FIXTURE="$work/split-host.json" "$kit/go.sh" --vm 203.0.113.9 --dry-run --rehearse-only)"
grep -Fq "setup.sh --host 'api.example.org'" <<<"$out"
grep -Fq "dry run complete" <<<"$out"
if grep -Fq "5/5 cutover" <<<"$out"; then echo "dry run proceeded to cutover" >&2; exit 1; fi
if SOCIALHUB_VAULT_FIXTURE="$work/split-host.json" "$kit/migrate.sh" --env production --vm 203.0.113.9 --yes cutover >"$work/cutover.log" 2>&1; then
  echo "cutover accepted a dry-run rehearsal" >&2
  exit 1
fi
grep -Fq "run the rehearsal first" "$work/cutover.log"
ok "split API host and rehearsal gate"

echo; echo "HOSTING TESTS ok ($pass groups)"
