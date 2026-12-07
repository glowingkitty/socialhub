#!/usr/bin/env bash
# Tell the owner on Discord, in one compact push, that a chat is done or needs input.
#
#   scripts/discord-notify.sh done --summary "One short sentence with the result." --attach shot.png --attach clip.mp4 [--title T] [--dry-run] [--force]
#   scripts/discord-notify.sh ask  --question "Decision needed?" [--recommendation "…"] [--title T] [--dry-run] [--force]
#   scripts/discord-notify.sh check     # which webhook key/source would be used (never the URL)
#   scripts/discord-notify.sh pdf-password   # reads a review PDF password from stdin, no lifecycle marker
#
# Proof (owner rule, 23 Nov 2026; modelled on OpenMates scripts/push_proof.py): --attach FILE
# (repeatable) sends screenshots (.png .jpg .jpeg .webp .gif), videos (.mp4 .webm .mov) and PDF reports as real
# Discord files with the push, at most 10 files and ~9.5 MB in total (the webhook limit). A large
# screenshot is re-encoded as JPEG and scaled down, a large video re-encoded with ffmpeg (H.264,
# at most 1280 px, then 720 px); a file that still does not fit is refused. Every `done` push
# needs at least one screenshot or video; work with nothing visual to show (research, backend,
# docs, tooling) passes --no-proof "<why>", which adds a loud "No screenshot or video" line.
# Collect proof with frontend/scripts/proof-capture.mjs (web) and, for Apple, simulator or device
# captures made on Marco's Mac (apple/README.md); there is no Apple CI.
# Attachments go only to the owner's private channel; compressed copies are deleted afterwards.
#
# Same format and limits as the OpenMates agent push (scripts/agent_question.py there):
#   ✅ <short chat title>: <result>                       done: at most 110 characters
#   ❓ <short chat title>: <question> Recommendation: …   ask: at most 120 characters
# Links count as one character; the title is cut to 30. Markdown and icons you wrote are
# stripped (exactly one icon is added); secrets and personal data are scrubbed before
# anything is sent or logged. Too-long text is rejected with exit 1: rewrite it shorter.
# One push of each kind per chat per 20 minutes unless --force. Send exactly one push when a
# chat finishes (done) or is blocked on the owner (ask), never for progress.
#
# Webhook: the first set key of DISCORD_WEBHOOK_AGENT_QUESTIONS, DISCORD_WEBHOOK_DAILY_MEETING,
# DISCORD_WEBHOOK_DEV_NIGHTLY, looked up in the environment, then this repo's .env (gitignored),
# then $DISCORD_ENV_FALLBACK (default: a sibling OpenMates checkout's .env, so the existing
# configuration is reused without copying the secret). The URL is never printed, logged or put
# on a command line. Confirmed pushes are logged to .local/discord/pushes.jsonl. Each confirmed
# push also writes the chat-lifecycle done/question marker and push-log line in the same format
# as OpenMates' agent_question.py (into $OPENMATES_ROOT, default ../OpenMates, gitignored logs/),
# so the dev server's chat supervisor counts it exactly like an OpenMates push.
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
state="$root/.local/discord"
keys=(DISCORD_WEBHOOK_AGENT_QUESTIONS DISCORD_WEBHOOK_DAILY_MEETING DISCORD_WEBHOOK_DEV_NIGHTLY)
fallback="${DISCORD_ENV_FALLBACK:-$root/../OpenMates/.env}"
SUMMARY_MAX=110 ASK_MAX=120 TITLE_MAX=30 RATE_LIMIT=1200

die() { echo "discord-notify: $*" >&2; exit 1; }
command -v jq >/dev/null || die "jq is required"
command -v curl >/dev/null || die "curl is required"

# value_from FILE KEY: KEY's value from a dotenv file (quotes removed), empty when absent.
value_from() {
  [[ -f "$1" ]] || return 0
  sed -n -E "s/^[[:space:]]*$2[[:space:]]*=[[:space:]]*//p" "$1" | tail -n 1 | sed -E "s/^['\"]//; s/['\"][[:space:]]*$//"
}
# Sets webhook_url and webhook_source (key@source) without printing the value.
find_webhook() {
  local key value source
  for key in "${keys[@]}"; do
    for source in env repo fallback; do
      case $source in
        env) value="${!key:-}" ;;
        repo) value="$(value_from "$root/.env" "$key")" ;;
        fallback) value="$(value_from "$fallback" "$key")" ;;
      esac
      if [[ -n "$value" ]]; then webhook_url="$value"; webhook_source="$key@$source"; return 0; fi
    done
  done
  die "no Discord webhook configured (${keys[*]}) in the environment, $root/.env or $fallback"
}

