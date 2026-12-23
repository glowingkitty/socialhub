# SocialHub production Vault on socialhub-1 (owner decision, 23 Dec 2026): the production secrets
# live on the production server, not on the dev host. Same shape as OpenMates' production Vault
# (single node, one unseal key, root token removed after setup, a scoped periodic service token),
# with integrated (raft) storage so `socialhub-vault backup` takes a consistent online snapshot.
# Reachable only inside the VM: no published port, the host talks to it through `docker exec`.
storage "raft" {
  path    = "/vault/file"
  node_id = "socialhub-1"
}
listener "tcp" {
  address     = "0.0.0.0:8200"
  tls_disable = true
}
api_addr      = "http://127.0.0.1:8200"
cluster_addr  = "http://127.0.0.1:8201"
ui            = false
disable_mlock = true
log_level     = "info"
