#!/usr/bin/env bash
# TestFlight release of the SocialHub Apple apps (iOS + macOS), driven from the dev server over
# SSH (Tailscale) on Marco's Mac. Apple builds and tests run only on that Mac (owner rule).
#
#   scripts/apple-remote-release.sh [--ios-only|--macos-only] [--no-upload]
#                                   [--no-wait] [--wait-minutes 45] [--config FILE]
#
# Owner rule (28 Nov 2026): Apple tests are NOT run on the Mac; the Mac only builds, archives and
# uploads to TestFlight. Tests are skipped by default (--skip-tests is accepted and changes nothing)
# and nobody asks Marco about it. Only when Marco asks for a Mac test run in that chat, with
# SOCIALHUB_APPLE_MAC_TESTS=1: --with-tests (mac-check before the archive) or --tests-only
# [--only-testing SocialHubUITests/ChatsUITests …] (no keychain, archive or upload); their
# mac-check results are copied back to .local/apple-release/<build>/.
#
# 1. reads the local, uncommitted config (default ~/.config/socialhub/apple-remote.env, mode 600):
#      SSH_TARGET, MAC_REPO, DEVELOPMENT_TEAM, ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY_PATH (.p8 on the Mac),
#      SOCIALHUB_BUILD_KEYCHAIN, SOCIALHUB_BUILD_KEYCHAIN_PASSWORD_FILE (file on the Mac),
#      SOCIALHUB_MAC_XCODE_LOCK; optional DEVELOPER_DIR, SOCIALHUB_API_URL, DESERT_ANT_API_KEY (Voz).
#    Values are never printed; they reach the Mac only through the remote command's stdin/environment.
# 2. refuses unless local HEAD is pushed to origin/main; checks that the Mac is reachable.
# SOCIALHUB_APPLE_RESUME_BUILD can point to an existing, unuploaded build whose application source
# is unchanged. The Mac revalidates the saved archives before exporting.
#
# 3. moves the Mac checkout to exactly that commit (detached); local Mac commits or changes are
#    first saved on a branch backup/<UTC time>.
# 4. runs scripts/apple-testflight.sh there (archive, verify, upload) and tees the output
#    into .local/apple-release/<build>.log.
# 5. polls App Store Connect (apple/scripts/asc-build-status.swift on the Mac) every 60 s until the
#    uploaded builds are VALID or INVALID (or the timeout), sets What to Test from
#    apple/TESTFLIGHT_NOTES.md and prints version, build and state.
# The single-quoted printf lines are shell code for the Mac, expanded there.
# shellcheck disable=SC2016
set -euo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$root"
say() { printf '[apple-release] %s\n' "$*"; }
die() { printf '[apple-release] FAILED: %s\n' "$*" >&2; exit 1; }

config="${SOCIALHUB_APPLE_REMOTE_ENV:-$HOME/.config/socialhub/apple-remote.env}"
# Upper bound for the Mac step (waiting for the Xcode lock, build, archive, upload): a hung step
# fails with a message instead of waiting forever.
mac_timeout_minutes="${SOCIALHUB_MAC_TIMEOUT_MINUTES:-180}"
mac_args=() wait=1 wait_minutes=45 ios=1 mac=1 upload=1 tests_only=0 mac_tests=0
while [[ $# -gt 0 ]]; do
  case "$1" in
    --ios-only) mac=0; mac_args+=("$1") ;;
    --macos-only) ios=0; mac_args+=("$1") ;;
    --no-upload) upload=0; mac_args+=("$1") ;;
    --skip-tests) ;;   # the default
    --with-tests) mac_tests=1; mac_args+=("$1") ;;
    --tests-only) upload=0 tests_only=1 mac_tests=1; mac_args+=("$1") ;;
    --only-testing) mac_args+=("$1" "${2:?--only-testing needs a test id}"); shift ;;
    --no-wait) wait=0 ;;
    --wait-minutes) wait_minutes="${2:?--wait-minutes needs a number}"; shift ;;
    --config) config="${2:?--config needs a file}"; shift ;;
    -h|--help) sed -n '2,29p' "$0"; exit 0 ;;
    *) die "unknown option $1" ;;
  esac
  shift
done
(( ios || mac )) || die "--ios-only and --macos-only exclude each other"
(( ! mac_tests )) || [[ "${SOCIALHUB_APPLE_MAC_TESTS:-}" == 1 ]] \
  || die "Apple tests are not run on the Mac (owner rule, 28 Nov 2026); run without --with-tests/--tests-only (SOCIALHUB_APPLE_MAC_TESTS=1 only when Marco asks for a Mac test run)"
