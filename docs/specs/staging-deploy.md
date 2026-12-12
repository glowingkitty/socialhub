# Real web stack and staging deployment

The real web build is opt-in via `VITE_BACKEND_MODE=real`. The public Vercel build uses browser-local fixtures.

## Isolated acceptance environment

Run from a committed revision on the dev host.

```sh
scripts/e2b.sh --proof-dir .local/e2b/real-proof web-core
```

The runner uploads one Git archive to a fresh E2B sandbox. Postgres 16, Dragonfly, Garage S3, the Rust API, maintenance worker, Caddy, and the static real-mode web build run on loopback. The web origin is `http://localhost:5188`, the WebAuthn RP ID is `localhost`, and Caddy proxies `/api/*` to port 8017. The CLI uses the same API URL as the browser and has its own encrypted device journal. The development mailbox uses synthetic addresses inside the sandbox. `--proof-dir` retrieves recordings and screenshots before teardown.

## Shared-host staging

Where it runs (checked 6 Dec 2026): the API, worker, Postgres, Dragonfly, Garage and coturn run
in Docker on the dev server (Compose project `socialhub-staging`), reached at
`socialhub-api.glowingkitty.com` through the host's Caddy. The web app at
`socialhub.glowingkitty.com` is served by Vercel (DNS points there); the dev server's web
container on port 18017 serves the same bundle and proxies `/api`.

Deploy `compose.staging.yaml` as its own Compose project. Its services use a
separate Docker network and persistent volumes. The web container listens on
loopback port 18017. The host's Caddy serves HTTPS and forwards the staging
hostname to that port. The hostname and signup domain are deployment settings.

1. Point the staging DNS record at the host. Copy
   `infra/staging/staging.env.example` to a host-local configuration file.
   Set the HTTPS origin, bare WebAuthn RP ID, exact allowed email domain, and
   verified Brevo sender address. Put a copy of `infra/garage.toml` at the
   configured Garage path, replacing the development RPC secret with a random
   32-byte hexadecimal value. Keep the Garage config private and its value stable.
2. In Vault KV v2, provision `kv/data/socialhub/staging` with
   `postgres_password` (URL-safe), `s3_access_key`, `s3_secret_key`, and
   `brevo_api_key`. Issue a deployment token scoped to the supplied
   `infra/staging/vault-policy.hcl` and keep it in a private host file.
   The staging script reads Vault through the host's Vault container and removes
   its temporary Compose credentials file on exit.
3. Deploy with `scripts/staging-deploy.sh` (owner rule, 6 Dec 2026: images are never built on
   the dev server). It builds `infra/staging/Dockerfile` (targets `server` and `web`) in a fresh
   E2B sandbox with Docker, downloads the saved images, and then, under the staging lock
   `.local/staging/deploy.lock` shared by all chats and worktrees, loads them, runs the
   migrations, restarts `server`, `worker` and `web` with `scripts/staging.sh … deploy` (no build),
   uploads the web container's `/srv` prebuilt to the Vercel project `socialhub-staging`, promotes it
   and checks that the public alias serves the new bundle.

```sh
scripts/staging-deploy.sh                          # origin/main, server and web
scripts/staging-deploy.sh --parts web --expect "a string the change adds"
scripts/staging-deploy.sh --revision <sha> --parts server
scripts/staging.sh /path/to/staging.env signup-access allow tester@example.test
curl --fail -H "Host: ${staging_host}" http://127.0.0.1:18017/api/health
```

   Deploy order: each finished deploy records its revision in `.local/staging/deployed.env`.
   A revision that is already contained in the deployed one is skipped; one that diverged from
   it needs `--force`. The images that ran before are tagged
   `socialhub-staging-{server,web}:before-<sha12>` for a rollback
   (`docker image tag … :latest` and `scripts/staging.sh … deploy <service>`). Build arguments
   (`SOCIALHUB_ORIGIN`, `SOCIALHUB_PUBLIC_API_URL`, `SOCIALHUB_APPLE_APP_IDS`) come from the host
   config; the Vercel project link lives in `~/.config/socialhub-staging/vercel-project.json`.
   The script prints `STAGING deployed|skipped|failed(…) <parts> <sha12> <time>` last; exit 75
   means E2B was unavailable after six tries (restart it later, without asking).
   The dev server needs no registry: the sandbox's `docker save` archive is loaded directly
   (`docker load`), which is the same as pulling. A registry such as GHCR would need a token
   with `write:packages`, which the dev server does not have.

4. Have the host administrator install a Caddy drop-in based on
   `infra/staging/site.caddy.example`, with the chosen hostname and loopback
   port. Validate and reload the host proxy. Check the public health endpoint
   and verify real delivery to an approved test mailbox.

```sh
curl --fail "https://${staging_host}/api/health"
```

