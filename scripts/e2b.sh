#!/usr/bin/env bash
# Run SocialHub's Linux test suites in an E2B sandbox (owner rule, 23 Nov 2026).
#
# Linux test suites run in E2B and Apple lanes run on GitHub Actions.
# This wrapper uploads ONE committed revision (git archive, so uncommitted edits are not
# tested) to a fresh Linux E2B sandbox, runs scripts/e2b/suite.sh there, streams the output
# and exits with the suite's status. It uses the dev server's shared standalone E2B runner
# (same template, slot and budget accounting as the dev server's other projects).
#
#   scripts/e2b.sh [--revision REV] [--timeout SECONDS] [--media full|none] [--proof-dir DIR] <suite> [suite args]
#   scripts/e2b.sh --repo PATH [--revision REV] shell -- <command>
#
# Suites (see scripts/e2b/suite.sh):
#   frontend              tsc, unit specs, production build
#   playwright [args]     component + flow specs without @motion (args go to `playwright test`,
#                         e.g. --shard=1/4, a spec path, -g "name", --project=phone)
#   motion [args]         @motion specs, serial
#   transcription-quality call vs voice-message transcription of the same speech, real Whistle
#   vad [args]            voice pauses: crates/socialhub-vad tests and tests/quality/voice-pauses.spec.ts
#                         with the real model on noisy speech fixtures
#   rust-lint             cargo fmt --check, clippy -D warnings, wasm32 checks, node --check
#   rust-test [args]      workspace tests with Postgres, Dragonfly, Garage S3 and 3 browsers;
#                         args run one target instead (-p socialhub-server --test calls [filter])
#   web-core              real-backend e2e: WASM core + server + CLI + Playwright
#   cli                   CLI end-to-end tests (real binary against a real server)
#   shell-lint            bash -n (and ShellCheck errors when installed) on every shell script
#   proof <args>          Playwright proof recording (frontend/scripts/proof-capture.mjs args);
#                         --proof-dir DIR brings the screenshots and videos back
#   shell -- <command>    with --proof-dir DIR, files the command writes to $SOCIALHUB_OUT
#                         come back (rendered PDFs, images)
#   chat-window-core     encrypted 10k device journal in the production WASM build, offline
#   chat-window          production bundle, 10k mixed rows, latency/heap and stable scrolling
#   hosting               Hetzner kit: S3 scripts, backup/restore, migration steps, two-account sync (local Garage)
#   bench [chat_list [RTT_MS]]  scale + media benchmarks (release) and WASM benchmarks; or one scenario
#   all                   frontend, playwright, motion, rust-lint, rust-test, web-core (not bench)
#   shell -- <command>    any command from the repo root (after the base setup)
#
# Long suites outlast a turn: start them with Bash run_in_background and let the completion
# re-invoke the chat. Quote the final "E2B <suite> <status> <sha>" line when reporting.
# Apple builds and tests are never run here or anywhere in the cloud (apple/README.md).
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
python="${SOCIALHUB_E2B_PYTHON:-$HOME/.cache/openmates/heavy-remote/venv/bin/python}"
runner="${SOCIALHUB_E2B_RUNNER:-}"
if [[ -z "$runner" ]]; then
  for candidate in "$HOME/projects/OpenMates/scripts/e2b_repo_run.py" "$HOME/projects/OpenMates/scripts/socialhub_e2b.py"; do
    [[ -f "$candidate" ]] && { runner="$candidate"; break; }
  done
fi
[[ -n "$runner" && -f "$runner" ]] || { echo "e2b: standalone E2B runner not found (set SOCIALHUB_E2B_RUNNER)" >&2; exit 2; }
[[ -x "$python" ]] || { echo "e2b: runner Python not found at $python (set SOCIALHUB_E2B_PYTHON)" >&2; exit 2; }

revision=HEAD timeout=3600 external_repo="" media=full design="" proof_dir="" relay_only=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --repo) external_repo="$2"; shift 2 ;;
    --media) media="$2"; shift 2 ;;
    --design) design="$2"; shift 2 ;;
    --proof-dir) proof_dir="$2"; shift 2 ;;
    --relay-only) relay_only=1; shift ;;
    --revision) revision="$2"; shift 2 ;;
    --timeout) timeout="$2"; shift 2 ;;
    -h|--help) sed -n '2,31p' "$0"; exit 0 ;;
    *) break ;;
  esac
