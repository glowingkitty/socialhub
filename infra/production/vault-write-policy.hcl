# SocialHub production secrets, written from the dev server (scripts/secrets.sh set production …).
# Write-only: the writer can create and patch the entry and read its version number for
# check-and-set, but it can never read a value back. Nothing on the dev server or staging can
# read kv/data/socialhub/production (the staging policies name only socialhub/staging).
path "kv/data/socialhub/production" {
  capabilities = ["create", "patch"]
}
path "kv/metadata/socialhub/production" {
  capabilities = ["read"]
}
path "auth/token/renew-self" {
  capabilities = ["update"]
}
