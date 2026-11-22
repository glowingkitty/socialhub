#!/usr/bin/env bash
# Tell the owner on Discord, in one compact push, that a chat is done or needs input.
#
#   scripts/discord-notify.sh done --summary "One short sentence with the result." [--title T] [--dry-run] [--force]
#   scripts/discord-notify.sh ask  --question "Decision needed?" [--recommendation "…"] [--title T] [--dry-run] [--force]
#   scripts/discord-notify.sh check     # which webhook key/source would be used (never the URL)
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
summary="" question="" recommendation="" title="${CLAUDE_CHAT_TITLE:-SocialHub}" dry_run=0 force=0
while [[ $# -gt 0 ]]; do
  case "$1" in
    --summary) summary="${2:-}"; shift 2 ;;
    --question) question="${2:-}"; shift 2 ;;
    --recommendation) recommendation="${2:-}"; shift 2 ;;
    --title) title="${2:-}"; shift 2 ;;
    --dry-run) dry_run=1; shift ;;
    --force) force=1; shift ;;
    *) die "unknown option $1" ;;
  esac
done

case "$command" in
  check) find_webhook; echo "Discord webhook: $webhook_source"; exit 0 ;;
  done) [[ -n "$summary" ]] || die "done needs --summary"; icon="✅"; limit=$SUMMARY_MAX; body="$(printf '%s' "$summary" | scrub | clean)" ;;
  ask) [[ -n "$question" ]] || die "ask needs --question"; icon="❓"; limit=$ASK_MAX
       body="$(printf '%s' "$question" | scrub | clean)"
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

if (( dry_run )); then printf '%s\n' "$message"; exit 0; fi

chat="${CLAUDE_CODE_SESSION_ID:-}"
[[ -n "$chat" ]] || die "CLAUDE_CODE_SESSION_ID is not set; cannot identify this chat"
mkdir -p "$state"
marker="$state/$chat-$command.json"
now="$(date +%s)"
if (( ! force )) && [[ -f "$marker" ]]; then
  last="$(jq -r '.ts // 0' "$marker" 2>/dev/null || echo 0)"
  (( now - ${last%.*} < RATE_LIMIT )) && die "this chat already sent a $command push in the last 20 minutes (use --force)"
fi

find_webhook
payload="$(jq -cn --arg content "$message" '{content: $content, allowed_mentions: {parse: []}}')"
response=""
for delay in 2 5 0; do
  # The URL goes to curl through a config pipe, never through argv or output.
  response="$(printf '%s' "$payload" | curl -sS --max-time 30 -X POST \
      -H 'Content-Type: application/json' -H 'User-Agent: SocialHub-Notify/1.0' \
      --data-binary @- -K <(printf 'url = "%s"\n' "${webhook_url}$( [[ "$webhook_url" == *\?* ]] && echo '&' || echo '?')wait=true") 2>/dev/null || true)"
  [[ -n "$(printf '%s' "$response" | jq -r '.id // empty' 2>/dev/null)" ]] && break
  response=""
  (( delay > 0 )) && sleep "$delay"
done
[[ -n "$response" ]] || die "Discord delivery was not confirmed after 3 attempts"

jq -cn --argjson ts "$now" --arg at "$(date -u +%Y-%m-%dT%H:%M:%SZ)" --arg kind "$command" --arg chat "$chat" \
  --arg title "$title" --arg text "$message" --arg source "${webhook_source%@*}" \
  '{ts: $ts, at: $at, kind: $kind, chat_id: $chat, title: $title, text: $text, webhook_key: $source}' >> "$state/pushes.jsonl"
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
