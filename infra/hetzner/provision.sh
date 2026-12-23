#!/usr/bin/env bash
# One command to build the Hetzner VM from a bare Ubuntu 24.04 / Debian 12 server.
# Run it from the dev host (it needs Vault and, for --images from-host, Docker). It changes only the
# VM named by --host; it never touches the running site, DNS or the old stack.
#
#   infra/hetzner/provision.sh --env production --host 203.0.113.10 [--ssh-key ~/.ssh/id_ed25519]
#                              [--steps preflight,setup,secrets,images,up] [--images from-host|build-on-vm] [--revision SHA]
#                              [--tag TAG] [--no-turn] [--dry-run]
#
# Steps (all idempotent, run in this order; default is all of them):
#   preflight  SSH works, Vault secret is complete, S3 and backup buckets answer
#   setup      copy the kit and run setup.sh (firewall, SSH keys only, upgrades, Docker, Caddy, backups)
#   secrets    render Vault socialhub/<env> into /etc/socialhub/stack.env (root-only, mode 600)
#   images     load the server and web images (default: the images the running staging stack uses,
#              streamed over SSH, so the VM serves exactly the revision already tested)
#   up         migrate and start postgres, dragonfly, server, worker, web (+ TURN); check /api/health
# The database starts EMPTY here; scripts/migrate.sh (infra/hetzner/migrate.sh) fills it at cutover.
set -euo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
root="$(cd "$here/../.." && pwd)"
# shellcheck source=lib/vault.sh
. "$here/lib/vault.sh"

env_name="" host="" user=root key="" root_from="" steps="preflight,setup,secrets,images,up" images=from-host revision="" tag="" turn=1 dry=0
while [[ $# -gt 0 ]]; do
  case "$1" in
    --env) env_name="$2"; shift 2 ;;
    --host) host="$2"; shift 2 ;;
    --user) user="$2"; shift 2 ;;
    --ssh-key) key="$2"; shift 2 ;;
    --steps) steps="$2"; shift 2 ;;
    --images) images="$2"; shift 2 ;;
    --revision) revision="$2"; shift 2 ;;
    --tag) tag="$2"; shift 2 ;;
    --no-turn) turn=0; shift ;;
    --root-from) root_from="$2"; shift 2 ;;
    --dry-run) dry=1; shift ;;
    -h|--help) sed -n '2,20p' "$0"; exit 0 ;;
    *) echo "unknown option $1" >&2; exit 2 ;;
  esac
done
[[ "$env_name" == staging || "$env_name" == production ]] || { echo "--env staging|production" >&2; exit 2; }
[[ -n "$host" ]] || { echo "--host IP-or-name of the new VM" >&2; exit 2; }
[[ "$images" == from-host || "$images" == build-on-vm ]] || { echo "--images from-host|build-on-vm" >&2; exit 2; }
want() { [[ ",$steps," == *",$1,"* ]]; }
step() { printf '\n=== %s ===\n' "$*"; }
ssh_opts=(-o BatchMode=yes -o StrictHostKeyChecking=accept-new -o ConnectTimeout=15)
[[ -n "$key" ]] && ssh_opts+=(-i "$key")
vm() { ssh "${ssh_opts[@]}" "$user@$host" "$@"; }
run() { if (( dry )); then printf '[dry-run] %s\n' "$*"; else "$@"; fi; }

if [[ -n "$revision" ]]; then
  [[ "$images" == build-on-vm ]] || { echo "--revision requires --images build-on-vm" >&2; exit 2; }
  revision="$(git -C "$root" rev-parse --verify --end-of-options "$revision^{commit}")"
  if [[ "$env_name" == production ]]; then
    git -C "$root" merge-base --is-ancestor "$revision" origin/main ||
      { echo "Production image revision must be on origin/main" >&2; exit 2; }
  fi
