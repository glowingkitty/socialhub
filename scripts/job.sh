#!/usr/bin/env bash
# Long dev-server jobs that survive low memory and resume by themselves (owner rule, 6 Dec 2026).
#
#   scripts/job.sh start NAME [--min-mem-gib N] [--mac-testflight-idle] -- command [args]
#   scripts/job.sh wait NAME        # blocks until the job ends; prints its log tail; exits with its status
#   scripts/job.sh status NAME      # active|done(N)|failed(N)|unknown, plus the log path
#   scripts/job.sh log NAME         # the log path
#
# `start` runs the command as a transient systemd user unit (socialhub-job-NAME) in the current
# directory, so it is NOT a child of the chat: Claude Code's low-memory reaping of idle background
# shells cannot stop it. Before the command starts, the unit waits (checking every 60 s) until the
# dev server has at least --min-mem-gib GiB available (default 3) and memory pressure is low
# (PSI some avg10 <= 10; CPU load is ignored, the heavy part runs elsewhere) and, with --mac-testflight-idle,
# until no TestFlight build is running on the Mac. Output goes to .local/jobs/NAME.log in the main
# checkout. The chat then runs `scripts/job.sh wait NAME` with Bash run_in_background (a tiny
# process); if that waiter is reaped, the chat simply starts `wait` again, without asking anyone.
set -euo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
main_root="$(cd "$(git -C "$root" rev-parse --git-common-dir)/.." && pwd)"
jobs="$main_root/.local/jobs"
action="${1:-}" name="${2:-}"
[[ -n "$action" && "$name" =~ ^[A-Za-z0-9_.-]+$ ]] || { sed -n '2,15p' "$0"; exit 2; }
shift 2
unit="socialhub-job-$name"
log="$jobs/$name.log"
mkdir -p "$jobs"

job_status() {
  if systemctl --user is-active --quiet "$unit" 2>/dev/null; then echo active; return; fi
  local code
  code="$(sed -n 's/^JOB-EXIT //p' "$log" 2>/dev/null | tail -1)"
  if [[ -z "$code" ]]; then echo unknown
  elif [[ "$code" == 0 ]]; then echo "done(0)"
  else echo "failed($code)"
  fi
}

case "$action" in
  start)
    min_mem=3 mac_idle=0
    while [[ $# -gt 0 && "$1" != -- ]]; do
      case "$1" in
        --min-mem-gib) min_mem="$2"; shift 2 ;;
        --mac-testflight-idle) mac_idle=1; shift ;;
        *) echo "job: unknown option $1" >&2; exit 2 ;;
      esac
    done
    [[ "${1:-}" == -- && $# -gt 1 ]] || { echo "job: give the command after --" >&2; exit 2; }
    shift
    if systemctl --user is-active --quiet "$unit"; then echo "job: $name is already running (log $log)"; exit 0; fi
    systemctl --user reset-failed "$unit" >/dev/null 2>&1 || true
    printf '=== job %s started %s in %s: %s\n' "$name" "$(date -u +%FT%TZ)" "$PWD" "$*" >> "$log"
    # The waiting and the command run inside the unit; JOB-EXIT is the last line of the log.
    systemd-run --user --quiet --collect --unit "$unit" --working-directory "$PWD" \
      --setenv=PATH="$PATH" --setenv=HOME="$HOME" --setenv=LANG="${LANG:-C.UTF-8}" \
      -p StandardOutput="append:$log" -p StandardError="append:$log" \
      /usr/bin/env bash -c '
        min_mem="$1" mac_idle="$2" root="$3"; shift 3
        avail() { awk "/^MemAvailable:/ { printf \"%d\", \$2 / 1048576 }" /proc/meminfo; }
        mac_busy() {
          [[ "$mac_idle" == 1 ]] || return 1
          ( set -a; source "$HOME/.config/socialhub/apple-remote.env" >/dev/null 2>&1
            ssh -o BatchMode=yes -o ConnectTimeout=15 "$SSH_TARGET" "pgrep -f apple-testflight.sh" >/dev/null )
        }
        said=""
        while :; do
          reason=""
          (( $(avail) >= min_mem )) || reason="dev server has $(avail) GiB available (< $min_mem GiB)"
          # Memory pressure (PSI "some avg10"): tasks stalled on memory more than 10 % of the time.
          psi="$(awk -F"avg10=" "/^some/ { split(\$2, a, \" \"); printf \"%d\", a[1] }" /proc/pressure/memory 2>/dev/null || echo 0)"
          [[ -z "$reason" ]] && (( ${psi:-0} > 10 )) && reason="memory pressure ${psi} % (> 10 %)"
          [[ -z "$reason" ]] && mac_busy && reason="a TestFlight build is running on the Mac"
          [[ -z "$reason" ]] && break
          [[ "$reason" != "$said" ]] && { echo "job: waiting: $reason ($(date -u +%T))"; said="$reason"; }
          sleep 60
        done
        echo "job: starting $(date -u +%T)"
        set +e; "$@"; code=$?
        echo "JOB-EXIT $code"
        exit "$code"
      ' job "$min_mem" "$mac_idle" "$root" "$@"
    echo "job: $name started as $unit (log $log); follow with: scripts/job.sh wait $name"
    ;;
  wait)
    while systemctl --user is-active --quiet "$unit" 2>/dev/null; do sleep 20; done
    tail -n 30 "$log" 2>/dev/null || true
    s="$(job_status)"
    echo "job: $name $s"
    case "$s" in "done(0)") exit 0 ;; failed\(*) code="${s#failed(}"; exit "${code%)}" ;; *) exit 1 ;; esac
    ;;
  status) echo "$(job_status) $log" ;;
  log) echo "$log" ;;
  *) echo "job: unknown action $action" >&2; exit 2 ;;
esac
