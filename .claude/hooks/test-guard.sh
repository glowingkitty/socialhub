#!/usr/bin/env bash
# PreToolUse(Bash) guard: test suites never run on the dev server (AGENTS.md "Testing and CI").
# Full Playwright and Rust suites run directly in E2B. Locally a chat may
# run at most ONE spec file (optionally with -g / --project) or one package-filtered Rust test
# while debugging. Override only when Marco explicitly asks in that chat: prefix the command
# with SOCIALHUB_ALLOW_LOCAL_SUITE=1.
#
# Only the program actually invoked by each simple command is inspected (after env
# assignments and wrappers such as timeout/nohup/bash), so grep patterns, commit messages
# and docs that merely mention these commands are not blocked.
set -euo pipefail
command="$(jq -r '.tool_input.command // empty')"
[[ -z "$command" ]] && exit 0
[[ "$command" == *SOCIALHUB_ALLOW_LOCAL_SUITE=1* ]] && exit 0

block() {
  printf 'BLOCKED: %s\nRun test suites directly in E2B. See "Testing and CI" in AGENTS.md. Locally run at most one spec file, e.g. `npx playwright test tests/flows/x.spec.ts -g "case" --project=phone`.\n' "$1" >&2
  exit 2
}

block2() { # heavy builds that belong in E2B
  printf 'BLOCKED: %s\nSee "Heavy work runs in E2B" in AGENTS.md.\n' "$1" >&2
  exit 2
}

check_playwright() { # $@: arguments after `playwright test`
  local args=" $* " specs
  [[ "$args" =~ [[:space:]]--list[[:space:]] ]] && return 0
  [[ "$args" =~ --repeat-each ]] && block "--repeat-each reruns timing tests locally; run the test in E2B."
  specs="$(grep -oE '[^[:space:]"'"'"']+\.(spec|test)\.(ts|tsx|js|mjs)' <<<"$args" | sort -u | wc -l || true)"
  (( specs == 1 )) || block "a Playwright run must name exactly one spec file (found $specs)."
}

