# SocialHub staging deploy token: read the staging secrets and keep itself alive.
# The token is periodic (scripts/staging-vault.sh, docs/specs/staging-deploy.md "Vault token"):
# it never expires while it is renewed at least once per period.
path "kv/data/socialhub/staging" {
  capabilities = ["read"]
}
path "auth/token/renew-self" {
  capabilities = ["update"]
}
path "auth/token/lookup-self" {
  capabilities = ["read"]
}
