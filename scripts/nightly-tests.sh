#!/usr/bin/env bash
# Nightly full SocialHub test run, entirely in E2B (never on the dev server).
#
#   scripts/nightly-tests.sh [--revision REV] [--no-notify] [--only "suite …"]
#   (by hand: systemctl --user start socialhub-nightly-tests.service)
#
# Started by the user systemd timer socialhub-nightly-tests.timer (03:00 Europe/Berlin; unit files
# in infra/dev-host/). Every suite runs in its own fresh E2B sandbox against one commit of
# origin/main, in parallel: frontend, playwright (4 shards), motion, web-core (real backend; it
# includes the former daily onboarding check onboarding-daily.spec.ts), rust-test, rust-lint, cli,
# shell-lint. Apple tests stay out (the Mac only builds for TestFlight).
#
# A run that fails for infrastructure reasons (no sandbox, E2B error, timeout) is retried once and
# then reported as an infrastructure failure, never as test failures.
#
# Results: scripts/nightly/report.mjs writes the status file that every chat reads at start
# ($SOCIALHUB_TEST_STATUS, default <main checkout>/.local/test-status.md) and keeps the history in
# .local/nightly/state.json. Discord: one push per night, only when something changed (newly
# failing, newly fixed, infrastructure failure), plus a short weekly summary on Sundays.
set -euo pipefail

src="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# The main checkout owns .local (status file, state, Discord config); the runner may live in a worktree.
main="${SOCIALHUB_MAIN_CHECKOUT:-$(cd "$(git -C "$src" rev-parse --git-common-dir)/.." && pwd)}"
state="${SOCIALHUB_NIGHTLY_STATE:-$main/.local/nightly}"
status_file="${SOCIALHUB_TEST_STATUS:-$main/.local/test-status.md}"
revision=origin/main notify=1 only=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --revision) revision="$2"; shift 2 ;;
    --no-notify) notify=0; shift ;;
    --only) only="$2"; shift 2 ;;
    -h|--help) sed -n '2,19p' "$0"; exit 0 ;;
    *) echo "nightly: unknown argument $1" >&2; exit 2 ;;
  esac
done

mkdir -p "$state/runs"
if [[ "${SOCIALHUB_NIGHTLY_LOCKED:-}" != 1 ]]; then  # the start script holds it already (fd 9)
  exec 9>"$state/lock"
  flock -n 9 || { echo "nightly: another run is in progress"; exit 0; }
fi

git -C "$src" fetch --quiet origin main
sha="$(git -C "$src" rev-parse --verify "$revision^{commit}")"
stamp="$(date -u +%Y-%m-%dT%H%M%SZ)"
run="$state/runs/$stamp"
mkdir -p "$run"
ln -sfn "$run" "$state/latest"
echo "nightly: $sha → $run"

# name|timeout seconds|suite and args
jobs=(
  "frontend|3600|frontend"
  "playwright-1|3600|playwright --shard=1/4"
  "playwright-2|3600|playwright --shard=2/4"
  "playwright-3|3600|playwright --shard=3/4"
  "playwright-4|3600|playwright --shard=4/4"
  "motion|3600|motion"
  "web-core-1|2700|web-core --shard=1/4"
  "web-core-2|2700|web-core --shard=2/4"
  "web-core-3|2700|web-core --shard=3/4"
  "web-core-4|2700|web-core --shard=4/4"
  "rust-test-1|1800|rust-test --shard=1/6"
  "rust-test-2|1800|rust-test --shard=2/6"
  "rust-test-3|1800|rust-test --shard=3/6"
  "rust-test-4|1800|rust-test --shard=4/6"
  "rust-test-5|1800|rust-test --shard=5/6"
  "rust-test-6|1800|rust-test --shard=6/6"
  "rust-lint|3600|rust-lint"
  "cli|3600|cli"
  "shell-lint|1800|shell-lint"
)

