#!/usr/bin/env bash
# Wait for the GitHub Actions runs of one commit and print the result per workflow and job.
#
#   scripts/ci-watch.sh [<commit-sha>]      # default: HEAD (push it first)
#
# Chats run this in the background right after `git push` (Bash run_in_background), so they
# are re-invoked when CI finishes, instead of polling. Exit status: 0 all runs succeeded (or no
# workflow matched the changed paths), 1 a run failed, 3 cancelled (a newer push to the same
# branch superseded it: watch that commit instead), 2 gh/usage error.
# Output ends with one line `CI <status> <sha7> <total>` that chats quote in the Discord push.
# Failed Playwright tests: see the run's "Merge failure report" job summary and its
# playwright-report artifact (`gh run download <id> -n playwright-report`).
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$root"
command -v gh >/dev/null || { echo "ci-watch: gh is required" >&2; exit 2; }
command -v jq >/dev/null || { echo "ci-watch: jq is required" >&2; exit 2; }
sha="$(git rev-parse "${1:-HEAD}")"
git branch -r --contains "$sha" 2>/dev/null | grep -q . || echo "ci-watch: warning: $sha is not on a pushed branch yet" >&2

# Runs are created a few seconds after the push; path filters may mean none are created.
ids=""
for _ in $(seq 1 18); do
  ids="$(gh run list --commit "$sha" --limit 20 --json databaseId -q '.[].databaseId' 2>/dev/null || true)"
  [[ -n "$ids" ]] && break
  sleep 5
done
if [[ -z "$ids" ]]; then
  echo "No workflow run for ${sha:0:7} (no CI-relevant paths changed, or the commit is not pushed)."
  echo "CI none ${sha:0:7} 0s"
  exit 0
fi

# Wait until every run of the commit is complete (a later re-run or a second workflow may
# appear while waiting, so re-list until nothing is pending).
while :; do
  pending="$(gh run list --commit "$sha" --limit 20 --json databaseId,status -q '.[] | select(.status != "completed") | .databaseId')"
  [[ -z "$pending" ]] && break
  for id in $pending; do gh run watch "$id" --interval 15 >/dev/null 2>&1 || true; done
done

duration() { # seconds -> 3m07s
  local s=$1; (( s < 0 )) && s=0; printf '%dm%02ds' $((s / 60)) $((s % 60))
}
status=success total=0
for id in $(gh run list --commit "$sha" --limit 20 --json databaseId -q '.[].databaseId'); do
  run="$(gh run view "$id" --json name,conclusion,url,createdAt,updatedAt,jobs)"
  conclusion="$(jq -r .conclusion <<<"$run")"
  wall="$(jq '((.updatedAt | fromdateiso8601) - (.createdAt | fromdateiso8601))' <<<"$run")"
  (( wall > total )) && total=$wall
  case "$conclusion" in
    success) ;;
    cancelled) [[ "$status" == failure ]] || status=cancelled ;;
    *) status=failure ;;
  esac
  printf '%s: %s in %s  %s\n' "$(jq -r .name <<<"$run")" "$conclusion" "$(duration "$wall")" "$(jq -r .url <<<"$run")"
  jq -r '.jobs[] | select(.conclusion != "skipped") | [.name, .conclusion,
      (if .completedAt and .startedAt then ((.completedAt | fromdateiso8601) - (.startedAt | fromdateiso8601)) else 0 end)] | @tsv' <<<"$run" |
    while IFS=$'\t' read -r name result secs; do
      printf '  - %-44s %-9s %s\n' "$name" "$result" "$(duration "$secs")"
    done
done
echo "CI $status ${sha:0:7} $(duration "$total")"
case "$status" in
  success) exit 0 ;;
  cancelled) echo "Superseded by a newer push; watch the newest commit instead." >&2; exit 3 ;;
  *) exit 1 ;;
esac
