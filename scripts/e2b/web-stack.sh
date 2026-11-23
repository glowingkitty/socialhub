#!/usr/bin/env bash
# Sourced inside the E2B suite after building the application.
start_web_stack() {
  export SOCIALHUB_DEVELOPMENT=true SOCIALHUB_ALLOW_DEVELOPMENT_FIXTURES=true
  export SOCIALHUB_RP_ID=localhost SOCIALHUB_ORIGIN=http://localhost:5188
  export SOCIALHUB_WEB_URL="$SOCIALHUB_ORIGIN" SOCIALHUB_CORS_ORIGINS='["http://localhost:5188"]'
  export SOCIALHUB_API_URL=http://localhost:8017 SOCIALHUB_CLI="$root/target/debug/socialhub"
  export SOCIALHUB_MAILBOX="$root/.local/development-mailbox"

  target/debug/socialhub-server migrate
  target/debug/socialhub-server serve --port 8017 > target/server.log 2>&1 &
  local server_pid=$!
  target/debug/socialhub-server worker --interval 5 > target/worker.log 2>&1 &
  local worker_pid=$!
  trap "kill $server_pid $worker_pid 2>/dev/null || true" EXIT

  timeout 60 bash -c 'until curl -fs "$SOCIALHUB_API_URL/health" >/dev/null; do sleep 1; done' \
    || { tail -100 target/server.log; return 1; }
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
