# Least-privilege policy for Terraform Portainer module (terraform/portainer)
path "kv/data/portainer/*" {
  capabilities = ["read"]
}

path "kv/data/cloudflare/*" {
  capabilities = ["read"]
}

path "kv/data/vault/aws-kms" {
  capabilities = ["read"]
}

path "kv/metadata/cloudflare/*" {
  capabilities = ["read", "list"]
}

path "kv/metadata/portainer/*" {
  capabilities = ["read", "list"]
}

path "kv/metadata/vault/*" {
  capabilities = ["read", "list"]
}

path "auth/token/create" {
  capabilities = ["create", "update"]
}

path "auth/token/lookup-self" {
  capabilities = ["read"]
}
