#!/usr/bin/env bash
# Smoke test against any S3 endpoint: put / get / head / list / presigned GET / multipart / delete
# (and, with --cors-origin, a CORS preflight). Uses a unique key prefix and removes everything.
#
#   scripts/s3/smoke.sh --endpoint URL --bucket NAME [--region R] [--addressing path|virtual]
#                       [--cors-origin ORIGIN] [--keep]
#   scripts/s3/smoke.sh --probe --endpoint URL --bucket NAME    # find the region/addressing that work
#
# Credentials: S3_ACCESS_KEY / S3_SECRET_KEY (or SOCIALHUB_S3_*). Prints one "S3 SMOKE ok|FAILED" line.
set -euo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib.sh
source "$here/lib.sh"

probe=0 keep=0 cors_origin=""
s3_parse_common "$@"
set -- "${S3_REST[@]}"
while [[ $# -gt 0 ]]; do
  case "$1" in
    --probe) probe=1; shift ;;
    --keep) keep=1; shift ;;
    --cors-origin) cors_origin="$2"; shift 2 ;;
    -h|--help) sed -n '2,10p' "$0"; exit 0 ;;
    *) s3_die "unknown option $1" ;;
  esac
done

if (( probe )); then
  # The Hetzner docs do not state which SigV4 region string and addressing style the endpoint takes
  # (docs/runbooks/hetzner-migration.md "Verified and unverified"). Try the combinations.
  s3_init
  from_host="$(sed -E 's#^https?://([a-z0-9]+)\.your-objectstorage\.com.*#\1#;t;s#.*##' <<<"$S3_ENDPOINT")"
  regions=(); [[ -n "${S3_REGION:-}" ]] && regions+=("$S3_REGION"); [[ -n "$from_host" ]] && regions+=("$from_host")
  regions+=(garage us-east-1 eu-central-1)
  mapfile -t regions < <(printf '%s\n' "${regions[@]}" | awk '!seen[$0]++')
  winners=()
  for style in path virtual; do
    for region in "${regions[@]}"; do
      if S3_QUICK=1 S3_REGION="$region" S3_ADDRESSING="$style" bash "$0" --endpoint "$S3_ENDPOINT" --bucket "$S3_BUCKET" >"$S3_TMP/p.log" 2>&1; then
        echo "works : addressing=$style region=$region"; winners+=("$style $region")
      else
        echo "fails : addressing=$style region=$region ($(tail -n1 "$S3_TMP/p.log" | cut -c1-110))"
      fi
    done
  done
  (( ${#winners[@]} )) || { echo "S3 SMOKE FAILED: no combination works"; exit 1; }
  read -r style region <<<"${winners[0]}"
  echo "use: SOCIALHUB_S3_ADDRESSING=$style SOCIALHUB_S3_REGION=$region  (store as s3_addressing and s3_region in Vault)"
  exit 0
fi
quick=0; [[ "${S3_QUICK:-}" == 1 ]] && quick=1
s3_init

prefix="smoke/$(date -u +%Y%m%dT%H%M%SZ)-$RANDOM$RANDOM/"
fail() { echo "S3 SMOKE FAILED: $*"; exit 1; }
cleanup() {
  if (( ! keep )); then
    s3aws s3 rm "s3://$S3_BUCKET/$prefix" --recursive >/dev/null 2>&1 || true
    for up in $(s3aws s3api list-multipart-uploads --bucket "$S3_BUCKET" --prefix "$prefix" --query 'Uploads[].UploadId' --output text 2>/dev/null | tr '\t' ' ' | sed 's/None//'); do
      s3aws s3api abort-multipart-upload --bucket "$S3_BUCKET" --key "${prefix}mpu.bin" --upload-id "$up" >/dev/null 2>&1 || true
    done
  fi
  s3_cleanup
}
trap cleanup EXIT
sha() { openssl dgst -sha256 -r "$1" | cut -d' ' -f1; }
step() { printf '  %-34s' "$1"; }
ok() { echo ok; }

echo "S3 smoke: $S3_ENDPOINT bucket=$S3_BUCKET region=$S3_REGION addressing=$S3_ADDRESSING"
head -c 1048576 /dev/urandom > "$S3_TMP/small.bin"
step "bucket reachable"; s3aws s3api head-bucket --bucket "$S3_BUCKET" >/dev/null 2>&1 || fail "head-bucket (keys, region, addressing or bucket name)"; ok
step "put (1 MiB)"; s3aws s3api put-object --bucket "$S3_BUCKET" --key "${prefix}small.bin" --body "$S3_TMP/small.bin" --content-type application/octet-stream >/dev/null 2>"$S3_TMP/e" || fail "put: $(head -c 200 "$S3_TMP/e")"; ok
step "head"; size="$(s3aws s3api head-object --bucket "$S3_BUCKET" --key "${prefix}small.bin" --query ContentLength --output text)"; [[ "$size" == 1048576 ]] || fail "head size $size"; ok
step "get and compare"; s3aws s3api get-object --bucket "$S3_BUCKET" --key "${prefix}small.bin" "$S3_TMP/small.get" >/dev/null || fail "get"; [[ "$(sha "$S3_TMP/small.bin")" == "$(sha "$S3_TMP/small.get")" ]] || fail "downloaded bytes differ"; ok
step "overwrite"; printf 'second' | s3aws s3 cp - "s3://$S3_BUCKET/${prefix}small.bin" >/dev/null || fail "overwrite"; [[ "$(s3aws s3 cp "s3://$S3_BUCKET/${prefix}small.bin" -)" == second ]] || fail "overwrite not visible"; ok
step "list"; s3aws s3api list-objects-v2 --bucket "$S3_BUCKET" --prefix "$prefix" --query 'Contents[].Key' --output text | grep -q "${prefix}small.bin" || fail "list"; ok
if (( ! quick )) && [[ "${S3_QUICK:-}" != 1 ]]; then
  step "presigned GET (curl)"
  url="$(s3aws s3 presign "s3://$S3_BUCKET/${prefix}small.bin" --expires-in 300)"
  [[ "$(curl -fsS --max-time 30 "$url")" == second ]] || fail "presigned GET"; ok
  step "presigned GET after expiry/tamper"
  code="$(curl -s -o /dev/null -w '%{http_code}' --max-time 30 "${url/X-Amz-Signature=/X-Amz-Signature=00}")"
  [[ "$code" == 403 || "$code" == 400 ]] || fail "tampered presigned URL answered $code"; ok
  step "multipart (3 parts, 11 MiB)"
  head -c 5242880 /dev/urandom > "$S3_TMP/p1"; head -c 5242880 /dev/urandom > "$S3_TMP/p2"; head -c 1048576 /dev/urandom > "$S3_TMP/p3"
  cat "$S3_TMP/p1" "$S3_TMP/p2" "$S3_TMP/p3" > "$S3_TMP/mpu.src"
  up="$(s3aws s3api create-multipart-upload --bucket "$S3_BUCKET" --key "${prefix}mpu.bin" --query UploadId --output text)" || fail "create-multipart-upload"
  parts=()
  for n in 1 2 3; do
    etag="$(s3aws s3api upload-part --bucket "$S3_BUCKET" --key "${prefix}mpu.bin" --upload-id "$up" --part-number "$n" --body "$S3_TMP/p$n" --query ETag --output text)" || fail "upload-part $n"
    parts+=("$(jq -nc --argjson n "$n" --arg e "$etag" '{PartNumber:$n,ETag:$e}')")
  done
  printf '%s\n' "${parts[@]}" | jq -s '{Parts: .}' > "$S3_TMP/parts.json"
  s3aws s3api complete-multipart-upload --bucket "$S3_BUCKET" --key "${prefix}mpu.bin" --upload-id "$up" --multipart-upload "file://$S3_TMP/parts.json" >/dev/null || fail "complete-multipart-upload"
  s3aws s3api get-object --bucket "$S3_BUCKET" --key "${prefix}mpu.bin" "$S3_TMP/mpu.get" >/dev/null || fail "get multipart object"
  [[ "$(sha "$S3_TMP/mpu.src")" == "$(sha "$S3_TMP/mpu.get")" ]] || fail "multipart bytes differ"; ok
  step "abort multipart"
  up2="$(s3aws s3api create-multipart-upload --bucket "$S3_BUCKET" --key "${prefix}aborted.bin" --query UploadId --output text)" || fail "create (abort test)"
  s3aws s3api abort-multipart-upload --bucket "$S3_BUCKET" --key "${prefix}aborted.bin" --upload-id "$up2" >/dev/null || fail "abort"
  left="$(s3aws s3api list-multipart-uploads --bucket "$S3_BUCKET" --prefix "${prefix}aborted" --query 'length(Uploads || `[]`)' --output text)"
  [[ "$left" == 0 ]] || fail "aborted upload still listed"; ok
  if [[ -n "$cors_origin" ]]; then
    step "CORS preflight ($cors_origin)"
    hdr="$(curl -s -D - -o /dev/null -X OPTIONS --max-time 30 -H "Origin: $cors_origin" -H 'Access-Control-Request-Method: GET' "$url" | tr -d '\r')"
    grep -qi "^access-control-allow-origin: *\(\*\|$cors_origin\)" <<<"$hdr" || fail "no Access-Control-Allow-Origin for $cors_origin"; ok
  fi
fi
step "delete"; s3aws s3api delete-object --bucket "$S3_BUCKET" --key "${prefix}small.bin" >/dev/null || fail "delete"
code="$(s3aws s3api head-object --bucket "$S3_BUCKET" --key "${prefix}small.bin" 2>&1 || true)"; grep -qiE "404|Not Found|NoSuchKey" <<<"$code" || fail "object still there after delete"; ok
echo "S3 SMOKE ok $S3_ENDPOINT $S3_BUCKET region=$S3_REGION addressing=$S3_ADDRESSING"
