#!/usr/bin/env bash
# Batched TestFlight releases (owner rules, 6 Dec 2026; from dev three times a day since 22 Dec 2026).
# Chats never start a TestFlight release themselves; Tier 1 registers integrated Apple work, and a
# scheduler builds the newest dev revision at 08:00, 13:00 and 18:00 UTC once its core flows pass.
#
#   scripts/testflight-batch.sh request [--commit SHA] [--chat UUID] [--note TEXT]
#       Register "my work needs TestFlight". SHA (default HEAD) must be on origin/dev. The chat
#       (default $CLAUDE_CODE_SESSION_ID) gets a waiter and is woken with the build number once a
#       build that contains SHA is uploaded and processed (or with the error if its change broke
#       the build). End the turn after requesting; do not poll.
#   scripts/testflight-batch.sh status          pending requests, last build, next run
#   scripts/testflight-batch.sh run [--now]     the scheduler (systemd timer every 10 min)
#   scripts/testflight-batch.sh install         install/refresh the dev-host timer
#
# Scheduler rules: one release per slot (08, 13, 18 UTC; --now releases at once), always from the
# newest origin/dev, only when at least one request is pending, dev differs from the last uploaded
# build, and the core flows passed on that exact revision (scripts/ci/core-gate.mjs); otherwise
# it does nothing. After an
# upload every chat whose commit is contained is woken with the build. A failed build is reported
# once per main commit to the chat whose change most likely broke it (files named in the error,
# else the newest Apple/core change), and the next slot retries.
# The release runs scripts/apple-remote-release.sh with SOCIALHUB_TESTFLIGHT_BATCH=1 from the
# runner worktree .local/testflight/runner (always the released dev revision); during it the Mac carries a
# release marker so simulator checks (--tests-only) wait instead of taking the Xcode lock.
set -euo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
main_root="$(cd "$(git -C "$root" rev-parse --git-common-dir)/.." && pwd)"
dir="$main_root/.local/testflight"
queue="$dir/requests.json"
state="$dir/state.env"
runner="$dir/runner"
waiters="${SOCIALHUB_WAITERS:-$HOME/projects/OpenMates/scripts/claude_chat_waiters.py}"
min_gap=$(( ${SOCIALHUB_TESTFLIGHT_GAP_MINUTES:-60} * 60 ))
slots="${SOCIALHUB_TESTFLIGHT_SLOTS:-8 13 18}"   # UTC hours of the three daily TestFlight batches
release_ref="${SOCIALHUB_TESTFLIGHT_REF:-dev}"
# The newest slot start (epoch seconds) at or before now.
last_slot() {
  local day hour best=0 t
  for day in "$(date -u -d yesterday +%F)" "$(date -u +%F)"; do
    for hour in $slots; do
      t="$(date -u -d "$day $hour:00" +%s)"
      (( t <= $(date +%s) && t > best )) && best=$t
    done
  done
  printf '%s' "$best"
}
mkdir -p "$dir"
[[ -f "$queue" ]] || echo '[]' > "$queue"
say() { printf '[testflight-batch] %s\n' "$*"; }
die() { printf '[testflight-batch] %s\n' "$*" >&2; exit 1; }
now() { date +%s; }
iso() { date -u -d "@$1" +%FT%TZ; }

LAST_SHA="" LAST_BUILD="" LAST_START=0 FAIL_SHA="" FAIL_REPORTED=""
load() { [[ -f "$state" ]] && source "$state" || true; }
save() {
  printf 'LAST_SHA=%q\nLAST_BUILD=%q\nLAST_START=%q\nFAIL_SHA=%q\nFAIL_REPORTED=%q\n' \
    "$LAST_SHA" "$LAST_BUILD" "$LAST_START" "$FAIL_SHA" "$FAIL_REPORTED" > "$state.tmp"
  mv "$state.tmp" "$state"
}
# Queue edits hold queue.lock; jq programs get the queue and write it back atomically.
edit() { # jq-args… (filter last)
  exec 8>"$dir/queue.lock"; flock 8
  jq "$@" "$queue" > "$queue.tmp" && mv "$queue.tmp" "$queue"
  flock -u 8
}
contains() { git -C "$root" merge-base --is-ancestor "$1" "$2" 2>/dev/null; } # $1 in $2

