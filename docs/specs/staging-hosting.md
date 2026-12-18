# Staging hosting proposal

Status: proposal, 2026-11-22. Decided 2026-12-18: option (a) in SocialHub's own Hetzner account (VM + Object Storage + a separate backup bucket). The provisioning kit, migration tooling and owner checklist are prepared: [hetzner-checklist.md](../runbooks/hetzner-checklist.md), [hetzner-migration.md](../runbooks/hetzner-migration.md). Nothing has been ordered yet.

SocialHub is a codename. No product name or domain has been chosen, so this document uses
`example.org` placeholders. Every hostname below is configuration.

## Goal and boundaries

- Run one internet-reachable **staging** backend for the Rust CLI now, then for the SwiftUI Apple
  app (TestFlight) and later the web app.
- Use a separate server. It is **not the OpenMates dev server** and shares no databases,
  buckets, credentials, SMTP accounts or backups with it.
- The public Vercel UI demo stays on browser-local fixtures and is **not** connected to staging.
  Do not add the demo origin to `SOCIALHUB_CORS_ORIGINS`.
- Staging holds only test accounts. Data may be wiped at any time.

## What has to run

| Component | Local today (`compose.yaml`, README) | Staging |
|---|---|---|
| API | `socialhub-server serve`, port 8017 | same binary, behind a TLS reverse proxy |
| Maintenance | `socialhub-server worker --interval 5` | same binary as a second service |
| Schema | `socialhub-server migrate` / `init-db` | `migrate` as a one-off step before each deploy |
| PostgreSQL 16 | container, 127.0.0.1:5457 | container or managed; holds the data that must survive |
| Dragonfly | container, 127.0.0.1:6387 | container; holds only cache and rate limits, rebuilt on loss |
| S3 storage | Garage, 127.0.0.1:9017 | Garage or provider object storage; holds encrypted blobs only |
| SMTP | dev mailbox in `.local/` | transactional email provider (STARTTLS) |

## Options

Approximate monthly costs as of 2026-11-22, excluding VAT. Hetzner changed its prices in April
and June 2026, and sources disagree on current figures. **Check the live price pages before
ordering.** "est." means the figure could not be confirmed.

| | (a) One EU VPS + compose | (b) VPS + managed storage/DB | (c) PaaS (Fly.io / Railway) | (d) Other EU VPS (e.g. Scaleway, OVHcloud, netcup) |
|---|---|---|---|---|
| Setup | Hetzner Cloud VM (2 vCPU / 4 GB, e.g. CX23 or CPX22), Docker Compose: Postgres, Dragonfly, Garage, Caddy | Same VM for the API, worker and Dragonfly. Hetzner Object Storage for blobs and backups. Managed Postgres from an EU provider (Hetzner offers none) | App machines plus the platform's managed Postgres. Redis add-on or Dragonfly machine. External S3 | Same as (a) on another provider |
| Server | ~€5.50–8.50 + €0.50 IPv4 | same | usage-based, ~$10–25 est. | ~€5–12 est. |
| Object storage | inside the VM (Garage); + ~€5–6.50 Hetzner Object Storage for offsite backups | ~€5–6.50 (1 TB + 1 TB egress included) | ~€5–6.50 (external) | provider S3 ~€1–6 est. |
| Database | inside the VM | ~€15–40 est. | ~$30–40 est. | inside the VM |
| VM backups/snapshots | +20% of server price (Hetzner option) | same | included or est. | varies |
| **Total (est.)** | **~€12–17** | **~€30–55** | **~$45–80** | **~€10–20** |
| Matches local compose | yes | partly | no (platform-specific config) | yes |
| EU data residency | yes (DE/FI) | yes, if every provider is EU | needs EU region pinned | yes |
| Ops effort | OS updates and backups are ours | fewer DB chores; more accounts and credentials | least server work; vendor lock-in, US company | as (a) |

Email for all options: Postmark's free developer plan sends 100 emails a month, which may be
enough for staging. Its 10K Basic plan is $15/month. Amazon SES, Resend and Brevo (EU) are
alternatives; their pricing was not checked.

## Recommendation

**Option (a):** one Hetzner Cloud VM in an EU region running Docker Compose with Caddy for
automatic TLS. Postgres gets nightly encrypted backups to separate object storage, such as a
Hetzner Object Storage bucket in another location.

- **Privacy:** an EU provider and region, and one machine to audit. Blobs are already
  client-encrypted. Backups are encrypted again before they leave the VM (e.g. `age` or restic).
- **Cost:** the lowest fixed cost, in a predictable range of about €12–17 a month.
- **Simplicity:** one host and one compose file. It is close to the `compose.yaml` that CI
  and local development already use, so staging tests the same topology.
- **Upgrade path:** if staging grows into production, the database moves to managed Postgres
  (option b) without changing the application, because only `SOCIALHUB_DATABASE_URL` changes.

## What is needed

- [ ] **Domain:** a staging host such as `api.staging.example.org` (the API) and, later,
      `staging.example.org` (the web origin for passkeys). It stays configurable until the
      product domain is chosen.
