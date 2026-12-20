#!/usr/bin/env bash
set -euo pipefail
main="${SOCIALHUB_MAIN_CHECKOUT:-$HOME/projects/socialhub}"
state="${SOCIALHUB_CI_STATE:-$main/.local/ci}"
reports="${SOCIALHUB_DAILY_DIR:-$HOME/.local/state/socialhub-daily}/results"
date="$(TZ=Europe/Berlin date +%F)"
if (( $(TZ=Europe/Berlin date +%H | sed 's/^0*//;s/^$/0/') >= 12 )); then
  date="$(TZ=Europe/Berlin date -d tomorrow +%F)"
fi
mkdir -p -m 700 "$reports"
case "${1:-}" in
  start|collect)
    if [[ -s "$state/latest.json" ]]; then
      jq --arg date "$date" '. + {date: $date}' "$state/latest.json" > "$reports/$date.tmp.$$"
      mv "$reports/$date.tmp.$$" "$reports/$date.json"
    fi ;;
  status) [[ ! -s "$reports/$date.json" ]] || cat "$reports/$date.json" ;;
  *) exit 2 ;;
esac
