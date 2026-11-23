#!/usr/bin/env bash
# Run SocialHub's Linux test suites in an E2B sandbox (owner rule, 23 Nov 2026).
#
# GitHub Actions is disabled for SocialHub and test suites never run on the dev server.
# This wrapper uploads ONE committed revision (git archive, so uncommitted edits are not
# tested) to a fresh Linux E2B sandbox, runs scripts/e2b/suite.sh there, streams the output
# and exits with the suite's status. It uses the dev server's shared standalone E2B runner
# (same template, slot and budget accounting as the dev server's other projects).
#
#   scripts/e2b.sh [--revision REV] [--timeout SECONDS] [--media full|none] <suite> [suite args]
#   scripts/e2b.sh --repo PATH [--revision REV] shell -- <command>
#
# Suites (see scripts/e2b/suite.sh):
#   frontend              tsc, unit specs, production build
#   playwright [args]     component + flow specs without @motion (args go to `playwright test`,
#                         e.g. --shard=1/4, a spec path, -g "name", --project=phone)
#   motion [args]         @motion specs, serial
#   rust-lint             cargo fmt --check, clippy -D warnings, wasm32 checks, node --check
#   rust-test             workspace tests with Postgres, Dragonfly, Garage S3 and 3 browsers
#   web-core              real-backend e2e: WASM core + server + CLI + Playwright
#   bench                 scale + media benchmarks (release) and WASM benchmarks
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

revision=HEAD timeout=3600 external_repo="" media=full
while [[ $# -gt 0 ]]; do
  case "$1" in
    --repo) external_repo="$2"; shift 2 ;;
    --media) media="$2"; shift 2 ;;
    --revision) revision="$2"; shift 2 ;;
    --timeout) timeout="$2"; shift 2 ;;
    -h|--help) sed -n '2,27p' "$0"; exit 0 ;;
    *) break ;;
  esac
done
[[ $# -gt 0 ]] || { echo "e2b: name a suite (see --help)" >&2; exit 2; }
suite="$1"; shift
[[ "$media" == full || "$media" == none ]] || { echo "e2b: --media must be full or none" >&2; exit 2; }

if [[ -n "$external_repo" ]]; then
  [[ "$suite" == shell && "${1:-}" == -- && $# -gt 1 ]] \
    || { echo "e2b: --repo requires shell -- <command>" >&2; exit 2; }
  root="$(git -C "$external_repo" rev-parse --show-toplevel)"
  shift
  command=("$@")
else
  command=(env "VITE_SOCIALHUB_MEDIA=$media" bash scripts/e2b/suite.sh "$suite" "$@")
fi
sha="$(git -C "$root" rev-parse --verify "$revision^{commit}")"
if ! git -C "$root" diff --quiet HEAD -- || ! git -C "$root" diff --cached --quiet; then
  [[ "$revision" == HEAD ]] && echo "e2b: note: uncommitted changes are NOT part of this run (testing ${sha:0:12})" >&2
fi

started=$(date +%s)
set +e
"$python" "$runner" --repo "$root" --revision "$sha" --timeout "$timeout" -- "${command[@]}"
status=$?
set -e
elapsed=$(( $(date +%s) - started ))
result=$([[ $status -eq 0 ]] && echo passed || echo "failed($status)")
printf 'E2B %s %s %s %dm%02ds\n' "$suite" "$result" "${sha:0:12}" $((elapsed / 60)) $((elapsed % 60))
exit "$status"
