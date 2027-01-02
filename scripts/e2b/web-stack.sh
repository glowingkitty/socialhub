#!/usr/bin/env bash
# Sourced inside the E2B suite after building the application.
start_web_stack() {
  export SOCIALHUB_DEVELOPMENT=true SOCIALHUB_ALLOW_DEVELOPMENT_FIXTURES=true
  # Public posts go through the deterministic mock moderation (never a real model in tests).
  export SOCIALHUB_MODERATION='{"provider":"mock","admin_email":"admin@example.test"}'
  export SOCIALHUB_COMMUNITY_CLOUD_REVIEW=true
  # AI-generated/nudity/face checks and known-CSAM matching: mocks with generated markers only.
  export SOCIALHUB_AI_DETECTION='{"provider":"mock"}' SOCIALHUB_CSAM='{"hash_providers":["mock"],"classifier":"mock"}'
  # The seeded-feed spec publishes hundreds of posts through the API: no per-account post limit
  # (and the every-messenger-form spec saves 12 profile changes in a minute)
  # and no plan quotas (docs/specs/subscriptions.md). Every spec signs up and pairs from
  # 127.0.0.1: no per-address signup or lookup limits, no proof-of-work spike (Rust tests cover them).
  # The People list too (60 pages a minute): every test looks at it from the same address.
  # Guest devices too (per_ip.guest_registrations, 20 an hour by default): a full run registers
  # more guests than that, and later specs got "Too many new devices from this network". The other
  # per-address guest limits keep their defaults.
  export SOCIALHUB_LIMITS='{"account":{"messages":{"minute":60,"hour":1500,"day":5000},"connection_requests":{"day":100},"qr_codes":{"minute":20,"hour":400},"profile_updates":{"minute":30,"hour":300},"posts":{},"reports":{}},"quotas":{"enabled":false},"promo":{"slots":1000000},"calls":{"ring_seconds":12},"signups_per_ip":{},"directory":{},"per_ip":{"guest_messages":{"minute":120,"hour":1200,"day":5000},"guest_connection_requests":{"day":60},"guest_registrations":{},"username_checks":{"minute":30}},"guest_pow":{"per_minute":100000},"lookups":{"code_inspects":{},"contact_invite_inspects":{},"pairing_creates":{},"pairing_lookups":{}}}'
  # Guest and Plus: one free first month; every later account goes on to payment (billing.spec.ts).
  [[ "${VITE_SOCIALHUB_GUEST_PLUS:-}" == 1 ]] && SOCIALHUB_LIMITS="${SOCIALHUB_LIMITS/\"slots\":1000000/\"slots\":1}"
  # …a guest's group holds three and their files 1 MB, with Plus fifty and 100 MB (guest-group.spec.ts)…
  [[ "${VITE_SOCIALHUB_GUEST_PLUS:-}" == 1 ]] && SOCIALHUB_LIMITS="{\"group_members_by_plan\":{\"guest\":3,\"paid\":50},\"chat_files_by_plan\":{\"guest\":{\"file_bytes\":1048576,\"day_bytes\":104857600,\"days\":7},\"paid\":{\"file_bytes\":104857600,\"days\":30}},${SOCIALHUB_LIMITS#\{}"
  # …and without a plan one device goes on (one-device.spec.ts).
  [[ "${VITE_SOCIALHUB_GUEST_PLUS:-}" == 1 ]] && export SOCIALHUB_FREE_ONE_DEVICE=1
  export SOCIALHUB_RP_ID=localhost SOCIALHUB_ORIGIN=http://localhost:5188
  export SOCIALHUB_WEB_URL="$SOCIALHUB_ORIGIN" SOCIALHUB_CORS_ORIGINS='["http://localhost:5188"]'
  export SOCIALHUB_API_URL="$SOCIALHUB_ORIGIN/api" SOCIALHUB_CLI="$root/target/debug/socialhub"
  export SOCIALHUB_STATIC_ROOT="$root/frontend/build-real" SOCIALHUB_API_UPSTREAM=127.0.0.1:8017
  export SOCIALHUB_WEB_BIND=127.0.0.1 SOCIALHUB_EXTERNAL_WEB=1
  if [[ "${SOCIALHUB_PWA_TEST:-}" == 1 ]]; then
    ln -s build-real "$root/frontend/build-live"
    export SOCIALHUB_STATIC_ROOT="$root/frontend/build-live"
  fi
  export SOCIALHUB_MAILBOX="$root/.local/development-mailbox"
  export SOCIALHUB_E2B_CALL_BUDGET=1
  # Telegram sticker import against a local Bot API mock (synthetic fixtures only).
  export SOCIALHUB_TELEGRAM_BOT_TOKEN=123456:TEST-token SOCIALHUB_TELEGRAM_API_BASE=http://127.0.0.1:8019
  node frontend/tests/real/telegram-bot-mock.mjs 8019 "$SOCIALHUB_TELEGRAM_BOT_TOKEN" > target/telegram-mock.log 2>&1 &
  local telegram_pid=$!
  # A real TURN relay for calls (docs/specs/calls.md): coturn on loopback with REST credentials.
  if ! command -v turnserver >/dev/null; then
    sudo DEBIAN_FRONTEND=noninteractive apt-get -o DPkg::Lock::Timeout=600 install -y -qq --no-install-recommends coturn >/dev/null
  fi
  export SOCIALHUB_TURN_SECRET=e2b-turn-secret-not-for-production
  export SOCIALHUB_CALLS='{"turn_urls":["turn:127.0.0.1:3478?transport=udp","turn:127.0.0.1:3478?transport=tcp"],"stun_urls":[]}'
  turnserver -n --listening-ip=127.0.0.1 --relay-ip=127.0.0.1 --listening-port=3478 \
    --min-port=49160 --max-port=49400 --use-auth-secret --static-auth-secret="$SOCIALHUB_TURN_SECRET" \
    --realm=socialhub.test --no-tls --no-dtls --no-cli --allow-loopback-peers --fingerprint \
    --log-file=stdout > target/coturn.log 2>&1 &
  local turn_pid=$!

  # Stripe TEST mode (billing.spec.ts), only when the runner passed a sandbox key by name
  # (OPENMATES_HEAVY_REMOTE_ENV=STRIPE_TEST_SECRET_KEY; never in argv, git or logs). No webhook
  # endpoint reaches this sandbox: the worker reconciles from Stripe's event list every pass, and
  # the spec replays real events with this run's own signing secret.
  if [[ -n ${STRIPE_TEST_SECRET_KEY:-} ]]; then
    [[ $STRIPE_TEST_SECRET_KEY == sk_test_* || $STRIPE_TEST_SECRET_KEY == rk_test_* ]] \
      || { echo "web-stack: STRIPE_TEST_SECRET_KEY must be a test-mode key; refusing" >&2; return 1; }
    export SOCIALHUB_STRIPE_MODE=test SOCIALHUB_STRIPE_SECRET_KEY="$STRIPE_TEST_SECRET_KEY"
    SOCIALHUB_STRIPE_WEBHOOK_SECRET="whsec_e2b$(openssl rand -hex 24)"
    export SOCIALHUB_STRIPE_WEBHOOK_SECRET STRIPE_TEST_WEBHOOK_SECRET="$SOCIALHUB_STRIPE_WEBHOOK_SECRET"
    export SOCIALHUB_BILLING='{"sync_minutes":0,"sync_days":1}' SOCIALHUB_STRIPE_E2E=1
    target/debug/socialhub-server billing-setup > target/billing-setup.json
  fi
  target/debug/socialhub-server migrate
  target/debug/socialhub-server serve --port 8017 > target/server.log 2>&1 &
  local server_pid=$!
  target/debug/socialhub-server worker --interval 5 > target/worker.log 2>&1 &
  local worker_pid=$!
  caddy run --config infra/staging/Caddyfile --adapter caddyfile > target/caddy.log 2>&1 &
  local caddy_pid=$!
  trap "kill $server_pid $worker_pid $caddy_pid $telegram_pid $turn_pid 2>/dev/null || true" EXIT

  timeout 60 bash -c 'until curl -fs "$SOCIALHUB_API_URL/health" >/dev/null; do sleep 1; done' \
    || { tail -n 100 -- target/server.log target/caddy.log; return 1; }
  kill -0 "$worker_pid"
}

export_web_proof() {
  local -a files=()
  mapfile -d '' -t files < <(find frontend/test-results/real -type f \( -name '*.webm' -o -name '*.png' -o -name '*.vtt' -o -name '*.start' \) -print0)
  [[ ${#files[@]} -gt 0 ]] || return 0
  local archive
  archive="$(mktemp)"
  tar -czf "$archive" -- "${files[@]}"
  printf 'SOCIALHUB_PROOF_BEGIN\n'
  base64 -w 120 "$archive"
  printf 'SOCIALHUB_PROOF_END\n'
  rm -f "$archive"
}
