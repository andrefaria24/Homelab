# Admin policy
resource "vault_policy" "admin" {
  name   = "admin"
  policy = file("policies/admin-policy.hcl")
}
# Operator policy for daily use. Created but not attached to any role, so applying it
# changes nobody's access. Follow-up: attach it to a separate, email-bound OIDC role
# (e.g. "google-operator") and make that the default_role, keeping google-admin for
# deliberate admin sessions.
resource "vault_policy" "operator" {
  name   = "operator"
  policy = file("policies/operator-policy.hcl")
}
