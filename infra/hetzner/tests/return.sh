#!/usr/bin/env bash
# Runs INSIDE an E2B sandbox: the way back after a server release, with the real compose.yaml, both
# real server versions and a database that already has the new version's migrations.
#   infra/hetzner/tests/return.sh OLD_SOURCE.tar.gz OLD_SHA
set -euo pipefail
cd "$(dirname "$0")/../../.."; root=$PWD
[[ "$HOME" == /home/user || -n "${E2B_SANDBOX:-}${E2B_SANDBOX_ID:-}" ]] || { echo "only inside E2B" >&2; exit 2; }
source_tar="$(realpath "${1:?old source}")" old="${2:?old sha}" new=1111111111111111111111111111111111111111
ok() { echo "ok: $*"; }
bad() { echo "FAILED: $*" >&2; sudo socialhub-compose logs --tail 25 server worker migrate 2>&1 | tail -40; exit 1; }
sudo apt-get update -qq >/dev/null; sudo apt-get install -y -qq docker.io docker-compose >/dev/null 2>&1 || true
command -v dockerd >/dev/null || { curl -fsSL https://get.docker.com | sudo sh >/dev/null 2>&1; }
(sudo dockerd >/tmp/dockerd.log 2>&1 &); for _ in $(seq 60); do sudo docker info >/dev/null 2>&1 && break; sleep 1; done
sudo docker compose version >/dev/null 2>&1 || { sudo mkdir -p /usr/local/lib/docker/cli-plugins; sudo curl -fsSL -o /usr/local/lib/docker/cli-plugins/docker-compose "https://github.com/docker/compose/releases/download/v2.39.4/docker-compose-linux-x86_64"; sudo chmod +x /usr/local/lib/docker/cli-plugins/docker-compose; }

export CARGO_PROFILE_DEV_DEBUG=0 CARGO_TARGET_DIR=$root/target
mkdir -p /tmp/old /tmp/image; tar -xzf "$source_tar" -C /tmp/old
image() { # $1 sha, from the binary just built
  cp target/debug/socialhub-server /tmp/image/
  printf 'FROM debian:bookworm-slim\nRUN apt-get update -qq && apt-get install -y -qq ca-certificates libssl3 >/dev/null\nCOPY socialhub-server /usr/local/bin/\nUSER 65534:65534\nENTRYPOINT ["socialhub-server"]\n' > /tmp/image/Dockerfile
  sudo docker build -q --label "dev.socialhub.revision=$1" -t "socialhub-server:$1" /tmp/image >/dev/null
}
cargo build --locked -q -p socialhub-server; image "$new"
(cd /tmp/old && cargo build --locked -q -p socialhub-server); image "$old"
# The web container only passes /api on here.
printf 'FROM caddy:2-alpine\nCOPY Caddyfile /etc/caddy/Caddyfile\n' > /tmp/image/Dockerfile
printf ':80 {\n handle_path /api/* {\n reverse_proxy server:8017\n }\n}\n' > /tmp/image/Caddyfile
sudo docker build -q -t socialhub-web:test /tmp/image >/dev/null

sudo mkdir -p /etc/socialhub /opt/socialhub/vault /var/lib/socialhub/vault
sudo cp infra/hetzner/compose.yaml /opt/socialhub/; sudo cp infra/hetzner/vault/vault.hcl /opt/socialhub/vault/
sed -n "/^install -m 755 \/dev\/stdin \/usr\/local\/bin\/socialhub-compose/,/^CONF$/p" infra/hetzner/setup.sh | sed '1d;$d' | sudo tee /usr/local/bin/socialhub-compose >/dev/null
sudo chmod 755 /usr/local/bin/socialhub-compose
sudo tee /etc/socialhub/stack.env >/dev/null <<ENV
POSTGRES_PASSWORD=only-for-this-test
SOCIALHUB_BREVO_API_KEY=not-a-key
SOCIALHUB_IDENTIFIER_KEY=$(head -c 32 /dev/zero | sha256sum | cut -c1-64)
SOCIALHUB_ORIGIN=https://app.example.org
SOCIALHUB_API_HOST=api.example.org
SOCIALHUB_RP_ID=app.example.org
SOCIALHUB_S3_ACCESS_KEY=test
SOCIALHUB_S3_SECRET_KEY=test
SOCIALHUB_S3_BUCKET=test
SOCIALHUB_S3_REGION=test
SOCIALHUB_S3_ENDPOINT=http://127.0.0.1:9
SOCIALHUB_SMTP_FROM=test@example.org
ENV
sudo touch /etc/socialhub/local.env /etc/socialhub/profile.env
printf 'SOCIALHUB_IMAGE_TAG=test\nSOCIALHUB_BACKEND_IMAGE_TAG=%s\n' "$old" | sudo tee /etc/socialhub/image.env >/dev/null
db() { sudo socialhub-compose exec -T postgres psql -U socialhub -d socialhub -qtAc "$1"; }
runs() { for s in server worker; do [[ "$(sudo docker inspect -f '{{index .Config.Labels "dev.socialhub.revision"}} {{.State.Running}}' "$(sudo socialhub-compose ps -q $s)")" == "$1 true" ]] || return 1; done; }
healthy() { for _ in $(seq 40); do curl -fsS --max-time 5 http://127.0.0.1:18017/api/health 2>/dev/null | grep -q '"ok"' && return; sleep 1; done; return 1; }

sudo socialhub-compose up -d postgres dragonfly migrate server worker web >/dev/null 2>&1 || bad "old version does not start"
healthy && runs "$old" || bad "old version is not healthy"; before=$(db 'SELECT max(version) FROM _sqlx_migrations'); ok "old version runs, newest migration $before"
sudo bash -s -- check "$old" < infra/hetzner/return-backend.sh || bad "check with the old image"
if sudo bash -s -- check 2222222222222222222222222222222222222222 < infra/hetzner/return-backend.sh; then bad "check without the image must fail"; fi; ok "a missing old image is noticed"
# As scripts/production-deploy.sh starts it (over stdin), then as a file.
sudo bash -s -- "$new" < infra/hetzner/deploy-backend.sh >/dev/null 2>&1; code=$?
if runs "$new"; then echo "note: deploy over stdin works"; else echo "note: deploy over stdin exits $code but the OLD version still runs"; fi
sudo bash infra/hetzner/deploy-backend.sh "$new" </dev/null >/dev/null 2>&1 || bad "deploy"
healthy && runs "$new" || bad "new version"; after=$(db 'SELECT max(version) FROM _sqlx_migrations'); ((after > before)) || bad "no newer migration to test with"; ok "new version runs, newest migration $after"
sudo bash -s -- run "$old" < infra/hetzner/return-backend.sh 2>/tmp/run.err || { cat /tmp/run.err; bad "return"; }
healthy && runs "$old" || bad "after the return"; [[ "$(db 'SELECT max(version) FROM _sqlx_migrations')" == "$after" ]] || bad "the database changed"; ok "old version runs on the newer database"
grep -qx "SOCIALHUB_IMAGE_TAG=test" /etc/socialhub/image.env 2>/dev/null || sudo grep -qx "SOCIALHUB_IMAGE_TAG=test" /etc/socialhub/image.env || bad "the web tag is lost"
sudo socialhub-compose restart server worker >/dev/null 2>&1; healthy && runs "$old" || bad "after a restart"; ok "still the old version after a restart"
sudo pkill dockerd; sleep 6; (sudo dockerd >>/tmp/dockerd.log 2>&1 &); for _ in $(seq 60); do sudo docker info >/dev/null 2>&1 && break; sleep 1; done
healthy && runs "$old" || bad "after a reboot"; ok "still the old version after Docker started again, as after a reboot"
if sudo socialhub-compose up -d server worker >/tmp/up.log 2>&1; then echo "note: a plain up works"; else ok "a plain up stops at migrate, as the runbook warns"; fi
if healthy && runs "$old"; then echo "note: the running version survives a plain up"; else echo "note: a plain up takes the server DOWN"; fi
sudo bash -s -- run "$old" < infra/hetzner/return-backend.sh >/dev/null 2>&1 || bad "return again"; ok "the return script repairs that"
echo "RETURN TEST ok"
