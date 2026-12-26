# Least-privilege policy for Terraform Proxmox module (terraform/proxmox)
path "kv/data/proxmox/*" {
  capabilities = ["read"]
}

path "kv/metadata/proxmox/*" {
  capabilities = ["read", "list"]
}

path "auth/token/create" {
  capabilities = ["create", "update"]
}

path "auth/token/lookup-self" {
  capabilities = ["read"]
}
