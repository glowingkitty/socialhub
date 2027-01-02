#!/usr/bin/env bash
# Runs INSIDE the Linux E2B sandbox (started by scripts/e2b.sh). Never run it on the dev server:
# it installs system packages with sudo and starts Postgres, Dragonfly and Garage.
# The sandbox (Debian, x86_64, 8 vCPU / 8 GB, sudo, no Docker) already has rustup, Node 24,
# corepack and Playwright's Chromium; everything else is installed per run.
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$root"
[[ -n "${E2B_SANDBOX:-}${E2B_SANDBOX_ID:-}" || "$HOME" == /home/user ]] \
  || { echo "suite.sh runs only inside the E2B sandbox; use scripts/e2b.sh" >&2; exit 2; }

export CI=1 CARGO_TERM_COLOR=always CARGO_INCREMENTAL=0 PW_WORKERS="${PW_WORKERS:-4}"
export PNPM_HOME="$HOME/.local/share/pnpm" PATH="$HOME/.local/wasm-bindgen:$HOME/.cargo/bin:$PATH"
suite="${1:?suite}"; shift

# With --proof-dir (SOCIALHUB_EXPORT_PROOF=1), stream .e2b-out back to the dev server.
export_out_dir() {
  [[ "${SOCIALHUB_EXPORT_PROOF:-}" == 1 && -d "$root/.e2b-out" ]] || return 0
  [[ -n "$(find "$root/.e2b-out" -type f -print -quit)" ]] || return 0
  local archive
  archive="$(mktemp)"
  tar -czf "$archive" -C "$root/.e2b-out" .
  printf 'SOCIALHUB_PROOF_BEGIN\n'
  base64 -w 120 "$archive"
  printf 'SOCIALHUB_PROOF_END\n'
  rm -f "$archive"
}

# Corepack resolves pnpm from the package.json in the current directory: always run it in frontend/.
pn() { (cd "$root/frontend" && corepack pnpm "$@"); }
step() { printf '\n=== %s === (%dm%02ds)\n' "$*" $((SECONDS / 60)) $((SECONDS % 60)); }
proof_speech() {
  # Synthetic speech from the existing Whistle proof. Keep it outside the checkout.
  export SOCIALHUB_PROOF_SPEECH=/tmp/proof-speech.wav
  curl -fsSL -o "$SOCIALHUB_PROOF_SPEECH" \
    https://raw.githubusercontent.com/larsbrubaker/whistle-rust/8ade7ab7920183dfa145bf7f04d9685ab6c839d8/test-data/clips/en_samantha.wav
}
vad_fixtures() {
  # Voice pauses (crates/socialhub-vad): the pinned model and two synthetic speech clips; the
  # noisy recordings are mixed from them in the tests. Never committed.
  proof_speech
  export SOCIALHUB_PROOF_SPEECH_2=/tmp/proof-speech-2.wav
  curl -fsSL -o "$SOCIALHUB_PROOF_SPEECH_2" \
    https://raw.githubusercontent.com/larsbrubaker/whistle-rust/8ade7ab7920183dfa145bf7f04d9685ab6c839d8/test-data/clips/en_daniel.wav
  (cd frontend && node scripts/fetch-vad-model.mjs)
  export SOCIALHUB_VAD_MODEL="$root/frontend/static/models/vad/silero_vad_16k_op15.onnx" SOCIALHUB_VAD_REQUIRED=1
}
frontend_deps() {
  [[ -d frontend/node_modules ]] && return 0
  step "pnpm install"
  pn install --frozen-lockfile
}
browsers() { # $@: browser names
  frontend_deps
  video_fixtures
  step "Playwright browsers: $*"
  pn exec playwright install --with-deps "$@"
}
video_fixtures() {
  local clips=frontend/tests/fixtures/video sticker=frontend/tests/fixtures/stickers/video.webm
  [[ -s "$clips/h264.mp4" && -s "$clips/iphone-hevc.mov" && -s "$sticker" ]] && return 0
  step "Generate synthetic video fixtures"
  command -v ffmpeg >/dev/null || sudo DEBIAN_FRONTEND=noninteractive apt-get install -y -qq ffmpeg >/dev/null
  if [[ ! -s "$clips/h264.mp4" || ! -s "$clips/iphone-hevc.mov" ]]; then
    bash frontend/scripts/make-video-fixtures.sh
  fi
  if [[ ! -s "$sticker" ]]; then
    bash scripts/stickers/make-fixtures.sh --video-only
  fi
}
rust_toolchain() {
  step "Rust toolchain (rust-toolchain.toml)"
  rustup show active-toolchain || rustup toolchain install
}
wasm_bindgen() {
  local version
  version="$(awk '/^name = "wasm-bindgen"$/ { getline; gsub(/version = |"/, ""); print; exit }' Cargo.lock)"
  if [[ "$(wasm-bindgen --version 2>/dev/null)" != "wasm-bindgen $version" ]]; then
    step "wasm-bindgen $version"
    mkdir -p "$HOME/.local/wasm-bindgen"
    curl -fsSL "https://github.com/wasm-bindgen/wasm-bindgen/releases/download/${version}/wasm-bindgen-${version}-x86_64-unknown-linux-musl.tar.gz" \
      | tar -xz --strip-components=1 -C "$HOME/.local/wasm-bindgen"
  fi
  export SOCIALHUB_WASM_BINDGEN="$HOME/.local/wasm-bindgen/wasm-bindgen"
}
services() {
  step "Postgres, Dragonfly, Garage S3"
  bash scripts/e2b/services.sh
}
playwright_specs() { # $1: PW_MOTION value, rest: playwright args
  local motion="$1"; shift
  browsers chromium webkit
  step "Playwright (PW_MOTION=$motion) $*"
  PW_MOTION="$motion" pn exec playwright test --reporter=list "$@"
}

