terraform {
  # Write-only resource arguments (data_wo) require Terraform 1.11 or later.
  required_version = ">= 1.11.0"

  backend "s3" {
    bucket       = "andrefaria-homelab-tfstate-337501927775"
    key          = "portainer/terraform.tfstate"
    region       = "us-east-2"
    encrypt      = true
    use_lockfile = true
  }

  required_providers {
    portainer = {
      source  = "portainer/portainer"
      version = "1.34.3"
    }

    vault = {
      source  = "hashicorp/vault"
      version = "5.6.0"
    }
  }
}
