variable "vault_address" {
  description = "Vault server URL"
  type        = string
}

variable "cn_root" {
  description = "CN of root certificate"
  type        = string
}

variable "issuer_name" {
  description = "Certificate issuer name"
  type        = string
}

variable "allowed_domains" {
  description = "Allowed domains for PKI role"
  type        = list(string)
}

variable "google_allowed_redirect_uris" {
  description = "Google OIDC allowed redirect URIs"
  type        = list(string)
}

# Optional local overrides. When unset, client_id is read from
# kv/google/oidc/vault-client-id (non-secret) and client_secret is read
# ephemerally from kv/google/oidc/vault (never stored in Terraform state).
variable "google_client_id" {
  description = "Google OIDC client ID (optional; defaults to kv/google/oidc/vault-client-id)"
  type        = string
  default     = null
}

variable "google_client_secret" {
  description = "Google OIDC client secret (optional; defaults to ephemeral kv/google/oidc/vault client_secret)"
  type        = string
  sensitive   = true
  ephemeral   = true
  default     = null
}

variable "google_client_secret_version" {
  description = "Increment when rotating the Google OIDC client secret in Vault to trigger an update via oidc_client_secret_wo"
  type        = number
  default     = 1
}

variable "vault_admin_emails" {
  description = "Google account email(s) allowed to sign in to Vault through the google-admin OIDC role. Confirm these are the intended accounts."
  type        = list(string)
  default     = ["andre.faria.24@gmail.com"]

  validation {
    condition     = length(var.vault_admin_emails) > 0 && alltrue([for e in var.vault_admin_emails : can(regex("^[^@,\\s]+@[^@,\\s]+$", e))])
    error_message = "vault_admin_emails must contain at least one email address, and addresses must not contain commas or spaces."
  }
}

variable "github_repo" {
  description = "GitHub repository (owner/name) allowed to authenticate via jwt-github"
  type        = string
  default     = "andrefaria24/Homelab"
}

variable "github_branch" {
  description = "GitHub branch allowed to run apply roles via jwt-github"
  type        = string
  default     = "master"
}

variable "ssh_allowed_users" {
  description = "Comma-separated SSH principals allowed by the Vault SSH ansible signing role"
  type        = string
  default     = "faria135"
}

variable "ssh_default_user" {
  description = "Default SSH principal for the Vault SSH ansible signing role"
  type        = string
  default     = "faria135"
}
