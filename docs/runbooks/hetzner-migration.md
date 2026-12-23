# Hetzner migration runbook

Moves SocialHub from the OpenMates dev host (Docker Compose, Garage, Postgres) to its own Hetzner
account: one Cloud VM plus Hetzner Object Storage (S3), as recommended in
[staging-hosting.md](../specs/staging-hosting.md) option (a). Marco's part is the click list in
[hetzner-checklist.md](hetzner-checklist.md); everything else is in `infra/hetzner/` and `scripts/s3/`.
Status on 21 December 2026: `socialhub-1` runs in `fsn1` on CX23 x86 with Ubuntu 24.04, both IP
families, a firewall, automatic backups and deletion and rebuild protection. The VM costs
€7.09/month before VAT. Both Object Storage buckets are private and reachable with the project
credential in Vault. Images were built from main `4879de0e9`. The no-downtime rehearsal matched
244 encrypted objects (119,936,155 bytes) and all 163 PostgreSQL table counts after a scratch
restore. VM API health and the server's storage check passed. The existing public API still
serves production. Caddy and the application backup timers on the VM stay disabled until cutover.

Cutover on 22 December 2026 (18:37 to 18:44 UTC, about 8 minutes of downtime): the final sync
matched 244 objects and all 163 table counts. `socialhub-api.glowingkitty.com` now has A
`78.18.33.91`, AAAA `2a01:4f8:c016:214a::1`, CAA for Let's Encrypt and TTL 300. Caddy obtained
its certificate. Health answers 200 over IPv4 and IPv6, and the two-account sync passed through
the public name from E2B. The first encrypted backup and its freshness check passed. The script
stopped at 5/7 because many SSH connections tripped the VM's `ufw limit 22/tcp`; the remaining
steps ran by hand. `migrate.sh` now multiplexes SSH and starts Caddy and the backup timers
itself. Snapshot `socialhub-1-pre-cutover` (image 472556120) and the stopped old stack on the
dev host remain until 5 January 2027 for rollback. Production deploys from main are not armed
yet (`$HOME/.config/socialhub-production/cutover-host` is absent).

## Approvals

For any request that creates costs, send one short Discord message labelled **SocialHub**. Include
a two-column table with what gets created and the monthly price, then the total. Ask for yes or no.
A verified yes authorizes that purchase. Keep terminal commands out of the message and limit
status updates to one to three lines.

| What gets created | Monthly price excl. VAT |
|---|---:|
| One CX23 in Falkenstein, with IPv4 and automatic backups | €7.09 |
| Object Storage base fee for both buckets | €6.49 |
| **Total before usage overages** | **€13.58 (about €13.60)** |

After the live no-downtime rehearsal, send the result in Discord and ask one separate yes/no
question for the maintenance window.

## What moves and what does not

| Data | Where today | After | How |
|---|---|---|---|
| Encrypted objects (chat media, contact photos, post media) | Garage bucket `socialhub-encrypted` | Hetzner Object Storage, same bucket name | `rclone` byte for byte; already client-encrypted, nothing is decrypted or re-encrypted |
| Database | Postgres 16 volume | Postgres 16 on the VM | `pg_dump -Fc` streamed into `pg_restore` over SSH |
| Cache and rate limits | Dragonfly | Dragonfly on the VM | not copied; rebuilt empty (counters restart) |
| Secrets | Vault `kv socialhub/staging` | Vault `kv socialhub/production`, rendered to `/etc/socialhub/stack.env` (mode 600) on the VM | `provision.sh` over SSH; the VM never talks to Vault |
| Public API and TLS | `socialhub-api.glowingkitty.com`, Caddy on the dev host | Same API name on the VM, automatic Let's Encrypt | `setup.sh` |
| Web origin and RP ID | `socialhub.glowingkitty.com` on Vercel | Same name on Vercel | Preserve the CNAME and confirm the Vercel API target |

`identifier_key` must be copied unchanged (the checklist does it): it keys the HMACs of emails and IPs.

## S3 compatibility with Hetzner Object Storage

Checked against the server code (`crates/socialhub-server/src/storage.rs`) and Hetzner's public docs
(docs.hetzner.com/storage/object-storage, read 18 Dec 2026).

