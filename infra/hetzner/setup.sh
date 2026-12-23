#!/usr/bin/env bash
# Idempotent VM setup. Runs ON the Hetzner VM as root (provision.sh copies the kit and runs it):
# Ubuntu 24.04 or Debian 12. Safe to run again after every kit update.
#
#   setup.sh --host socialhub.glowingkitty.com [--no-turn]
#
# Installs/configures: firewall (SSH + 80 + 443, plus TURN ports), key-only SSH, unattended
# security upgrades with a 04:30 reboot window, Docker, Caddy (automatic TLS), age + rclone for
# encrypted backups, the nightly backup timer, a 2 GiB swap file, and journald limits.
set -euo pipefail
kit="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
host="" turn=1 root_from="" no_root_ssh=0
while [[ $# -gt 0 ]]; do
  case "$1" in
    --host) host="$2"; shift 2 ;;
    --no-turn) turn=0; shift ;;
    --root-from) root_from="$2"; shift 2 ;;   # root SSH only from this address (the operator host)
    --no-root-ssh) no_root_ssh=1; shift ;;    # deliberately allow only the admin user
    *) echo "unknown option $1" >&2; exit 2 ;;
  esac
done
[[ "$host" =~ ^[a-z0-9.-]+$ ]] || { echo "--host must be the public host name" >&2; exit 2; }
[[ -z $root_from || $root_from =~ ^[0-9]{1,3}(\.[0-9]{1,3}){3}$ ]] || { echo "--root-from must be an IPv4 address" >&2; exit 2; }
# With an admin key, AllowUsers lists shadmin and root@<root_from> only: without --root-from the
# operator host's root SSH (the deploy path) would be locked out. Refuse unless asked for.
if [[ -s "$kit/admin-authorized-key" && -z $root_from && $no_root_ssh == 0 ]]; then
  echo "refusing: --root-from <operator IPv4> is required (or --no-root-ssh), else root SSH is locked out" >&2; exit 2
fi
[[ $EUID -eq 0 ]] || { echo "run as root" >&2; exit 1; }
. /etc/os-release
case "$ID" in ubuntu|debian) ;; *) echo "unsupported OS $ID" >&2; exit 1 ;; esac
export DEBIAN_FRONTEND=noninteractive
step() { printf '\n== %s ==\n' "$*"; }

step "packages"
apt-get update -qq
apt-get install -y -qq ufw unattended-upgrades apt-listchanges curl ca-certificates gnupg rsync jq age rclone \
  fail2ban debian-keyring debian-archive-keyring apt-transport-https postgresql-client >/dev/null

step "SSH: keys only (refuses to lock you out)"
if ! grep -qs '^ssh-\|^ecdsa-\|^sk-' /root/.ssh/authorized_keys; then
  echo "no SSH key in /root/.ssh/authorized_keys: refusing to disable password login" >&2; exit 1
fi
install -d -m 755 /etc/ssh/sshd_config.d
install -m 644 /dev/stdin /etc/ssh/sshd_config.d/10-socialhub.conf <<'CONF'
PasswordAuthentication no
KbdInteractiveAuthentication no
PermitRootLogin prohibit-password
X11Forwarding no
MaxAuthTries 3
CONF
sshd -t && { systemctl reload ssh 2>/dev/null || systemctl reload sshd; }

step "firewall (ufw): 22 limited, 80, 443$([[ $turn == 1 ]] && echo ', TURN 3478 + relay range')"
ufw default deny incoming >/dev/null
ufw default allow outgoing >/dev/null
ufw limit 22/tcp >/dev/null
ufw allow 80/tcp >/dev/null
ufw allow 443/tcp >/dev/null
if [[ $turn == 1 ]]; then
  ufw allow 3478/udp >/dev/null; ufw allow 3478/tcp >/dev/null; ufw allow 49160:49260/udp >/dev/null
fi
ufw --force enable >/dev/null
ufw status | sed -n '1,14p'