# Batched TestFlight (owner rule, 6 Dec 2026): chats never start a release or archive build; they
# run scripts/testflight-batch.sh request, and its hourly scheduler runs this script with
# SOCIALHUB_TESTFLIGHT_BATCH=1 from latest main. SOCIALHUB_TESTFLIGHT_DIRECT=1 only when Marco asks.
batch_release=0
if (( ! tests_only )); then
  [[ "${SOCIALHUB_TESTFLIGHT_BATCH:-}${SOCIALHUB_TESTFLIGHT_DIRECT:-}" == *1* ]] \
    || die "TestFlight releases are batched: run scripts/testflight-batch.sh request (after pushing) and end your turn; the chat is woken with the build number (AGENTS.md \"Batched TestFlight\")"
  [[ "${SOCIALHUB_TESTFLIGHT_BATCH:-}" == 1 ]] && batch_release=1
else
  # A short simulator check holds the Xcode lock only for a bounded time.
  mac_timeout_minutes="${SOCIALHUB_MAC_TIMEOUT_MINUTES:-90}"
fi

# --- 1. config ------------------------------------------------------------------------------------
[[ -r "$config" ]] || die "no config at $config (see apple/README.md \"TestFlight release\")"
# shellcheck disable=SC1090
source "$config"
for key in SSH_TARGET MAC_REPO DEVELOPMENT_TEAM ASC_KEY_ID ASC_ISSUER_ID ASC_KEY_PATH \
  SOCIALHUB_BUILD_KEYCHAIN SOCIALHUB_BUILD_KEYCHAIN_PASSWORD_FILE SOCIALHUB_MAC_XCODE_LOCK; do
  [[ -n "${!key:-}" ]] || die "$key is not set in $config"
done
# Lines "export NAME=value" for the Mac (stdin of the remote shell, never argv or the screen).
remote_env() {
  local key
  for key in DEVELOPMENT_TEAM ASC_KEY_ID ASC_ISSUER_ID ASC_KEY_PATH SOCIALHUB_BUILD_KEYCHAIN \
    SOCIALHUB_BUILD_KEYCHAIN_PASSWORD_FILE SOCIALHUB_MAC_XCODE_LOCK DEVELOPER_DIR SOCIALHUB_API_URL \
    SOCIALHUB_CLEANUP_REPOS SOCIALHUB_CLEANUP_BELOW_GB SOCIALHUB_CLEANUP_TARGET_GB SOCIALHUB_MIN_FREE_GB \
    SOCIALHUB_APPLE_CORE_FROM_BUILD DESERT_ANT_API_KEY; do
    [[ -n "${!key:-}" ]] && printf 'export %s=%q\n' "$key" "${!key}"
  done
  # A requested Simulator check of live flows: TEST_RUNNER_SH_* (e.g. SH_LIVE_UI_TESTS and the
  # permanent test account's SH_DEVICE_*) reach the test runner the same way, never argv.
  local name
  while IFS= read -r name; do
    printf 'export %s=%q\n' "$name" "${!name}"
  done < <(compgen -e | grep '^TEST_RUNNER_SH_' || true)
  printf 'export PATH="$HOME/.cargo/bin:$HOME/.local/bin:/opt/homebrew/bin:/usr/local/bin:$PATH"\n'
  printf '[[ -n "${DEVELOPER_DIR:-}" ]] || export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer\n'
  printf 'cd %q\n' "$MAC_REPO"
}
ssh_opts=(-o BatchMode=yes -o ConnectTimeout=15 -o ServerAliveInterval=30 -o ServerAliveCountMax=20)
on_mac() { ssh "${ssh_opts[@]}" "$SSH_TARGET" /bin/bash -s; }   # script on stdin

# --- 2. local commit + reachability -------------------------------------------------------------
git fetch --quiet origin main
sha="$(git rev-parse HEAD)"
git merge-base --is-ancestor "$sha" origin/main \
  || die "local HEAD ${sha:0:12} is not on origin/main: push it first (the Mac builds only pushed commits)"
[[ -z "$(git status --porcelain --untracked-files=no)" ]] \
  || say "note: local uncommitted changes are not part of the release (building ${sha:0:12})"
ssh "${ssh_opts[@]}" "$SSH_TARGET" true 2>/dev/null \
  || die "the Mac ($SSH_TARGET) is offline or asleep. Marco: wake the Mac and check that Tailscale is connected, then rerun"
say "Mac reachable; releasing commit ${sha:0:12}"

# --- release priority -----------------------------------------------------------------------------
# A batched release puts a marker next to the Xcode lock on the Mac. Simulator checks
# (--tests-only) wait while it exists (younger than 4 h), so they never take the Xcode lock during
# a release; a check that is already running finishes first (bounded by its 90 min timeout).
release_marker="$SOCIALHUB_MAC_XCODE_LOCK.release"
if (( batch_release )); then
  ssh "${ssh_opts[@]}" "$SSH_TARGET" "touch $(printf %q "$release_marker")" \
    || die "could not set the release marker on the Mac"
  trap 'ssh "${ssh_opts[@]}" "$SSH_TARGET" "rm -f $(printf %q "$release_marker")" >/dev/null 2>&1 || true' EXIT
