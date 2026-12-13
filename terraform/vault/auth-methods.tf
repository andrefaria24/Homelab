# Enable OIDC authentication
resource "vault_jwt_auth_backend" "oidc" {
  type               = "oidc"
  path               = "oidc"
  oidc_discovery_url = "https://accounts.google.com"
  oidc_client_id     = var.google_client_id
  oidc_client_secret = var.google_client_secret
  default_role       = "google-admin"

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
  user_claim            = "sub"
  bound_audiences       = [var.google_client_id]
  allowed_redirect_uris = var.google_allowed_redirect_uris
  oidc_scopes           = ["email"]
  token_policies        = ["admin"]
  role_type             = "oidc"

  bound_claims = {
    email = join(",", [for e in var.vault_admin_emails : lower(trimspace(e))])
  }
  bound_claims_type = "string"

  token_ttl     = 3600  # 1h
  token_max_ttl = 28800 # 8h, hard cap including renewals
}
