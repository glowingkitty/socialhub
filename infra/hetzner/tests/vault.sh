#!/usr/bin/env bash
# Production Vault lifecycle on a real Vault binary (E2B; no Docker, no dev host): fresh install,
# render, token scope and renewal, restart (sealed -> app files untouched -> unseal), backup,
# restore on a "new server" with the recovery key, a wrong recovery key, rollback and token reissue.
# Synthetic values only. Last line: "VAULT TESTS ok" or a failure.
set -euo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"; kit="$here/.."
version=${VAULT_VERSION:-1.19.5}
work=$(mktemp -d); pids=()
cleanup() { for p in "${pids[@]}"; do kill "$p" 2>/dev/null || true; done; rm -rf -- "$work"; }
trap cleanup EXIT
fail() { echo "VAULT TESTS FAILED: $*" >&2; exit 1; }
ok() { echo "ok: $*"; }
# says PATTERN CMD...: CMD succeeds and its output matches (no grep -q on a pipe: SIGPIPE + pipefail)
says() { local p=$1 o; shift; o=$("$@") || return 1; grep -q -- "$p" <<<"$o"; }

if ! command -v vault >/dev/null; then
  arch=$(uname -m); arch=${arch/x86_64/amd64}; arch=${arch/aarch64/arm64}
  curl -fsSL -o "$work/vault.zip" "https://releases.hashicorp.com/vault/$version/vault_${version}_linux_${arch}.zip"
  (cd "$work" && unzip -q vault.zip vault) && export PATH="$work:$PATH"
fi
vault version

start() { # start NAME PORT
  local d="$work/$1"; mkdir -p "$d/data"
  cat > "$d/vault.hcl" <<HCL
storage "raft" { path = "$d/data" node_id = "$1" }
listener "tcp" { address = "127.0.0.1:$2" tls_disable = true }
api_addr = "http://127.0.0.1:$2"
cluster_addr = "http://127.0.0.1:$(( $2 + 1 ))"
disable_mlock = true
ui = false
HCL
  vault server -config="$d/vault.hcl" > "$d/log" 2>&1 & pids+=($!); eval "pid_$1=$!"
  for _ in $(seq 1 50); do curl -s -o /dev/null "http://127.0.0.1:$2/v1/sys/health" && return; sleep 0.2; done
  cat "$d/log"; fail "vault $1 did not start"
}
use() { # use NAME PORT: point socialhub-vault at that instance and its own "server" directories
  export SOCIALHUB_VAULT_LOCAL=1 VAULT_ADDR="http://127.0.0.1:$2"
  export SOCIALHUB_VAULT_DIR="$work/$1/etc/vault" SOCIALHUB_ETC="$work/$1/etc"
  export SOCIALHUB_RENDER_ENV="$kit/lib/render-env.sh" SOCIALHUB_VAULT_TTY=/dev/null
  mkdir -p "$SOCIALHUB_ETC"
}
sv() { "$kit/socialhub-vault" "$@"; }
tok() { cat "$SOCIALHUB_VAULT_DIR/service.token"; }

echo "--- fresh install"
start a 8299; use a 8299
says "initial root token revoked" sv init || fail "init"
[[ $(stat -c %a "$SOCIALHUB_VAULT_DIR/unseal.key") == 400 && $(stat -c %a "$SOCIALHUB_VAULT_DIR/service.token") == 600 ]] || fail "key file modes"
says "initialized=true sealed=false" sv status || fail "status after init"
says "already initialized" sv init || fail "second init must be a no-op"
ok "init: unsealed, kv enabled, service token, root revoked, re-run harmless"

echo "--- secrets in, env files out"
jq '. + {api_host: "api.example.org"}' "$here/vault-fixture.example.json" | sv put socialhub/production
printf 'rk_live_synthetic0000' | sv set-field socialhub/app SOCIALHUB_STRIPE_SECRET_KEY
printf '%s' 'AGE-SECRET-KEY-1SYNTHETICSYNTHETIC' | sv set-field socialhub/backup-identity age_identity
echo 203.0.113.10 > "$SOCIALHUB_ETC/public-ip"
[[ $(sv render) == changed ]] || fail "first render"
grep -q "^SOCIALHUB_TURN_EXTERNAL_IP='203.0.113.10'$" "$SOCIALHUB_ETC/stack.env" || fail "stack.env content"
grep -q "^SOCIALHUB_STRIPE_SECRET_KEY='rk_live_synthetic0000'$" "$SOCIALHUB_ETC/local.env" || fail "local.env content"
[[ $(stat -c %a "$SOCIALHUB_ETC/stack.env") == 600 && $(stat -c %a "$SOCIALHUB_ETC/local.env") == 600 ]] || fail "env file modes"
[[ $(sv render) == unchanged ]] || fail "second render must be unchanged"
ok "render: stack.env and local.env written (600), unchanged on re-run"