- [ ] **DNS:** A and AAAA records for the hosts; a CAA record allowing Let's Encrypt.
- [ ] **TLS:** Caddy with automatic certificates and HTTP→HTTPS redirect. Only Caddy binds to
      public ports. Postgres, Dragonfly, Garage and the API port bind to localhost or the
      compose network.
- [ ] **Environment** (from `Settings` in `crates/socialhub-server/src/state.rs`; every default
      there is a development fixture and must be overridden):
  - `SOCIALHUB_DATABASE_URL`: a unique password per environment
  - `SOCIALHUB_REDIS_URL`
  - `SOCIALHUB_S3_ENDPOINT`, `SOCIALHUB_S3_ACCESS_KEY`, `SOCIALHUB_S3_SECRET_KEY`,
    `SOCIALHUB_S3_BUCKET`
  - `SOCIALHUB_RP_ID`: the WebAuthn RP ID, e.g. `staging.example.org`
  - `SOCIALHUB_ORIGIN`: e.g. `https://staging.example.org`
  - `SOCIALHUB_CORS_ORIGINS`: a JSON list of staging web origins only, never the Vercel demo
  - `SOCIALHUB_SMTP_HOST`, `SOCIALHUB_SMTP_PORT` (587), `SOCIALHUB_SMTP_USER`,
    `SOCIALHUB_SMTP_PASSWORD`, `SOCIALHUB_SMTP_FROM` (e.g. `accounts@staging.example.org`)
  - `SOCIALHUB_SMTP_TLS`: `starttls` (port 587, default) or `tls` (implicit TLS, port 465)
  - `SOCIALHUB_PRODUCT_NAME`: the name used in verification emails (codename until chosen)
  - `SOCIALHUB_WEB_URL`: the web app origin the CLI shows in pairing/connection links
    (defaults to `SOCIALHUB_ORIGIN`); clients read it from `GET /client-config`
  - `SOCIALHUB_DEVELOPMENT=false`, `SOCIALHUB_ALLOW_DEVELOPMENT_FIXTURES=false`
- [ ] **Email:** set up a provider account and verify the sender domain with SPF, DKIM and
      DMARC (start with `p=none`, then tighten it). Use a separate sending stream for staging.
- [ ] **Secrets:** keep them out of git. Store them in an owner-held password manager or vault and
      place them on the host in a root-only env file (or as CI environment secrets for the deploy
      job). Rotate them if a secret leaks or someone leaves.
- [ ] **Backups:** nightly `pg_dump`, encrypted, to offsite object storage with about 14 days'
      retention. Run a restore test into a scratch database before launch, then monthly, and
      record the result. Garage data is either backed up too or declared disposable for staging.
- [ ] **Monitoring:** an external uptime check on the existing `GET /health` endpoint (it also
      checks the database) and alerts on disk and memory. Alert the owner, not a public channel.
- [ ] **Logs:** structured logs with no plaintext content, email addresses, codes or tokens.
      Keep 14 days with journald or Docker log rotation, and ship them nowhere else by default.
- [ ] **Firewall:** a provider firewall plus `ufw` that allows only 80/443 and SSH. SSH uses
      keys only, with no root password login, and ideally an IP allowlist.
- [ ] **OS updates:** `unattended-upgrades` for security patches, scheduled reboots, and
      pinned image tags in compose (as `compose.yaml` already does).
- [ ] **Packaging:** a multi-stage `Dockerfile` for `socialhub-server`, and staging compose
      services for `serve` and `worker`. If Docker is not used for the app, systemd units can
      run it instead. Run `migrate` as a separate one-off command.
- [ ] **CI deploy:** a `deploy-staging` workflow that runs only after green Rust CI for the same
      commit. It needs manual approval through a GitHub environment with required reviewers,
      builds and pushes the image, runs `migrate`, then restarts the services, and is re-runnable
      for rollback to a previous tag.
- [ ] **Cost owner:** name a person and billing account for each provider, and set budget alerts
      where the provider offers them.

### Apple app

- The API base URL is build configuration, such as an xcconfig per scheme or an Info.plist key,
  not a hard-coded value. Have separate Debug/Staging/Production schemes.
- Passkeys later: serve `https://<rp-id>/.well-known/apple-app-site-association` (JSON, no
  redirect, `application/json`) listing `webcredentials` and, for universal links,
  `applinks`. Add the matching Associated Domains entitlement. The RP ID must equal
  `SOCIALHUB_RP_ID`.
- Distribution needs a TestFlight build through an Apple Developer Program account, App Store
  Connect access, and a privacy policy URL on the staging or product domain.

## Open decisions for the owner

1. Provider: Hetzner (recommended), another EU VPS, or a PaaS.
2. Domain: which domain or subdomain staging uses before the product name is final.
3. Email provider and sender address.
4. Monthly budget ceiling, with alerts.
5. Who holds the credentials (provider, DNS, SMTP, Apple developer, backup keys) and who has
   recovery access.