# infra LOG RC: true when the run never reached the suite or E2B itself failed.
infra() {
  local log="$1" rc="$2"
  [[ "$rc" == 0 ]] && return 1
  [[ "$rc" == 124 ]] && return 0
  grep -q 'in Linux E2B sandbox' "$log" || return 0
  grep -qE 'E2B repository run timed out|RemoteUnavailable|SandboxException|no E2B capacity|sandbox (was )?not found|e2b: (standalone|runner)|No space left on device' "$log" && return 0
  # The sandbox started, but the suite printed nothing of its own (killed before the first step).
  grep -q '^=== ' "$log" || return 0
  # A download that failed while the sandbox was being set up (toolchain, services, browsers):
  # the network, not the code under test.
  local last
  last="$(grep '^=== ' "$log" | tail -n 1)"
  if [[ "$last" =~ ^===\ (Rust\ toolchain|wasm-bindgen|Postgres,\ Dragonfly,\ Garage\ S3|pnpm\ install|Playwright\ browsers|Caddy) ]] \
    && grep -qE '^curl: \([0-9]+\)|Could not resolve host|Temporary failure (in name resolution|resolving)|E: Failed to fetch|ERR_PNPM_META_FETCH_FAIL|ECONNRESET|ETIMEDOUT|error: could not download' "$log"; then
    return 0
  fi
  return 1
}

run_job() { # name timeout suite…
  local name="$1" timeout="$2"; shift 2
  local attempt rc log
  for attempt in 1 2; do
    log="$run/$name.attempt$attempt.log"
    set +e
    "$src/scripts/e2b.sh" --revision "$sha" --timeout "$timeout" "$@" > "$log" 2>&1 < /dev/null
    rc=$?
    set -e
    if ! infra "$log" "$rc"; then
      cp "$log" "$run/$name.log"
      printf '%s\n' "$rc" > "$run/$name.rc"; echo test > "$run/$name.kind"; echo "$attempt" > "$run/$name.attempts"
      return 0
    fi
    echo "nightly: $name attempt $attempt: infrastructure failure (exit $rc)" >&2
  done
  cp "$log" "$run/$name.log"
  printf '%s\n' "$rc" > "$run/$name.rc"; echo infra > "$run/$name.kind"; echo 2 > "$run/$name.attempts"
}

started=$(date +%s)
pids=()
for job in "${jobs[@]}"; do
  IFS='|' read -r name timeout suite <<<"$job"
  if [[ -n "$only" && " $only " != *" ${name%%-[0-9]} "* && " $only " != *" $name "* ]]; then continue; fi
  # shellcheck disable=SC2086 # suite args are split on purpose
  run_job "$name" "$timeout" $suite &
  pids+=($!)
  sleep 5  # stagger the git archive uploads
done
for pid in "${pids[@]}"; do wait "$pid" || true; done
elapsed=$(( $(date +%s) - started ))

report_args=(--run "$run" --sha "$sha" --repo "$src" --state "$state/state.json" --status "$status_file" --elapsed "$elapsed")
node "$src/scripts/nightly/report.mjs" "${report_args[@]}" > "$run/report.json"
summary="$(jq -r '.summary' "$run/report.json")"
echo "nightly: $summary"
echo "nightly: status → $status_file"
if [[ -n "${SOCIALHUB_CI_E2B_RESULT:-}" ]]; then
  # The controller checks every expected job and exact revision before promotion.
  jq --arg sha "$sha" --arg logs "$run" --slurpfile report "$run/report.json" '
    .history[-1] | select(.sha == $sha) | . + {logs: $logs, checks: $report[0].checks}
  ' "$state/state.json" > "$SOCIALHUB_CI_E2B_RESULT.tmp"
  mv "$SOCIALHUB_CI_E2B_RESULT.tmp" "$SOCIALHUB_CI_E2B_RESULT"
fi

if (( notify )) && [[ "$(jq -r '.notify' "$run/report.json")" == true ]]; then
  # Not a chat: a fixed sender id and no chat-lifecycle marker (OPENMATES_ROOT points nowhere).
  env -u OPENMATES_CHAT_ID CLAUDE_CODE_SESSION_ID="nightly-tests" OPENMATES_ROOT=/nonexistent "$main/scripts/discord-notify.sh" done --force \
    --title "Nightly tests" --summary "$(jq -r '.push' "$run/report.json")" \
    --no-proof "Test report; details in .local/test-status.md on the dev server." \
    || echo "nightly: Discord push failed" >&2
fi
# Keep 30 runs of logs.
find "$state/runs" -mindepth 1 -maxdepth 1 -type d | sort | head -n -30 | xargs -r rm -rf --