elif (( tests_only )); then
  said=0
  while printf 'f=%q; [[ -e "$f" ]] && (( $(date +%%s) - $(stat -f %%m "$f") < 14400 ))\n' "$release_marker" | on_mac 2>/dev/null; do
    (( said )) || say "a batched TestFlight release is running on the Mac; this simulator check waits for it"
    said=1
    sleep 120
  done
fi

# --- 3. Mac checkout at exactly $sha ------------------------------------------------------------
# Under the Mac's Xcode lock, so it never moves the checkout under another chat's running build
# (that build's --expect-commit would also refuse a moved checkout).
say "moving the Mac checkout (waits for the Xcode lock while another Apple run is going)"
{
  remote_env
  printf 'sha=%q\n' "$sha"
  cat <<'MAC'
set -euo pipefail
generated=(':(exclude)apple/SocialHub/Info.plist' ':(exclude)apple/SocialHub/Info-macOS.plist')
git fetch --quiet origin
git cat-file -e "$sha^{commit}" 2>/dev/null || { echo "[mac] commit $sha not found after git fetch"; exit 1; }
git merge-base --is-ancestor "$sha" origin/main || { echo "[mac] $sha is not on origin/main"; exit 1; }
dirty="$(git status --porcelain -- . "${generated[@]}")"
ahead=0
if git symbolic-ref -q HEAD >/dev/null; then ahead="$(git rev-list --count origin/main..HEAD)"; fi
if [[ -n "$dirty" || "$ahead" != 0 ]]; then
  backup="backup/$(date -u +%Y%m%d-%H%M%S)"
  if [[ -n "$dirty" ]]; then
    git checkout -q -b "$backup"
    # Ignored files (the generated Info.plists) are never added by -A; naming them in a pathspec
    # would make git add fail.
    git add -A -- .
    git -c user.name="SocialHub release" -c user.email="release@localhost" commit -q --no-verify \
      -m "Local Mac changes saved before TestFlight release ${sha:0:12}"
  else
    git branch "$backup" HEAD
  fi
  echo "[mac] saved local commits/changes on branch $backup"
fi
git checkout -q --detach "$sha"
[[ "$(git rev-parse HEAD)" == "$sha" ]] || { echo "[mac] checkout failed"; exit 1; }
echo "[mac] checkout at ${sha:0:12}"
MAC
} | ssh "${ssh_opts[@]}" "$SSH_TARGET" "lockf -k -t 7200 $(printf %q "$SOCIALHUB_MAC_XCODE_LOCK") /bin/bash -s" \
  || die "could not move the Mac checkout ($MAC_REPO) to ${sha:0:12}"