# scrub: remove webhook URLs, private keys, emails, JWTs, bearer tokens, API keys,
# NAME=value values and long random tokens outside links; collapse whitespace.
scrub() {
  sed -E \
    -e 's#https?://(canary\.|ptb\.)?discord(app)?\.com/api/webhooks/[^[:space:]]+#[removed]#g' \
    -e 's#-----BEGIN [A-Z ]*PRIVATE KEY-----.*#[removed]#g' \
    -e 's#[[:alnum:]._%+-]+@[[:alnum:]-]+(\.[[:alnum:]-]+)+#[removed]#g' \
    -e 's#eyJ[[:alnum:]_-]{5,}\.[[:alnum:]_-]{5,}\.[[:alnum:]_-]{5,}#[removed]#g' \
    -e 's#[Bb]earer[[:space:]]+[[:alnum:]._~+/=-]{12,}#[removed]#g' \
    -e 's#(sk|pk|rk|ghp|gho|ghu|ghs|ghr|github_pat|glpat|xox[abprs])[-_][[:alnum:]_-]{16,}#[removed]#g' \
    -e 's#\b([A-Z][A-Z0-9_]{3,})=[^[:space:].<][^[:space:]]*#\1=[removed]#g' \
  | awk '{
      out = ""
      for (i = 1; i <= NF; i++) {
        w = $i
        if (w !~ /^https?:\/\// && w ~ /[A-Za-z0-9_-]{32,}/ && w !~ /^[a-z0-9]+([_-][a-z0-9]+)+$/) w = "[removed]"
        out = out (i > 1 ? " " : "") w
      }
      print out
    }'
}
# clean: strip markdown, icons the caller wrote and list markers; links stay whole.
clean() {
  sed -E \
    -e 's/\[([^]]+)\]\(([^)]+)\)/\1 \2/g' \
    -e 's/\*\*|__|`//g' \
    -e 's/^[[:space:]]*(#+|>)[[:space:]]+//' \
    -e 's/(✅|❓|🚨|⚠️|⚠|✔️|✔|☑️|❗|❌|🔴|🟢)//g' \
    -e 's/^[[:space:]]*([-•]|[0-9]+[.)])[[:space:]]+//' \
  | tr '\n' ' ' | sed -E 's/[[:space:]]+/ /g; s/^ //; s/ $//'
}
# visible_length: characters with each link counted as one.
visible_length() { printf '%s' "$1" | sed -E 's#https?://[^[:space:]<>"]+#L#g' | awk '{ print length($0) }'; }

command="${1:-}"; shift || true
summary="" question="" recommendation="" title="${CLAUDE_CHAT_TITLE:-SocialHub}" dry_run=0 force=0 no_proof=""
attach=()
while [[ $# -gt 0 ]]; do
  case "$1" in
    --summary) summary="${2:-}"; shift 2 ;;
    --question) question="${2:-}"; shift 2 ;;
    --recommendation) recommendation="${2:-}"; shift 2 ;;
    --title) title="${2:-}"; shift 2 ;;
    --dry-run) dry_run=1; shift ;;
    --force) force=1; shift ;;
    --attach) attach+=("${2:-}"); shift 2 ;;
    --no-proof) no_proof="${2:-}"; shift 2 ;;
    *) die "unknown option $1" ;;
  esac
done

