# Non-secret Google OIDC client ID stored in Vault (kv/google/oidc/vault-client-id)
data "vault_kv_secret_v2" "google_oidc_client_id" {
  mount = "kv"
  name  = "google/oidc/vault-client-id"
}

# Google OIDC client secret read ephemerally from Vault (kv/google/oidc/vault)
# so it is never persisted in Terraform state (requires Vault provider >= 5.7.0).
ephemeral "vault_kv_secret_v2" "google_oidc" {
  mount = "kv"
  name  = "google/oidc/vault"
}

locals {
  google_client_id = coalesce(var.google_client_id, data.vault_kv_secret_v2.google_oidc_client_id.data["client_id"])
}

# Enable Google OIDC authentication
resource "vault_jwt_auth_backend" "oidc" {
  type                          = "oidc"
  path                          = "oidc"
  oidc_discovery_url            = "https://accounts.google.com"
  oidc_client_id                = local.google_client_id
  oidc_client_secret_wo         = coalesce(var.google_client_secret, ephemeral.vault_kv_secret_v2.google_oidc.data["client_secret"])
  oidc_client_secret_wo_version = var.google_client_secret_version
  default_role                  = "google-admin"

  tune {
    listing_visibility           = "hidden"
    allowed_response_headers     = []
    audit_non_hmac_request_keys  = []
    audit_non_hmac_response_keys = []
    passthrough_request_headers  = []
    # OIDC sessions: 1h by default, renewable up to 8h (was 768h = 32 days)
    default_lease_ttl = "1h"
    max_lease_ttl     = "8h"
    token_type        = "default-service"
  }
}

# Configure OIDC role for Google accounts.
# Only the Google account(s) in var.vault_admin_emails may sign in.
# (email_verified is a boolean claim and can't be matched as a string bound claim.)
resource "vault_jwt_auth_backend_role" "google-admin" {
  backend               = vault_jwt_auth_backend.oidc.path
  role_name             = "google-admin"
  token_policies        = ["admin"]
  user_claim            = "email"
  role_type             = "oidc"
  allowed_redirect_uris = var.google_allowed_redirect_uris
  oidc_scopes           = ["openid", "email", "profile"]

  claim_mappings = {
    email = "email"
    name  = "name"
  }

  bound_claims = {
    email = join(",", [for e in var.vault_admin_emails : lower(trimspace(e))])
  }
  bound_claims_type = "string"

  token_ttl     = 3600  # 1h
  token_max_ttl = 28800 # 8h, hard cap including renewals
}

# Enable GitHub Actions JWT authentication (G04)
resource "vault_jwt_auth_backend" "github" {
  type               = "jwt"
  path               = "jwt-github"
  oidc_discovery_url = "https://token.actions.githubusercontent.com"
  bound_issuer       = "https://token.actions.githubusercontent.com"

  tune {
    listing_visibility = "hidden"
    default_lease_ttl  = "10m"
    max_lease_ttl      = "30m"
    token_type         = "default-service"
  }
}

resource "vault_jwt_auth_backend_role" "github_terraform_vault" {
  backend         = vault_jwt_auth_backend.github.path
  role_name       = "terraform-vault"
  role_type       = "jwt"
  user_claim      = "actor"
  bound_audiences = ["https://github.com/andrefaria24"]

  bound_claims = {
    repository       = var.github_repo
    ref              = "refs/heads/${var.github_branch}"
    job_workflow_ref = "${var.github_repo}/.github/workflows/terraform.yml@refs/heads/${var.github_branch}"
  }

  token_policies = [vault_policy.terraform_vault.name]
  token_ttl      = 600
  token_max_ttl  = 1800
}

resource "vault_jwt_auth_backend_role" "github_terraform_proxmox" {
  backend         = vault_jwt_auth_backend.github.path
  role_name       = "terraform-proxmox"
  role_type       = "jwt"
  user_claim      = "actor"
  bound_audiences = ["https://github.com/andrefaria24"]

  bound_claims = {
    repository       = var.github_repo
    ref              = "refs/heads/${var.github_branch}"
    job_workflow_ref = "${var.github_repo}/.github/workflows/terraform.yml@refs/heads/${var.github_branch}"
  }

  token_policies = [vault_policy.terraform_proxmox.name]
  token_ttl      = 600
  token_max_ttl  = 1800
}

resource "vault_jwt_auth_backend_role" "github_terraform_portainer" {
  backend         = vault_jwt_auth_backend.github.path
  role_name       = "terraform-portainer"
  role_type       = "jwt"
  user_claim      = "actor"
  bound_audiences = ["https://github.com/andrefaria24"]

  bound_claims = {
    repository       = var.github_repo
    ref              = "refs/heads/${var.github_branch}"
    job_workflow_ref = "${var.github_repo}/.github/workflows/terraform.yml@refs/heads/${var.github_branch}"
  }

  token_policies = [vault_policy.terraform_portainer.name]
  token_ttl      = 600
  token_max_ttl  = 1800
}

resource "vault_jwt_auth_backend_role" "github_terraform_plan" {
  backend           = vault_jwt_auth_backend.github.path
  role_name         = "terraform-plan"
  role_type         = "jwt"
  user_claim        = "actor"
  bound_audiences   = ["https://github.com/andrefaria24"]
  bound_claims_type = "glob"

  bound_claims = {
    repository       = var.github_repo
    job_workflow_ref = "${var.github_repo}/.github/workflows/terraform.yml@*"
  }

  token_policies = [vault_policy.terraform_plan.name]
  token_ttl      = 600
  token_max_ttl  = 1800
}

# AppRole authentication for unattended Vault Agent PKI renewal daemons (G14)
resource "vault_auth_backend" "approle" {
  type = "approle"
  path = "approle"

  tune {
    listing_visibility = "hidden"
    default_lease_ttl  = "1h"
    max_lease_ttl      = "4h"
    token_type         = "default-service"
  }
}

resource "vault_approle_auth_backend_role" "vault_agent" {
  for_each = toset(["docker-1", "proxmox-1", "proxmox-2", "pi"])

  backend            = vault_auth_backend.approle.path
  role_name          = "vault-agent-${each.key}"
  token_policies     = [vault_policy.pki_agent.name]
  token_ttl          = 3600
  token_max_ttl      = 14400
  secret_id_ttl      = 0
  secret_id_num_uses = 0
}
