ephemeral "vault_kv_secret_v2" "portainer" {
  mount = "kv"
  name  = "portainer/terraform-api-key"
}

provider "portainer" {
  endpoint = var.portainer_address
  api_key  = ephemeral.vault_kv_secret_v2.portainer.data["api_key"]
}
