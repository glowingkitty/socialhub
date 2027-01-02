# syntax=docker/dockerfile:1
# Built in E2B (x86_64) for the arm64 staging host (scripts/staging-deploy.sh, owner rule
# 6 Dec 2026): the build stages run on the build machine ($BUILDPLATFORM) and cross-compile the
# server for $TARGETPLATFORM; the runtime stages only COPY, so no emulation is needed. A native
# build (build machine = target) skips the cross setup.
FROM --platform=$BUILDPLATFORM rust:1.98.1-bookworm AS rust-build
ARG TARGETARCH
ARG BUILDARCH
WORKDIR /src
# Cross toolchain and the target's OpenSSL (the server links openssl-sys), plus a copy of the
# target's libssl3 and CA certificates for the runtime image.
RUN set -eu; \
    case "$TARGETARCH" in arm64) triple=aarch64-unknown-linux-gnu gnu=aarch64-linux-gnu ;; \
                          amd64) triple=x86_64-unknown-linux-gnu gnu=x86_64-linux-gnu ;; \
                          *) echo "unsupported TARGETARCH $TARGETARCH" >&2; exit 1 ;; esac; \
    if [ "$TARGETARCH" != "$BUILDARCH" ]; then \
      dpkg --add-architecture "$TARGETARCH"; apt-get update; \
      apt-get install -y --no-install-recommends "gcc-$gnu" "libc6-dev-$TARGETARCH-cross" \
        "libssl-dev:$TARGETARCH" "libssl3:$TARGETARCH"; \
      rm -rf /var/lib/apt/lists/*; \
    fi; \
    echo "$triple" > /target-triple; \
    mkdir -p "/runtime/usr/lib/$gnu"; cp -a "/usr/lib/$gnu/libssl.so.3" "/usr/lib/$gnu/libcrypto.so.3" "/runtime/usr/lib/$gnu/"
COPY Cargo.toml Cargo.lock rust-toolchain.toml ./
COPY crates/ crates/
# The server embeds the shared interest catalog (crates/socialhub-server/src/interests.rs).
COPY frontend/src/lib/interests/catalog.json frontend/src/lib/interests/catalog.json
# The server and core embed the About me story prompts (crates/*/src/about_story.rs).
COPY frontend/src/lib/story-prompts.json frontend/src/lib/story-prompts.json
# The server embeds its email and push texts per language (crates/socialhub-server/build.rs).
COPY frontend/src/lib/i18n/messages/ frontend/src/lib/i18n/messages/
COPY scripts/cargo.sh scripts/build-web-core.sh scripts/build-signal-import.sh scripts/build-face.sh scripts/build-whistle.sh scripts/build-vad.sh scripts/build-home.sh scripts/pack-face-model.sh scripts/
RUN set -eu; triple="$(cat /target-triple)"; \
    if [ "$TARGETARCH" != "$BUILDARCH" ]; then \
      gnu="$(echo "$triple" | sed 's/-unknown//')"; upper="$(echo "$triple" | tr 'a-z-' 'A-Z_')"; \
      rustup target add "$triple"; \
      export "CARGO_TARGET_${upper}_LINKER=$gnu-gcc" "CC_$(echo "$triple" | tr - _)=$gnu-gcc" \
        PKG_CONFIG_ALLOW_CROSS=1 PKG_CONFIG_LIBDIR="/usr/lib/$gnu/pkgconfig:/usr/share/pkgconfig"; \
    fi; \
    cargo build --locked --release -p socialhub-server --target "$triple"; \
    cargo build --locked --release -p socialhub-server --target "$triple" --example staging_review_fixture --example staging_call_pair; \
    mkdir -p /runtime/review-state/state; \
    chmod 700 /runtime/review-state/state; \
    cp "target/$triple/release/socialhub-server" "target/$triple/release/examples/staging_review_fixture" "target/$triple/release/examples/staging_call_pair" /runtime/
RUN version="$(awk '/^name = "wasm-bindgen"$/ { getline; gsub(/version = |"/, ""); print; exit }' Cargo.lock)" \
    && cargo install --locked wasm-bindgen-cli --version "$version" \
    && SOCIALHUB_WASM_BINDGEN="$(command -v wasm-bindgen)" scripts/build-web-core.sh \
    && scripts/build-signal-import.sh \
    && SOCIALHUB_WASM_BINDGEN="$(command -v wasm-bindgen)" scripts/build-face.sh \
    && SOCIALHUB_WASM_BINDGEN="$(command -v wasm-bindgen)" scripts/build-whistle.sh \
    && SOCIALHUB_WASM_BINDGEN="$(command -v wasm-bindgen)" scripts/build-vad.sh \
    && SOCIALHUB_WASM_BINDGEN="$(command -v wasm-bindgen)" scripts/build-home.sh

# The server's own check of public post audio uses the web's Whistle model (Apache-2.0,
# Cactus Compute), pinned like frontend/scripts/fetch-whistle-model.mjs and hash-checked here and
# again when the transcription child loads it (crates/socialhub-server/src/audio_moderation.rs).
RUN mkdir -p /runtime/models \
    && curl -fsSL -o /runtime/models/whistle.cact \
      https://huggingface.co/Cactus-Compute/whistle/resolve/741118687e1f008f06d1351a402a731274789790/whistle.cact \
    && echo "b6e02f048568ac5d01a2042556c658061e699acbc0aa2a1439f52f3d461dffeb  /runtime/models/whistle.cact" | sha256sum -c -

FROM mwader/static-ffmpeg:8.1.1@sha256:735f84b905e00d5c618b667f0b053f83b1096f5fc404c607e6134bf2275a0e0a AS video-tools