# Screen tests, then the ones that need motion. Both always run: a red test in the first pass used to end the machine
# there, so its motion tests never ran (26 Dec 2026). The last line tells a finished machine from a broken one.
screen_tests() {
  local red=0
  browsers chromium webkit # outside the "||" below: a failed download must end the machine, not fail every test
  step "Playwright, tests without motion"
  PW_MOTION=skip pn exec playwright test --reporter=list --pass-with-no-tests --retries=0 "$@" || red=$?
  step "Playwright, tests with motion"
  PW_WORKERS=1 PW_MOTION=only pn exec playwright test --reporter=list --pass-with-no-tests --retries=0 "$@" || red=$?
  step "screen tests finished"
  return "$red"
}

run_suite() {
  local name="$1"; shift
  # Tier 1 passes --skip-quarantined: tests listed in tests/quarantine.json are skipped there
  # (they are known failures that the full run still executes and reports).
  local argument rest=() pattern
  for argument in "$@"; do [[ "$argument" == --skip-quarantined ]] || rest+=("$argument"); done
  if (( ${#rest[@]} != $# )); then
    set -- "${rest[@]}"
    local kind=web; [[ "$name" == web-core ]] && kind=real
    pattern="$(node scripts/ci/quarantine.mjs grep "$kind" 2>/dev/null || true)"
    # Only next to selected spec files: a lone option would make Playwright run every spec.
    local has_spec=0
    for argument in "$@"; do [[ "$argument" == -* ]] || has_spec=1; done
    if [[ -n "$pattern" && $has_spec -eq 1 ]]; then set -- "$@" "--grep-invert=$pattern"; fi
  fi
  case "$name" in
    tier1-web)
      if [[ -f scripts/ci/affected.test.mjs ]]; then
        step "CI test selection and release gate"; node --test scripts/ci/*.test.mjs
      fi
      frontend_deps
      browsers chromium
      step "web lint and type checks"; pn check
      step "web unit specs"; pn exec playwright test tests/unit --project=phone --reporter=list --retries=0
      local selected=0 argument
      for argument in "$@"; do [[ "$argument" == -* ]] || selected=1; done
      if (( selected )); then
        # Home's own specs need its picking logic; without it they skip themselves.
        if [[ " $* " == *flows/home.spec.ts* && -f scripts/build-home.sh ]]; then
          step "Home WASM (picking logic)"; rust_toolchain; wasm_bindgen; scripts/build-home.sh
        fi
        screen_tests "$@"
      fi ;;
    repeat-web)
      # Only the named tests, several times (scripts/ci/flaky.mjs): no lint, no unit tests.
      frontend_deps
      screen_tests "$@" ;;
    frontend)
      frontend_deps
      step "tsc"; pn check
      browsers chromium
      step "unit specs"; (pn exec playwright test tests/unit --project=phone --reporter=list)
      step "production build"; pn build
      step "web model policy"; (cd frontend && node scripts/check-web-models.mjs) ;;
    chat-window|chat-window-core)
      local spec=tests/flows/long-chat-window.spec.ts
      if [[ "$name" == chat-window-core ]]; then
        rust_toolchain; wasm_bindgen
        cargo build --locked -p socialhub-client-core --example long_chat_journal
        scripts/build-web-core.sh
        export VITE_BACKEND_MODE=real VITE_SOCIALHUB_API_URL=http://localhost:8017 SH_CHAT_ENCRYPTED=1
        spec=tests/quality/encrypted-chat-window.spec.ts
      fi
      browsers chromium
      step "Production chat window benchmark"
      if [[ "$name" == chat-window-core ]]; then
        # The offline chat needs the production core and import bridge. The PWA suite similarly
        # builds with Vite directly when the unrelated verification and speech models are absent.
        scripts/build-signal-import.sh
        pn exec vite build
      else
        # The long-chat fixture seeds the sealed demo state through the test hooks (__shStored).
        VITE_SOCIALHUB_TEST=1 pn build
      fi
      local result=0
      SH_CHAT_BENCH_BUILD=1 pn exec playwright test "$spec" \
        --project=phone --workers=1 --retries=0 --reporter=list "$@" || result=$?
      if [[ "${SOCIALHUB_EXPORT_PROOF:-}" == 1 ]]; then
        mkdir -p .e2b-out
        (cd frontend/test-results/browser && find . -type f \( -name '*.webm' -o -name '*.png' \) \
          -exec cp --parents {} "$root/.e2b-out" \;)
        export_out_dir
      fi
      return "$result" ;;
    playwright)
      [[ $# -gt 0 ]] || set -- tests/components tests/flows
      playwright_specs skip "$@" ;;
    transcription-quality)
      # Call vs voice-message transcription of the same speech with the real Whistle model
      # (tests/quality): the WASM, the pinned model and a synthetic clip fetched for this run.
      frontend_deps; rust_toolchain; wasm_bindgen
      step "Whistle WASM, model and speech clip"
      scripts/build-whistle.sh
      (cd frontend && node scripts/fetch-whistle-model.mjs)
      proof_speech
      # A second voice for the same stretch of talk (same pinned test data, never committed).
      export SOCIALHUB_PROOF_SPEECH_2=/tmp/proof-speech-2.wav
      curl -fsSL -o "$SOCIALHUB_PROOF_SPEECH_2" \
        https://raw.githubusercontent.com/larsbrubaker/whistle-rust/8ade7ab7920183dfa145bf7f04d9685ab6c839d8/test-data/clips/en_daniel.wav
      [[ $# -gt 0 ]] || set -- tests/quality --project=laptop
      playwright_specs skip "$@" ;;
    motion)
      [[ $# -gt 0 ]] || set -- tests/components tests/flows
      PW_WORKERS=1 playwright_specs only "$@" ;;
    rust-lint)
      rust_toolchain; video_fixtures
      step "cargo fmt"; cargo fmt --all -- --check
      step "clippy"; cargo clippy --all-targets --locked -- -D warnings
      step "wasm32 check"
      cargo check --locked -p socialhub-client-core --no-default-features --target wasm32-unknown-unknown
      cargo clippy --locked -p socialhub-web-core --target wasm32-unknown-unknown -- -D warnings
      cargo clippy --locked -p socialhub-whistle --target wasm32-unknown-unknown -- -D warnings
      cargo clippy --locked -p socialhub-vad --target wasm32-unknown-unknown -- -D warnings
      cargo clippy --locked -p socialhub-home --target wasm32-unknown-unknown -- -D warnings
      step "node --check"; node --check web/client.js && node --check web/app.js && node --check tests/browser-parity.mjs ;;
    rust-test)
      # The workspace links many separate integration-test binaries. Strip their
      # symbol tables to leave room for every binary and the service data.
      export CARGO_PROFILE_DEV_STRIP=symbols CARGO_PROFILE_TEST_STRIP=symbols
      rust_toolchain; wasm_bindgen
      # `rust-test --shard=2/6`: this machine's share of the whole workspace (scripts/ci/rust-shard.mjs).
      local shard="" share=""
      if [[ "${1:-}" == --shard=* ]]; then
        shard="${1#--shard=}"; shift
        share="$(cargo metadata --locked --format-version 1 --no-deps | node scripts/ci/rust-shard.mjs "$shard")"
      fi
      if [[ -n "$shard" && "$shard" != 1/* ]] || [[ $# -gt 0 && " $* " != *" browser "* && " $* " != *vad* ]]; then
        # Named tests: browsers, the crypto WASM (browser.rs only) and the voice clips stay out.
        services; video_fixtures
      else
        step "voice pause fixtures"; vad_fixtures
        services  # before browsers: both use apt, which takes a lock
        browsers chromium firefox webkit
        step "crypto WASM"; scripts/build-crypto.sh
      fi
      step "build CLI + server"; cargo build --locked -p socialhub-cli -p socialhub-server
      if [[ $# -gt 0 ]]; then  # `rust-test -p <crate> --test <file> [filter] [-- --nocapture]`: one target
        step "cargo test $*"; RUST_BACKTRACE=1 cargo test --locked "$@"; return
      fi
      if [[ -n "$shard" ]]; then
        local failed=0
        # shellcheck disable=SC2086 # one --test per word on purpose
        if [[ -n "$share" ]]; then
          step "cargo test, share $shard"; cargo test --locked --workspace --no-fail-fast $share -- --test-threads=2 || failed=1
        fi
        [[ "$shard" == 1/* ]] || return "$failed"
        step "unit tests"; cargo test --locked --workspace --no-fail-fast --lib --bins -- --test-threads=2 || failed=1
        step "doc tests"; cargo test --locked --workspace --no-fail-fast --doc -- --test-threads=2 || failed=1
        step "apple fixture example"; cargo test --locked -p socialhub-crypto --example apple_fixture || failed=1
        return "$failed"
      fi
      step "cargo test --workspace"; cargo test --locked --workspace --no-fail-fast -- --test-threads=2
      step "apple fixture example"; cargo test --locked -p socialhub-crypto --example apple_fixture ;;
    web-core)
      local rest=()
      for arg in "$@"; do
        if [[ "$arg" == "--project=pwa" ]]; then export SOCIALHUB_PWA_TEST=1; fi
        # Every named test at phone size, also those without the @phone tag.
        if [[ "$arg" == "--phone-size" ]]; then export SOCIALHUB_PHONE_SIZE=1; rest+=(--project=phone); else rest+=("$arg"); fi
      done
      set -- "${rest[@]}"
      rust_toolchain; wasm_bindgen
      services  # before browsers: both use apt, which takes a lock
      # One big build at a time: with 8 GB, two or three at once hung the machine (24 Dec 2026). Only the
      # face WASM overlaps with something, the browser download, which needs no memory.
      if [[ "${SOCIALHUB_PWA_TEST:-}" == 1 ]]; then
        browsers chromium
      elif [[ -f tests/prebuilt-wasm.tar.gz ]]; then
        # A release check brings both modules, built from the same sources (scripts/ci/prebuilt-wasm.mjs).
        browsers chromium firefox webkit
        step "face and VAD WASM (built before)"
        rustup target add wasm32-unknown-unknown >/dev/null 2>&1 || true
        tar -xzf tests/prebuilt-wasm.tar.gz
        ls -l frontend/src/lib/verification/generated/*.wasm frontend/src/lib/voice-pauses-wasm/generated/*.wasm frontend/static/models/face/*
      else
        mkdir -p target
        rustup target add wasm32-unknown-unknown >/dev/null 2>&1 || true
        scripts/build-face.sh >target/build-face.log 2>&1 &
        local face=$!
        browsers chromium firefox webkit
        step "face-match WASM (started before the browsers)"
        wait "$face" || { tail -n 60 target/build-face.log >&2; return 1; }
        tail -n 5 target/build-face.log
        step "VAD WASM (voice pauses)"; scripts/build-vad.sh
      fi
      step "build server + CLI"; cargo build --locked -p socialhub-server -p socialhub-cli
      cargo build --locked -p socialhub-cli --example seed_web_feed
      cargo build --locked -p socialhub-crypto --bin socialhub-crypto  # calls: the frame reference
      [[ ! -f scripts/build-home.sh ]] || { step "Home WASM (picking logic)"; scripts/build-home.sh; }
      step "WASM client core"; scripts/build-web-core.sh | tee target/wasm-size.txt
      scripts/build-signal-import.sh
      [[ "${SOCIALHUB_PWA_TEST:-}" == 1 ]] || { step "Whistle WASM (rough browser transcripts)"; scripts/build-whistle.sh; }
      step "Caddy (loopback in E2B)"
      if ! command -v caddy >/dev/null; then
        mkdir -p target/caddy
        (cd target/caddy && apt-get download caddy && dpkg-deb -x caddy_*.deb .)
        export PATH="$root/target/caddy/usr/bin:$PATH"
      fi
      step "real-backend test build"
      (
        cd frontend
        corepack pnpm check
        if [[ "${SOCIALHUB_PWA_TEST:-}" != 1 ]]; then
          node scripts/fetch-face-models.mjs --real
          node scripts/fetch-whistle-model.mjs
          node scripts/fetch-vad-model.mjs
          node scripts/fetch-profile-photo-models.mjs
        fi
        export VITE_BACKEND_MODE=real VITE_SOCIALHUB_TEST=1 VITE_SOCIALHUB_API_URL=http://localhost:5188/api
        VITE_SOCIALHUB_SYNC_MS=1000 corepack pnpm exec vite build --outDir build-real
        node scripts/check-web-models.mjs build-real
        node scripts/check-gathering-release.mjs build-real
        if [[ "${SOCIALHUB_PWA_TEST:-}" == 1 ]]; then
          VITE_SOCIALHUB_SYNC_MS=1900 corepack pnpm exec vite build --outDir build-next
        fi
      )
      step "server and maintenance worker"
      source scripts/e2b/web-stack.sh
      start_web_stack
      if [[ "${SOCIALHUB_PWA_TEST:-}" == 1 ]]; then
        node frontend/scripts/check-pwa-release.mjs "$SOCIALHUB_ORIGIN" frontend/build-real
      fi
      step "Playwright (real backend)"
      # Real speech for the fake microphone (post audio proof; voice pauses in chat-files.spec.ts).
      proof_speech
      local result=0
      pn exec playwright test -c playwright.real.config.ts "$@" || result=$?
      if [[ $result -ne 0 ]]; then
        tail -n 100 -- target/server.log target/worker.log target/caddy.log target/coturn.log
      fi
      if [[ -f frontend/test-results/real-results.json ]]; then
        node frontend/scripts/web-core-summary.mjs target/wasm-size.txt frontend/test-results/real-results.json
      fi
      if [[ "${SOCIALHUB_EXPORT_PROOF:-}" == 1 && -d frontend/test-results/real ]]; then
        export_web_proof
      fi
      return "$result" ;;
    sync)
      # History consistency across accounts and devices (crates/socialhub-server/tests/chat_sync.rs).
      rust_toolchain
      services
      cargo test --locked -p socialhub-server --test chat_sync -- --nocapture ;;
    cli)
      # CLI end to end: the real `socialhub` binary against a real server (Postgres, Dragonfly,
      # Garage S3): accounts, contacts, connections, posts, chat files, pairing, password change,
      # contact sync (crates/socialhub-server/tests/cli.rs, contacts_sync.rs).
      rust_toolchain
      services
      step "build CLI + server"; cargo build --locked -p socialhub-cli -p socialhub-server
      step "CLI end-to-end tests"
      cargo test --locked -p socialhub-server --no-fail-fast --test cli --test contacts_sync -- --test-threads=2 ;;
    shell-lint)
      # Syntax check of every tracked shell script; ShellCheck errors when it is available.
      step "bash -n"
      local bad=0 file
      while IFS= read -r -d '' file; do
        bash -n "$file" || { echo "error: bash -n failed: $file"; bad=1; }
      done < <(find . -name '*.sh' -not -path '*/node_modules/*' -not -path './target/*' -print0)
      if command -v shellcheck >/dev/null; then
        step "shellcheck --severity=error"
        while IFS= read -r -d '' file; do
          shellcheck --severity=error "$file" || bad=1
        done < <(find . -name '*.sh' -not -path '*/node_modules/*' -not -path './target/*' -print0)
      fi
      return "$bad" ;;
    bench)
      # `bench chat_list [RTT_MS]`: only the chat-list scenario (BENCH_ONLY in tests/bench.rs).
      local only="${1:-}"
      rust_toolchain
      services  # before browsers: both use apt, which takes a lock
      if [[ -n "$only" ]]; then
        step "native benchmark: $only"
        BENCH_ONLY="$only" BENCH_RTT_MS="${2:-60}" BENCH_OUT="$root/target/bench" \
          cargo test --release --locked -p socialhub-server --test bench -- --ignored --nocapture --test-threads=1
        cat target/bench/summary.md
        return
      fi
      wasm_bindgen
      browsers chromium
      step "crypto WASM"; scripts/build-crypto.sh
      step "runner"; echo "$(nproc) vCPU, $(awk '/MemTotal/ {printf "%.1f GiB", $2/1048576}' /proc/meminfo),$(grep -m1 'model name' /proc/cpuinfo | cut -d: -f2)"
      # The large contact cases hold more sockets than the sandbox's default soft limit.
      local open_files
      open_files="$(ulimit -Sn)"
      if [[ "$open_files" != unlimited ]] && (( open_files < 32768 )); then
        ulimit -Sn 32768
      fi
      echo "Open-file limit: $(ulimit -Sn)"
      step "native benchmarks"
      BENCH_OUT="$root/target/bench" cargo test --release --locked -p socialhub-server --test bench -- --ignored --nocapture --test-threads=1
      step "WASM benchmarks"; node tests/wasm-bench.mjs
      for f in target/bench/*; do [[ -f "$f" ]] && { echo "--- $f"; cat "$f"; }; done ;;
    hosting)
      # Hetzner kit (infra/hetzner, scripts/s3): scripts against local Garage + Postgres, the S3
      # adapter tests, and a two-account CLI sync through a local server.
      rust_toolchain
      services
      step "tools (rclone, age, awscli, shellcheck)"
      sudo DEBIAN_FRONTEND=noninteractive apt-get -o DPkg::Lock::Timeout=600 install -y -qq --no-install-recommends rclone age awscli shellcheck jq unzip >/dev/null
      step "S3 adapter tests"
      cargo test --locked -p socialhub-server --lib storage
      cargo test --locked -p socialhub-server --test object_storage
      step "build server + CLI"; cargo build --locked -p socialhub-server -p socialhub-cli
      step "hosting kit tests"; bash infra/hetzner/tests/run.sh ;;
    all)
      local failed=()
      for s in frontend playwright motion rust-lint rust-test web-core cli shell-lint; do
        bash "$root/scripts/e2b/suite.sh" "$s" || failed+=("$s")  # own process: keeps set -e
      done
      [[ ${#failed[@]} -eq 0 ]] || { echo "failed suites: ${failed[*]}"; return 1; } ;;
    proof)
      # `proof <proof-capture.mjs args>`: Playwright proof recording of the fixture demo app
      # (owner rule, 6 Dec 2026: no proof recordings on the dev server). Without --base the
      # sandbox's own Vite dev server on 127.0.0.1:5187 is used. Files come back with --proof-dir.
      frontend_deps
      # The demo imports the Signal-import WASM worker (generated, not in git); the face engine
      # has a stub when its WASM is missing.
      rust_toolchain; wasm_bindgen
      step "Signal-import WASM"; scripts/build-signal-import.sh
      if [[ " $* " == *"proof-steps/whistle.mjs"* || " $* " == *"proof-steps/whistle-voice.mjs"* || " $* " == *"proof-steps/post-audio"* ]]; then
        # The real transcriber for its proof: WASM, pinned model, and a synthetic speech clip
        # from whistle-rust's test data (fetched for this run, never committed).
        step "Whistle WASM, model and speech clip"
        scripts/build-whistle.sh
        (cd frontend && node scripts/fetch-whistle-model.mjs)
        proof_speech
      fi
      if [[ " $* " == *"proof-steps/voice-pauses.mjs"* ]]; then
        # Voice pauses proof: the VAD WASM, its pinned model and the synthetic speech clip.
        step "VAD WASM, model and speech clip"
        scripts/build-vad.sh
        (cd frontend && node scripts/fetch-vad-model.mjs)
        proof_speech
      fi
      browsers chromium webkit
      step "ffmpeg"
      command -v ffmpeg >/dev/null || sudo DEBIAN_FRONTEND=noninteractive apt-get install -y -qq ffmpeg >/dev/null
      if [[ " $* " != *" --base "* ]]; then
        step "Vite dev server (fixtures)"
        # Stopped after the capture: a live child keeps the E2B command from returning.
        (cd frontend && SOCIALHUB_VITE_IDLE_MINUTES=0 corepack pnpm exec vite dev --port 5187 --strictPort \
          < /dev/null > /tmp/vite.log 2>&1 &)
        timeout 120 bash -c 'until curl -fs http://127.0.0.1:5187/ >/dev/null; do sleep 1; done' || { tail -50 /tmp/vite.log; return 1; }
      fi
      step "proof capture $*"
      local result=0
      node frontend/scripts/proof-capture.mjs "$@" || result=$?
      pkill -f "vite dev --port 5187" 2>/dev/null || true
      if [[ -d frontend/test-results/discord-proof ]]; then
        mkdir -p "$root/.e2b-out"
        cp -r frontend/test-results/discord-proof/. "$root/.e2b-out/"
        export_out_dir
      fi
      return "$result" ;;
    vad)
      # Voice pauses before sending: the VAD crate's tests and the browser pipeline (worker, cut,
      # encoder) with the real model on noisy speech fixtures.
      rust_toolchain; wasm_bindgen; vad_fixtures
      step "cargo test -p socialhub-vad"; RUST_BACKTRACE=1 cargo test --locked -p socialhub-vad -- --nocapture
      step "VAD WASM"; scripts/build-vad.sh
      [[ $# -gt 0 ]] || set -- tests/quality/voice-pauses.spec.ts --project=laptop
      playwright_specs skip "$@" ;;
    shell)
      [[ "${1:-}" == -- ]] && shift
      [[ $# -gt 0 ]] || { echo "shell: supply a command after --" >&2; return 2; }
      # Files the command writes to $SOCIALHUB_OUT (e.g. a rendered PDF) come back with --proof-dir.
      export SOCIALHUB_OUT="$root/.e2b-out"
      mkdir -p "$SOCIALHUB_OUT"
      local result=0
      "$@" || result=$?
      export_out_dir
      return "$result" ;;
    *) echo "unknown suite: $name" >&2; return 2 ;;
  esac
}

run_suite "$suite" "$@"