wake() { # chat base-key message [keep]: wake the chat once (fresh key); keep = still waiting after
  local chat="$1" key="$2" msg="$3" keep="${4:-}" once
  [[ -f "$waiters" ]] || { say "no waiter tool ($waiters); not waking $chat"; return 0; }
  # Usage guard (owner rule, 7 Dec 2026): a wake reopens closed chats, so at low weekly usage it
  # waits in deferred-wakes.jsonl and is delivered by the first run after the reset.
  if [[ "${SOCIALHUB_TESTFLIGHT_FLUSH:-}" != 1 ]] && "$root/scripts/usage-guard.sh" blocked 2>/dev/null; then
    jq -cn --arg chat "$chat" --arg key "$key" --arg msg "$msg" --arg keep "$keep" \
      '{chat: $chat, key: $key, msg: $msg, keep: $keep}' >> "$dir/deferred-wakes.jsonl"
    say "usage guard: wake for ${chat:0:8} deferred until the weekly reset"
    return 0
  fi
  once="$key-$(date +%s)"
  python3 "$waiters" add --chat "$chat" --kind handoff --key "$once" --on "SocialHub TestFlight batch" \
    --timeout-minutes 900 >/dev/null 2>&1 || true
  python3 "$waiters" fire --chat "$chat" --key "$once" --message "$msg" >/dev/null \
    && say "woke ${chat:0:8}: $msg" || say "could not wake ${chat:0:8}"
  [[ -n "$keep" ]] || python3 "$waiters" clear --chat "$chat" --key "$key" >/dev/null 2>&1 || true
}

cmd_request() {
  local commit="" chat="${CLAUDE_CODE_SESSION_ID:-}" note=""
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --commit) commit="$2"; shift 2 ;; --chat) chat="$2"; shift 2 ;; --note) note="$2"; shift 2 ;;
      *) die "unknown option $1" ;;
    esac
  done
  [[ "$chat" =~ ^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$ ]] \
    || die "need the chat's full id (--chat UUID or CLAUDE_CODE_SESSION_ID)"
  git -C "$root" fetch -q origin main dev
  commit="$(git -C "$root" rev-parse "${commit:-HEAD}^{commit}")"
  contains "$commit" "origin/$release_ref" || contains "$commit" origin/main \
    || die "${commit:0:12} is not on origin/$release_ref: integrate it through scripts/ci-submit.sh first"
  load
  if [[ -n "$LAST_SHA" ]] && contains "$commit" "$LAST_SHA"; then
    say "already on TestFlight: build $LAST_BUILD ($release_ref ${LAST_SHA:0:12}) contains ${commit:0:12}"
    return 0
  fi
  local id key
  id="$(date -u +%Y%m%d%H%M%S)-${chat:0:8}"
  key="tf-batch-${chat:0:8}"
  # One pending request per chat: a newer request replaces the older one (it contains it).
  edit --arg chat "$chat" --arg commit "$commit" --arg note "$note" --arg id "$id" --arg key "$key" \
    --arg at "$(iso "$(now)")" \
    'map(select(.status != "pending" or .chat != $chat))
     + [{id: $id, chat: $chat, commit: $commit, note: $note, at: $at, key: $key, status: "pending"}]'
  if [[ -f "$waiters" ]]; then
    python3 "$waiters" clear --chat "$chat" --key "$key" >/dev/null 2>&1 || true
    python3 "$waiters" add --chat "$chat" --kind handoff --key "$key" --timeout-minutes 900 \
      --on "SocialHub batched TestFlight build containing ${commit:0:12}" >/dev/null
  fi
  say "queued ${commit:0:12} for ${chat:0:8}; the next batch from $release_ref runs at the next of $slots UTC once its core flows pass."
  say "End your turn: the chat is woken with the build number (key $key). Don't start apple-remote-release.sh."
}

cmd_status() {
  load
  say "last upload: ${LAST_BUILD:-none} from $release_ref ${LAST_SHA:0:12}; last start $( ((LAST_START)) && iso "$LAST_START" || echo never)"
  [[ -n "$FAIL_SHA" ]] && say "last failure: $release_ref ${FAIL_SHA:0:12}"
  jq -r '.[] | select(.status == "pending") | "pending  \(.chat[0:8])  \(.commit[0:12])  \(.at)  \(.note)"' "$queue"
  jq -r '[.[] | select(.status == "included")] | .[-5:][] | "included \(.chat[0:8])  \(.commit[0:12])  build \(.build)"' "$queue"
  systemctl --user is-active --quiet socialhub-testflight-batch.service 2>/dev/null && say "a release is running now (log: $dir/current.log)" || true
}

# Once the manual export starts, automatic signing errors are historical.
terminal_log() {
  awk '/automatic export failed; retrying with the release profiles/ { count=0; next }
       { lines[++count]=$0 }
       END { for (i=1; i<=count; i++) print lines[i] }' "$1"
}

