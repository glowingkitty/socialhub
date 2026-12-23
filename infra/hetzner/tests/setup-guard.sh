#!/usr/bin/env bash
# setup.sh must never write an AllowUsers line that locks the operator host's root SSH out, and
# provision.sh must always pass the operator's address. Runs without a VM (the guard comes before
# setup.sh's root check).
set -euo pipefail
kit="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
work="$(mktemp -d)"; trap 'rm -rf -- "$work"' EXIT
guard="$work/kit-guard"; mkdir -p "$guard"; cp "$kit/setup.sh" "$guard/"; echo "ssh-ed25519 AAAA test" > "$guard/admin-authorized-key"
set +e; out=$(bash "$guard/setup.sh" --host example.org 2>&1); code=$?; set -e
[[ $code == 2 && $out == *"--root-from"* ]] || { echo "setup.sh without --root-from: $code $out" >&2; exit 1; }
set +e; out=$(bash "$guard/setup.sh" --host example.org --root-from 'x; rm' 2>&1); code=$?; set -e
[[ $code == 2 ]] || { echo "setup.sh accepted a bad --root-from" >&2; exit 1; }
if [[ $EUID -ne 0 ]]; then
  set +e; out=$(bash "$guard/setup.sh" --host example.org --root-from 192.0.2.1 2>&1); code=$?; set -e
  [[ $code == 1 && $out == *"run as root"* ]] || { echo "setup.sh guard blocked a valid --root-from: $code $out" >&2; exit 1; }
fi
grep -q -- "setup.sh --host '\$api_host' --root-from '\$root_from'" "$kit/provision.sh" || { echo "provision.sh does not pass --root-from" >&2; exit 1; }
echo "setup guard: ok"
