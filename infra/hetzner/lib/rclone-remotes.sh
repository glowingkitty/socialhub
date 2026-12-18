# Source it. Defines rclone remotes "src" and "dst" from SRC_* / DST_* variables, no config file:
#   SRC_S3_ENDPOINT SRC_S3_REGION SRC_S3_ACCESS_KEY SRC_S3_SECRET_KEY SRC_BUCKET [SRC_S3_ADDRESSING=path]
#   DST_...  (same names)
# Run rclone natively, or in Docker on the old stack's network (RCLONE_DOCKER_NETWORK=name), where the
# Garage endpoint http://s3:3900 only resolves. Objects stay client-encrypted ciphertext: rclone only
# copies bytes, no server-side or client-side transformation is configured.
remote_env() { # $1 = src|dst, $2 = SRC|DST
  local n="$1" p="$2" v
  local ep="${p}_S3_ENDPOINT" rg="${p}_S3_REGION" ak="${p}_S3_ACCESS_KEY" sk="${p}_S3_SECRET_KEY" ad="${p}_S3_ADDRESSING" bk="${p}_BUCKET"
  for v in "$ep" "$ak" "$sk" "$bk"; do [[ -n "${!v:-}" ]] || { echo "missing $v" >&2; return 1; }; done
  local N="${n^^}"
  export "RCLONE_CONFIG_${N}_TYPE=s3" "RCLONE_CONFIG_${N}_PROVIDER=Other" \
    "RCLONE_CONFIG_${N}_ENDPOINT=${!ep}" "RCLONE_CONFIG_${N}_REGION=${!rg:-}" \
    "RCLONE_CONFIG_${N}_ACCESS_KEY_ID=${!ak}" "RCLONE_CONFIG_${N}_SECRET_ACCESS_KEY=${!sk}" \
    "RCLONE_CONFIG_${N}_FORCE_PATH_STYLE=$([[ "${!ad:-path}" == virtual ]] && echo false || echo true)" \
    "RCLONE_CONFIG_${N}_NO_CHECK_BUCKET=true"
}
remotes_init() {
  export RCLONE_CONFIG="${RCLONE_CONFIG:-/dev/null}"
  remote_env src SRC && remote_env dst DST
}
rc() { # rclone, native or in Docker
  if [[ -n "${RCLONE_DOCKER_NETWORK:-}" ]]; then
    local envs=() k
    while IFS='=' read -r k _; do envs+=(-e "$k"); done < <(env | grep '^RCLONE_CONFIG_' || true)
    docker run --rm --network "$RCLONE_DOCKER_NETWORK" "${envs[@]}" "${RCLONE_IMAGE:-rclone/rclone:1.69.3}" "$@"
  else
    rclone "$@"
  fi
}
