#!/usr/bin/env bash
# Turn the Vault secret into the VM's env file. Reads the KV data object (JSON) on stdin and prints
# KEY='value' lines (docker compose env-file syntax) on stdout; exits 1 naming the missing key.
# Values may not contain control characters, ' or \ (they would break the quoting).
#   vault kv get ... | render-env.sh [--public-ip IP]
set -euo pipefail
ip=""
[[ "${1:-}" == --public-ip ]] && ip="$2"
jq -er --arg ip "$ip" '
  . as $d | ([39] | implode) as $q
  | def bad($v): ($v | explode | any(. < 32 or . == 127 or . == 39 or . == 92));
  ({
    POSTGRES_PASSWORD: "postgres_password",
    SOCIALHUB_IDENTIFIER_KEY: "identifier_key",
    SOCIALHUB_BREVO_API_KEY: "brevo_api_key",
    SOCIALHUB_S3_ACCESS_KEY: "s3_access_key",
    SOCIALHUB_S3_SECRET_KEY: "s3_secret_key",
    SOCIALHUB_S3_ENDPOINT: "s3_endpoint",
    SOCIALHUB_S3_REGION: "s3_region",
    SOCIALHUB_S3_BUCKET: "s3_bucket",
    SOCIALHUB_ORIGIN: "origin",
    SOCIALHUB_RP_ID: "rp_id",
    SOCIALHUB_SMTP_FROM: "smtp_from",
    BACKUP_S3_ACCESS_KEY: "backup_s3_access_key",
    BACKUP_S3_SECRET_KEY: "backup_s3_secret_key",
    BACKUP_S3_ENDPOINT: "backup_s3_endpoint",
    BACKUP_S3_REGION: "backup_s3_region",
    BACKUP_BUCKET: "backup_bucket",
    BACKUP_AGE_RECIPIENT: "backup_age_recipient"
  } | to_entries[]
  | .key as $name | $d[.value] as $v
  | if ($v | type) != "string" or ($v | length) == 0 or bad($v) then error("Missing or invalid Vault key: " + .value)
    elif $name == "POSTGRES_PASSWORD" and ($v | test("^[A-Za-z0-9_-]+$") | not) then error("postgres_password must be URL-safe (A-Za-z0-9_-)")
    elif $name == "SOCIALHUB_ORIGIN" and ($v | test("^https://[a-z0-9.-]+$") | not) then error("origin must be https://host (no path, no slash)")
    elif $name == "BACKUP_AGE_RECIPIENT" and ($v | test("^age1[a-z0-9]+$") | not) then error("backup_age_recipient must be an age public key (age1...)")
    else $name + "=" + $q + $v + $q end),
  (if $d.api_host == null then empty
   elif ($d.api_host | type) == "string" and ($d.api_host | test("^[a-z0-9.-]+$"))
   then "SOCIALHUB_API_HOST=" + $q + $d.api_host + $q
   else error("Vault api_host must be a DNS hostname") end),
  # Optional values, passed through when present.
  ({
    SOCIALHUB_S3_ADDRESSING: "s3_addressing",
    BACKUP_S3_ADDRESSING: "backup_s3_addressing",
    SOCIALHUB_ADMIN_EMAIL: "admin_email",
    SOCIALHUB_TYPESAFE_API_KEY: "typesafe_api_key",
    SOCIALHUB_SIGHTENGINE_API_USER: "sightengine_api_user",
    SOCIALHUB_SIGHTENGINE_API_SECRET: "sightengine_api_secret",
    SOCIALHUB_PHOTODNA_KEY: "photodna_key",
    SOCIALHUB_ARACHNID_USER: "arachnid_user",
    SOCIALHUB_ARACHNID_TOKEN: "arachnid_token",
    SOCIALHUB_TELEGRAM_BOT_TOKEN: "telegram_bot_token",
    SOCIALHUB_TURN_SECRET: "turn_secret",
    SOCIALHUB_CALLS: "calls",
    SOCIALHUB_MODERATION: "moderation",
    SOCIALHUB_AI_DETECTION: "ai_detection",
    SOCIALHUB_CSAM: "csam",
    SOCIALHUB_APNS_KEY: "apns_key",
    SOCIALHUB_APNS_KEY_ID: "apns_key_id",
    SOCIALHUB_APNS_TEAM_ID: "apns_team_id",
    SOCIALHUB_SIGNUP_CAP: "signup_cap",
    SOCIALHUB_PRODUCT_NAME: "product_name"
  } | to_entries[]
  | .key as $name | $d[.value] as $v
  | select(($v | type) == "string" and ($v | length) > 0 and (bad($v) | not))
  | $name + "=" + $q + $v + $q),
  (if $ip != "" then "SOCIALHUB_TURN_EXTERNAL_IP=" + $q + $ip + $q else empty end)
'
