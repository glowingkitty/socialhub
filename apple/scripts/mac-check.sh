#!/usr/bin/env bash
printf "%s\n" "Build Mac simulator jobs are refused. Use python3 ~/projects/openmates-dev-mcp/apple_ci_queue.py request socialhub. While the repo is private, use web/E2B tests." >&2
exit 2
