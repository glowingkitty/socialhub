# Real web stack and staging deployment

The real web build is opt-in via `VITE_BACKEND_MODE=real`. The public Vercel build uses browser-local fixtures.

## Isolated acceptance environment

Run from a committed revision on the dev host.

```sh
scripts/e2b.sh --proof-dir .local/e2b/real-proof web-core
```

The runner uploads one Git archive to a fresh E2B sandbox. Postgres 16, Dragonfly, Garage S3, the Rust API, maintenance worker, Caddy, and the static real-mode web build run on loopback. The web origin is `http://localhost:5188`, the WebAuthn RP ID is `localhost`, and Caddy proxies `/api/*` to port 8017. The CLI uses the same API URL as the browser and has its own encrypted device journal. The development mailbox uses synthetic addresses inside the sandbox. `--proof-dir` retrieves recordings and screenshots before teardown.

## Future single-host staging recipe

Use `compose.staging.yaml`. Caddy uses the same routing as E2B, serves the compiled React app, and manages TLS for the configured hostname. The browser's API URL is set at build time. The CLI's API URL should be `https://<staging-host>/api`.

1. Set up DNS for the staging host and restrict inbound connections to Caddy and administrative SSH.
2. Copy the staging settings template from `infra/staging/staging.env.example` to `/etc/socialhub/staging.env` with mode 0600. Copy `infra/garage.toml` to a host-local file, generate a unique 32-byte hexadecimal RPC secret, and point `SOCIALHUB_GARAGE_CONFIG` at that file.
3. From the reviewed revision, validate the configuration, start the services, and check health on the staging host.

```sh
docker compose --env-file /etc/socialhub/staging.env -f compose.staging.yaml config --quiet
docker compose --env-file /etc/socialhub/staging.env -f compose.staging.yaml up -d --build
curl --fail "https://${staging_host}/api/health"
```

| Setting | Value |
| --- | --- |
| `SOCIALHUB_ORIGIN`, `SOCIALHUB_RP_ID` | HTTPS origin without a trailing slash, and its bare hostname |
| `POSTGRES_PASSWORD` | Random URL-safe password, used in both Postgres and the connection URL |
| `SOCIALHUB_S3_ACCESS_KEY`, `SOCIALHUB_S3_SECRET_KEY`, `SOCIALHUB_S3_BUCKET` | Unique credentials and bucket name. Generate Garage keys in the format documented for the pinned Garage release |
| `SOCIALHUB_GARAGE_CONFIG` | Absolute path to the private Garage configuration |
| `SOCIALHUB_SMTP_HOST`, `SOCIALHUB_SMTP_PORT`, `SOCIALHUB_SMTP_TLS` | SMTP endpoint and transport, such as 587 with STARTTLS or 465 with implicit TLS |
| `SOCIALHUB_SMTP_USER`, `SOCIALHUB_SMTP_PASSWORD`, `SOCIALHUB_SMTP_FROM` | Provider credentials and verified sender address |
| `SOCIALHUB_PRODUCT_NAME` | Name used in verification email |

Postgres readiness gates the migration. The migration must succeed before the API starts. Preserve the Postgres, Garage, and Caddy volumes during upgrades.

Before enrolling staging users, choose the domain and SMTP provider, verify SPF/DKIM/DMARC, check TLS issuance and automated renewal, and test an encrypted offsite backup and restore for Postgres and Garage. Posting, event creation and joining, and space creation require a validated paid profile. E2B grants this via the development fixture endpoint. Staging disables that endpoint and needs a way to provision validated test accounts. Public posts enter the moderation queue when development fixtures are disabled. Staging needs a moderation path to publish them. Validate the Compose images and SMTP/TLS path on the future staging host.
