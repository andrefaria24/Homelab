ephemeral "vault_kv_secret_v2" "portainer" {
  mount = "kv"
  name  = "portainer/terraform-api-key"
}

# Cloudflare API token for the cloudflare-ddns Docker secret (field api_token)
ephemeral "vault_kv_secret_v2" "cloudflare" {
  mount = "kv"
  name  = "cloudflare/api-token"
}

# Least-privilege AWS IAM credentials for Vault KMS auto-unseal
ephemeral "vault_kv_secret_v2" "vault_aws_kms" {
  mount = "kv"
  name  = "vault/aws-kms"
}

locals {
  cloudflare_api_token = coalesce(var.cloudflare_api_token, ephemeral.vault_kv_secret_v2.cloudflare.data["api_token"])
}

provider "portainer" {
  endpoint = var.portainer_address
  api_key  = ephemeral.vault_kv_secret_v2.portainer.data["api_key"]
}
