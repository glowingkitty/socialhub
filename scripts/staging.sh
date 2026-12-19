#!/usr/bin/env bash
# Resolve staging credentials from Vault for this Compose invocation only.
set -euo pipefail
umask 077

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
config="${1:?usage: scripts/staging.sh CONFIG check|up|signup-access}"
case "${2:-}" in
  check) command=(config --quiet) ;;
  up) command=(up -d --build) ;;
  build) command=(build "${@:3}") ;;
  migrate) command=(run --rm --no-deps migrate) ;;
  deploy) command=(up -d --no-build "${@:3}") ;;
  review-seed|review-reset)
    command=(run --rm -T --no-deps review-device "${2#review-}") ;;
  review-verify) command=(run --rm -i -T --no-deps review-device verify) ;;
  review-device) command=(up -d --no-build --no-deps review-device) ;;
  review-stop) command=(stop review-device) ;;
  signup-access) command=(run --rm --no-deps server signup-access "${@:3}") ;;
  # Free an open-beta slot from a dead synthetic test/check account (never a real person's).
  erase-test-account) command=(run --rm --no-deps server erase-test-account "${@:3}") ;;
  sweep-test-accounts) command=(run --rm --no-deps server sweep-test-accounts "${@:3}") ;;
  space-photo-import) command=(run --rm -T --no-deps server space-photo-import) ;;
  catalog-import) command=(run --rm -T --no-deps server catalog-import) ;;
  conference-sync) command=(run --rm -T --no-deps server conference-sync "${@:3}") ;;
  # Operator check after an APNs change: the test push to one account's Apple devices.
  push-test) command=(run --rm --no-deps server push-test "${@:3}") ;;
  community-cloud-costs) command=(run --rm -T --no-deps server community-cloud-costs "${@:3}") ;;
  # Paid plans: create/update the Stripe sandbox catalog and check the webhook endpoint.
  billing-setup) command=(run --rm -T --no-deps server billing-setup "${@:3}") ;;
  *) echo "usage: scripts/staging.sh CONFIG check|up|build|migrate|deploy|signup-access|erase-test-account|sweep-test-accounts|catalog-import|conference-sync|space-photo-import|push-test|community-cloud-costs|billing-setup" >&2; exit 2 ;;
esac
token_file="${SOCIALHUB_VAULT_TOKEN_FILE:?set SOCIALHUB_VAULT_TOKEN_FILE to a scoped Vault token file}"
vault_container="${SOCIALHUB_VAULT_CONTAINER:-vault}"
[[ -f "$config" && -s "$token_file" ]] || { echo "Staging config or Vault token file is missing." >&2; exit 2; }
# Renew the periodic deploy token on every use (the daily user timer does it too).
SOCIALHUB_VAULT_TOKEN_FILE="$token_file" SOCIALHUB_VAULT_CONTAINER="$vault_container" "$root/scripts/staging-vault.sh" renew

runtime="${XDG_RUNTIME_DIR:-${TMPDIR:-/tmp}}"
secrets="$(mktemp "$runtime/socialhub-staging.XXXXXXXX")"
trap 'rm -f -- "$secrets"' EXIT

