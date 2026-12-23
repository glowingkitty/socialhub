# socialhub-production-read: the standing, periodic (168 h) production read token on the dev host
# (owner, 23 Dec 2026; same design as OpenMates' periodic service token and the staging deploy token).
# Production settings only. Never staging, never socialhub/backup-identity (it decrypts backups),
# no writes, no default policy. Stays on the dev host; never copied to socialhub-1.
path "kv/data/socialhub/production" {
  capabilities = ["read"]
}
path "auth/token/renew-self" {
  capabilities = ["update"]
}
path "auth/token/lookup-self" {
  capabilities = ["read"]
}
