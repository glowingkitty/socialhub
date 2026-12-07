# The operator token can patch the one existing KV entry and read its version for CAS.
path "kv/data/socialhub/staging" {
  capabilities = ["patch"]
}
path "kv/metadata/socialhub/staging" {
  capabilities = ["read"]
}
path "auth/token/renew-self" {
  capabilities = ["update"]
}
