#!/usr/bin/env bash
# Runs INSIDE an E2B sandbox (started by scripts/staging-deploy.sh). Builds the staging images
# from infra/staging/Dockerfile exactly as the dev server used to, and saves them to one
# compressed archive the deploy script downloads. Never run it on the dev server.
#
#   bash scripts/e2b/staging-build.sh <server|web|server,web> <out.tar.zst>
#
# Build arguments come from the environment: SOCIALHUB_ORIGIN, SOCIALHUB_PUBLIC_API_URL,
# SOCIALHUB_APPLE_APP_IDS (all public values), SOCIALHUB_BUILD_REV (image label) and
# SOCIALHUB_TARGET_PLATFORM (the staging host's platform, default linux/arm64: the sandbox is
# x86_64, the dev server arm64; the Dockerfile cross-compiles, so nothing runs emulated).
set -euo pipefail
[[ "$HOME" == /home/user || -n "${E2B_SANDBOX:-}${E2B_SANDBOX_ID:-}" ]] \
  || { echo "staging-build.sh runs only inside the E2B sandbox; use scripts/staging-deploy.sh" >&2; exit 2; }
parts="${1:?parts}" out="${2:?output archive}"
rev="${SOCIALHUB_BUILD_REV:-unknown}"
platform="${SOCIALHUB_TARGET_PLATFORM:-linux/arm64}"

step() { printf '\n=== %s ===\n' "$*"; }
step "Docker"
sudo apt-get update -qq >/dev/null
sudo DEBIAN_FRONTEND=noninteractive apt-get install -y -qq docker.io zstd >/dev/null
(sudo dockerd >/tmp/dockerd.log 2>&1 &)
for _ in $(seq 1 60); do sudo docker info >/dev/null 2>&1 && break; sleep 1; done
sudo docker info >/dev/null || { tail -30 /tmp/dockerd.log; exit 1; }

images=()
build() { # $1 target, $2 tag, rest: build args
  local target="$1" tag="$2"; shift 2
  step "docker build --target $target --platform $platform ($rev)"
  # BuildKit (needed for FROM --platform=$BUILDPLATFORM); bookworm's docker.io has it built in.
  sudo DOCKER_BUILDKIT=1 docker build --progress=plain --platform "$platform" \
    -f infra/staging/Dockerfile --target "$target" \
    --label "dev.socialhub.revision=$rev" -t "$tag" "$@" .
  images+=("$tag")
}
[[ ",$parts," == *",server,"* ]] && build server "${SOCIALHUB_SERVER_IMAGE:-socialhub-staging-server:latest}"
[[ ",$parts," == *",web,"* ]] && build web socialhub-staging-web:latest \
  --build-arg "SOCIALHUB_ORIGIN=${SOCIALHUB_ORIGIN:?}" \
  --build-arg "SOCIALHUB_BUILD_REV=$rev" \
  --build-arg "SOCIALHUB_PUBLIC_API_URL=${SOCIALHUB_PUBLIC_API_URL:-}" \
  --build-arg "SOCIALHUB_APPLE_APP_IDS=${SOCIALHUB_APPLE_APP_IDS:-}"
[[ ${#images[@]} -gt 0 ]] || { echo "nothing to build: parts=$parts" >&2; exit 2; }

for image in "${images[@]}"; do
  arch="$(sudo docker image inspect -f '{{.Os}}/{{.Architecture}}' "$image")"
  [[ "$arch" == "$platform" ]] || { echo "$image is $arch, expected $platform" >&2; exit 1; }
done
step "docker save ${images[*]}"
mkdir -p "$(dirname "$out")"
sudo docker save "${images[@]}" | zstd -T0 -6 -q -o "$out"
ls -la "$out"
