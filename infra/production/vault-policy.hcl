# SocialHub production server (the future production VM only): read its own secrets and keep its
# token alive. Never issue a token with this policy on the dev server or for staging.
path "kv/data/socialhub/production" {
  capabilities = ["read"]
}
path "auth/token/renew-self" {
  capabilities = ["update"]
}
path "auth/token/lookup-self" {
  capabilities = ["read"]
}
