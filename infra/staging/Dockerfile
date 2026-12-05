FROM rust:1.98.1-bookworm AS rust-build
WORKDIR /src
COPY Cargo.toml Cargo.lock rust-toolchain.toml ./
COPY crates/ crates/
# The server embeds the shared interest catalog (crates/socialhub-server/src/interests.rs).
COPY frontend/src/lib/interests/catalog.json frontend/src/lib/interests/catalog.json
# The server and core embed the About me story prompts (crates/*/src/about_story.rs).
COPY frontend/src/lib/story-prompts.json frontend/src/lib/story-prompts.json
COPY scripts/cargo.sh scripts/build-web-core.sh scripts/build-signal-import.sh scripts/build-face.sh scripts/pack-face-model.sh scripts/
RUN cargo build --locked --release -p socialhub-server
RUN version="$(awk '/^name = "wasm-bindgen"$/ { getline; gsub(/version = |"/, ""); print; exit }' Cargo.lock)" \
    && cargo install --locked wasm-bindgen-cli --version "$version" \
    && SOCIALHUB_WASM_BINDGEN="$(command -v wasm-bindgen)" scripts/build-web-core.sh \
    && scripts/build-signal-import.sh \
    && SOCIALHUB_WASM_BINDGEN="$(command -v wasm-bindgen)" scripts/build-face.sh

FROM debian:bookworm-slim AS server
RUN apt-get update && apt-get install -y --no-install-recommends ca-certificates \
    && rm -rf /var/lib/apt/lists/*
COPY --from=rust-build /src/target/release/socialhub-server /usr/local/bin/
USER 65534:65534
ENTRYPOINT ["socialhub-server"]

FROM node:24-bookworm-slim AS web-build
WORKDIR /src/frontend
COPY frontend/package.json frontend/pnpm-lock.yaml ./
RUN corepack pnpm install --frozen-lockfile
COPY frontend/index.html frontend/vite.config.ts ./
COPY frontend/static/ static/
COPY frontend/src/ src/
COPY --from=rust-build /src/frontend/src/lib/backend/generated/ ./src/lib/backend/generated/
COPY --from=rust-build /src/frontend/src/lib/signal-import/generated/ ./src/lib/signal-import/generated/
# Profile verification: the face-match WASM and the SHA-256 pinned models, served from this origin.
COPY --from=rust-build /src/frontend/src/lib/verification/generated/ ./src/lib/verification/generated/
# The packed SFace model (face-pack, scripts/build-face.sh); YuNet comes from fetch-face-models.
COPY --from=rust-build /src/frontend/static/models/face/ ./static/models/face/
COPY frontend/scripts/fetch-face-models.mjs scripts/
RUN node scripts/fetch-face-models.mjs --real
ARG SOCIALHUB_ORIGIN
ARG SOCIALHUB_PUBLIC_API_URL
RUN VITE_BACKEND_MODE=real VITE_SOCIALHUB_API_URL="${SOCIALHUB_PUBLIC_API_URL:-${SOCIALHUB_ORIGIN}/api}" \
    corepack pnpm exec vite build --outDir build-real
# Native app passkeys and universal links (apple/project.yml associated domains): the apps
# allowed to use this domain's passkeys, "<TEAM ID>.dev.socialhub.app" (team id from the release
# config, not stored in the repo), and that open share links (`/s/<token>`, the key stays in the
# fragment, which never reaches a server) and invite links (`/i/<token>`, docs/specs/invite-links.md)
# in the app, and group invite links (`/g/<token>`, docs/specs/group-invite-links.md). Only `/s/*`,
# `/i/*` and `/g/*` open in the app. Unset: no
# file, and the native apps fall back to password + authenticator and links open on the web.
ARG SOCIALHUB_APPLE_APP_IDS
RUN if [ -n "${SOCIALHUB_APPLE_APP_IDS:-}" ]; then \
      mkdir -p build-real/.well-known && \
      apps="$(printf '%s' "$SOCIALHUB_APPLE_APP_IDS" | tr ',' '\n' | sed 's/.*/"&"/' | paste -sd, -)" && \
      printf '{"applinks":{"details":[{"appIDs":[%s],"components":[{"/":"/s/*","comment":"Posts shared by link"},{"/":"/i/*","comment":"Invite links"},{"/":"/g/*","comment":"Group invite links"},{"/":"/u/*","comment":"Shared public profiles"}]}]},"webcredentials":{"apps":[%s]}}\n' "$apps" "$apps" > build-real/.well-known/apple-app-site-association; \
    fi

FROM caddy:2.10.2-alpine AS web
COPY infra/staging/Caddyfile /etc/caddy/Caddyfile
COPY --from=web-build /src/frontend/build-real/ /srv/
