#!/usr/bin/env bash
# Sourced inside the E2B suite after building the application.
start_web_stack() {
  export SOCIALHUB_DEVELOPMENT=true SOCIALHUB_ALLOW_DEVELOPMENT_FIXTURES=true
  # Public posts go through the deterministic mock moderation (never a real model in tests).
  export SOCIALHUB_MODERATION='{"provider":"mock","admin_email":"admin@example.test"}'
  # AI-generated/nudity/face checks and known-CSAM matching: mocks with generated markers only.
  export SOCIALHUB_AI_DETECTION='{"provider":"mock"}' SOCIALHUB_CSAM='{"hash_providers":["mock"],"classifier":"mock"}'
  # The seeded-feed spec publishes hundreds of posts through the API: no per-account post limit
  # and no plan quotas (docs/specs/subscriptions.md).
  export SOCIALHUB_LIMITS='{"account":{"messages":{"minute":60,"hour":1500,"day":5000},"connection_requests":{"day":100},"qr_codes":{"minute":20,"hour":400},"posts":{},"reports":{}},"quotas":{"enabled":false}}'
  export SOCIALHUB_RP_ID=localhost SOCIALHUB_ORIGIN=http://localhost:5188
  export SOCIALHUB_WEB_URL="$SOCIALHUB_ORIGIN" SOCIALHUB_CORS_ORIGINS='["http://localhost:5188"]'
  export SOCIALHUB_API_URL="$SOCIALHUB_ORIGIN/api" SOCIALHUB_CLI="$root/target/debug/socialhub"
  export SOCIALHUB_STATIC_ROOT="$root/frontend/build-real" SOCIALHUB_API_UPSTREAM=127.0.0.1:8017
  export SOCIALHUB_WEB_BIND=127.0.0.1 SOCIALHUB_EXTERNAL_WEB=1
  export SOCIALHUB_MAILBOX="$root/.local/development-mailbox"
  # Telegram sticker import against a local Bot API mock (synthetic fixtures only).
  export SOCIALHUB_TELEGRAM_BOT_TOKEN=123456:TEST-token SOCIALHUB_TELEGRAM_API_BASE=http://127.0.0.1:8019
  node frontend/tests/real/telegram-bot-mock.mjs 8019 "$SOCIALHUB_TELEGRAM_BOT_TOKEN" > target/telegram-mock.log 2>&1 &
  local telegram_pid=$!

  target/debug/socialhub-server migrate
  target/debug/socialhub-server serve --port 8017 > target/server.log 2>&1 &
  local server_pid=$!
  target/debug/socialhub-server worker --interval 5 > target/worker.log 2>&1 &
  local worker_pid=$!
  caddy run --config infra/staging/Caddyfile --adapter caddyfile > target/caddy.log 2>&1 &
  local caddy_pid=$!
  trap "kill $server_pid $worker_pid $caddy_pid $telegram_pid 2>/dev/null || true" EXIT

  timeout 60 bash -c 'until curl -fs "$SOCIALHUB_API_URL/health" >/dev/null; do sleep 1; done' \
    || { tail -n 100 -- target/server.log target/caddy.log; return 1; }
  kill -0 "$worker_pid"
}

export_web_proof() {
  local -a files=()
  mapfile -d '' -t files < <(find frontend/test-results/real -type f \( -name '*.webm' -o -name '*.png' -o -name '*.vtt' \) -print0)
  [[ ${#files[@]} -gt 0 ]] || return 0
  local archive
  archive="$(mktemp)"
  tar -czf "$archive" -- "${files[@]}"
  printf 'SOCIALHUB_PROOF_BEGIN\n'
  base64 -w 120 "$archive"
  printf 'SOCIALHUB_PROOF_END\n'
  rm -f "$archive"
}