elif [[ "$env_name" == production && "$images" == build-on-vm ]]; then
  echo "Pass --revision with the approved main commit to build" >&2
  exit 2
fi

public_ip="$host"; [[ "$host" =~ ^[0-9.]+$ ]] || public_ip="$(getent ahostsv4 "$host" | awk 'NR==1{print $1}')"
# Production with its own Vault on the VM (socialhub-vault, owner decision 23 Dec 2026): the
# secrets stay there. Only the non-secret names come here; the VM renders its own env files.
vm_vault=0
if [[ "$env_name" == production ]] && (( ! dry )) && vm 'test -s /etc/socialhub/vault/service.token' 2>/dev/null; then vm_vault=1; fi
if (( vm_vault )); then
  data="$(vm 'socialhub-vault get socialhub/production | jq -c "{origin, rp_id, api_host}"')" || { echo "cannot read the VM's Vault (socialhub-vault status)" >&2; exit 1; }
  rendered="(rendered on the VM from its own Vault)"
else
  data="$(vault_read "$env_name")" || exit 1
  rendered="$("$here/lib/render-env.sh" --public-ip "$public_ip" <<<"$data")" || { echo "Vault socialhub/$env_name is incomplete (see message above)" >&2; exit 1; }
fi
origin_host="$(jq -r .origin <<<"$data" | sed 's#^https://##')"
[[ "$(jq -r .rp_id <<<"$data")" == "$origin_host" || "$(jq -r .origin <<<"$data")" == https://*."$(jq -r .rp_id <<<"$data")" ]] \
  || { echo "rp_id must equal the origin host (or be its parent domain)" >&2; exit 1; }

api_host="$(jq -er --arg host "$origin_host" '(.api_host // $host) | select(type == "string" and test("^[a-z0-9.-]+$"))' <<<"$data")" ||
  { echo "Vault api_host must be a DNS hostname" >&2; exit 2; }

if want preflight; then
  step "preflight"
  run vm 'true' || { echo "cannot SSH to $user@$host with keys" >&2; exit 1; }
  echo "SSH ok; Vault secret complete ($(wc -l <<<"$rendered") settings); origin $origin_host"
  if (( ! dry && ! vm_vault )); then
    S3_ENDPOINT="$(jq -r .s3_endpoint <<<"$data")" S3_REGION="$(jq -r .s3_region <<<"$data")" S3_BUCKET="$(jq -r .s3_bucket <<<"$data")" \
    S3_ACCESS_KEY="$(jq -r .s3_access_key <<<"$data")" S3_SECRET_KEY="$(jq -r .s3_secret_key <<<"$data")" \
    S3_ADDRESSING="$(jq -r '.s3_addressing // "path"' <<<"$data")" "$root/scripts/s3/smoke.sh"
  fi
fi

if want setup; then
  step "setup (firewall, SSH keys only, upgrades, Docker, Caddy, backups)"
  run vm 'rm -rf /opt/socialhub-kit && mkdir -p /opt/socialhub-kit'
  if (( dry )); then echo "[dry-run] tar infra/hetzner | ssh ... tar -x"; else
    tar -C "$here" --exclude=tests -cf - . | vm 'tar -C /opt/socialhub-kit -xf -'
  fi
  # Root SSH stays allowed from this host: the address the VM sees for this very connection.
  if [[ -z $root_from ]]; then
    if (( dry )); then root_from=192.0.2.1; else root_from="$(vm 'set -- $SSH_CLIENT; echo "$1"')"; fi
  fi
  [[ $root_from =~ ^[0-9]{1,3}(\.[0-9]{1,3}){3}$ ]] ||
    { echo "cannot tell this host's IPv4 as the VM sees it; pass --root-from IPv4" >&2; exit 1; }
  run vm "bash /opt/socialhub-kit/setup.sh --host '$api_host' --root-from '$root_from' $([[ $turn == 0 ]] && echo --no-turn)"
fi

if want secrets && (( vm_vault )); then
  step "secrets: the VM renders its env files from its own Vault"
  vm "printf '%s\n' '$public_ip' > /etc/socialhub/public-ip && socialhub-vault render"
elif want secrets; then
  step "secrets from Vault socialhub/$env_name"
  if (( dry )); then echo "[dry-run] install -m 600 stack.env on the VM ($(wc -l <<<"$rendered") settings)"; else
    printf '%s\n' "$rendered" | vm 'umask 077 && install -d -m 700 /etc/socialhub && cat > /etc/socialhub/stack.env.new && mv /etc/socialhub/stack.env.new /etc/socialhub/stack.env && chmod 600 /etc/socialhub/stack.env'
  fi
fi

if want images; then
  step "images ($images)"
  tag="${tag:-$(date -u +%Y%m%d%H%M)}"
  if [[ "$images" == from-host ]]; then
    server_src="${SOCIALHUB_SERVER_IMAGE:-socialhub-staging-server}" web_src="${SOCIALHUB_WEB_IMAGE:-socialhub-staging-web}"
    if (( ! dry )); then
      for image in "$server_src" "$web_src"; do
        docker image inspect "$image" >/dev/null 2>&1 ||
          { echo "image $image not found on this host (provide the image or use --images build-on-vm)" >&2; exit 1; }
      done
    fi
    run docker tag "$server_src" "socialhub-server:$tag"
    run docker tag "$web_src" "socialhub-web:$tag"
    if (( dry )); then echo "[dry-run] docker save socialhub-server:$tag socialhub-web:$tag | gzip | ssh docker load"; else
      docker save "socialhub-server:$tag" "socialhub-web:$tag" | gzip -1 | vm 'gunzip | docker load'
    fi
  else
    rev="${revision:-$(git -C "$root" rev-parse HEAD)}"
    echo "building $rev on the VM (about 40 minutes on 2 vCPU; the swap file covers the memory peak)"
    if (( dry )); then echo "[dry-run] git archive $rev | ssh docker build"; else
      git -C "$root" archive "$rev" | vm 'rm -rf /opt/socialhub-src && mkdir -p /opt/socialhub-src && tar -C /opt/socialhub-src -xf -'
      vm "cd /opt/socialhub-src && docker build -f infra/staging/Dockerfile --target server -t socialhub-server:$tag . && docker build -f infra/staging/Dockerfile --target web --build-arg SOCIALHUB_ORIGIN='https://$origin_host' --build-arg SOCIALHUB_PUBLIC_API_URL='https://$api_host/api' -t socialhub-web:$tag ."
    fi
  fi
  run vm "printf 'SOCIALHUB_IMAGE_TAG=%s\n' '$tag' > /etc/socialhub/image.env"
fi

if want up; then
  step "start the stack"
  run vm 'socialhub-compose config --quiet'
  run vm 'socialhub-compose up -d'
  if (( ! dry )); then
    for _ in $(seq 1 60); do
      if vm "curl -fsS -H 'Host: $api_host' http://127.0.0.1:18017/api/health" >/dev/null 2>&1; then echo "health ok on the VM (loopback)"; healthy=1; break; fi
      sleep 5
    done
    [[ "${healthy:-0}" == 1 ]] || { vm 'socialhub-compose ps; socialhub-compose logs --tail 40 server' || true; echo "stack did not become healthy" >&2; exit 1; }
    vm 'socialhub-compose ps --format "table {{.Service}}\t{{.Status}}"'
    # The server's own object-store adapter against the real bucket (region, addressing, keys).
    vm 'socialhub-compose run --rm --no-deps server storage-check' || { echo "the server cannot use the bucket (see docs/runbooks/hetzner-migration.md, S3 compatibility)" >&2; exit 1; }
  fi
fi
echo; echo "provision $env_name on $host: done (DNS is untouched; run infra/hetzner/migrate.sh for the cutover)"
