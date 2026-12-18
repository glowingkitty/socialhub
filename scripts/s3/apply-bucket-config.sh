#!/usr/bin/env bash
# Apply the SocialHub bucket rules to any S3-compatible bucket, then read them back:
#   * lifecycle: abort incomplete multipart uploads after 7 days (they are billed and never
#     visible as objects), and expire everything under the temporary prefix `tmp/` after 2 days;
#   * CORS: none by default. The server never hands out presigned URLs and browsers only talk to
#     the API, so no browser origin needs bucket access (crates/socialhub-server/src/storage.rs).
#     Pass --cors-origin only if a future feature lets browsers use presigned bucket URLs.
#
# Durable objects (chat media, contact photos, posts) get NO lifecycle expiry on purpose: the
# worker deletes them at their own expiry and keeps the metadata rows (docs/legal/data-inventory.md
# section 3), and a bucket rule would delete a photo that a contact or post still references.
#
#   scripts/s3/apply-bucket-config.sh --endpoint https://fsn1.your-objectstorage.com --region fsn1 \
#       --bucket socialhub-encrypted [--cors-origin https://socialhub.glowingkitty.com]... \
#       [--tmp-prefix tmp/] [--tmp-days 2] [--mpu-days 7] [--print]
# Credentials: S3_ACCESS_KEY / S3_SECRET_KEY (or SOCIALHUB_S3_*).
set -euo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib.sh
source "$here/lib.sh"

tmp_prefix=tmp/ tmp_days=2 mpu_days=7 print_only=0 origins=()
s3_parse_common "$@"
set -- "${S3_REST[@]}"
while [[ $# -gt 0 ]]; do
  case "$1" in
    --cors-origin) origins+=("$2"); shift 2 ;;
    --tmp-prefix) tmp_prefix="$2"; shift 2 ;;
    --tmp-days) tmp_days="$2"; shift 2 ;;
    --mpu-days) mpu_days="$2"; shift 2 ;;
    --print) print_only=1; shift ;;
    -h|--help) sed -n '2,19p' "$0"; exit 0 ;;
    *) s3_die "unknown option $1" ;;
  esac
done
[[ "$tmp_prefix" == */ && "$tmp_prefix" != / ]] || s3_die "--tmp-prefix must end in / and not be empty (an empty prefix would expire durable objects)"
[[ "$tmp_days" =~ ^[1-9][0-9]*$ && "$mpu_days" =~ ^[1-9][0-9]*$ ]] || s3_die "days must be positive integers"

# Two spellings of the same rules: the current one (Filter) and the legacy one (Prefix on the rule),
# because S3 implementations differ in which they accept.
lifecycle() { # $1 = filter | legacy
  jq -n --arg style "$1" --arg prefix "$tmp_prefix" --argjson tmp "$tmp_days" --argjson mpu "$mpu_days" '
    def scope($p): if $style == "filter" then {Filter: {Prefix: $p}} else {Prefix: $p} end;
    {Rules: [
      ({ID: "abort-incomplete-multipart", Status: "Enabled", AbortIncompleteMultipartUpload: {DaysAfterInitiation: $mpu}} + scope("")),
      ({ID: "expire-tmp", Status: "Enabled", Expiration: {Days: $tmp}} + scope($prefix))
    ]}'
}
cors() {
  printf '%s\n' "${origins[@]}" | jq -R . | jq -s '{CORSRules: [{
    AllowedOrigins: ., AllowedMethods: ["GET","HEAD","PUT"], AllowedHeaders: ["*"],
    ExposeHeaders: ["ETag","Content-Length","Content-Range"], MaxAgeSeconds: 3600}]}'
}
if (( print_only )); then lifecycle filter; (( ${#origins[@]} )) && cors; exit 0; fi

s3_init
echo "bucket $S3_BUCKET at $S3_ENDPOINT (region $S3_REGION, $S3_ADDRESSING-style)"
s3aws s3api head-bucket --bucket "$S3_BUCKET" >/dev/null || s3_die "bucket not reachable with these keys (create it in the console first)"

applied=""
for style in filter legacy; do
  lifecycle "$style" > "$S3_TMP/lifecycle.json"
  if s3aws s3api put-bucket-lifecycle-configuration --bucket "$S3_BUCKET" --lifecycle-configuration "file://$S3_TMP/lifecycle.json" 2>"$S3_TMP/err"; then
    applied="$style"; break
  fi
  echo "lifecycle ($style form) refused: $(head -c 300 "$S3_TMP/err")" >&2
done
[[ -n "$applied" ]] || s3_die "the endpoint accepted neither lifecycle form"
echo "lifecycle applied ($applied form)"

if (( ${#origins[@]} )); then
  cors > "$S3_TMP/cors.json"
  s3aws s3api put-bucket-cors --bucket "$S3_BUCKET" --cors-configuration "file://$S3_TMP/cors.json"
  echo "CORS applied for: ${origins[*]}"
else
  s3aws s3api delete-bucket-cors --bucket "$S3_BUCKET" 2>/dev/null || true
  echo "CORS: none (the browser never contacts the bucket)"
fi

# Read back: the rules must be there with the values we set.
got="$(s3aws s3api get-bucket-lifecycle-configuration --bucket "$S3_BUCKET")"
jq -e --argjson mpu "$mpu_days" --argjson tmp "$tmp_days" '
  ([.Rules[] | select(.AbortIncompleteMultipartUpload.DaysAfterInitiation == $mpu)] | length) == 1 and
  ([.Rules[] | select(.Expiration.Days == $tmp)] | length) == 1' <<<"$got" >/dev/null \
  || { echo "$got" >&2; s3_die "lifecycle read-back does not match what was applied"; }
echo "lifecycle read back OK: abort multipart after ${mpu_days}d, expire ${tmp_prefix}* after ${tmp_days}d"
if (( ${#origins[@]} )); then
  s3aws s3api get-bucket-cors --bucket "$S3_BUCKET" | jq -e --arg o "${origins[0]}" '.CORSRules[0].AllowedOrigins | index($o)' >/dev/null \
    || s3_die "CORS read-back does not match"
  echo "CORS read back OK"
fi
