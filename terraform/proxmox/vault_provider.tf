# Local runs authenticate interactively via Google OIDC (auth_login_oidc).
# GitHub Actions CI replaces this file in the ephemeral runner checkout with
# auth_login_jwt (mount = "jwt-github") using the GitHub OIDC token.
provider "vault" {
  address         = var.vault_address
  skip_tls_verify = false

  auth_login_oidc {
    mount                     = "oidc"
    role                      = "google-admin"
    callback_listener_address = "tcp://localhost:8250"
    callback_address          = "http://localhost:8250"
  }
}
