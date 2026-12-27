# Run it yourself

You need Git, Node.js 24, [Rust](https://rustup.rs) and, for the server, Docker with Compose. The right Rust version installs itself from `rust-toolchain.toml`. Everything below uses development settings and invented data.

```sh
git clone https://github.com/glowingkitty/socialhub.git
cd socialhub
```

## The web app with example data

No server needed. People and chats are invented and stay in your browser.

```sh
cd frontend
corepack pnpm install --frozen-lockfile
corepack pnpm dev
```

Open <http://127.0.0.1:5187/>. The first start downloads a few pinned models.

## The server and the terminal app

From the top folder, in another terminal:

```sh
docker compose up -d --wait
export SOCIALHUB_DEVELOPMENT=true SOCIALHUB_ALLOW_DEVELOPMENT_FIXTURES=true
scripts/cargo.sh build --locked -p socialhub-server -p socialhub-cli
scripts/cargo.sh run --locked -p socialhub-server -- init-db
scripts/cargo.sh run --locked -p socialhub-server -- serve
```

The server listens on `http://localhost:8017`, with PostgreSQL, Dragonfly and file storage in Docker. Sign-in codes aren’t emailed: they appear in `.local/development-mailbox/`.

- Terminal app: `target/debug/socialhub --help`
- Background jobs, in a terminal with the same two settings: `scripts/cargo.sh run --locked -p socialhub-server -- worker --interval 5`

## The web app with your own server

Stop the server and the example app first. Start the server again so it accepts the web app's address:

```sh
export SOCIALHUB_CORS_ORIGINS='["http://127.0.0.1:5187"]'
scripts/cargo.sh run --locked -p socialhub-server -- serve
```

In another terminal, build the shared core for the browser once, then start the web app:

```sh
rustup target add wasm32-unknown-unknown
cargo install wasm-bindgen-cli --locked --version 0.2.129
SOCIALHUB_WASM_BINDGEN="$(command -v wasm-bindgen)" scripts/build-web-core.sh
cd frontend
VITE_BACKEND_MODE=real VITE_SOCIALHUB_API_URL=http://localhost:8017 corepack pnpm dev
```

## The Apple apps

You need a Mac with Xcode 26 and [XcodeGen](https://github.com/yonaskolb/XcodeGen). From the top folder:

```sh
apple/scripts/build-core.sh
apple/scripts/build-signal-import.sh
cd apple && xcodegen generate
```

Then open the project in Xcode. More in the [Apple notes](../apple/README.md#build-and-verification).

## Check a change

```sh
scripts/cargo.sh fmt --all --check
scripts/cargo.sh test --locked -p socialhub-crypto
cd frontend
corepack pnpm check          # types, texts and settings
```

## Contribute

For ordinary bugs and ideas, open an issue before starting a large change. Include the app, the version or commit, and the steps with invented data. Keep pull requests small and say how you checked them. Report security problems [privately](../SECURITY.md).

The pictures in the README and these pages are drawn by [`readme-pictures.mjs`](../frontend/scripts/readme-pictures.mjs).
