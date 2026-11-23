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
scan_patterns='https?://((canary|ptb)\.)?discord(app)?\.com/api/webhooks/[0-9]+/|-----BEGIN ([A-Z0-9]+ )*PRIVATE KEY-----|gh[pousr]_[A-Za-z0-9]{30,}|github_pat_[A-Za-z0-9_]{30,}|sk-[A-Za-z0-9_-]{30,}|/home/superdev|/tmp/claude-[0-9]+|/home/user/socialhub'
if git grep --cached -IliE -e "$scan_patterns" -- . ':!scripts/prepare-public.sh'; then
  printf 'Review the paths above for secrets, webhook URLs or dev-server details.\n'
  scan_status=1
else
  grep_status=$?
  (( grep_status == 1 )) || exit "$grep_status"
fi

printf '\nReview unresolved media origins and follow docs/open-source-checklist.md.\n'
printf 'Scan the proposed public history for secrets, media and private details before publishing. This command does not modify history.\n'
if "$apply"; then exit "$scan_status"; fi
