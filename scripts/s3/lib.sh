# Shared helpers for the S3 tools (source it). Any S3-compatible endpoint: Hetzner Object Storage,
# Garage, MinIO. Settings come from flags or the environment:
#   S3_ENDPOINT   e.g. https://fsn1.your-objectstorage.com
#   S3_REGION     SigV4 region; Hetzner: the location code (fsn1, nbg1, hel1); Garage: garage
#   S3_BUCKET
#   S3_ACCESS_KEY / S3_SECRET_KEY   (fall back to SOCIALHUB_S3_ACCESS_KEY / SOCIALHUB_S3_SECRET_KEY)
#   S3_ADDRESSING path (default) | virtual
# Needs the AWS CLI (v1 or v2), jq, curl, openssl.

s3_die() { echo "error: $*" >&2; exit 1; }
s3_need() { command -v "$1" >/dev/null 2>&1 || s3_die "$1 is required"; }

s3_init() {
  S3_ENDPOINT="${S3_ENDPOINT:-${SOCIALHUB_S3_ENDPOINT:-}}"
  S3_REGION="${S3_REGION:-${SOCIALHUB_S3_REGION:-}}"
  S3_BUCKET="${S3_BUCKET:-${SOCIALHUB_S3_BUCKET:-}}"
  S3_ACCESS_KEY="${S3_ACCESS_KEY:-${SOCIALHUB_S3_ACCESS_KEY:-}}"
  S3_SECRET_KEY="${S3_SECRET_KEY:-${SOCIALHUB_S3_SECRET_KEY:-}}"
  S3_ADDRESSING="${S3_ADDRESSING:-${SOCIALHUB_S3_ADDRESSING:-path}}"
  [[ -n "$S3_ENDPOINT" ]] || s3_die "no endpoint (--endpoint or S3_ENDPOINT)"
  [[ -n "$S3_BUCKET" ]] || s3_die "no bucket (--bucket or S3_BUCKET)"
  [[ -n "$S3_ACCESS_KEY" && -n "$S3_SECRET_KEY" ]] || s3_die "no credentials (S3_ACCESS_KEY / S3_SECRET_KEY)"
  [[ "$S3_ADDRESSING" == path || "$S3_ADDRESSING" == virtual ]] || s3_die "addressing must be path or virtual"
  S3_ENDPOINT="${S3_ENDPOINT%/}"
  if [[ -z "$S3_REGION" ]]; then
    # https://fsn1.your-objectstorage.com -> fsn1
    S3_REGION="$(sed -E 's#^https?://([a-z0-9]+)\.your-objectstorage\.com.*#\1#;t;s#.*#garage#' <<<"$S3_ENDPOINT")"
  fi
  s3_need aws; s3_need jq; s3_need curl; s3_need openssl
  S3_TMP="$(mktemp -d)"
  # The AWS CLI reads its addressing style from a config file only.
  printf '[default]\nregion = %s\ns3 =\n    addressing_style = %s\n' "$S3_REGION" "$S3_ADDRESSING" > "$S3_TMP/aws-config"
  chmod 600 "$S3_TMP/aws-config"
  trap 's3_cleanup' EXIT
}
s3_cleanup() { [[ -n "${S3_TMP:-}" ]] && rm -rf -- "$S3_TMP"; return 0; }

# aws CLI against the endpoint. Credentials only in the environment of this one process.
# "when_required": newer CLIs add CRC32 trailers that not every S3 implementation accepts.
s3aws() {
  AWS_ACCESS_KEY_ID="$S3_ACCESS_KEY" AWS_SECRET_ACCESS_KEY="$S3_SECRET_KEY" \
  AWS_CONFIG_FILE="$S3_TMP/aws-config" AWS_DEFAULT_REGION="$S3_REGION" \
  AWS_EC2_METADATA_DISABLED=true AWS_PAGER="" \
  AWS_REQUEST_CHECKSUM_CALCULATION=when_required AWS_RESPONSE_CHECKSUM_VALIDATION=when_required \
    timeout "${S3_CALL_TIMEOUT:-300}" aws --cli-connect-timeout 15 --cli-read-timeout 60 --endpoint-url "$S3_ENDPOINT" "$@"
}
# Parse the flags every S3 tool shares; unknown ones are left in S3_REST.
s3_parse_common() {
  S3_REST=()
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --endpoint) S3_ENDPOINT="$2"; shift 2 ;;
      --region) S3_REGION="$2"; shift 2 ;;
      --bucket) S3_BUCKET="$2"; shift 2 ;;
      --addressing) S3_ADDRESSING="$2"; shift 2 ;;
      *) S3_REST+=("$1"); shift ;;
    esac
  done
}
