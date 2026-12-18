# Hetzner move: checklist for Marco (one page)

You do the clicks and the Vault commands below. Then one command moves everything. Nothing is
ordered, created or changed for you; the running site is not touched until the cutover step, and
the old stack stays intact for rollback. Why and how it works: [hetzner-migration.md](hetzner-migration.md).

## 1. Hetzner account and projects (console.hetzner.com)

1. Register at Hetzner with the SocialHub billing details. Verify the account (ID check can take a day).
2. **Data processing agreement:** conclude Hetzner's DPA (Auftragsverarbeitungsvertrag) in your
   account's data-protection/legal settings, download the signed PDF, keep it where the other DPAs
   are. (I could not confirm the exact menu from Hetzner's public docs; if you cannot find it, ask
   Hetzner support for the AVV and note the date in `docs/legal/gdpr-compliance.md`.)
3. Create **two projects** (separate projects mean separate S3 keys, so a stolen VM key cannot touch backups):
   - `socialhub`: the server and the data bucket
   - `socialhub-backup`: only the backup bucket
4. Set a budget alert in each project's billing settings (about 30 EUR a month).

## 2. Server (project `socialhub` > Servers > Add Server)

- Location **Falkenstein (fsn1)**. Image **Ubuntu 24.04**. Type **Shared vCPU, x86 (Intel/AMD): CX23**
  (2 vCPU, 4 GB, 40 GB). **Not Arm/Ampere:** the images are built for x86.
- Networking: IPv4 **and** IPv6 on.
- SSH key: add the dev host's public key. If none exists yet, on the dev host run
  `ssh-keygen -t ed25519 -N "" -f ~/.config/socialhub/hetzner_ed25519` and paste
  `~/.config/socialhub/hetzner_ed25519.pub`. Do not set a root password.
- Backups option: on (about +20%), a second safety net next to the nightly database backup.
- Cloud config: paste the contents of `infra/hetzner/cloud-init.yaml`.
- Name: `socialhub-1`. Create it and note the **public IPv4**.
- **Firewall** (project > Firewalls > Create, then apply to `socialhub-1`), inbound only:
  TCP 22, TCP 80, TCP 443, TCP+UDP 3478, UDP 49160-49260 (voice calls), ICMP. Outbound: allow all.

## 3. Object Storage (S3)

1. Project `socialhub` > Object Storage > Create bucket: name `socialhub-encrypted`
   (names are unique across all of Hetzner; if taken, use `socialhub-encrypted-<4 random letters>` and
   put that name in Vault below), location **Falkenstein (fsn1)**, **private**, no object lock.
2. Project `socialhub` > Security > S3 credentials > Generate credentials. Copy the access key and the
   secret now: the secret is shown once.
3. Project `socialhub-backup` > Object Storage > Create bucket: `socialhub-backups`
   (same naming rule), location **Nuremberg (nbg1)**, private. Generate credentials there too.

## 4. Vault (on the dev host)

Run these in a shell on the dev host. `v` runs the Vault CLI in the Vault container with an admin
token (the deploy token cannot write). Replace every `<placeholder>`; real values never go into git or chat.

```sh
read -rs ADMIN_TOKEN; export ADMIN_TOKEN       # a Vault admin or temporary root token
v() { docker exec -i -e VAULT_ADDR=http://127.0.0.1:8200 -e VAULT_TOKEN="$ADMIN_TOKEN" vault vault "$@"; }

# Backup key pair: the PRIVATE key stays only in Vault; the VM gets only the public key.
age-keygen -o /tmp/socialhub-backup.key          # prints "Public key: age1..." (apt install age if missing)
v kv put -mount=kv socialhub/backup-identity age_identity=- < /tmp/socialhub-backup.key
shred -u /tmp/socialhub-backup.key

# The new server's settings. identifier_key and brevo_api_key are copied UNCHANGED from the running
# stack (a new identifier_key would orphan every hashed email and rate limit).
v kv put -mount=kv socialhub/production \
  origin="https://socialhub.glowingkitty.com" rp_id="socialhub.glowingkitty.com" \
  smtp_from="<the verified sender address already used on staging>" \
  postgres_password="$(openssl rand -hex 24)" \
  identifier_key="$(v kv get -mount=kv -field=identifier_key socialhub/staging)" \
  brevo_api_key="$(v kv get -mount=kv -field=brevo_api_key socialhub/staging)" \
  turn_secret="$(openssl rand -hex 32)" \
  s3_endpoint="https://fsn1.your-objectstorage.com" s3_region="fsn1" s3_bucket="socialhub-encrypted" \
  s3_access_key="<data bucket access key>" s3_secret_key="<data bucket secret key>" \
  backup_s3_endpoint="https://nbg1.your-objectstorage.com" backup_s3_region="nbg1" backup_bucket="socialhub-backups" \
  backup_s3_access_key="<backup access key>" backup_s3_secret_key="<backup secret key>" \
  backup_age_recipient="<the age1... public key printed above>"

# Let the deploy token read the new paths (once):
v policy write socialhub-staging - < infra/hetzner/vault-policy.hcl
unset ADMIN_TOKEN
```

Optional keys (copy from `socialhub/staging` the same way if the running site uses them): `admin_email`,
`typesafe_api_key`, `sightengine_api_user`, `sightengine_api_secret`, `photodna_key`, `arachnid_user`,
`arachnid_token`, `telegram_bot_token`, `moderation`, `calls`, `signup_cap`, `product_name`.
Add them with `v kv patch -mount=kv socialhub/production key=value`. `calls` must name the new host: `{"turn_urls":["turn:socialhub.glowingkitty.com:3478?transport=udp","turn:socialhub.glowingkitty.com:3478?transport=tcp"],"stun_urls":["stun:socialhub.glowingkitty.com:3478"]}`.

## 5. DNS (one day before)

At the DNS provider of `glowingkitty.com`, lower the TTL of `socialhub.glowingkitty.com` to **300 seconds**.
Do not change the address yet; the script tells you when.

## 6. The command

On the dev host (or tell a chat to run it):

```sh
infra/hetzner/go.sh --vm <server IPv4> --ssh-key ~/.config/socialhub/hetzner_ed25519
```

It tests both buckets, applies the bucket rules, builds the server, rehearses the migration with no
downtime, asks "Start the maintenance window now?", then runs the cutover (about 10 to 20 minutes of
downtime). When it prints **ACTION: set the A record**, change the A record of
`socialhub.glowingkitty.com` to the server's IPv4 (and AAAA to its IPv6, or delete the AAAA). It waits
for DNS, fetches the certificate, runs the two-account test through the public name and prints
`TWO-ACCOUNT SYNC ok`. If anything fails: `infra/hetzner/migrate.sh --env production --vm <IP> rollback`.

## 7. Afterwards

- Keep the old stack stopped but intact for 14 days, then let the host's disk policy retire it.
- Next day: `infra/hetzner/restore-test.sh --env production --log .local/hetzner/restore-tests.log`
  must print `RESTORE TEST ok`; repeat monthly.
- Ask Hetzner to confirm the DPA is on file; update the processor note in the legal docs if the date changes.