case "$command" in
  check) find_webhook; echo "Discord webhook: $webhook_source"; exit 0 ;;
  pdf-password)
    set +x
    (( ! dry_run )) || die "password delivery has no dry-run mode"
    [[ ! -t 0 ]] || die "supply the review PDF password on stdin"
    IFS= read -r password || die "missing review PDF password"
    [[ "$password" =~ ^[A-Za-z0-9_-]{20,64}$ ]] || die "invalid review PDF password format"
    find_webhook
    delimiter='?'
    [[ "$webhook_url" != *\?* ]] || delimiter='&'
    response="$(printf '%s' "$password" |
      jq -Rs '{content: ("Password for the SocialHub TestFlight reviewer PDF: " + .), allowed_mentions: {parse: []}}' |
      curl -fsS --max-time 30 --data-binary @- -H 'Content-Type: application/json' \
        -K <(printf 'url = "%s%swait=true"\n' "$webhook_url" "$delimiter") 2>/dev/null)" ||
      die "separate review PDF password delivery was not confirmed"
    unset password
    jq -e '.id' >/dev/null <<< "$response" || die "separate review PDF password delivery was not confirmed"
    echo "Separate review PDF password message confirmed."
    exit 0 ;;
  done) [[ -n "$summary" ]] || die "done needs --summary"; icon="✅"; limit=$SUMMARY_MAX; body="$(printf '%s' "$summary" | scrub | clean)" ;;
  ask) [[ -n "$question" ]] || die "ask needs --question"; icon="❓"; limit=$ASK_MAX
       body="$(printf '%s' "$question" | scrub | clean)"
       # Owner decision (23 Nov 2026): GitHub Actions stays disabled and is not paid for; tests run
       # in E2B (scripts/e2b.sh). Questions about Actions, CI billing or minutes are already answered.
       if grep -qiE 'github ?actions|billing|spending limit|actions minutes|ci minutes|macos runner|ci (is )?(blocked|red|failing|queued)|enable (the )?ci' <<<"$question $recommendation"; then
         die "GitHub Actions is disabled by owner decision and will not be paid for; don't ask about it. Run the suite with scripts/e2b.sh and finish with a done push (AGENTS.md \"Testing and CI\")."
       fi
       # Owner rule (4 Dec 2026): routine housekeeping (killing crashed, hung or stale processes, test
       # runners, simulators, build or test sessions and dead terminal panes; freeing dead test accounts
       # on staging; the safe Mac cache cleanup; go/continue after Marco said yes) is answered by the dev
       # coordinator's question policy, never pushed. Its own escalations set OPENMATES_COORDINATOR_ESCALATION.
       connector="${OPENMATES_DEV_CONNECTOR:-$root/../openmates-dev-mcp}"
       if [[ -z "${OPENMATES_COORDINATOR_ESCALATION:-}" && -f "$connector/broker/question_policy.py" ]]; then
         log_flag=(--log); (( dry_run )) && log_flag=()
         decision="$(cd "$connector" && timeout 20 python3 -m broker.question_policy check --question "$question" \
           --recommendation "$recommendation" --title "$title" --chat "${CLAUDE_CODE_SESSION_ID:-}" "${log_flag[@]}" \
           2>/dev/null | tail -n 1)" || decision=""
         if [[ "$(jq -r '.action // empty' <<<"$decision" 2>/dev/null)" == auto ]]; then
           die "Not sent: routine housekeeping the coordinator answers itself (owner rule, 4 Dec). Answer: $(jq -r '.reply' <<<"$decision") It is logged in Marco's digest; mention it in your done push."
         fi
       fi
       if [[ -n "$recommendation" ]]; then
         [[ "$body" =~ [.?!…]$ ]] || body="$body."
         body="$body Recommendation: $(printf '%s' "$recommendation" | scrub | clean)"
       fi ;;
  *) sed -n '2,8p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//' >&2; exit 2 ;;
esac