step "unattended security upgrades (reboot 04:30 if needed)"
install -m 644 /dev/stdin /etc/apt/apt.conf.d/52socialhub-unattended <<'CONF'
Unattended-Upgrade::Automatic-Reboot "true";
Unattended-Upgrade::Automatic-Reboot-Time "04:30";
Unattended-Upgrade::Remove-Unused-Dependencies "true";
CONF
install -m 644 /dev/stdin /etc/apt/apt.conf.d/20auto-upgrades <<'CONF'
APT::Periodic::Update-Package-Lists "1";
APT::Periodic::Unattended-Upgrade "1";
CONF
systemctl enable --now unattended-upgrades >/dev/null 2>&1 || true

step "Docker"
if ! command -v docker >/dev/null || ! docker compose version >/dev/null 2>&1; then
  install -m 0755 -d /etc/apt/keyrings
  curl -fsSL "https://download.docker.com/linux/$ID/gpg" -o /etc/apt/keyrings/docker.asc
  chmod a+r /etc/apt/keyrings/docker.asc
  echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/$ID $VERSION_CODENAME stable" > /etc/apt/sources.list.d/docker.list
  apt-get update -qq
  apt-get install -y -qq docker-ce docker-ce-cli containerd.io docker-compose-plugin docker-buildx-plugin >/dev/null
fi
install -d -m 755 /etc/docker
install -m 644 /dev/stdin /etc/docker/daemon.json <<'CONF'
{"log-driver": "json-file", "log-opts": {"max-size": "10m", "max-file": "3"}, "live-restore": true, "no-new-privileges": true}
CONF
systemctl enable --now docker >/dev/null
systemctl reload docker 2>/dev/null || true

step "Caddy (automatic TLS)"
if ! command -v caddy >/dev/null; then
  curl -fsSL 'https://dl.cloudsmith.io/public/caddy/stable/gpg.key' | gpg --dearmor --yes -o /usr/share/keyrings/caddy-stable-archive-keyring.gpg
  curl -fsSL 'https://dl.cloudsmith.io/public/caddy/stable/debian.deb.txt' > /etc/apt/sources.list.d/caddy-stable.list
  apt-get update -qq
  apt-get install -y -qq caddy >/dev/null
fi
install -d -m 755 /etc/caddy/conf.d
install -m 644 "$kit/Caddyfile.host" /etc/caddy/conf.d/socialhub.caddy
echo 'import /etc/caddy/conf.d/*.caddy' > /etc/caddy/Caddyfile
install -d -m 755 /etc/systemd/system/caddy.service.d
printf '[Service]\nEnvironment=SOCIALHUB_HOST=%s\n' "$host" > /etc/systemd/system/caddy.service.d/socialhub.conf
systemctl daemon-reload
caddy validate --config /etc/caddy/Caddyfile --adapter caddyfile >/dev/null 2>&1 || SOCIALHUB_HOST="$host" caddy validate --config /etc/caddy/Caddyfile --adapter caddyfile
systemctl enable caddy >/dev/null; systemctl restart caddy

step "swap (2 GiB) and journald limits"
if ! swapon --show | grep -q .; then
  fallocate -l 2G /swapfile && chmod 600 /swapfile && mkswap /swapfile >/dev/null && swapon /swapfile
  grep -q '^/swapfile' /etc/fstab || echo '/swapfile none swap sw 0 0' >> /etc/fstab
fi
install -d /etc/systemd/journald.conf.d
printf '[Journal]\nSystemMaxUse=300M\nMaxRetentionSec=14day\n' > /etc/systemd/journald.conf.d/socialhub.conf
systemctl restart systemd-journald

