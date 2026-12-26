# Least-privilege PKI issuance policy for Vault Agent certificate automation
path "local-andrecfaria-com-root/issue/homelab-servers" {
  capabilities = ["create", "update"]
}

path "local-andrecfaria-com-root/cert/ca" {
  capabilities = ["read"]
}

path "local-andrecfaria-com-root/cert/ca_chain" {
  capabilities = ["read"]
}
