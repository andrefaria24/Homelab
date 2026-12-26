# Homelab Servers Role (short-lived 30-day leaf certs renewed automatically by Vault Agent)
resource "vault_pki_secret_backend_role" "homelab-servers" {
  backend                     = vault_mount.pki.path
  name                        = "homelab-servers"
  ttl                         = 2592000 # 30 days (720h)
  max_ttl                     = 2592000 # 30 days (720h)
  allow_ip_sans               = true
  key_type                    = "rsa"
  key_bits                    = 2048
  allowed_domains             = var.allowed_domains
  allow_subdomains            = true
  allow_any_name              = false
  allow_bare_domains          = true
  allow_localhost             = false
  allow_wildcard_certificates = false
  client_flag                 = false
  require_cn                  = false

  ext_key_usage = ["ServerAuth"]
}

# Publish CA and CRL URLs on newly issued certificates
resource "vault_pki_secret_backend_config_urls" "homelab" {
  backend                 = vault_mount.pki.path
  issuing_certificates    = ["${var.vault_address}/v1/${vault_mount.pki.path}/ca"]
  crl_distribution_points = ["${var.vault_address}/v1/${vault_mount.pki.path}/crl"]
}
