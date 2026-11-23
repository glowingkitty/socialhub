#!/usr/bin/env bash
# DISABLED (owner rule, 23 Nov 2026). GitHub Actions is off for SocialHub: the repo is private,
# Actions billing is blocked and Marco will not pay for it. Nothing may trigger, wait for, retry
# or report on GitHub Actions runs. This script used to wait for a commit's Actions runs; it now
# only says so and exits 0, so a stale instruction cannot leave a chat waiting.
# Run Linux test suites in E2B instead: scripts/e2b.sh <suite> (AGENTS.md "Testing and CI").
echo "ci-watch: GitHub Actions is disabled for SocialHub (owner rule, 23 Nov 2026). Nothing to wait for." >&2
echo "ci-watch: run the suites in E2B with scripts/e2b.sh <suite> and quote its final 'E2B …' line." >&2
echo "CI disabled ${1:-HEAD}"
exit 0
