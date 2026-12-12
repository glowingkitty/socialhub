#!/usr/bin/env bash
# Report proposed removals. --apply stages only the listed files for removal and audits the tree.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

case "${1:-}" in
  '') apply=false ;;
  --apply) apply=true ;;
  *) printf 'Usage: %s [--apply]\n' "$0" >&2; exit 2 ;;
esac
[[ $# -le 1 ]] || exit 2

manifest=docs/reports/media-remove.txt
allowlist=docs/reports/media-allowlist.txt
media_pattern='\.(png|jpe?g|gif|webp|avif|svg|mp4|webm|mov|ttf|otf|woff2?|mp3|wav|ogg|m4a|ico|icns|pdf|vtt)$'
removals=()
while IFS= read -r path; do
  [[ -n "$path" && "$path" != \#* ]] || continue
  case "$path" in
    frontend/static/images/*|frontend/static/media/*|frontend/static/stickers/*|frontend/static/proof/*|\
    frontend/src/lib/demo-media-files.ts|apple/SocialHub/Resources/Media/*|\
    docs/design/watch-wireframes/*.png|docs/reports/misuse-threat-assessment-summary.pdf|\
    docs/reports/naming-round-4.pdf|docs/reports/naming-round-5.pdf|\
    apple/SocialHub/Resources/Assets.xcassets/Photos/*.imageset/*|\
    apple/SocialHub/Resources/Assets.xcassets/Stickers/*.imageset/*) ;;
    *) printf 'Invalid manifest path: %s\n' "$path" >&2; exit 2 ;;
  esac
  [[ "$path" != *'/../'* && "$path" != *'/./'* ]] || exit 2
  if git --literal-pathspecs ls-files --error-unmatch -- "$path" >/dev/null 2>&1; then
    removals+=("$path")
  fi
done < "$manifest"

if "$apply"; then
  if (( ${#removals[@]} )); then git --literal-pathspecs rm -- "${removals[@]}"; fi
else
  printf 'Dry run. Would stage %s paths for removal.\n' "${#removals[@]}"
  if (( ${#removals[@]} )); then printf '  %s\n' "${removals[@]}"; fi
fi

scan_status=0
unexpected_media="$(git ls-files | rg -i "$media_pattern" | rg -vxF -f "$manifest" -f "$allowlist" || [[ $? -eq 1 ]])"
if [[ -n "$unexpected_media" ]]; then
  printf '\nMedia missing from the inventory manifests:\n%s\n' "$unexpected_media"
  scan_status=1
fi
sensitive_files="$(git ls-files | rg '(^|/)(\.env($|\.)|\.local/|\.tools/|test-results/)' | rg -v '(^|/)\.env\.example$' || [[ $? -eq 1 ]])"
if [[ -n "$sensitive_files" ]]; then
  printf '\nReview tracked local or environment files:\n%s\n' "$sensitive_files"
  scan_status=1
fi

# Report paths only. A dedicated history scan is also required before public release.
scan_patterns='https?://((canary|ptb)\.)?discord(app)?\.com/api/webhooks/[0-9]+/|-----BEGIN ([A-Z0-9]+ )*PRIVATE KEY-----|gh[pousr]_[A-Za-z0-9]{30,}|github_pat_[A-Za-z0-9_]{30,}|(^|[^[:alnum:]_-])sk-[A-Za-z0-9_-]{30,}|/home/superdev|/tmp/claude-[0-9]+|/home/user/socialhub'
# Strip only the exact synthetic URL in each reviewed fixture. A different
# endpoint or a credential elsewhere on the same line still fails the scan.
scan_results="$(
  { git grep --cached -IniE -e "$scan_patterns" -- . ':!scripts/prepare-public.sh' || [[ $? -eq 1 ]]; } |
    sed -E '
      /^crates\/socialhub-server\/src\/crosspost\/direct\.rs:[0-9]+:/s@https://discord\.com/api/webhooks/12345/synthetic_webhook_token"@"@
      /^frontend\/scripts\/proof-steps\/direct-channels\.mjs:[0-9]+:/s@https://discord\.com/api/webhooks/123456789/synthetic-webhook"@"@
      /^frontend\/tests\/components\/crosspost\.spec\.ts:[0-9]+:/s@https://discord\.com/api/webhooks/1234567890/synthetic-webhook-secret([^[:alnum:]_-]|$)@\1@
    ' |
    { rg -i -e "$scan_patterns" || [[ $? -eq 1 ]]; } |
    sed -E 's/:[0-9]+:.*$//' | sort -u
)"
if [[ -n "$scan_results" ]]; then
  printf '%s\n' "$scan_results"
  printf 'Review the paths above for secrets, webhook URLs or dev-server details.\n'
  scan_status=1
fi

printf '\nReview unresolved media origins and follow docs/open-source-checklist.md.\n'
printf 'Scan the proposed public history for secrets, media and private details before publishing. This command does not modify history.\n'
if "$apply"; then exit "$scan_status"; fi
