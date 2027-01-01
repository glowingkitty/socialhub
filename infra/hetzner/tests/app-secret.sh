#!/usr/bin/env bash
# app-secret without a VM: stubbed socialhub-compose, curl and a fake terminal. Proves that a value
# lands only in local.env (mode 600), never in output, argv (the stubs record every argv) or the
# Vault-rendered stack.env, and that test keys, full secret keys and the switch are refused.
set -euo pipefail
kit="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
work="$(mktemp -d)"; trap 'rm -rf -- "$work"' EXIT
mkdir -p "$work/bin"
cat > "$work/bin/curl" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "curl $*" >> "$STUB_LOG"
config=""; [[ " $* " == *" -K - "* ]] && config=$(cat)
printf '%s\n' "$config" >> "$STUB_CONFIGS"
case "$*" in
  *api/health*) exit 0 ;;
  *api/billing/plans*) echo '{"available": false}'; exit 0 ;;
esac
# The Stripe key check: 200 for the good key, 401 otherwise.
if grep -q 'Bearer rk_live_GOODVALUE' <<<"$config"; then printf 200; else printf 401; fi
STUB
cat > "$work/bin/socialhub-compose" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "compose $*" >> "$STUB_LOG"
STUB
chmod +x "$work/bin/"*
export PATH="$work/bin:$PATH" STUB_LOG="$work/argv.log" STUB_CONFIGS="$work/configs.log" APP_SECRET_TEST=1
export APP_SECRET_STACK_ENV="$work/stack.env" APP_SECRET_LOCAL_ENV="$work/local.env" APP_SECRET_COMPOSE_FILE="$kit/compose.yaml"
printf "SOCIALHUB_RP_ID='example.org'\nSOCIALHUB_BREVO_API_KEY='brevo-x'\n" > "$work/stack.env"
cp "$work/stack.env" "$work/stack.before"
run() { # run VALUE ARGS...: answer both prompts with VALUE, capture all output
  local value=$1; shift
  printf '%s\n%s\n' "$value" "$value" > "$work/tty"
  APP_SECRET_TTY="$work/tty" "$kit/app-secret" "$@" > "$work/out" 2>&1
}
fail() { echo "FAIL: $*" >&2; cat "$work/out" >&2; exit 1; }

run rk_live_GOODVALUE set SOCIALHUB_STRIPE_SECRET_KEY || fail "good restricted key refused"
grep -qx "SOCIALHUB_STRIPE_SECRET_KEY='rk_live_GOODVALUE'" "$work/local.env" || fail "not stored in local.env"
[[ $(stat -c %a "$work/local.env") == 600 ]] || fail "local.env is not mode 600"
cmp -s "$work/stack.env" "$work/stack.before" || fail "stack.env changed"
for f in "$work/out" "$work/argv.log"; do ! grep -q GOODVALUE "$f" || fail "value leaked into $(basename "$f")"; done
grep -q 'Bearer rk_live_GOODVALUE' "$work/configs.log" || fail "key check did not use curl's stdin config"
grep -q 'compose up -d server worker' "$work/argv.log" || fail "no restart"

for bad in sk_live_FULLVALUE rk_test_TESTVALUE sk_test_TESTVALUE rk_live_WRONGVALUE "rk_live_x'y"; do
  cp "$work/local.env" "$work/local.before"
  if run "$bad" set SOCIALHUB_STRIPE_SECRET_KEY; then fail "accepted $bad"; fi
  cmp -s "$work/local.env" "$work/local.before" || fail "$bad changed local.env"
  ! grep -q "${bad#*_*_}" "$work/out" "$work/argv.log" || fail "$bad leaked"
done
if run x set SOCIALHUB_STRIPE_LIVE_ENABLED; then fail "switch settable as a secret"; fi
if run pk_test_x set SOCIALHUB_STRIPE_PUBLISHABLE_KEY; then fail "test publishable key accepted"; fi
if run whsec_x set SOCIALHUB_NOT_A_NAME; then fail "unknown name accepted"; fi

# The switch needs the webhook secret first, and then an explicit YES.
printf 'YES\n' > "$work/tty"
if APP_SECRET_TTY="$work/tty" "$kit/app-secret" billing on > "$work/out" 2>&1; then fail "switch on without webhook secret"; fi
run whsec_HOOKVALUE set SOCIALHUB_STRIPE_WEBHOOK_SECRET || fail "webhook secret refused"
printf 'no\n' > "$work/tty"
if APP_SECRET_TTY="$work/tty" "$kit/app-secret" billing on > "$work/out" 2>&1; then fail "switch on without YES"; fi
! grep -q SOCIALHUB_STRIPE_LIVE_ENABLED "$work/local.env" || fail "switch written without YES"
# With YES but billing still unavailable at the server: rolled back.
printf 'YES\n' > "$work/tty"
if APP_SECRET_TTY="$work/tty" "$kit/app-secret" billing on > "$work/out" 2>&1; then fail "switch kept although the server refuses billing"; fi
! grep -q "SOCIALHUB_STRIPE_LIVE_ENABLED='true'" "$work/local.env" || fail "switch not rolled back"
# The guest limit changes in the running server, only after YES, and restarts nothing.
: > "$work/argv.log"
printf 'no\n' > "$work/tty"
if APP_SECRET_TTY="$work/tty" "$kit/app-secret" guest-limit set 800 > "$work/out" 2>&1; then fail "guest limit without YES"; fi
! grep -q 'guest-limit set' "$work/argv.log" || fail "guest limit sent without YES"
printf 'YES\n' > "$work/tty"
APP_SECRET_TTY="$work/tty" "$kit/app-secret" guest-limit set 800 > "$work/out" 2>&1 || fail "guest limit"
grep -q 'compose exec -T server socialhub-server guest-limit set 800 --operator' "$work/argv.log" || fail "guest limit not sent"
! grep -q 'compose up' "$work/argv.log" || fail "guest limit restarted the stack"
if "$kit/app-secret" guest-limit set lots > "$work/out" 2>&1; then fail "guest limit takes a word"; fi
"$kit/app-secret" billing status > "$work/out" 2>&1
! grep -Eq 'GOODVALUE|HOOKVALUE' "$work/out" "$work/argv.log" || fail "status leaked a value"
grep -q "SOCIALHUB_STRIPE_SECRET_KEY: set" "$work/out" || fail "status"
"$kit/app-secret" list > "$work/out" 2>&1
grep -q "SOCIALHUB_STRIPE_SECRET_KEY  (this VM only)" "$work/out" || fail "list"
! grep -q VALUE "$work/out" || fail "list leaked"
echo "app-secret: ok"