if ! docker exec -i -e VAULT_ADDR=http://127.0.0.1:8200 "$vault_container" sh -c '
    VAULT_TOKEN=$(cat)
    export VAULT_TOKEN
    exec vault kv get -mount=kv -format=json socialhub/staging
  ' < "$token_file" 2>/dev/null |
  jq -er '
    # The identifier key (HMAC of emails, IPs, followers) falls back to the former CSAM evidence
    # key, a random 32-byte secret that is no longer used for anything else (no evidence is
    # stored). Copy that value to `identifier_key` unchanged; a new value needs a rehash.
    .data.data as $raw
    | ($raw + {identifier_key: ($raw.identifier_key // $raw.evidence_key)}) as $data
    | ({
      POSTGRES_PASSWORD: "postgres_password",
      SOCIALHUB_S3_ACCESS_KEY: "s3_access_key",
      SOCIALHUB_S3_SECRET_KEY: "s3_secret_key",
      SOCIALHUB_BREVO_API_KEY: "brevo_api_key",
      SOCIALHUB_IDENTIFIER_KEY: "identifier_key"
    } | to_entries[]
    | .key as $name | $data[.value] as $value
    | if ($value | type) != "string" or ($value | length) == 0
        or ($value | explode | any(. < 32 or . == 127 or . == 39 or . == 92))
        or ($name == "POSTGRES_PASSWORD" and ($value | test("^[A-Za-z0-9_-]+$") | not))
      then error("Missing or invalid staging secret: " + $name)
      else $name + "=\u0027" + $value + "\u0027"
      end),
    # Optional: the admin who is emailed about suspensions, and the moderation model key.
    ({
      SOCIALHUB_ADMIN_EMAIL: "admin_email",
      SOCIALHUB_DIAGNOSTIC_DISCORD_WEBHOOK: "diagnostic_discord_webhook",
      SOCIALHUB_CATALOG_REMOVAL_DISCORD_WEBHOOK: "catalog_removal_discord_webhook",
      SOCIALHUB_TYPESAFE_API_KEY: "typesafe_api_key",
      SOCIALHUB_SIGHTENGINE_API_USER: "sightengine_api_user",
      SOCIALHUB_SIGHTENGINE_API_SECRET: "sightengine_api_secret",
      SOCIALHUB_ARACHNID_USER: "arachnid_user",
      SOCIALHUB_ARACHNID_TOKEN: "arachnid_token",
      SOCIALHUB_TELEGRAM_BOT_TOKEN: "telegram_bot_token",
      SOCIALHUB_APNS_KEY_ID: "apns_key_id",
      SOCIALHUB_APNS_TEAM_ID: "apns_team_id",
      SOCIALHUB_TEST_ACCOUNT_SECRET: "test_account_secret",
      # Paid plans (docs/specs/subscriptions.md "Payments"): Stripe SANDBOX keys only; the server
      # refuses live keys. Without the secret key and the webhook secret, payments stay off.
      SOCIALHUB_STRIPE_SECRET_KEY: "stripe_secret_key",
      SOCIALHUB_STRIPE_PUBLISHABLE_KEY: "stripe_publishable_key",
      SOCIALHUB_STRIPE_WEBHOOK_SECRET: "stripe_webhook_secret",
      # In-App Purchase: the App Store Server API key (optional; signed transactions are
      # verified against the Apple root certificate without it).
      SOCIALHUB_APPLE_IAP_KEY_ID: "apple_iap_key_id",
      SOCIALHUB_APPLE_IAP_ISSUER_ID: "apple_iap_issuer_id",
      SOCIALHUB_APPLE_IAP_PRIVATE_KEY: "apple_iap_private_key"
    } | to_entries[]
    | .key as $name | $data[.value] as $value
    | select(($value | type) == "string" and ($value | length) > 0
        and ($value | explode | all(. >= 32 and . != 127 and . != 39 and . != 92)))
    | $name + "=\u0027" + $value + "\u0027"),
    # The APNs .p8 key (docs/specs/push-notifications.md) is multi-line PEM: it travels
    # base64-encoded on one line and the server decodes it.
    ($data.apns_key | select(type == "string" and length > 0)
      | "SOCIALHUB_APNS_KEY=\u0027" + (if test("-----BEGIN") then @base64 else . end) + "\u0027")
  ' > "$secrets"; then
  echo "Could not read complete staging credentials from Vault KV socialhub/staging." >&2
  exit 1
fi

# APNs by reference (docs/specs/push-notifications.md "APNs key"): an APNs token key belongs to
# the Apple Developer team, so the team's existing key can be reused. When Vault has no apns_key,
# SOCIALHUB_APNS_ENV_FILE in the staging config names a private env file holding APNS_TEAM_ID,
# APNS_KEY_ID and APNS_PRIVATE_KEY; the values go only into this run's secrets file.
apns_ref="$(sed -n 's/^SOCIALHUB_APNS_ENV_FILE=//p' "$config" | tail -1 | tr -d "\"'")"
if [[ -n "$apns_ref" ]] && ! grep -q '^SOCIALHUB_APNS_KEY=' "$secrets"; then
  [[ -r "$apns_ref" ]] || { echo "SOCIALHUB_APNS_ENV_FILE is set but not readable." >&2; exit 1; }
  ref() { sed -n "s/^$1=//p" "$apns_ref" | tail -1 | sed -e "s/^[\"']//" -e "s/[\"']\$//"; }
  apns_pem="$(ref APNS_PRIVATE_KEY | sed 's/\\n/\n/g')"
  if [[ "$apns_pem" == *"-----BEGIN"* && -n "$(ref APNS_KEY_ID)" && -n "$(ref APNS_TEAM_ID)" ]]; then
    {
      printf "SOCIALHUB_APNS_KEY='%s'\n" "$(printf '%s\n' "$apns_pem" | base64 -w0)"
      printf "SOCIALHUB_APNS_KEY_ID='%s'\n" "$(ref APNS_KEY_ID)"
      printf "SOCIALHUB_APNS_TEAM_ID='%s'\n" "$(ref APNS_TEAM_ID)"
    } >> "$secrets"
  else
    echo "SOCIALHUB_APNS_ENV_FILE lacks APNS_PRIVATE_KEY (PEM), APNS_KEY_ID or APNS_TEAM_ID." >&2
    exit 1
  fi
  unset apns_pem
fi

unset POSTGRES_PASSWORD SOCIALHUB_S3_ACCESS_KEY SOCIALHUB_S3_SECRET_KEY SOCIALHUB_BREVO_API_KEY SOCIALHUB_IDENTIFIER_KEY SOCIALHUB_ADMIN_EMAIL SOCIALHUB_TYPESAFE_API_KEY SOCIALHUB_SIGHTENGINE_API_USER SOCIALHUB_SIGHTENGINE_API_SECRET SOCIALHUB_ARACHNID_USER SOCIALHUB_ARACHNID_TOKEN SOCIALHUB_TELEGRAM_BOT_TOKEN SOCIALHUB_APNS_KEY SOCIALHUB_APNS_KEY_ID SOCIALHUB_APNS_TEAM_ID SOCIALHUB_TEST_ACCOUNT_SECRET SOCIALHUB_APP_REVIEW_CODE_HASH SOCIALHUB_APP_REVIEW_PASSWORD SOCIALHUB_DIAGNOSTIC_DISCORD_WEBHOOK SOCIALHUB_STRIPE_SECRET_KEY SOCIALHUB_STRIPE_PUBLISHABLE_KEY SOCIALHUB_STRIPE_WEBHOOK_SECRET SOCIALHUB_APPLE_IAP_KEY_ID SOCIALHUB_APPLE_IAP_ISSUER_ID SOCIALHUB_APPLE_IAP_PRIVATE_KEY
docker compose --env-file "$config" --env-file "$secrets" -f "$root/compose.staging.yaml" "${command[@]}"
