# Vault SSH Client Signer Secrets Engine (G10)
# Issues short-lived signed SSH user certificates for Ansible and operator access.
resource "vault_mount" "ssh_client_signer" {
  path               = "ssh-client-signer"
  type               = "ssh"
  description        = "SSH client certificate authority for Ansible and operator access"
  listing_visibility = "hidden"
}

resource "vault_ssh_secret_backend_ca" "ssh_client_signer" {
  backend              = vault_mount.ssh_client_signer.path
  generate_signing_key = true
}

resource "vault_ssh_secret_backend_role" "ansible" {
  name                    = "ansible"
  backend                 = vault_mount.ssh_client_signer.path
  key_type                = "ca"
  algorithm_signer        = "rsa-sha2-512"
  allow_user_certificates = true
  allowed_users           = var.ssh_allowed_users
  default_user            = var.ssh_default_user
  allowed_extensions      = "permit-pty,permit-port-forwarding,permit-agent-forwarding"
  default_extensions = {
    "permit-pty" = ""
  }
  ttl     = "600"  # 10m
  max_ttl = "1800" # 30m

  depends_on = [vault_ssh_secret_backend_ca.ssh_client_signer]
}