terraform {
  required_version = ">= 1.10.0"

  backend "s3" {
    bucket       = "andrefaria-homelab-tfstate-337501927775"
    key          = "proxmox/terraform.tfstate"
    region       = "us-east-2"
    encrypt      = true
    use_lockfile = true
  }

  required_providers {
    proxmox = {
      source  = "telmate/proxmox"
      version = "3.0.2-rc06"
    }

    vault = {
      source  = "hashicorp/vault"
      version = "5.6.0"
    }
  }
}

provider "proxmox" {
  pm_api_url          = ephemeral.vault_kv_secret_v2.proxmox.data["api_url"]
  pm_api_token_id     = ephemeral.vault_kv_secret_v2.proxmox.data["api_token_id"]
  pm_api_token_secret = ephemeral.vault_kv_secret_v2.proxmox.data["api_token_secret"]

  pm_tls_insecure = false
  pm_timeout      = 900
}