FROM debian:bookworm-slim AS server
# What `apt-get install ca-certificates` brought before (it pulls libssl3), copied from the
# build stage so the target stage needs no RUN (no emulation when cross-building).
COPY --from=rust-build /etc/ssl/certs/ /etc/ssl/certs/
COPY --from=rust-build /usr/share/ca-certificates/ /usr/share/ca-certificates/
COPY --from=rust-build /runtime/usr/ /usr/
COPY --from=video-tools /ffmpeg /ffprobe /usr/local/bin/
COPY --from=rust-build /runtime/socialhub-server /runtime/staging_review_fixture /runtime/staging_call_pair /usr/local/bin/
COPY --from=rust-build --chown=65534:65534 /runtime/review-state/ /var/lib/socialhub-review/
COPY --from=rust-build /runtime/models/whistle.cact /usr/local/share/socialhub/whistle.cact
# Conference schedule configs read by the worker (docs/specs/conference-schedules.md).
COPY catalog/conferences/ /usr/local/share/socialhub/conferences/
ENV SOCIALHUB_CONFERENCE_DIR=/usr/local/share/socialhub/conferences
USER 65534:65534
ENTRYPOINT ["socialhub-server"]

FROM --platform=$BUILDPLATFORM node:24-bookworm-slim AS web-build
WORKDIR /src/frontend
COPY frontend/package.json frontend/pnpm-lock.yaml ./
RUN corepack pnpm install --frozen-lockfile
COPY frontend/index.html frontend/vite.config.ts frontend/pwa-build.ts ./
COPY frontend/static/ static/
COPY frontend/src/ src/
COPY catalog/congress-40c3.json /src/catalog/
COPY apple/SocialHub/Resources/Speech/Supertonic3.json /src/apple/SocialHub/Resources/Speech/
COPY --from=rust-build /src/frontend/src/lib/backend/generated/ ./src/lib/backend/generated/
COPY --from=rust-build /src/frontend/src/lib/signal-import/generated/ ./src/lib/signal-import/generated/
# Profile verification: the face-match WASM and the SHA-256 pinned models, served from this origin.
COPY --from=rust-build /src/frontend/src/lib/verification/generated/ ./src/lib/verification/generated/
# The packed SFace model (face-pack, scripts/build-face.sh); YuNet comes from fetch-face-models.
COPY --from=rust-build /src/frontend/static/models/face/ ./static/models/face/
# Rough browser transcripts: the Whistle WASM; its SHA-256 pinned model is fetched below.
COPY --from=rust-build /src/frontend/src/lib/whistle/generated/ ./src/lib/whistle/generated/
# Voice pauses before sending: the VAD WASM (scripts/build-vad.sh); its pinned model is fetched below.
COPY --from=rust-build /src/frontend/src/lib/voice-pauses-wasm/generated/ ./src/lib/voice-pauses-wasm/generated/
COPY --from=rust-build /src/frontend/src/lib/home/generated/ ./src/lib/home/generated/
COPY frontend/scripts/fetch-face-models.mjs frontend/scripts/fetch-whistle-model.mjs frontend/scripts/fetch-vad-model.mjs frontend/scripts/fetch-profile-photo-models.mjs frontend/scripts/check-gathering-release.mjs scripts/
RUN node scripts/fetch-face-models.mjs --real && node scripts/fetch-whistle-model.mjs && node scripts/fetch-vad-model.mjs && node scripts/fetch-profile-photo-models.mjs
ARG SOCIALHUB_ORIGIN
ARG SOCIALHUB_PUBLIC_API_URL
ARG VITE_DESERT_ANT_API_KEY
ARG SOCIALHUB_BUILD_REV
RUN VITE_BACKEND_MODE=real VITE_SOCIALHUB_BUILD="$SOCIALHUB_BUILD_REV" VITE_SOCIALHUB_API_URL="${SOCIALHUB_PUBLIC_API_URL:-${SOCIALHUB_ORIGIN}/api}" \
    corepack pnpm exec vite build --outDir build-real && node scripts/check-gathering-release.mjs build-real
# Native app passkeys and universal links (apple/project.yml associated domains): the apps
# allowed to use this domain's passkeys, "<TEAM ID>.dev.socialhub.app" (team id from the release
# config, not stored in the repo), and that open share links (`/s/<token>`, the key stays in the
# fragment, which never reaches a server) and contact invites (`/i#t=…`, docs/specs/invite-links.md)
# in the app, and group invite links (`/g/<token>`, docs/specs/group-invite-links.md). Only `/s/*`,
# `/i`, `/i/*` and `/g/*` open in the app. Unset: no
# file, and the native apps fall back to password + authenticator and links open on the web.
ARG SOCIALHUB_APPLE_APP_IDS
RUN if [ -n "${SOCIALHUB_APPLE_APP_IDS:-}" ]; then \
      mkdir -p build-real/.well-known && \
      apps="$(printf '%s' "$SOCIALHUB_APPLE_APP_IDS" | tr ',' '\n' | sed 's/.*/"&"/' | paste -sd, -)" && \
      printf '{"applinks":{"details":[{"appIDs":[%s],"components":[{"/":"/s/*","comment":"Posts shared by link"},{"/":"/i","comment":"Contact invites"},{"/":"/i/*","comment":"Invite links"},{"/":"/g/*","comment":"Group invite links"},{"/":"/u/*","comment":"Shared public profiles"}]}]},"webcredentials":{"apps":[%s]}}\n' "$apps" "$apps" > build-real/.well-known/apple-app-site-association; \
    fi

FROM caddy:2.10.2-alpine AS web
COPY infra/staging/Caddyfile /etc/caddy/Caddyfile
COPY --from=web-build /src/frontend/build-real/ /srv/
