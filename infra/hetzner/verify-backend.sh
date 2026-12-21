#!/usr/bin/env bash
# Read the revision from the images of both running containers, not from a tag.
set -euo pipefail
revision="${1:?revision}"
[[ "$revision" =~ ^[0-9a-f]{40}$ ]]
for service in server worker; do
  container="$(socialhub-compose ps -q "$service")"
  [[ -n "$container" ]]
  [[ "$(docker inspect -f '{{.State.Running}}' "$container")" == true ]]
  image="$(docker inspect -f '{{.Image}}' "$container")"
  actual="$(docker image inspect -f '{{index .Config.Labels "dev.socialhub.revision"}}' "$image")"
  [[ "$actual" == "$revision" ]]
  printf '%s %s\n' "$service" "$actual"
done