printf "SOCIALHUB_STRIPE_PUBLISHABLE_KEY='pk_live_synthetic'\nSOCIALHUB_STRIPE_LIVE_ENABLED='false'\n" > "$work/local.env.old"
says "imported 2 value" sv import-env "$work/local.env.old" || fail "import-env"
[[ $(sv get socialhub/app | jq -r '[.SOCIALHUB_STRIPE_PUBLISHABLE_KEY, .SOCIALHUB_STRIPE_SECRET_KEY] | join(" ")') == "pk_live_synthetic rk_live_synthetic0000" ]] || fail "import-env merge"
sv render >/dev/null; grep -q "^SOCIALHUB_STRIPE_LIVE_ENABLED='false'$" "$SOCIALHUB_ETC/local.env" || fail "imported value rendered"
ok "import-env: existing app-secret values merge into Vault and render back"

echo "--- service token scope"
t=$(tok)
VAULT_TOKEN=$t vault kv get -mount=kv socialhub/production >/dev/null || fail "service token cannot read production"
! VAULT_TOKEN=$t vault kv put -mount=kv socialhub/other x=1 >/dev/null 2>&1 || fail "service token wrote another path"
! VAULT_TOKEN=$t vault kv metadata delete -mount=kv socialhub/app >/dev/null 2>&1 || fail "service token deleted metadata"
! VAULT_TOKEN=$t vault policy write evil - <<<'path "*" { capabilities = ["sudo"] }' >/dev/null 2>&1 || fail "service token wrote a policy"
! VAULT_TOKEN=$t vault token create >/dev/null 2>&1 || fail "service token created a token"
VAULT_TOKEN=$t vault token lookup -format=json | jq -e '.data.policies == ["socialhub-vm"] and .data.period == 604800 and .data.orphan' >/dev/null || fail "token shape"
unset t
says "valid for 168 h" sv renew || fail "renew"
ok "token: read/write only its paths, no policy or token admin, periodic 168 h, renews to 168 h"

echo "--- rollback"
v=$(sv version socialhub/app)
printf 'rk_live_other000000000' | sv set-field socialhub/app SOCIALHUB_STRIPE_SECRET_KEY
sv rollback socialhub/app "$v"
[[ $(sv get socialhub/app | jq -r .SOCIALHUB_STRIPE_SECRET_KEY) == rk_live_synthetic0000 ]] || fail "rollback"
sv drop-field socialhub/app SOCIALHUB_STRIPE_SECRET_KEY; sv render >/dev/null
! grep -q STRIPE_SECRET_KEY "$SOCIALHUB_ETC/local.env" || fail "drop-field"
sv rollback socialhub/app "$v"; sv render >/dev/null
ok "app values: set, rollback to an earlier version, drop"

echo "--- app-secret writes to this server's Vault"
mkdir -p "$work/bin"
cat > "$work/bin/curl" <<'STUB'
#!/usr/bin/env bash
config=""; [[ " $* " == *" -K - "* ]] && config=$(cat)
case "$*" in
  *api/health*) [[ -e $HEALTH_DOWN ]] && exit 7; exit 0 ;;
  *api/billing/plans*) echo '{"available": false}'; exit 0 ;;
esac
if grep -q 'Bearer rk_live_GOODVALUE' <<<"$config"; then printf 200; else printf 401; fi
STUB
printf '#!/usr/bin/env bash\n' > "$work/bin/socialhub-compose"
chmod +x "$work/bin/"*
as() { # as VALUE ARGS...: app-secret in Vault mode with VALUE typed twice
  local value=$1; shift; printf '%s\n%s\n' "$value" "$value" > "$work/tty"
  PATH="$work/bin:$PATH" APP_SECRET_TEST=1 APP_SECRET_TTY="$work/tty" HEALTH_DOWN="$work/down" \
    APP_SECRET_STACK_ENV="$SOCIALHUB_ETC/stack.env" APP_SECRET_LOCAL_ENV="$SOCIALHUB_ETC/local.env" \
    APP_SECRET_COMPOSE_FILE="$kit/compose.yaml" APP_SECRET_VAULT="$kit/socialhub-vault" \
    APP_SECRET_VAULT_TOKEN="$SOCIALHUB_VAULT_DIR/service.token" "$kit/app-secret" "$@" > "$work/out" 2>&1
}
as rk_live_GOODVALUE set SOCIALHUB_STRIPE_SECRET_KEY || { cat "$work/out"; fail "app-secret set in Vault mode"; }
[[ $(sv get socialhub/app | jq -r .SOCIALHUB_STRIPE_SECRET_KEY) == rk_live_GOODVALUE ]] || fail "value not in Vault"
grep -qx "SOCIALHUB_STRIPE_SECRET_KEY='rk_live_GOODVALUE'" "$SOCIALHUB_ETC/local.env" || fail "value not rendered"
! grep -q rk_live_GOODVALUE "$work/out" || fail "value printed"
touch "$work/down"
! as whsec_synthetic set SOCIALHUB_STRIPE_WEBHOOK_SECRET || fail "unhealthy change must fail"
rm -f "$work/down"
[[ $(sv get socialhub/app | jq -r '.SOCIALHUB_STRIPE_WEBHOOK_SECRET // "none"') == none ]] || fail "failed change not rolled back in Vault"
! grep -q WEBHOOK "$SOCIALHUB_ETC/local.env" || fail "failed change not rolled back in local.env"
as x unset SOCIALHUB_STRIPE_SECRET_KEY || fail "unset"
[[ $(sv get socialhub/app | jq -r '.SOCIALHUB_STRIPE_SECRET_KEY // "none"') == none ]] || fail "unset in Vault"
as x list && grep -q "Vault on this server" "$work/out" || fail "list"
printf rk_live_synthetic0000 | sv set-field socialhub/app SOCIALHUB_STRIPE_SECRET_KEY; sv render >/dev/null
ok "app-secret: set/unset go into this server's Vault and back to local.env; a failed health check rolls Vault back"

