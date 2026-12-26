# Day-to-day operator access (NOT attached to any OIDC role yet; see proposals/vault-oidc-lockdown.md)
# Read/write application secrets in the KV v2 engine, read PKI info, manage own token.

path "kv/data/*" {
  capabilities = ["create", "read", "update", "list"]
}

path "kv/metadata/*" {
  capabilities = ["read", "list"]
}

path "kv/metadata/" {
  capabilities = ["list"]
}

path "local-andrecfaria-com-root/roles/*" {
  capabilities = ["read", "list"]
}

path "local-andrecfaria-com-root/cert/*" {
  capabilities = ["read"]
}

path "local-andrecfaria-com-root/certs" {
  capabilities = ["list"]
}

path "sys/mounts" {
  capabilities = ["read"]
}

path "sys/internal/ui/mounts/*" {
  capabilities = ["read"]
}

path "ssh-client-signer/sign/ansible" {
  capabilities = ["create", "update"]
}

path "ssh-client-signer/public_key" {
  capabilities = ["read"]
}
