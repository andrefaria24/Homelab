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

# Least-privilege SSH certificate signing policy for Ansible and CI
resource "vault_policy" "ssh_ansible" {
  name   = "ssh-ansible"
  policy = file("policies/ssh-ansible.hcl")
}

# Least-privilege Terraform module policies
resource "vault_policy" "terraform_vault" {
  name   = "terraform-vault"
  policy = file("policies/terraform-vault.hcl")
}

resource "vault_policy" "terraform_proxmox" {
  name   = "terraform-proxmox"
  policy = file("policies/terraform-proxmox.hcl")
}

resource "vault_policy" "terraform_portainer" {
  name   = "terraform-portainer"
  policy = file("policies/terraform-portainer.hcl")
}

resource "vault_policy" "terraform_plan" {
  name   = "terraform-plan"
  policy = file("policies/terraform-plan.hcl")
}

# Least-privilege PKI certificate issuance policy for Vault Agent
resource "vault_policy" "pki_agent" {
  name   = "pki-agent"
  policy = file("policies/pki-agent.hcl")
}