step "SocialHub files"
install -d -m 755 /opt/socialhub
install -d -m 700 /etc/socialhub
install -m 644 "$kit/compose.yaml" /opt/socialhub/compose.yaml
install -d -m 755 /usr/local/lib/socialhub
install -m 644 "$kit/lib/backup-common.sh" /usr/local/lib/socialhub/backup-common.sh
install -m 755 "$kit/pg-manifest.sh" /usr/local/lib/socialhub/pg-manifest.sh
install -m 755 "$kit/backup.sh" /usr/local/sbin/socialhub-backup
install -m 755 "$kit/restore-test.sh" /usr/local/sbin/socialhub-restore-test
install -m 755 "$kit/app-secret" /usr/local/sbin/app-secret
install -m 755 "$kit/socialhub-vault" /usr/local/sbin/socialhub-vault
install -m 755 "$kit/lib/render-env.sh" /usr/local/lib/socialhub/render-env.sh
install -d -m 755 /opt/socialhub/vault
install -m 644 "$kit/vault/vault.hcl" /opt/socialhub/vault/vault.hcl
# Vault's raft data (encrypted by Vault) and the unseal key + service token (root only).
install -d -m 700 -o 100 -g 1000 /var/lib/socialhub/vault
install -d -m 700 /etc/socialhub/vault
install -m 755 /dev/stdin /usr/local/bin/socialhub-compose <<'CONF'
#!/bin/sh
# docker compose for the SocialHub stack with its secrets and image tag.
[ -f /etc/socialhub/image.env ] || : > /etc/socialhub/image.env
# local.env (app-secret, this VM only, never rendered from Vault) comes after stack.env and wins.
[ -f /etc/socialhub/local.env ] || (umask 077 && : > /etc/socialhub/local.env)
exec docker compose -p socialhub --env-file /etc/socialhub/stack.env --env-file /etc/socialhub/local.env \
  --env-file /etc/socialhub/image.env --env-file /etc/socialhub/profile.env -f /opt/socialhub/compose.yaml "$@"
CONF
install -m 644 "$kit"/units/*.service "$kit"/units/*.timer /etc/systemd/system/
systemctl daemon-reload
systemctl enable --now socialhub-backup.timer socialhub-restore-test.timer >/dev/null
# Vault units: unseal at boot, daily token renewal and snapshot. They only act once
# `socialhub-vault init` has run (docs/runbooks/hetzner-migration.md "Production Vault").
systemctl enable socialhub-vault-unseal.service >/dev/null
systemctl enable --now socialhub-vault-renew.timer socialhub-vault-backup.timer >/dev/null
if [[ $turn == 1 ]]; then printf 'COMPOSE_PROFILES=calls\n' > /etc/socialhub/profile.env; else : > /etc/socialhub/profile.env; fi
[[ -f /etc/socialhub/image.env ]] || : > /etc/socialhub/image.env
systemctl enable --now fail2ban >/dev/null 2>&1 || true

step "admin user (phone, key only) and app-secret"
# The admin key is read from admin-authorized-key (one public key per line, in the kit).
if [[ -s "$kit/admin-authorized-key" ]]; then
  id shadmin >/dev/null 2>&1 || adduser --disabled-password --gecos "" shadmin >/dev/null
  install -d -m 700 -o shadmin -g shadmin /home/shadmin/.ssh
  install -m 600 -o shadmin -g shadmin "$kit/admin-authorized-key" /home/shadmin/.ssh/authorized_keys
  passwd -l shadmin >/dev/null
  printf 'shadmin ALL=(root) NOPASSWD: /usr/local/sbin/app-secret\n' > /etc/sudoers.d/socialhub-admin
  chmod 440 /etc/sudoers.d/socialhub-admin; visudo -cf /etc/sudoers.d/socialhub-admin >/dev/null
  ln -sf /usr/local/sbin/app-secret /usr/local/bin/app-secret
  printf 'AllowUsers shadmin %s\n' "${root_from:+root@$root_from}" > /etc/ssh/sshd_config.d/20-socialhub-users.conf
  install -m 644 /dev/stdin /etc/fail2ban/jail.d/socialhub.local <<'CONF'
[sshd]
enabled = true
maxretry = 4
bantime = 1h
findtime = 10m
CONF
  sshd -t && { systemctl reload ssh 2>/dev/null || systemctl reload sshd; }
  systemctl restart fail2ban >/dev/null 2>&1 || true
fi
echo; echo "setup done on $(hostname) for $host"
