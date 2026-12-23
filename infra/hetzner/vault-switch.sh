#!/usr/bin/env bash
# One-time switch of SocialHub production to its own Vault on socialhub-1 (owner decision,
# 23 Dec 2026). Run from the dev host after `provision.sh --env production --steps setup` has
# installed the kit with socialhub-vault. Safe to re-run: every step checks first.
#
#   infra/hetzner/vault-switch.sh --host 78.18.33.91 [--dry-run]
#
# 1. fresh database backup   2. start and initialize the Vault (no app restart)
# 3. production settings from the dev Vault into the VM Vault, over SSH stdin only
# 4. values set with app-secret (local.env) move into the VM Vault on the VM itself
# 5. render the env files from the VM Vault and compare: identical -> nothing restarts;
#    different -> restart server and worker, health check, automatic rollback on failure
# 6. Vault snapshot to the backup bucket, units on, status
# The backup decryption identity is not copied here: the dev host's standing token cannot read it
# (by design). docs/runbooks/hetzner-migration.md "Production Vault" has the owner's step for it.
set -euo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
host="" dry=0
while [[ $# -gt 0 ]]; do
  case "$1" in
    --host) host="$2"; shift 2 ;;
    --dry-run) dry=1; shift ;;
    *) echo "unknown option $1" >&2; exit 2 ;;
  esac
done
[[ $host =~ ^[0-9.]+$ ]] || { echo "--host IPv4 of socialhub-1" >&2; exit 2; }
vm() { ssh -o BatchMode=yes -o StrictHostKeyChecking=yes -o ConnectTimeout=15 "root@$host" "$@"; }
step() { printf '\n== %s\n' "$*"; }
act() { if (( dry )); then printf '[dry-run] %s\n' "$*"; else vm "$*"; fi; }
# shellcheck source=lib/vault.sh
. "$here/lib/vault.sh"

step "preflight"
vm 'command -v socialhub-vault >/dev/null && grep -q "^  vault:" /opt/socialhub/compose.yaml' \
  || { echo "kit without socialhub-vault on the VM: run provision.sh --steps setup first" >&2; exit 1; }
vm 'curl -fsS -o /dev/null http://127.0.0.1:18017/api/health' || { echo "the app is not healthy now; not switching" >&2; exit 1; }
echo "kit installed, app healthy"

step "1/6 fresh database backup"
act 'systemctl start socialhub-backup.service && journalctl -u socialhub-backup.service -n 3 --no-pager | grep "backup: ok"'

step "2/6 Vault up and initialized (the app is not touched)"
act 'socialhub-compose up -d --no-deps vault && socialhub-vault init && socialhub-vault status'

step "3/6 production settings into the VM Vault (SSH stdin, never on disk)"
if (( dry )); then echo "[dry-run] vault_read production | ssh socialhub-vault put socialhub/production"; else
  if vm 'socialhub-vault get socialhub/production >/dev/null 2>&1'; then echo "already there; kept"
  else vault_read production | jq -c . | vm 'socialhub-vault put socialhub/production'; echo "copied"; fi
fi

step "4/6 app-secret values (local.env) into the VM Vault, on the VM"
act '[ -s /etc/socialhub/local.env ] && socialhub-vault import-env /etc/socialhub/local.env || echo "no local values"'

step "5/6 render from the VM Vault and compare"
act 'install -d -m 700 /etc/socialhub/pre-vault && for f in stack.env local.env; do [ -f /etc/socialhub/$f ] && cp -p /etc/socialhub/$f /etc/socialhub/pre-vault/$f; done; true'
if (( dry )); then echo "[dry-run] socialhub-vault render; restart only if the files changed"; else
  result=$(vm 'socialhub-vault render')
  if [[ $result == unchanged ]]; then
    echo "rendered files are identical to the running ones: nothing restarts"
  else
    echo "rendered files differ in these names (values not shown):"
    vm 'for f in stack.env local.env; do diff <(sort /etc/socialhub/pre-vault/$f 2>/dev/null | cut -d= -f1) <(sort /etc/socialhub/$f | cut -d= -f1) | sed -n "s/^[<>] /  $f: /p"; diff <(sort /etc/socialhub/pre-vault/$f 2>/dev/null) <(sort /etc/socialhub/$f) >/dev/null || echo "  $f: values changed"; done'
    if ! vm 'socialhub-compose up -d --no-deps server worker >/dev/null && for i in $(seq 1 30); do curl -fsS -o /dev/null http://127.0.0.1:18017/api/health && exit 0; sleep 2; done; exit 1'; then
      echo "NOT HEALTHY: rolling back to the previous env files" >&2
      vm 'for f in stack.env local.env; do [ -f /etc/socialhub/pre-vault/$f ] && cp -p /etc/socialhub/pre-vault/$f /etc/socialhub/$f; done; socialhub-compose up -d --no-deps server worker >/dev/null; for i in $(seq 1 30); do curl -fsS -o /dev/null http://127.0.0.1:18017/api/health && echo "rolled back, healthy" && exit 1; sleep 2; done; echo "ROLLBACK NOT HEALTHY" >&2; exit 2'
    fi
    echo "restarted server and worker on the rendered files: healthy"
  fi
fi

step "6/6 snapshot, units, status"
act 'socialhub-vault backup && systemctl enable --now socialhub-vault-renew.timer socialhub-vault-backup.timer >/dev/null && systemctl enable socialhub-vault-unseal.service >/dev/null && socialhub-vault status'
echo
echo "Switched. Next: the two-account check through the public name, the owner copies the recovery key"
echo "(sudo app-secret recovery-key), the backup identity moves over, then the dev-host token is revoked."