title="$(printf '%s' "$title" | scrub | clean)"
(( ${#title} > TITLE_MAX )) && title="${title:0:$((TITLE_MAX - 1))}…"
length="$(visible_length "$body")"
(( length <= limit )) || die "text is $length characters (limit $limit, links count as one). Rewrite it as one shorter sentence."
message="$icon $title: $body"

# --- Proof attachments -------------------------------------------------------------------
IMAGE_RE='\.(png|jpe?g|webp|gif)$' VIDEO_RE='\.(mp4|webm|mov)$' DOC_RE='\.pdf$'
MAX_FILES=10 MESSAGE_BYTES=$((9 * 1024 * 1024 + 512 * 1024)) IMAGE_MAX_BYTES=$((4 * 1024 * 1024))
visual=0
(( ${#attach[@]} <= MAX_FILES )) || die "at most $MAX_FILES attachments per push (got ${#attach[@]})"
for file in "${attach[@]}"; do
  [[ -f "$file" ]] || die "attachment not found: $file"
  case "$file" in *"/.auth"*|*ci-private*|*/.env*|.env*) die "refusing to attach a private path: $file" ;; esac
  lower="$(printf '%s' "$file" | tr '[:upper:]' '[:lower:]')"
  if [[ "$lower" =~ $IMAGE_RE || "$lower" =~ $VIDEO_RE ]]; then visual=1
  elif [[ "$lower" =~ $DOC_RE ]]; then :  # documents (reports) ride along but are not proof
  else die "unsupported attachment (screenshots, videos and PDF documents only): $file"; fi
done
if [[ "$command" == done ]] && (( ! visual )); then
  [[ -n "$no_proof" ]] || die "a done push needs proof: --attach a screenshot or video of the result (AGENTS.md \"Proof on Discord\"), or --no-proof \"<why>\" for work with nothing visual to show"
fi
if [[ -n "$no_proof" ]] && (( ! visual )); then
  reason="$(printf '%s' "$no_proof" | scrub | clean)"
  message="$message"$'\n'"⚠️ No screenshot or video: ${reason:0:160}"
fi

if (( dry_run )); then
  printf '%s\n' "$message"
  for file in "${attach[@]}"; do printf '[attached: %s]\n' "$(basename "$file")"; done
  exit 0
fi

chat="${CLAUDE_CODE_SESSION_ID:-}"
[[ -n "$chat" ]] || die "CLAUDE_CODE_SESSION_ID is not set; cannot identify this chat"
mkdir -p "$state"
marker="$state/$chat-$command.json"
now="$(date +%s)"
if (( ! force )) && [[ -f "$marker" ]]; then
  last="$(jq -r '.ts // 0' "$marker" 2>/dev/null || echo 0)"
  (( now - ${last%.*} < RATE_LIMIT )) && die "this chat already sent a $command push in the last 20 minutes (use --force)"
fi

# Fit the attachments into one message: re-encode large screenshots/videos (temporary copies).
work=""
cleanup() { [[ -n "$work" ]] && rm -r -- "$work"; return 0; }
trap cleanup EXIT
prepared=()
if (( ${#attach[@]} )); then
  command -v ffmpeg >/dev/null || die "ffmpeg is required to prepare attachments"
  work="$(mktemp -d "${TMPDIR:-/tmp}/discord-proof.XXXXXX")"
  size_of() { stat -c %s "$1"; }
  used=0 index=0
  for file in "${attach[@]}"; do
    index=$((index + 1))
    lower="$(printf '%s' "$file" | tr '[:upper:]' '[:lower:]')"
    name="$(basename "$file")"
    out="$work/$index-$name" left=$((MESSAGE_BYTES - used))
    cp -- "$file" "$out"
    if [[ "$lower" =~ $DOC_RE ]]; then
      :  # PDFs are sent as they are
    elif [[ "$lower" =~ $IMAGE_RE ]]; then
      for side in 2560 1920 1440 1080 720; do
        (( $(size_of "$out") <= IMAGE_MAX_BYTES && $(size_of "$out") <= left )) && break
        out="$work/$index-${name%.*}-$side.jpg"
        ffmpeg -loglevel error -y -i "$file" -vf "scale='min($side,iw)':-2" -q:v 5 "$out" </dev/null || die "could not re-encode $name"
      done
    else
      for pass in "1280 30" "720 36"; do
        (( $(size_of "$out") <= left )) && break
        width="${pass% *}" crf="${pass#* }"
        out="$work/$index-${name%.*}-$width.mp4"
        ffmpeg -loglevel error -y -i "$file" -vf "scale='min($width,iw)':-2,fps=30" -c:v libx264 -preset veryfast \
          -crf "$crf" -pix_fmt yuv420p -an -movflags +faststart "$out" </dev/null || die "could not re-encode $name"
      done
    fi
    (( $(size_of "$out") <= left )) || die "$name does not fit into the push (${left} bytes left of ~9.5 MB): attach fewer or shorter files"
    used=$((used + $(size_of "$out")))
    prepared+=("$out")
  done
fi

find_webhook
payload="$(jq -cn --arg content "$message" '{content: $content, allowed_mentions: {parse: []}}')"
response=""
form=()
for i in "${!prepared[@]}"; do
  file="${prepared[$i]}"
  case "$(printf '%s' "$file" | tr '[:upper:]' '[:lower:]')" in
    *.png) type=image/png ;; *.jpg|*.jpeg) type=image/jpeg ;; *.webp) type=image/webp ;; *.gif) type=image/gif ;;
    *.mp4) type=video/mp4 ;; *.webm) type=video/webm ;; *.mov) type=video/quicktime ;; *.pdf) type=application/pdf ;; *) type=application/octet-stream ;;
  esac
  # The upload name drops the ordering prefix of the temporary copy.
  form+=(-F "files[$i]=@$file;type=$type;filename=$(basename "$file" | sed -E 's/^[0-9]+-//')")