Open beta (owner decision, 29 Nov 2026): anyone can sign up with any email address
until `SOCIALHUB_SIGNUP_CAP` email accounts exist (default 100 in `compose.staging.yaml`);
after that new addresses get `403 signup_full` and the apps say the beta is full, while
existing accounts keep logging in. The cap counts accounts that already exist, so no extra
personal data is kept for it. The first `limits.promo.slots` (100) email-verified signups
get the Plus plan free for 30 days (subscriptions.md); rate limits and post quotas stay on.

The allow-list is optional now: set `SOCIALHUB_SIGNUP_EMAIL_ALLOWLIST=true` (and
`SOCIALHUB_SIGNUP_EMAIL_DOMAIN_ONLY=<domain>` for a domain restriction) to require an
approved address again. Entries live in the staging database. Use `signup-access allow
ADDRESS`, `signup-access list` or `signup-access remove ADDRESS` with the host-local config.
Guest registration and chat do not require email. Development fixtures remain
disabled in staging. Before testing posting and event writes, provision the
required test entitlements and moderation path. Preserve the database and object
volumes across upgrades and exercise an encrypted backup and restore before
enrolling testers.

For a split deployment, set the browser's origin and passkey RP ID to the
frontend hostname. Build the static web artifact with
`SOCIALHUB_PUBLIC_API_URL` pointing to the HTTPS API hostname including
`/api`. Allow only explicit browser origins in `SOCIALHUB_CORS_ORIGINS`
if a staging web alias also needs API access.

Native app passkeys: also pass `--build-arg SOCIALHUB_APPLE_APP_IDS="<team id>.dev.socialhub.app"`
(team id: `DEVELOPMENT_TEAM` in `~/.config/socialhub/apple-remote.env` on the dev server; don't
print it). The web build then serves `/.well-known/apple-app-site-association` with
`webcredentials` for the iOS and macOS app, which use the same passkeys as the web app (the app's
associated domain is the RP ID, `apple/project.yml`). Check it with
`curl -s https://<web host>/.well-known/apple-app-site-association`; it must return JSON, not
the app's HTML.

`GET /public/preview` returns up to 20 validated profiles flagged
`public_profile.guest_visible` and up to 20 published root public posts.
It returns only the public display fields. Existing profiles are excluded
by default. The preview does not opt anyone into public discovery.

Test accounts: staging holds only real people's accounts and the permanent test accounts. Runs
that create accounts there mark them, erase them in their teardown, and the worker sweeps any
left after a day; see [test-accounts.md](test-accounts.md).

## Vault token

Staging secrets live in Vault KV `kv/data/socialhub/staging`. The deploy token follows the
OpenMates pattern (one long-lived service token per project with its own narrow policy), but
it is **periodic** and renewed automatically, so it never needs manual work:

- Policy `socialhub-staging` (`infra/staging/vault-policy.hcl`): read the staging secrets, and
  `auth/token/renew-self` / `auth/token/lookup-self` so the token can keep itself alive.
- Token: an orphan periodic token (`-period=768h`, 32 days), stored in the host-local
  `SOCIALHUB_VAULT_TOKEN_FILE`. A periodic token has no maximum lifetime; it only expires if it
  is not renewed for a whole period.
- Renewal: `scripts/staging.sh` renews it before every use (`scripts/staging-vault.sh renew`),
  and the user-level systemd timer `socialhub-staging-vault-renew.timer`
  (`infra/staging/systemd/`, installed in `~/.config/systemd/user/`, no root) renews it daily.
  `scripts/staging-vault.sh status` shows the remaining time.

The earlier token was a plain 24-hour token without renew rights, so it expired after a day.
Issuing a token needs Vault admin rights once (a temporary root token from the saved unseal
share, revoked right after); the host keeps a private one-time script for that.

### Enter Arachnid credentials

From a SocialHub checkout on the dev server, enter the Shield API username and password at the
two hidden prompts and check that both fields are set.

```sh
scripts/secrets.sh set staging arachnid_user
scripts/secrets.sh set staging arachnid_token
scripts/secrets.sh check staging
```

`scripts/secrets.sh list staging` prints field names. `check staging FIELD ...` checks the named
fields and exits unsuccessfully if any are missing or empty. Both use the read token.

The writer uses `SOCIALHUB_VAULT_WRITE_TOKEN_FILE` (default
`~/.config/socialhub-staging/vault-write-token`). Its separate policy allows PATCH on the
existing staging entry and reads its version for Vault's check-and-set. If another writer updates
the entry during the prompt, run the command again with the current version. The writer renews its
32-day lease each time `set` runs. The deploy token remains read-only.

