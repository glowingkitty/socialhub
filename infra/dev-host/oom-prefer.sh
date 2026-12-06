#!/usr/bin/env bash
# Dev host: make rebuildable build and preview processes the kernel OOM killer's first victims, so a
# memory spike kills a compiler or a dev server and never the zellij server that hosts every chat
# (6 Dec 2026, 16:12 UTC: the OOM killer took the `socialhub` zellij server, 3 GiB, and with it all
# SocialHub chats). Raising oom_score_adj needs no privileges and kills nothing by itself.
# Run every 30 s by the user timer socialhub-oom-prefer.timer (infra/dev-host/systemd/).
set -uo pipefail
score="${SOCIALHUB_OOM_PREFER_SCORE:-800}"
pattern='(^|/)(vite(\.js)?|esbuild|tsc|cargo|rustc|ld|ld\.lld|cc1|cc1plus|collect2|wasm-opt|wasm-bindgen|swift-frontend|swift-build|chrome|chromium|headless_shell|firefox|WebKitWebProcess|ffmpeg|playwright)( |$)'
for dir in /proc/[0-9]*; do
  [[ -O "$dir" ]] || continue
  read -r current < "$dir/oom_score_adj" 2>/dev/null || continue
  (( current >= score )) && continue
  cmd="$(tr '\0' ' ' < "$dir/cmdline" 2>/dev/null | cut -c1-300)"
  [[ -z "$cmd" ]] && continue
  # The program itself or a node script named like one (node …/vite/bin/vite.js).
  first="${cmd%% *}"; rest="${cmd#* }"; script="${rest%% *}"
  if [[ "$first" =~ $pattern || ( "${first##*/}" == node && "$script" =~ (vite|playwright|tsc|esbuild) ) ]]; then
    echo "$score" > "$dir/oom_score_adj" 2>/dev/null || true
  fi
done
