#!/usr/bin/env bash
# Run on the cutover VM, with the exact labelled image already loaded.
set -euo pipefail
revision="${1:?revision}"
[[ "$revision" =~ ^[0-9a-f]{40}$ ]]
grep -qF 'SOCIALHUB_BACKEND_IMAGE_TAG' /opt/socialhub/compose.yaml
exec 9>/run/socialhub-backend-deploy.lock
flock 9
[[ "$(docker image inspect -f '{{index .Config.Labels "dev.socialhub.revision"}}' "socialhub-server:$revision")" == "$revision" ]]
export SOCIALHUB_BACKEND_IMAGE_TAG="$revision"
# This script arrives on stdin (`ssh … bash -s`), and `compose run` reads stdin: without /dev/null it
# swallowed the rest, so the database moved on and the old version kept running (found 25 Dec 2026).
socialhub-compose run --rm --no-deps migrate </dev/null
umask 077
config=/etc/socialhub/image.env
temp="$(mktemp /etc/socialhub/image.env.XXXXXX)"
sed '/^SOCIALHUB_BACKEND_IMAGE_TAG=/d' "$config" > "$temp"
printf 'SOCIALHUB_BACKEND_IMAGE_TAG=%s\n' "$revision" >> "$temp"
mv "$temp" "$config"
socialhub-compose up -d --no-deps server worker </dev/null
