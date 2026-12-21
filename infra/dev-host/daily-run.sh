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
    # Publish completed evidence while a newer batch runs. The morning job can
    # continue using the latest completed batch without treating a running batch as red.
    latest="$state/latest.json"
    if [[ ! -s "$latest" ]] || ! jq -e '.finalization == "final"' "$latest" >/dev/null; then
      latest=""
      shopt -s nullglob
      for candidate in "$state"/runs/*/result.json; do
        if jq -e '.purpose == "batch" and .finalization == "final"' "$candidate" >/dev/null; then
          latest="$candidate"
        fi
      done
    fi
    if [[ -n "$latest" ]]; then
      jq --arg date "$date" '. + {date: $date}' "$latest" > "$reports/$date.tmp.$$"
      mv "$reports/$date.tmp.$$" "$reports/$date.json"
    fi ;;
  status) [[ ! -s "$reports/$date.json" ]] || cat "$reports/$date.json" ;;
  *) exit 2 ;;
esac