# Split on shell separators so each simple command is checked on its own.
while IFS= read -r part; do
  read -ra w <<<"${part//[()\{\}]/ }" || true
  i=0
  while (( i < ${#w[@]} )); do
    if [[ "${w[i]}" =~ ^[A-Za-z_][A-Za-z0-9_]*= || "${w[i]}" =~ ^(env|nohup|time|nice|ionice|exec|xvfb-run|bash|sh|command|rtk|proxy)$ ]]; then
      i=$((i + 1))
    elif [[ "${w[i]}" == timeout ]]; then
      i=$((i + 2))
    else
      break
    fi
  done
  (( i < ${#w[@]} )) || continue
  head="${w[i]}"
  rest=("${w[@]:i+1}")
  next="${rest[0]:-}"

  # Staging images are built in E2B (owner rule, 6 Dec 2026): never compile them on the dev server.
  if [[ "$head" =~ (^|/)scripts/staging\.sh$ && "${rest[1]:-}" =~ ^(build|up)$ ]]; then
    block2 "staging images are built in E2B. Deploy with scripts/staging-deploy.sh (Bash run_in_background); staging.sh keeps check/migrate/deploy and the account commands."
  fi
  if [[ "$head" == docker && ( "$next" == build || ( "$next" =~ ^(compose|buildx|image)$ && " ${rest[*]} " =~ [[:space:]]build[[:space:]] ) ) ]]; then
    block2 "Docker image builds run in E2B, not on the dev server (staging: scripts/staging-deploy.sh; anything else: scripts/e2b.sh shell -- …)."
  fi
  if [[ "$head" =~ (^|/)\.local/staging/deploy-[^/]*\.sh$ ]]; then
    block2 "the old per-chat deploy scripts build on the dev server; use scripts/staging-deploy.sh."
  fi
  if [[ "$head" =~ (^|/)scripts/build-(web-core|face|crypto|signal-import)\.sh$ ]]; then
    block2 "WASM builds run in E2B: scripts/e2b.sh --proof-dir <dir> shell -- bash -c 'scripts/${head##*/} && cp -r <generated dir> \"\$SOCIALHUB_OUT\"/' (the suites build WASM themselves)."
  fi
  # TestFlight releases are batched (owner rule, 6 Dec 2026): chats request, the scheduler builds.
  # Also catches the release wrapped in job.sh/systemd-run and the shared Mac queue's SocialHub app.
  if [[ "$command" != *SOCIALHUB_TESTFLIGHT_BATCH=1* && "$command" != *SOCIALHUB_TESTFLIGHT_DIRECT=1* ]]; then
    if [[ ( "$head" =~ apple-remote-release\.sh$ || ( "$head" =~ (job\.sh|systemd-run|setsid|caffeinate)$ && " ${rest[*]} " =~ [[:space:]][^[:space:]]*apple-remote-release\.sh[[:space:]] ) ) \
          && ! " ${rest[*]} " =~ [[:space:]]--tests-only[[:space:]] ]]; then
      block2 "TestFlight releases are batched: push, then run scripts/testflight-batch.sh request and end your turn; you are woken with the build number (AGENTS.md \"Batched TestFlight\"). Simulator checks (--tests-only) stay allowed."
    fi
    if [[ " ${w[*]} " == *mac_testflight_queue.py* && " ${w[*]} " == *enqueue* && " ${w[*]} " == *socialhub* ]]; then
      block2 "SocialHub TestFlight goes through scripts/testflight-batch.sh request, not the shared Mac queue."
    fi
  fi
  if [[ "$head" =~ (^|/)scripts/test\.sh$ ]]; then
    block "scripts/test.sh runs the whole Rust + browser suite (run it in E2B)."
  fi
  # GitHub Actions is off for SocialHub (owner rule, 23 Nov 2026): never start, rerun or wait on it.
  if [[ "$head" == gh && "$next" =~ ^(workflow|run)$ && "${rest[1]:-}" =~ ^(run|enable|rerun|watch)$ ]]; then
    block "GitHub Actions is disabled for SocialHub (owner rule, 23 Nov 2026). Run the suite with scripts/e2b.sh instead."
  fi
  if [[ "$head" =~ ^(pnpm|npm|yarn)$ ]]; then
    for arg in "${rest[@]}"; do
      [[ "$arg" =~ ^(test:components|test:e2e|test:unit)$ ]] && block "the package test scripts run whole Playwright suites."
    done
  fi
  # playwright test … | npx/bunx playwright test … | pnpm/yarn [exec|dlx] playwright test …
  if [[ "$head" =~ (^|/)playwright$ && "$next" == test ]]; then
    check_playwright "${rest[@]:1}"
  elif [[ "$head" =~ ^(npx|bunx|pnpm|yarn)$ ]]; then
    j=0
    while [[ "${rest[j]:-}" == -* || "${rest[j]:-}" =~ ^(exec|dlx)$ ]]; do
      [[ "${rest[j]}" =~ ^(--dir|-C|--prefix|--filter)$ ]] && j=$((j + 1))
      j=$((j + 1))
    done
    if [[ "${rest[j]:-}" == playwright && "${rest[j+1]:-}" == test ]]; then
      check_playwright "${rest[@]:j+2}"
    fi
  fi
  if [[ "$head" =~ (^|/)(cargo|cargo\.sh)$ ]]; then
    sub="$next"
    [[ "$sub" == +* ]] && sub="${rest[1]:-}"
    # Heavy compiles run in E2B (owner rule, 6 Dec 2026): locally only one package at a time and
    # no release builds; the dev host caps cargo at 6 jobs (~/.cargo/config.toml).
    if [[ "$sub" =~ ^(build|check|clippy|doc|bench|run)$ ]]; then
      args=" ${rest[*]} "
      if [[ "$args" =~ [[:space:]](--release|-r|--profile)[[:space:]] ]]; then
        block2 "release builds run in E2B: scripts/e2b.sh shell -- cargo build --release … (staging: scripts/staging-deploy.sh)."
      fi
      if [[ "$sub" != run && ( "$args" =~ [[:space:]](--workspace|--all)[[:space:]] || ! "$args" =~ [[:space:]](-p|--package)[[:space:]] ) ]]; then
        block2 "workspace-wide cargo $sub runs in E2B (scripts/e2b.sh rust-lint, or scripts/e2b.sh shell -- cargo $sub --workspace …); locally use -p <crate>."
      fi
    fi
    if [[ "$sub" =~ ^(test|nextest)$ ]]; then
      args=" ${rest[*]} "
      if [[ "$args" =~ [[:space:]](--workspace|--all)[[:space:]] || ! "$args" =~ [[:space:]](-p|--package)[[:space:]] ]]; then
        block "cargo test must target one package with a test filter (-p <crate> <name>); the workspace suite runs in E2B."
      fi
    fi
  fi
done < <(
  # Drop here-document bodies (file contents, inline scripts), then split on separators.
  awk '
    tag != "" { line = $0; if (strip) sub(/^\t+/, "", line); if (line == tag) tag = ""; next }
    { print }
    match($0, /<<-?[[:space:]]*["\047]?[A-Za-z_][A-Za-z0-9_]*["\047]?/) && substr($0, RSTART + 2, 1) != "<" {
      t = substr($0, RSTART, RLENGTH); strip = (t ~ /^<<-/); gsub(/^<<-?[[:space:]]*|["\047]/, "", t); tag = t
    }' <<<"$command" | sed -E "s/'[^']*'/''/g; s/\"[^\"]*\"/\"\"/g; s/(&&|\|\||;|\|)/\n/g"
)
exit 0