An administrator on the dev server can issue the writer with
`scripts/issue-staging-secrets-token.sh`. It reads the saved Vault share from the existing
`openmates-vault-setup-data` Docker volume at `unseal.key`, generates a temporary root token,
revokes it, and installs the scoped writer in the default token file with mode 600. To reissue
the writer, confirm that the old token has expired or revoke it before removing its token file
and rerunning the command.

For OpenMates later, use its existing hidden prompts and Vault importer on the dev server.
These proposed OpenMates field names store the username and password as `api_user` and
`api_token` at `kv/data/providers/arachnid`. The importer replaces the temporary entries in
OpenMates' owner-only `.env` with `IMPORTED_TO_VAULT` after a successful import.

```sh
openmates server env set SECRET__ARACHNID__API_USER --path ~/projects/OpenMates
openmates server env set SECRET__ARACHNID__API_TOKEN --path ~/projects/OpenMates
python3 ~/projects/OpenMates/scripts/sessions.py docker run-setup --service vault-setup
```

## Calls relay (coturn)

Voice calls (docs/specs/calls.md) need a TURN relay. `compose.staging.yaml` has a `turn` service
(coturn 4.19, host networking, compose profile `calls`, no logs, private and loopback peers
refused). Host-local settings in the staging env file:

```sh
COMPOSE_PROFILES=calls
SOCIALHUB_TURN_SECRET=<random, openssl rand -hex 32; to move into Vault as turn_secret>
SOCIALHUB_TURN_EXTERNAL_IP=<the host's public IPv4>
SOCIALHUB_CALLS={"turn_urls":["turn:<api host>:3478?transport=udp","turn:<api host>:3478?transport=tcp"],"stun_urls":["stun:<api host>:3478"]}
```

Two firewalls sit in front of the relay, and **both** must let it in. On 12 Dec 2026 ufw already
allowed UDP 3478 but its counter stayed at 0: the **Hetzner Cloud Firewall** (Hetzner Console →
Firewalls → the staging server's firewall → Inbound rules) dropped all inbound UDP before it reached
the host. Marco added these inbound rules there, source any IPv4/IPv6:

| Protocol | Port        | Why                                          |
|----------|-------------|----------------------------------------------|
| UDP      | 3478        | STUN and TURN (allocations, the call relay)  |
| TCP      | 3478        | TURN over TCP for networks that block UDP    |
| UDP      | 49160-49260 | Relay ports (coturn `--min-port/--max-port`) |

Keep TCP 22, 80 and 443 as they are. The Hetzner firewall applies before ufw and its rules can't be
read from the host; the check below tells them apart (see "a relay that answers on the host but not
from the internet").

The host firewall (ufw) must let the relay in too (root, once):

```sh
sudo ufw allow 3478/udp comment 'SocialHub TURN'
sudo ufw allow 3478/tcp comment 'SocialHub TURN'
sudo ufw allow 49160:49260/udp comment 'SocialHub TURN relay ports'
```

`scripts/staging-call-check.sh` does this after every server deploy (`CALLS-CHECK passed|failed(<step>)`;
a failure warns but does not fail the deploy). On 12 Dec 2026 it failed at `stun`: the Hetzner Cloud
Firewall dropped UDP 3478, so calls rang and were answered but never connected. On a failure the
script repeats the STUN request from inside the relay container (host network): if that answers, it
names the Hetzner Cloud Firewall and ufw rules above; if not, the relay container itself is down.
By hand, check from outside the host (an E2B sandbox): `turnutils_stunclient <ip>` answers, and
`turnutils_uclient -y -s -n 20 -m 1 -u <expiry:name> -w <base64 HMAC-SHA1(secret, user)> <ip>`
relays with 0 lost packets. Use a new user name per run (coturn's per-user quota answers 486 while
earlier allocations live), don't pass `-r` (it is the peer port, not the realm), and use `-s` (send
indications): the test client's channel bind between two of its own allocations gets 400, which
real calls don't depend on. APNs VoIP pushes need `SOCIALHUB_APNS_KEY`
(or `_KEY_FILE`), `SOCIALHUB_APNS_KEY_ID` and `SOCIALHUB_APNS_TEAM_ID`.

## Web app installation and updates

The standard live web build includes the install manifest and a fingerprint for the exact static
artifact. The existing notification worker handles Web Push and notification clicks. The worker
has no fetch handler and never writes to Cache Storage. HTML and SPA rewrites, the manifest, the
worker and the version probe use `Cache-Control: no-store`. Vite's content-hashed assets receive
immutable HTTP caching. The Vercel release retains the previous bundle's hashed assets for views
loaded on demand by open tabs.

An online launch or reload fetches current HTML. An open app checks for a new build on launch,
resume and reconnect and offers to reload when the user is ready. The staging deploy verifies the
fingerprint and cache headers on the public alias.

```sh
scripts/e2b.sh --proof-dir .local/pwa-proof web-core tests/real/pwa.spec.ts --project=pwa
```