| Topic | Finding | Status |
|---|---|---|
| Auth | Server signs every request with SigV4 (headers, payload hash). Hetzner supports SigV4. | docs |
| Region string | The adapter hard-coded `garage` as the signing region. Now `SOCIALHUB_S3_REGION` (default `garage`). Hetzner's docs do not state the region string; the location code (`fsn1`) is the expected one. | **unverified**: `smoke.sh --probe` finds it |
| Addressing | The adapter used path-style only. Now `SOCIALHUB_S3_ADDRESSING=path\|virtual` (default `path`). Hetzner's docs show only virtual-hosted URLs (`bucket.fsn1.your-objectstorage.com`) and never mention path-style. | **unverified**: `smoke.sh --probe` tries both |
| Presigned URLs | The server never creates them; browsers and apps talk only to the API, which streams objects. Hetzner supports presigning (SigV4 query), and `smoke.sh` tests it, for any future use. | n/a today |
| Multipart | The server uploads each chunk with a single PUT (limit 5 GB per PUT at Hetzner; chunks are far smaller). Multipart is used only by `rclone` during the migration and is covered by the smoke test; Hetzner allows 10,000 parts, 5 GB per part. | docs + tested locally |
| CORS | Not needed: no browser request ever reaches the bucket. `apply-bucket-config.sh` clears CORS by default and can set it (`--cors-origin`) if presigned browser access is ever added. | by design |
| Lifecycle | `AbortIncompleteMultipartUpload` (7 days) for everything; `Expiration` (2 days) only for the prefix `tmp/` (reserved for short-lived relay objects, such as older-history transfers). Hetzner supports `Expiration.Days`, `AbortIncompleteMultipartUpload` and prefix filters. Durable objects get **no** bucket expiry: the worker deletes them at their own expiry and a bucket rule would also delete photos that contacts or posts still reference. | docs + tested locally |
| Bucket creation | Production never creates the bucket (`initialize` runs only in development); you create it in the console. Hetzner's CreateBucket accepts only a few headers, which does not matter here. | docs |
| Credentials | One project key serves both private buckets during the migration, as approved by Marco. The January hardening task separates the keys and verifies per-bucket access. | docs |
| Encryption at rest | Hetzner offers only SSE-C; not used. Objects are already client-encrypted, backups are age-encrypted. | by design |
| Limits | 750 requests/s per bucket, 50 million objects, 64 kB minimum billable size (many tiny chunks cost more than their bytes). | docs |

Because the two unverified items are settings and the check is automatic, the first real contact with
Hetzner costs nothing: `go.sh` runs the smoke test and, if it fails, the probe, and stops before
changing anything.

## Parts

- `scripts/s3/lib.sh`, `apply-bucket-config.sh` (lifecycle + CORS, reads back), `smoke.sh` (put, get, head,
  list, overwrite, presigned GET and tampering, 3-part multipart, abort, delete, optional CORS preflight,
  `--probe`). Work against any S3 endpoint.
- `infra/hetzner/cloud-init.yaml`: optional first-boot hardening (key-only SSH, firewall, updates).
- `infra/hetzner/setup.sh`: idempotent VM setup: ufw (22, 80, 443, TURN), key-only SSH with a lock-out guard,
  unattended upgrades with a 04:30 reboot window, Docker, Caddy with automatic TLS, 2 GiB swap, journald
  limits, fail2ban, `age` and `rclone`, backup timers.
- `infra/hetzner/compose.yaml`: API, worker, migrate, Postgres 16, Dragonfly (pinned), web, TURN. Prebuilt images
  only, memory limits, `no-new-privileges`, dropped capabilities, log rotation, Postgres and the API reachable
  only inside the compose network; only the host Caddy sees port 18017 on loopback.
- `provision.sh`: preflight, setup, secrets (Vault to the VM), images, start. `--images from-host` ships the
  images the running stack already uses, so the VM serves the revision that was tested.
- `backup.sh` (02:30 UTC, on the VM): `pg_dump | age | rclone` to the backup bucket with a hash file, 14 days
  retention, refuses empty dumps. `restore-test.sh`: newest backup into a scratch database, hash check, decrypt,
  restore, migrations and row counts; also `--freshness-only` (daily on the VM, fails if the newest backup is
  older than 36 hours; watch the journal or add an uptime/alert check). Only the public age key is on the VM, so
  a compromised VM cannot read old backups; the private key is in Vault `socialhub/backup-identity`.
- `copy-objects.sh`, `verify-objects.sh`, `pg-manifest.sh`: the migration building blocks.
- `migrate.sh` (`rehearse`, `cutover`, `rollback [--carry-back]`, `status`), `go.sh` (the one command),
  `two-account-sync.sh` (a message between two fresh test accounts through the public name).

