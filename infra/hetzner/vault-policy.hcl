# SocialHub Hetzner provisioning token (stays on the dev host; never copied to the VM).
# Reads the per-environment secrets, and the backup decryption identity (only restore tests use it).
path "kv/data/socialhub/staging" {
  capabilities = ["read"]
}
path "kv/data/socialhub/production" {
  capabilities = ["read"]
}
path "kv/data/socialhub/backup-identity" {
  capabilities = ["read"]
}
path "auth/token/renew-self" {
  capabilities = ["update"]
}
path "auth/token/lookup-self" {
  capabilities = ["read"]
}
