#!/usr/bin/env bash
# Runs INSIDE the E2B sandbox: starts the same backing services as compose.yaml without Docker,
# on the same ports and with the same development-only credentials:
#   Postgres 16  127.0.0.1:5457  socialhub / development-only-socialhub, database socialhub
#   Dragonfly    127.0.0.1:6387  (v1.25.0, as compose.yaml)
#   Garage S3    127.0.0.1:9017  (v2.4.1, single node, default bucket socialhub-encrypted)
set -euo pipefail

DRAGONFLY_VERSION=v1.25.0
GARAGE_VERSION=v2.4.1
state=/tmp/socialhub-services
mkdir -p "$state"

wait_port() { # $1 port, $2 name
  timeout 60 bash -c "until (exec 3<>/dev/tcp/127.0.0.1/$1) 2>/dev/null; do sleep 1; done" \
    || { echo "$2 did not open port $1" >&2; tail -50 "$state/$2.log" 2>/dev/null; exit 1; }
}

# Postgres 16 from the PostgreSQL apt repository (Debian 12 ships 15; compose uses 16).
if ! command -v /usr/lib/postgresql/16/bin/postgres >/dev/null; then
  sudo DEBIAN_FRONTEND=noninteractive apt-get update -qq
  sudo DEBIAN_FRONTEND=noninteractive apt-get install -y -qq --no-install-recommends postgresql-common ca-certificates curl >/dev/null
  sudo /usr/share/postgresql-common/pgdg/apt.postgresql.org.sh -y >/dev/null
  sudo DEBIAN_FRONTEND=noninteractive apt-get install -y -qq --no-install-recommends postgresql-16 >/dev/null
fi
if ! pg_lsclusters -h 2>/dev/null | awk '$1 == 16 && $3 == 5457' | grep -q .; then
  sudo pg_dropcluster --stop 16 main 2>/dev/null || true
  sudo pg_createcluster 16 main -p 5457 >/dev/null
fi
sudo pg_ctlcluster 16 main start 2>/dev/null || true
wait_port 5457 postgres
sudo -u postgres psql -p 5457 -qtAc "SELECT 1 FROM pg_roles WHERE rolname = 'socialhub'" | grep -q 1 \
  || sudo -u postgres psql -p 5457 -qc "CREATE ROLE socialhub LOGIN SUPERUSER PASSWORD 'development-only-socialhub'"
sudo -u postgres psql -p 5457 -qtAc "SELECT 1 FROM pg_database WHERE datname = 'socialhub'" | grep -q 1 \
  || sudo -u postgres createdb -p 5457 -O socialhub socialhub

# Dragonfly (Redis protocol).
if [[ ! -x "$state/dragonfly" ]]; then
  curl -fsSL "https://github.com/dragonflydb/dragonfly/releases/download/${DRAGONFLY_VERSION}/dragonfly-x86_64.tar.gz" \
    | tar -xz -C "$state"
  mv "$state/dragonfly-x86_64" "$state/dragonfly"
fi
mkdir -p "$state/dragonfly-data"
nohup "$state/dragonfly" --logtostderr --maxmemory=512mb --proactor_threads=1 --port 6387 --bind 127.0.0.1 \
  --dir "$state/dragonfly-data" > "$state/dragonfly.log" 2>&1 &

# Garage S3, same settings as infra/garage.toml but with sandbox paths and port 9017.
if [[ ! -x "$state/garage" ]]; then
  curl -fsSL --retry 10 --retry-delay 15 --retry-max-time 420 --retry-all-errors --connect-timeout 15 -o "$state/garage" "https://garagehq.deuxfleurs.fr/_releases/${GARAGE_VERSION}/x86_64-unknown-linux-musl/garage"
  chmod +x "$state/garage"
fi
mkdir -p "$state/garage-meta" "$state/garage-data"
cat > "$state/garage.toml" <<EOF
metadata_dir = "$state/garage-meta"
data_dir = "$state/garage-data"
db_engine = "sqlite"
replication_factor = 1
rpc_bind_addr = "127.0.0.1:3901"
rpc_public_addr = "127.0.0.1:3901"
rpc_secret = "0000000000000000000000000000000000000000000000000000000000000003"
[s3_api]
s3_region = "garage"
api_bind_addr = "127.0.0.1:9017"
root_domain = ".s3.garage.localhost"
EOF
GARAGE_DEFAULT_ACCESS_KEY=GK00000000000000000000000000000001 \
GARAGE_DEFAULT_SECRET_KEY=0000000000000000000000000000000000000000000000000000000000000002 \
GARAGE_DEFAULT_BUCKET=socialhub-encrypted \
  nohup "$state/garage" -c "$state/garage.toml" server --single-node --default-bucket > "$state/garage.log" 2>&1 &

wait_port 6387 dragonfly
wait_port 9017 garage
echo "services up: postgres :5457, dragonfly :6387, garage :9017 (logs in $state)"
