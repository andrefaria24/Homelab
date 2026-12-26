terraform {
  required_version = ">= 1.9.8"

  backend "s3" {
    bucket       = "andrefaria-homelab-tfstate-337501927775"
    key          = "vault/terraform.tfstate"
    region       = "us-east-2"
    encrypt      = true
    use_lockfile = true
  }

  required_providers {
    vault = {
      source  = "hashicorp/vault"
      version = "5.3.0"
    }
  }
}
