# CI check: verify ephemeral LAN runner terraform plan (temporary, safe to remove)
# Vault audit logging (G05)
# Two independent devices ensure Vault does not block requests if the NAS bind
# mount (/vault/logs) becomes temporarily unavailable.

resource "vault_audit" "file" {
  type        = "file"
  path        = "file"
  description = "Persistent JSON audit log on NAS bind mount"

  options = {
    file_path = "/vault/logs/audit.log"
    mode      = "0640"
  }
}

resource "vault_audit" "stdout" {
  type        = "file"
  path        = "stdout"
  description = "Secondary stdout audit log so Vault does not block if /vault/logs fails"

  options = {
    file_path = "stdout"
  }
}