## Migration timeline

Lower the API DNS TTL to 300 seconds and wait out the former TTL before cutover. The Vercel CNAME
serves the browser origin and RP ID. Keep its AASA file in place. The intended A/AAAA and CAA
changes apply to the API hostname.

1. **Smoke and bucket rules** (no downtime). Both buckets pass `smoke.sh`; lifecycle applied and read back.
2. **Provision**: VM hardened, Docker and Caddy installed, secrets from Vault, images loaded, empty stack healthy
   on loopback. DNS is untouched, so Caddy cannot get a certificate yet (it gets one at step 7).
3. **Rehearsal** (no downtime): objects copied, counts, bytes and hashes verified; the live database is dumped and
   restored into a scratch database on the VM, row counts compared; the scratch database is dropped.
4. **Cutover** (maintenance window, typically 10 to 20 minutes, mostly the final sync and dump):
   get Marco's explicit approval after the rehearsal. Take one snapshot of the Hetzner VM;
   pre-sync objects while live; stop `web`, `worker`, `server` on the old host (Postgres and Garage stay up);
   final `rclone sync` (also removes objects the worker expired meanwhile) and full hash verification; dump and
   restore Postgres into the VM (`--clean --if-exists`); compare row counts of every table; start the stack;
   health on loopback; **DNS flip** (manual, or `--dns-hook`); the script waits for the new A record, Caddy
   fetches the certificate on first contact, `https://host/api/health`, then `two-account-sync.sh`.
5. **After**: the old stack stays stopped and intact for 14 days. Give dev a new staging Compose
   project with fresh database, bucket and test accounts. Point previews and dev builds at staging.
   Delete the temporary snapshot after the rollback window.

## Verification (what "done" means)

- `OBJECTS ok count=N bytes=B` (counts, sizes, content hashes of both buckets equal).
- Row counts of all tables identical before and after the restore.
- `/api/health` on loopback and through `https://socialhub-api.glowingkitty.com` on both IP families.
- Origin and CORS from Vercel, the existing RP ID and AASA at the Vercel hostname, sign-in and sync
  from TestFlight, and calls that exercise TURN over the new hostname.
- `STORAGE CHECK ok` (`socialhub-server storage-check` on the VM): the server's own adapter writes, reads and
  deletes an object in the new bucket with the production region, addressing and keys.
- `TWO-ACCOUNT SYNC ok`: two new anonymous test accounts connect and exchange a message through the public name
  (media needs an email account, so the bucket itself is covered by the storage check and the smoke test).
- Next day: `restore-test.sh --env production` prints `RESTORE TEST ok`, and `socialhub-backup.timer`
  has run. Schedule the full check monthly from the Vault-capable host.

## Rollback

- Before the DNS flip, or if verification fails: `migrate.sh --env production --vm IP rollback` stops the new
  stack, starts the old one and tells you to point DNS back (TTL 300 s). Nothing on the old side was changed.
