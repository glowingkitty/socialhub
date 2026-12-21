# Hetzner production move checklist

Production runs approved main revisions in the separate SocialHub Hetzner account, project
`socialhub`. The dev host runs staging for `dev`. See [the runbook](hetzner-migration.md) for the
rehearsal, the approval checkpoint and rollback.

## 1. Account

- Use the managed `hcloud --context socialhub` and `gandi --account personal` clients on the dev host.
  Handle cost approval in one SocialHub Discord message as described in the [runbook](hetzner-migration.md#approvals).
- Marco signs Hetzner's Art. 28 DPA (AVV) in the new account before moving user data. Keep the signed
  copy privately and record the date in [GDPR compliance](../legal/gdpr-compliance.md).
- Set the project alert to about €30/month in [Hetzner Console Usage](https://console.hetzner.com/usage).
  The public Cloud API does not expose this alert.

## 2. Server (project `socialhub` > Servers > Add Server)

- Location **Falkenstein (fsn1)**. Image **Ubuntu 24.04**. Type **Shared vCPU, x86 (Intel/AMD): CX23**
  (2 vCPU, 4 GB, 40 GB). Check live capacity. Try CX23 in `fsn1`, `nbg1`, then `hel1`, then
  repeat for CX33. Ask Marco before selecting a more expensive type.
- Networking: IPv4 **and** IPv6 on.
- SSH key: add the dev host's public key. If none exists yet, on the dev host run
  `ssh-keygen -t ed25519 -N "" -f ~/.config/socialhub/hetzner_ed25519` and paste
  `~/.config/socialhub/hetzner_ed25519.pub`. Do not set a root password.
- Backups option: on (about +20%), a second safety net next to the nightly database backup.
- Cloud config: use `infra/hetzner/cloud-init.yaml` in the Console if the managed client cannot send
  user data. The provisioning kit applies the same SSH and firewall settings after first boot.
- Name: `socialhub-1`. Create it and note the **public IPv4**.
- **Firewall** (project > Firewalls > Create, then apply to `socialhub-1`), inbound only:
  TCP 22, TCP 80, TCP 443, TCP+UDP 3478, UDP 49160-49260 (voice calls), ICMP. Outbound: allow all.

## 3. Object Storage (S3)

- Create private `socialhub-encrypted` in `fsn1` and private `socialhub-backups` in `nbg1`, both in
  the new SocialHub account. Budget one €6.49/month Object Storage base fee.
- Generate S3 credentials in Hetzner Console. Use distinct data and backup keys and scope them with
  bucket policies, since keys can access every bucket in their project by default. Keep a policy
  administrator credential off the VM. Verify each permitted operation and test that each runtime
  key is denied on the opposite bucket before transferring user data.
- Use the Hetzner S3 API to create the buckets once credentials are available. If either name is
  taken, use a unique suffix and record the real bucket name in Vault.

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
  api_host="socialhub-api.glowingkitty.com" \
  smtp_from="<the verified sender address already used on staging>" \
  postgres_password="$(openssl rand -hex 24)" \
  identifier_key="$(v kv get -mount=kv -field=identifier_key socialhub/staging 2>/dev/null || v kv get -mount=kv -field=evidence_key socialhub/staging)" \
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

Use the active staging identifier key unchanged. Older staging Vault entries name the same value
`evidence_key`. Compare it with the running server's `SOCIALHUB_IDENTIFIER_KEY` without printing
either value. Verify `brevo_api_key` the same way.

Optional keys (copy from `socialhub/staging` the same way if the running site uses them): `admin_email`,
`typesafe_api_key`, `sightengine_api_user`, `sightengine_api_secret`, `photodna_key`, `arachnid_user`,
`arachnid_token`, `telegram_bot_token`, `moderation`, `calls`, `signup_cap`, `product_name`.
Add them with `v kv patch -mount=kv socialhub/production key=value`. `calls` must name the new host: `{"turn_urls":["turn:socialhub-api.glowingkitty.com:3478?transport=udp","turn:socialhub-api.glowingkitty.com:3478?transport=tcp"],"stun_urls":["stun:socialhub-api.glowingkitty.com:3478"]}`.

## 5. DNS (one day before)

The live web name `socialhub.glowingkitty.com` is a Vercel CNAME and the WebAuthn RP ID.
The existing web and TestFlight builds use `socialhub-api.glowingkitty.com` for the backend. The
proposed cutover moves that API name and preserves the web CNAME. Lower the API A/AAAA TTL to 300
and wait out the previous TTL. Add a CAA record allowing Let's Encrypt at the API name.

## 6. Rehearsal and cutover

From the checkout, run:

```sh
infra/hetzner/go.sh --vm <server IPv4> --ssh-key /home/superdev/.config/socialhub/hetzner_ed25519 \
  --images build-on-vm --revision <approved main commit SHA> --rehearse-only
```

The existing host's images are arm64. The CX23 needs x86 images from the approved main commit.
After the no-downtime rehearsal, send the result to Marco in Discord and get his explicit yes.
Take one VM snapshot before the maintenance window. Run `migrate.sh cutover` and use Gandi to
set the API A and AAAA records to the VM at TTL 300. Verify production from the public name,
Vercel and TestFlight. If verification fails, follow the runbook's rollback steps.

## 7. Afterwards

- Keep the stopped rollback stack and its volumes for 14 days. Use separate volumes and test
  accounts for staging. Delete the temporary Hetzner snapshot after the rollback period.
- Next day, run `infra/hetzner/restore-test.sh --env production --log .local/hetzner/restore-tests.log`
  and require `RESTORE TEST ok`. Schedule the full restore monthly from the host that can access
  Vault. The VM's timer checks backup freshness.
