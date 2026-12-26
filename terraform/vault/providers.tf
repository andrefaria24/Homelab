terraform {
  # Write-only resource arguments (oidc_client_secret_wo) require Terraform 1.11+.
  required_version = ">= 1.11.0"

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
      version = "5.14.0"
    }
  }
}