- After real users wrote data on the new host: add `--carry-back` to copy new objects and the database back
  before the old stack starts (the database is replaced by the new host's dump).
- The new buckets and VM are never deleted automatically.

## Updating the new server later

The promotion controller queues `scripts/production-deploy.sh request FULL_SHA` after the
exact revision reaches `origin/main`. The trigger is off until the approved cutover has a real
`cutover-ok` receipt in the canonical dev checkout and
`$HOME/.config/socialhub-production/cutover-host` contains the approved VM's IPv4 address.
Create that file with mode 600 after verifying the API DNS and TLS. A rollback disarms the
trigger. The deploy checks both GitHub gates and the exact `origin/main` tip before building
in E2B and again before activation. It updates the backend image for server, worker and migrate.

The web origin and passkey RP ID stay on `socialhub.glowingkitty.com`. TestFlight uses
`https://socialhub-api.glowingkitty.com/api`. Include that existing API hostname in the
coordinated Caddy and DNS cutover. Dev and Vercel previews use staging with isolated test data.
The production backend trigger does not deploy the Vercel frontend.

After activation, run `scripts/production-deploy.sh verify FULL_SHA` on the dev host. It checks
the revision label from the running server and worker image IDs and confirms that the public
API is healthy on the approved VM. A successful deployment records its exact SHA under
`.local/production-deploy/` in the canonical checkout. If a launch fails after migration,
check the VM and schema before rolling back the image.

The promotion lane must pass an approved main revision to the production deploy. Use x86 images
for the VM. For a build on the VM, run `infra/hetzner/provision.sh --env production --host IP
--steps images,up --images build-on-vm --revision SHA`. Secrets change in Vault, then apply
`--steps secrets,up`.

## Production Vault

Production's secrets live on socialhub-1 in its own Vault (owner decision, 23 Dec 2026), not on the
dev host. The design is copied from OpenMates' production Vault (`backend/core/vault`): one node, one
unseal key kept on the server for automatic unsealing, the root token revoked right after setup (a
temporary one is made from the unseal key when admin work needs it and revoked again), and a scoped
periodic (168 h) service token renewed every day. Storage is raft, so backups are consistent online
snapshots.

- **Where**: the `vault` service in `infra/hetzner/compose.yaml` (no published port: only `docker
  exec` on the VM reaches it), data in `/var/lib/socialhub/vault` (encrypted by Vault), unseal key and
  service token in `/etc/socialhub/vault/` (root only). Tool: `socialhub-vault` (`infra/hetzner/`).
- **Paths**: `socialhub/production` (the settings), `socialhub/app` (values set with `app-secret`,
  by env name, including the live Stripe keys) and `socialhub/backup-identity`.
- **The app never reads Vault at run time**: `socialhub-vault render` writes `/etc/socialhub/stack.env`
  and `local.env`, and compose starts from those. A sealed, stopped or broken Vault cannot take down a
  running app, and after a reboot the app starts at once; `socialhub-vault-unseal.service` unseals
  Vault in parallel.
- **Entering secrets**: `sudo app-secret set NAME` (the phone admin user may run only `app-secret`).
  It writes into Vault, renders, restarts server and worker, checks health and rolls Vault back if
  the check fails.
- **Timers**: `socialhub-vault-renew.timer` (daily; fails below 72 h) and `socialhub-vault-backup.timer`
  (02:50 UTC: snapshot to the backup bucket under `vault/`, kept 30 days).
- **Recovery key**: the unseal key. Marco keeps a copy off the server, in his password manager:
  `sudo app-secret recovery-key` shows it on his own terminal once, never in chat.
- **Lost server**: new VM, `provision.sh --steps setup`, fetch the newest `vault/vault-*.snap` from the
  backup bucket (new Object Storage keys from the Hetzner console if needed), `socialhub-compose up -d
  vault`, `socialhub-vault restore FILE` (asks for the recovery key), `socialhub-vault render`, then
  `--steps images,up`. The database comes back from its own backup, decrypted with the identity from
  Vault.
- **Releases** (`scripts/production-deploy.sh`) use no secrets. `provision.sh --env production` reads
  only origin, rp_id and api_host from the VM's Vault and lets the VM render its own files.
- **Switch** from the dev Vault: `infra/hetzner/vault-switch.sh --host IP` (fresh backup, init, copy
  over SSH stdin, `app-secret` values moved on the VM, render and compare, restart only if different
  with automatic rollback, snapshot). Afterwards the dev host's standing read token
  (`~/.config/socialhub-production/vault-token`) is revoked. Production secrets in the dev Vault are
  deleted only with Marco's separate yes.
- **Tests**: `infra/hetzner/tests/vault.sh` (E2B, real Vault binary): fresh install, token scope and
  renewal, `app-secret` in Vault mode with rollback, restart and Vault down (env files untouched),
  backup, restore on a new server with the recovery key, a wrong key, token reissue.

## Tests and what they do not cover

`scripts/e2b.sh hosting` (E2B only) runs: shellcheck of every script; env rendering (rejecting incomplete and
unsafe values); bucket config, smoke test, probe and a wrong-key failure against local Garage; object copy,
resume, sync deletion, count and hash verification with a deliberately corrupted object; Postgres dump and
restore over a migrated schema with row-count manifests; encrypted backup, restore test, wrong key, tampered
file and empty dump; the Rust S3 adapter tests (path and virtual-host URLs, round trip against Garage); the
`storage-check` command, and the two-account CLI sync against a local server. Still unverified in the production account: the real
Hetzner endpoint (region and addressing), SSH/cloud-init/`setup.sh`/Caddy certificate issuance on a real VM,
the image transfer, and `migrate.sh`/`go.sh` end to end (they only parse and run `--help` in the suite). The
rehearsal phase is the first full exercise and changes nothing live.