echo "--- restart: sealed Vault leaves the app files alone, then unseals"
cp "$SOCIALHUB_ETC/stack.env" "$work/stack.before"
kill "$pid_a"; wait "$pid_a" 2>/dev/null || true
start a 8299
says "sealed=true" sv status || fail "should be sealed after restart"
! sv render >/dev/null 2>&1 || fail "render must fail while sealed"
cmp -s "$SOCIALHUB_ETC/stack.env" "$work/stack.before" || fail "a sealed Vault changed stack.env"
says unsealed sv unseal || fail "unseal"
[[ $(sv render) == unchanged ]] || fail "render after unseal"
sv renew >/dev/null || fail "service token after restart"
ok "restart: sealed -> env files untouched -> auto-unseal from the key file -> same settings"

echo "--- Vault down entirely"
kill "$pid_a"; wait "$pid_a" 2>/dev/null || true
! timeout 10 env SOCIALHUB_VAULT_LOCAL=1 bash -c '"$0" render' "$kit/socialhub-vault" >/dev/null 2>&1 || fail "render must fail with Vault down"
cmp -s "$SOCIALHUB_ETC/stack.env" "$work/stack.before" || fail "Vault down changed stack.env"
start a 8299; sv unseal >/dev/null
ok "Vault down: render refuses, env files untouched"

echo "--- backup"
export SOCIALHUB_VAULT_BACKUP_DIR="$work/backups"
says "vault backup: ok" sv backup || fail "backup"
snap=$(ls "$SOCIALHUB_VAULT_BACKUP_DIR"/vault-*.snap); (cd "$SOCIALHUB_VAULT_BACKUP_DIR" && sha256sum "$snap" | cut -d' ' -f1 | cmp -s - "$snap.sha256") || fail "backup sha"
! grep -aq rk_live_synthetic0000 "$snap" || fail "snapshot holds a value in clear"
cp "$work/a/etc/vault/unseal.key" "$work/recovery.key"
ok "backup: raft snapshot with sha256, no value in clear"

echo "--- lost server: restore on a new one with the recovery key"
start b 8399; use b 8399
export SOCIALHUB_VAULT_RECOVERY_KEY_FILE="$work/recovery.key"; says restored sv restore "$snap" || fail "restore"; unset SOCIALHUB_VAULT_RECOVERY_KEY_FILE
[[ $(sv get socialhub/app | jq -r .SOCIALHUB_STRIPE_SECRET_KEY) == rk_live_synthetic0000 ]] || fail "restored app value"
[[ $(sv get socialhub/backup-identity | jq -r .age_identity) == AGE-SECRET-KEY-1SYNTHETICSYNTHETIC ]] || fail "restored identity"
echo 203.0.113.10 > "$SOCIALHUB_ETC/public-ip"
[[ $(sv render) == changed ]] || fail "render on the new server"
cmp -s "$SOCIALHUB_ETC/stack.env" "$work/a/etc/stack.env" || fail "restored stack.env differs"
cmp -s "$SOCIALHUB_ETC/local.env" "$work/a/etc/local.env" || fail "restored local.env differs"
kill "$pid_b"; wait "$pid_b" 2>/dev/null || true; start b 8399
sv unseal >/dev/null && sv renew >/dev/null || fail "restored server after restart"
ok "restore: same secrets and env files on a new server; it unseals itself after a restart"

echo "--- wrong recovery key"
start c 8499; use c 8499
printf 'd3JvbmcgcmVjb3Zlcnkga2V5IGZvciB0ZXN0aW5nIG9ubHkh' > "$work/wrong.key"
! SOCIALHUB_VAULT_RECOVERY_KEY_FILE="$work/wrong.key" sv restore "$snap" >/dev/null 2>&1 || fail "a wrong key restored"
ok "a wrong recovery key opens nothing"

echo "--- reissue the service token through a temporary root"
use a 8299; old=$(tok)
says reissued sv issue-token || fail "issue-token"
[[ $(tok) != "$old" ]] || fail "token not replaced"; unset old
sv renew >/dev/null || fail "new token"
ok "issue-token: temporary root from the unseal key, revoked and checked invalid"

grep -nE '46\.62\.139\.27|dev-host|superdev' "$kit/socialhub-vault" && fail "socialhub-vault refers to the dev host"
echo "VAULT TESTS ok"