done
for delay in 2 5 0; do
  # The URL goes to curl through a config pipe, never through argv or output.
  url_config="$(printf 'url = "%s"\n' "${webhook_url}$( [[ "$webhook_url" == *\?* ]] && echo '&' || echo '?')wait=true")"
  if (( ${#prepared[@]} )); then
    response="$(curl -sS --max-time 120 -X POST -H 'User-Agent: SocialHub-Notify/1.0' \
        --form-string "payload_json=$payload" "${form[@]}" -K <(printf '%s\n' "$url_config") 2>/dev/null || true)"
  else
    response="$(printf '%s' "$payload" | curl -sS --max-time 30 -X POST \
        -H 'Content-Type: application/json' -H 'User-Agent: SocialHub-Notify/1.0' \
        --data-binary @- -K <(printf '%s\n' "$url_config") 2>/dev/null || true)"
  fi
  [[ -n "$(printf '%s' "$response" | jq -r '.id // empty' 2>/dev/null)" ]] && break
  response=""
  (( delay > 0 )) && sleep "$delay"
done
[[ -n "$response" ]] || die "Discord delivery was not confirmed after 3 attempts"
message_id="$(jq -r '.id' <<< "$response")"
channel_id="$(jq -r '.channel_id // empty' <<< "$response")"
attached_names="$(printf '%s' "$response" | jq -c '[.attachments[]?.filename]' 2>/dev/null || echo '[]')"
(( ${#prepared[@]} == 0 )) || [[ "$attached_names" != "[]" ]] || die "Discord accepted the message but no attachment arrived"

jq -cn --argjson ts "$now" --arg at "$(date -u +%Y-%m-%dT%H:%M:%SZ)" --arg kind "$command" --arg chat "$chat" \
  --arg title "$title" --arg text "$message" --arg source "${webhook_source%@*}" --argjson files "${attached_names:-[]}" \
  --arg no_proof "$no_proof" --arg message_id "$message_id" --arg channel_id "$channel_id" \
  '{ts: $ts, at: $at, kind: $kind, chat_id: $chat, title: $title, text: $text, webhook_key: $source, discord_message_id: $message_id, discord_channel_id: $channel_id, proof: {files: $files, no_proof: $no_proof}}' >> "$state/pushes.jsonl"
jq -cn --argjson ts "$now" --arg text "$message" '{ts: $ts, text: $text}' > "$marker"

# Done-signal (owner decision, 22 Nov 2026): the dev server's chat-lifecycle supervisor
# recognises a chat as done / waiting on Marco only by the marker that OpenMates'
# agent_question.py writes. Write the same marker and push-log line, in the same format, into
# that checkout's gitignored logs/ (private dev-server state; nothing is committed there).
lifecycle_root="${OPENMATES_ROOT:-$root/../OpenMates}"
if [[ -d "$lifecycle_root/logs" ]]; then
  mkdir -p "$lifecycle_root/logs/claude-idle-chats/questions" "$lifecycle_root/logs/agent-questions"
  jq -cn --argjson ts "$now" --arg text "$body" --arg kind "$icon" \
    '{ts: $ts, question: $text, kind: $kind}' > "$lifecycle_root/logs/claude-idle-chats/questions/$chat.json"
  jq -cn --argjson ts "$now" --arg at "$(date -u +%Y-%m-%dT%H:%M:%SZ)" --arg kind "$command" --arg chat "$chat" \
    --arg title "$title" --arg asks "$body" --arg recommendation "$(printf '%s' "$recommendation" | scrub | clean)" --arg text "$message" \
    '{ts: $ts, at: $at, source: "discord_notify", kind: $kind, chat_id: $chat, title: $title, asks: $asks,
      recommendation: $recommendation, options: [], task: "", text: $text}' >> "$lifecycle_root/logs/agent-questions/pushes.jsonl"
else
  echo "discord-notify: warning: $lifecycle_root/logs not found; the chat lifecycle will not see this push" >&2
fi
[[ "$command" == done ]] && echo "Done push sent." || echo "Question sent."
