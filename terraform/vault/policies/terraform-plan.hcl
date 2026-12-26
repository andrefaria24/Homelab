# Read-only policy for GitHub Actions PR plan workflows
path "sys/auth" {
  capabilities = ["read"]
}

path "sys/auth/*" {
  capabilities = ["read"]
}

path "sys/audit" {
  capabilities = ["read", "sudo"]
}

path "sys/audit/*" {
  capabilities = ["read", "sudo"]
}

path "sys/mounts" {
  capabilities = ["read"]
}

path "sys/mounts/*" {
  capabilities = ["read"]
}

path "sys/policies/acl/*" {
  capabilities = ["read", "list"]
}

path "auth/oidc/*" {
  capabilities = ["read", "list"]
}

path "auth/jwt-github/*" {
  capabilities = ["read", "list"]
}

path "identity/*" {
  capabilities = ["read", "list"]
}

path "local-andrecfaria-com-root/*" {
  capabilities = ["read", "list"]
}

path "kv/data/proxmox/*" {
  capabilities = ["read"]
}

path "kv/data/portainer/*" {
  capabilities = ["read"]
}

path "kv/data/google/oidc/vault" {
  capabilities = ["read"]
}

path "kv/data/cloudflare/*" {
  capabilities = ["read"]
}

path "kv/metadata/*" {
  capabilities = ["read", "list"]
}

path "auth/token/create" {
  capabilities = ["create", "update"]
}

path "auth/token/lookup-self" {
  capabilities = ["read"]
}