# --- 4. build, test, upload on the Mac -----------------------------------------------------------
build="${SOCIALHUB_APPLE_RESUME_BUILD:-$(date -u +%Y%m%d%H%M)}"
[[ "$build" =~ ^[0-9]{1,18}$ ]] || die "build number must be digits"
[[ -z "${SOCIALHUB_APPLE_RESUME_BUILD:-}" ]] || mac_args+=(--resume-archives)
mkdir -p "$root/.local/apple-release"
log="$root/.local/apple-release/$build.log"
say "running scripts/apple-testflight.sh on the Mac (build $build); log: $log"
set +e
# The whole run holds the Xcode lock from here on: the checkout step above released it, and
# another chat's run that got the lock in between may have moved the checkout. Under the lock,
# put a clean checkout back on $sha before testing (local changes were saved in step 3).
{
  remote_env
  printf 'sha=%q\n' "$sha"
  cat <<'MAC'
export SOCIALHUB_XCODE_LOCK_HELD=1
if [[ "$(git rev-parse HEAD)" != "$sha" ]]; then
  if [[ -z "$(git status --porcelain -- . ':(exclude)apple/SocialHub/Info.plist' ':(exclude)apple/SocialHub/Info-macOS.plist')" ]]; then
    echo "[mac] another run moved the checkout while this one waited; back to ${sha:0:12}"
    git checkout -q --detach "$sha"
  fi
fi
MAC
  # Hold an idle-sleep assertion while the build runs. The Mac releases it when the script exits.
  printf 'exec /usr/bin/caffeinate -i scripts/apple-testflight.sh --no-pull --expect-commit %q --build %q' "$sha" "$build"
  # printf with no arguments would still print one empty quoted word.
  (( ${#mac_args[@]} )) && printf ' %q' "${mac_args[@]}"
  printf ' </dev/null\n'
} | { say "waiting for the Mac's Xcode lock (another Apple run may be going)"
      timeout --kill-after=60 "${mac_timeout_minutes}m" ssh "${ssh_opts[@]}" "$SSH_TARGET" "lockf -k -t 7200 $(printf %q "$SOCIALHUB_MAC_XCODE_LOCK") /bin/bash -s"; } 2>&1 | tee "$log"
status=("${PIPESTATUS[@]}")
(( status[1] == 124 || status[1] == 137 )) \
  && die "the Mac step did not finish within ${mac_timeout_minutes} min (lock wait + build + upload; SOCIALHUB_MAC_TIMEOUT_MINUTES); last lines in $log. Check the Mac: pgrep -fl apple-testflight.sh"
set -e
# Copy the newest mac-check results back (small files only; build products and result bundles stay).
results="$root/.local/apple-release/$build"
mkdir -p "$results"
{
  remote_env
  cat <<'MAC'
d="$(ls -dt apple/build/mac-check-* 2>/dev/null | head -1)"
[[ -n "$d" ]] || exit 0
COPYFILE_DISABLE=1 tar -C "$d" --exclude dd --exclude dd-mac --exclude '*.xcresult' --exclude 'web/node_modules' -cf - .
MAC
} | on_mac 2>/dev/null | tar -xf - -C "$results" 2>/dev/null \
  && say "mac-check results: $results" || say "could not copy the mac-check results back"
if (( status[1] != 0 )); then
  (( status[1] == 255 )) && say "the SSH connection failed or dropped (Mac asleep/offline?)"
  die "the Mac release script failed (exit ${status[1]}); see the FAILED/hint lines above and $log (Mac logs: $MAC_REPO/apple/build/testflight-$build/)"
fi
(( tests_only )) && { say "tests passed on the Mac (--tests-only), commit ${sha:0:12}; results: $results"; exit 0; }
(( upload )) || { say "archives verified on the Mac, nothing uploaded (--no-upload)"; exit 0; }
version="$(awk -F'"' '/MARKETING_VERSION:/ { print $2; exit }' apple/project.yml)"
(( wait )) || { say "uploaded SocialHub $version ($build), commit ${sha:0:12}; not waiting for processing (--no-wait)"; exit 0; }

# --- 5. App Store Connect processing ---------------------------------------------------------------
platforms=""
(( ios )) && platforms="IOS"
(( mac )) && platforms="${platforms:+$platforms,}MAC_OS"
asc() { # extra args for asc-build-status; prints its JSON lines, returns its exit code
  {
    remote_env
    printf 'bin=apple/build/asc-build-status\n'
    printf '[[ -x "$bin" ]] || { mkdir -p apple/build; lockf -k -t 1800 "$SOCIALHUB_MAC_XCODE_LOCK" xcrun swiftc -O -o "$bin" apple/scripts/asc-build-status.swift >&2; }\n'
    printf 'exec "$bin" --bundle-id dev.socialhub.app --build %q --platforms %q' "$build" "$platforms"
    (( $# )) && printf ' %q' "$@"
    printf ' </dev/null\n'
  } | on_mac
}
say "waiting for App Store Connect to process build $build ($platforms), up to $wait_minutes min"
deadline=$(( $(date +%s) + wait_minutes * 60 ))
result="" rc=3
while :; do
  set +e
  result="$(asc 2> >(sed 's/^/[asc] /' >&2))"
  rc=$?
  set -e
  [[ -n "$result" ]] && say "$(tr '\n' ' ' <<<"$result")"
  case "$rc" in
    0) break ;;
    4) die "App Store Connect rejected the build (INVALID/FAILED); see the email from App Store Connect" ;;
    2) die "App Store Connect: API key rejected, no permission, or no app record (see [asc] lines)" ;;
    3|1|255) ;;   # still processing, or a transient network/SSH error
    *) say "unexpected status $rc" ;;
  esac
  (( $(date +%s) < deadline )) || { say "timed out after $wait_minutes min; check App Store Connect > TestFlight later"; exit 3; }
  sleep 60
done
asc --whats-new apple/TESTFLIGHT_NOTES.md 2> >(sed 's/^/[asc] /' >&2) >/dev/null || say "What to Test not set: paste apple/TESTFLIGHT_NOTES.md in App Store Connect"
grep -q MISSING_EXPORT_COMPLIANCE <<<"$result" \
  && say "App Store Connect asks for export compliance: answer it (apple/README.md \"Export compliance\") before testers can install"
say "done: SocialHub $version ($build), commit ${sha:0:12}, processed: $platforms"
say "App Store Connect > Apps > SocialHub > TestFlight (iOS and macOS builds); testers install with the TestFlight app"