done
[[ $# -gt 0 ]] || { echo "e2b: name a suite (see --help)" >&2; exit 2; }
suite="$1"; shift
[[ "$media" == full || "$media" == none ]] || { echo "e2b: --media must be full or none" >&2; exit 2; }
[[ "$design" =~ ^(current|refined)?$ ]] || { echo "e2b: --design must be current or refined" >&2; exit 2; }

if [[ -n "$external_repo" ]]; then
  [[ "$suite" == shell && "${1:-}" == -- && $# -gt 1 ]] \
    || { echo "e2b: --repo requires shell -- <command>" >&2; exit 2; }
  root="$(git -C "$external_repo" rev-parse --show-toplevel)"
  shift
  command=("$@")
else
  command=(env "VITE_SOCIALHUB_MEDIA=$media" ${design:+"VITE_SOCIALHUB_DESIGN=$design"} bash scripts/e2b/suite.sh "$suite" "$@")
fi
if [[ -n "$relay_only" ]]; then
  # Device-owned history phase 2 (docs/specs/chat-history.md): early deletion and device-scoped
  # reads, so no old packet reaches a device added later except by transfer or backup.
  [[ "$suite" =~ ^(web-core|shell)$ ]] || { echo "e2b: --relay-only requires web-core or shell" >&2; exit 2; }
  command=(env SOCIALHUB_CHAT_RELAY_EARLY_DELETE=true "${command[@]}")
fi
if [[ -n "$proof_dir" ]]; then
  [[ "$suite" =~ ^(web-core|proof|shell|chat-window|chat-window-core)$ ]] || { echo "e2b: --proof-dir requires web-core, proof, shell or chat-window" >&2; exit 2; }
  mkdir -p -- "$proof_dir"
  proof_data="$(mktemp)"
  trap 'rm -f -- "$proof_data"' EXIT
  command=(env SOCIALHUB_EXPORT_PROOF=1 "${command[@]}")
fi
# The launcher only waits: with a thread per CPU core, a dozen parallel launchers hit the process limit of a chat.
export TOKIO_WORKER_THREADS="${TOKIO_WORKER_THREADS:-2}"
sha="$(git -C "$root" rev-parse --verify "$revision^{commit}")"
if ! git -C "$root" diff --quiet HEAD -- || ! git -C "$root" diff --cached --quiet; then
  [[ "$revision" == HEAD ]] && echo "e2b: note: uncommitted changes are NOT part of this run (testing ${sha:0:12})" >&2
fi

started=$(date +%s)
set +e
if [[ -n "$proof_dir" ]]; then
  "$python" "$runner" --repo "$root" --sandbox-root /home/user/suite-src --revision "$sha" --timeout "$timeout" -- "${command[@]}" \
    | awk -v destination="$proof_data" '
        /^SOCIALHUB_PROOF_BEGIN$/ { proof = 1; next }
        /^SOCIALHUB_PROOF_END$/ { proof = 0; next }
        proof { print > destination; next }
        { print; fflush() }
        END { if (proof) exit 1 }
      '
  statuses=("${PIPESTATUS[@]}")
  status="${statuses[0]}"
  if [[ -s "$proof_data" ]] && base64 --decode "$proof_data" | tar -xzf - -C "$proof_dir"; then
    printf 'E2B proof saved to %s\n' "$proof_dir"
  else
    echo "e2b: no complete proof archive received" >&2
    [[ $status -ne 0 ]] || status=1
  fi
else
  # E2B at its concurrent-sandbox limit (429) is capacity, not a result: wait and ask again for up
  # to 30 minutes instead of failing the candidate (23 Dec 2026).
  capacity_log="$(mktemp)"
  for attempt in $(seq 1 30); do
    "$python" "$runner" --repo "$root" --sandbox-root /home/user/suite-src --revision "$sha" --timeout "$timeout" -- "${command[@]}" \
      2> >(tee "$capacity_log" >&2)
    status=$?
    wait
    if [[ $status -ne 0 ]] && grep -q 'maximum number of concurrent E2B sandboxes\|RateLimitException' "$capacity_log" \
        && ! grep -q 'Revision .* in Linux E2B sandbox' "$capacity_log"; then
      echo "e2b: E2B is at its sandbox limit; waiting 60 s and asking again ($attempt/30)" >&2
      sleep 60
      continue
    fi
    break
  done
  rm -f "$capacity_log"
fi
set -e
elapsed=$(( $(date +%s) - started ))
result=$([[ $status -eq 0 ]] && echo passed || echo "failed($status)")
printf 'E2B %s %s %s %dm%02ds\n' "$suite" "$result" "${sha:0:12}" $((elapsed / 60)) $((elapsed % 60))
exit "$status"