signing_lines() { terminal_log "$1" | grep -E "No profiles for|requires a provisioning profile|Cloud signing permission|doesn't include the .* (capability|entitlement)|Provisioning profile .* doesn't|No signing certificate|errSecInternalComponent|certificate .*expired|has expired"; }
xcode_setup_error() { # $1 log: Xcode waits for its licence or first-launch setup after an update
  grep -qiE "first-launch setup|runFirstLaunch|accept the Xcode license|agree to the Xcode" "$1"
}
signing_error() { signing_lines "$1" >/dev/null; }

# Which pending request most likely broke the build: files named in the log, else the newest
# Apple/core change since the last good build. Prints the request's chat id, or nothing.
blame() { # log main
  local log="$1" main="$2" base files commits=() c f req best="" best_n=999999 n
  load
  base="${LAST_SHA:-$(git -C "$root" rev-parse "$main~30")}"
  if signing_error "$log"; then
    # Signing/provisioning: the cause is a target, capability or entitlement change.
    files="$(git -C "$root" log --format= --name-only "$base..$main" -- apple/project.yml '*.entitlements' | sort -u || true)"
  else
    files="$(grep -oE '(apple|crates|core|scripts)/[A-Za-z0-9_./+-]+\.(swift|rs|yml|plist|h|m|sh|toml)' "$log" | sort -u | head -20 || true)"
  fi
  for f in $files; do
    c="$(git -C "$root" log -1 --format=%H "$base..$main" -- "$f" 2>/dev/null || true)"
    [[ -n "$c" ]] && commits+=("$c")
  done
  if (( ${#commits[@]} == 0 )); then
    c="$(git -C "$root" log -1 --format=%H "$base..$main" -- apple crates core Cargo.lock 2>/dev/null || true)"
    [[ -n "$c" ]] && commits+=("$c")
  fi
  (( ${#commits[@]} )) || return 0
  while IFS=$'\t' read -r chat req; do
    for c in "${commits[@]}"; do
      contains "$c" "$req" || continue
      n="$(git -C "$root" rev-list --count "$c..$req")"
      (( n < best_n )) && { best="$chat"; best_n=$n; }
    done
  done < <(jq -r '.[] | select(.status == "pending") | "\(.chat)\t\(.commit)"' "$queue")
  printf '%s' "$best"
}

flush_deferred() { # deliver wakes held back by the usage guard, once usage allows
  [[ -s "$dir/deferred-wakes.jsonl" ]] || return 0
  "$root/scripts/usage-guard.sh" blocked 2>/dev/null && return 0
  local f="$dir/deferred-wakes.$(date +%s).jsonl"
  mv "$dir/deferred-wakes.jsonl" "$f"
  while IFS=$'\t' read -r chat key msg keep; do
    SOCIALHUB_TESTFLIGHT_FLUSH=1 wake "$chat" "$key" "$msg" "$keep"
  done < <(jq -r '[.chat, .key, .msg, .keep] | @tsv' "$f")
}

gate() { # core flows on one exact revision; 1 = a flow failed, 3 = no answer (no Mac, time-out)
  local code=0
  (cd "$root" && node scripts/ci/core-gate.mjs "$1") > "$dir/core-gate-${1:0:12}.log" 2>&1 || code=$?
  (( code == 0 )) && return 0
  (( code == 3 )) && { say "no answer about the core flows of ${1:0:12} (log $dir/core-gate-${1:0:12}.log)"; return 3; }
  say "core flows failed on ${1:0:12} (log $dir/core-gate-${1:0:12}.log)"; return 1
}

cmd_run() {
  local force=0
  [[ "${1:-}" == --now ]] && force=1
  flush_deferred
  local main pending
  if [[ "${SOCIALHUB_TESTFLIGHT_LOCKED:-}" == 1 ]]; then
    # Started by infra/dev-host/testflight-batch-start.sh: it holds run.lock and has just moved
    # this runner worktree to origin/dev (never move the worktree this script runs from).
    main="$(git -C "$root" rev-parse HEAD)"
  else
    exec 9>"$dir/run.lock"
    flock -n 9 || { say "a batched release is already running"; return 0; }
    git -C "$root" fetch -q origin "$release_ref"
    main="$(git -C "$root" rev-parse "origin/$release_ref")"
  fi
  pending="$(jq '[.[] | select(.status == "pending")] | length' "$queue")"
  load
  (( pending > 0 )) || { say "nothing requested"; return 0; }
  if [[ "$main" == "$LAST_SHA" ]]; then
    say "$release_ref ${main:0:12} is already build $LAST_BUILD; pending requests wait for their commit to land"
    notify_included "$LAST_SHA" "$LAST_BUILD" "already uploaded"
    return 0
  fi
  local slot
  slot="$(last_slot)"
  if (( ! force && LAST_START >= slot )); then
    say "this slot's release already started at $(iso "$LAST_START"); next slot from: $slots UTC"
    return 0
  fi
  # Core flows (login, chat message, photo post, calls, adding a contact) must pass on this exact
  # revision; they are never quarantined. A failing feature steps aside (owner decision, 22 Dec
  # 2026): if the newest dev fails, the newest earlier change on dev that still adds something
  # since the last build and passes is released instead (at most two fallbacks per slot).
  local build_dir="$runner" newest="$main" tries=0 candidate
  local answer=0
  gate "$main" || answer=$?
  # Without an answer nothing is known to be wrong with this revision: ask it again later instead of
  # spending Macs on older ones.
  (( answer != 3 )) || { say "no release this slot; the core flows are asked again in an hour"; return 1; }
  if (( answer )); then
    main=""
    while read -r candidate; do
      [[ -n "$candidate" && "$candidate" != "$newest" ]] || continue
      git -C "$root" merge-base --is-ancestor "$candidate" "$newest" 2>/dev/null || continue
      if [[ -n "$LAST_SHA" ]]; then
        [[ "$candidate" != "$LAST_SHA" ]] && git -C "$root" merge-base --is-ancestor "$LAST_SHA" "$candidate" 2>/dev/null || continue
      fi
      (( tries++ < 2 )) || break
      if gate "$candidate"; then main="$candidate"; break; fi
    done < <(jq -rs 'map(select(.integrated == true)) | sort_by(-.started) | .[].revision' "$main_root"/.local/ci/candidates/*.json 2>/dev/null)
    [[ -n "$main" ]] || { say "core flows failed on ${newest:0:12} and no earlier change since build $LAST_BUILD passes; no release this slot"; return 1; }
    say "core flows failed on ${newest:0:12}; releasing ${main:0:12} without the later changes (they wait for the next slot)"
    # Never move the worktree this script runs from: build the earlier revision in its own one.
    build_dir="$dir/fallback"
    [[ -e "$build_dir/.git" ]] || { git -C "$main_root" worktree prune; git -C "$main_root" worktree add -q --detach "$build_dir" "$main"; }
    git -C "$build_dir" checkout -q --detach --force "$main"
  fi
  # The runner worktree is always exactly the released revision (the release builds its HEAD).
  if [[ "$build_dir" == "$runner" && "$root" != "$runner" ]]; then
    [[ -e "$runner/.git" ]] || { git -C "$main_root" worktree prune; git -C "$main_root" worktree add -q --detach "$runner" "$main"; }
    git -C "$runner" checkout -q --detach --force "$main"
  fi
  LAST_START="$(now)"; save
  local log="$dir/build-${main:0:12}-$(date -u +%Y%m%d%H%M).log"
  ln -sfn "$log" "$dir/current.log"
  say "release from $release_ref ${main:0:12} for $pending request(s); log $log"
  set +e
  ( cd "$build_dir" && SOCIALHUB_TESTFLIGHT_BATCH=1 scripts/apple-remote-release.sh ) > "$log" 2>&1
  local rc=$?
  set -e
  local build version
  build="$(sed -nE 's/.*on the Mac \(build ([0-9]+)\).*/\1/p' "$log" | tail -1)"
  version="$(sed -nE 's/.*(done|uploaded): SocialHub ([^ ]+) \(([0-9]+)\).*/\2/p' "$log" | tail -1)"
  if (( rc == 0 || rc == 3 )) && grep -qE '\[apple-release\] (done|uploaded):|timed out after' "$log"; then
    LAST_SHA="$main" LAST_BUILD="$build" FAIL_SHA="" FAIL_REPORTED=""; save
    local how="uploaded and processed"
    (( rc == 3 )) && how="uploaded (App Store Connect still processing)"
    say "build $build ($version) $how from $release_ref ${main:0:12}"
    notify_included "$main" "$build" "$how" "$version"
  else
    FAIL_SHA="$main"; save
    say "release failed (exit $rc); log $log"
    # Infrastructure (Xcode lock wait timed out, Mac offline, SSH dropped, step timeout): nobody's
    # change broke it; the next run retries without waking a chat.
    if grep -qE "could not move the Mac checkout|is offline or asleep|did not finish within|SSH connection failed|could not set the release marker" "$log"; then
      say "infrastructure failure (Mac lock, connection or timeout); retrying on the next run"
      LAST_START=0; save
      return 1
    fi
    # Report once per main commit; a signing failure once per distinct error (main keeps moving
    # while Marco fixes the portal, and the owner should not be woken every hour).
    local fail_key="$main"
    signing_error "$log" && fail_key="signing-$(signing_lines "$log" | sed -E 's/[0-9]{6,}//g' | sort -u | md5sum | cut -c1-12)"
    # An Xcode update on the Mac waits for its licence or first-launch setup (sudo, so only Marco):
    # nobody's change broke it. Automatic updates stay on (Marco, 15 Dec 2026); he gets one short
    # note with the two commands per update, and the next slot retries.
    if xcode_setup_error "$log"; then
      fail_key="xcode-setup-$(grep -oE 'Xcode [0-9]+(\.[0-9]+)*' "$log" | head -1 | tr ' ' '-')"
      if [[ "$FAIL_REPORTED" != "$fail_key" ]]; then
        local chat
        chat="$(jq -r '[.[] | select(.status == "pending")][0].chat // empty' "$queue")"
        [[ -n "$chat" ]] && wake "$chat" "tf-batch-${chat:0:8}" "The batched TestFlight release from $release_ref ${main:0:12} is blocked: Xcode on the build Mac was updated and waits for its setup (not a code change). Send Marco ONE short ask push (scripts/discord-notify.sh ask) with the two commands to run in Terminal on the Mac: sudo xcodebuild -license accept, then sudo xcodebuild -runFirstLaunch. Then wait; the next slot retries. Log: $log" keep
        FAIL_REPORTED="$fail_key"; save
      fi
      return 1
    fi
    if [[ "$FAIL_REPORTED" != "$fail_key" ]]; then
      local owner reason
      reason="$(terminal_log "$log" | grep -E 'error:|hint' | tail -3 | tr '\n' ' ' | cut -c1-500 || true)"
      [[ -n "$reason" ]] || reason="$(tail -3 "$log" | tr '\n' ' ' | cut -c1-500)"
      owner="$(blame "$log" "$main")"
      if signing_error "$log"; then
        reason="$(signing_lines "$log" | sort -u | head -6 | tr '\n' ' ' | cut -c1-700)"
        [[ -n "$owner" ]] || owner="$(jq -r '[.[] | select(.status == "pending")][0].chat // empty' "$queue")"
        [[ -n "$owner" ]] && wake "$owner" "tf-batch-${owner:0:8}" "The batched TestFlight release from $release_ref ${main:0:12} failed at SIGNING (your target/capability change is the likely cause). This needs Marco in the Apple developer portal: send ONE ask push with the exact steps (App IDs, capabilities, profiles or the API key's cloud-signing access), then wait; the next slot retries. Log: $log. Errors: $reason" keep
      elif [[ -n "$owner" ]]; then
        wake "$owner" "tf-batch-${owner:0:8}" "The batched TestFlight release from $release_ref ${main:0:12} FAILED and your change is the likely cause. Fix it through Tier 1 on dev (the next slot retries; you stay queued). Log: $log. Error: $reason" keep
      else
        say "could not tell which change broke it; the next run retries. Error: $reason"
      fi
      FAIL_REPORTED="$fail_key"; save
    fi
    return 1
  fi
}

notify_included() { # sha build how [version]
  local sha="$1" build="$2" how="$3" version="${4:-}" chat commit key ids=()
  while IFS=$'\t' read -r id chat commit key; do
    [[ -n "$id" ]] || continue
    contains "$commit" "$sha" || continue
    ids+=("$id")
    wake "$chat" "$key" "TestFlight build $build${version:+ (SocialHub $version)} is $how from $release_ref ${sha:0:12}; it contains your commit ${commit:0:12}. Send your one Discord done push now."
  done < <(jq -r '.[] | select(.status == "pending") | "\(.id)\t\(.chat)\t\(.commit)\t\(.key)"' "$queue")
  (( ${#ids[@]} )) || return 0
  edit --argjson ids "$(printf '%s\n' "${ids[@]}" | jq -R . | jq -s .)" --arg build "$build" --arg sha "$sha" \
    'map(if (.id as $i | $ids | index($i)) then .status = "included" | .build = $build | .main = $sha else . end)'
}

cmd_install() { # the timer and its starter (with the other dev-host units)
  "$root/infra/dev-host/install.sh"
  systemctl --user list-timers socialhub-testflight-batch.timer --no-legend
}

case "${1:-}" in
  request) shift; cmd_request "$@" ;;
  status) cmd_status ;;
  run) shift; cmd_run "$@" ;;
  install) cmd_install ;;
  *) sed -n '2,24p' "$0"; exit 2 ;;
esac
