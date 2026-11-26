FROM rust:1.98.1-bookworm AS rust-build
WORKDIR /src
COPY Cargo.toml Cargo.lock rust-toolchain.toml ./
COPY crates/ crates/
COPY scripts/cargo.sh scripts/build-web-core.sh scripts/build-signal-import.sh scripts/
RUN cargo build --locked --release -p socialhub-server
RUN version="$(awk '/^name = "wasm-bindgen"$/ { getline; gsub(/version = |"/, ""); print; exit }' Cargo.lock)" \
    && cargo install --locked wasm-bindgen-cli --version "$version" \
    && SOCIALHUB_WASM_BINDGEN="$(command -v wasm-bindgen)" scripts/build-web-core.sh \
    && scripts/build-signal-import.sh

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
ARG SOCIALHUB_ORIGIN
ARG SOCIALHUB_PUBLIC_API_URL
RUN VITE_BACKEND_MODE=real VITE_SOCIALHUB_API_URL="${SOCIALHUB_PUBLIC_API_URL:-${SOCIALHUB_ORIGIN}/api}" \
    corepack pnpm exec vite build --outDir build-real

FROM caddy:2.10.2-alpine AS web
COPY infra/staging/Caddyfile /etc/caddy/Caddyfile
COPY --from=web-build /src/frontend/build-real/ /srv/
