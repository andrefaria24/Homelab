# Configure Vault's global OIDC issuer so discovery advertises HTTPS without :8200
resource "vault_identity_oidc" "config" {
  issuer = var.vault_address
}

# Signing key for Vault OIDC provider tokens
resource "vault_identity_oidc_key" "homelab" {
  name               = "homelab"
  algorithm          = "RS256"
  rotation_period    = 86400
  verification_ttl   = 86400
  allowed_client_ids = ["*"]
}

# Andre's Vault Identity entity (imported from existing Google OIDC sub entity)
resource "vault_identity_entity" "andre" {
  name = "andre-faria"
  metadata = {
    email = "andre.faria.24@gmail.com"
    name  = "Andre Faria"
  }
}

# Existing Google OIDC email entity used by the google-admin role
import {
  to = vault_identity_entity.andre_email
  id = "a397ce87-3fc9-1a38-3766-2ca1fdb0b2f7"
}

resource "vault_identity_entity" "andre_email" {
  name = "entity_a974734a"
  metadata = {
    email = "andre.faria.24@gmail.com"
    name  = "Andre Faria"
  }

  lifecycle {
    prevent_destroy = true
  }
}

# Homelab administrators group for Vault OIDC SSO
resource "vault_identity_group" "homelab_admins" {
  name = "homelab-admins"
  type = "internal"
  member_entity_ids = [
    vault_identity_entity.andre.id,
    vault_identity_entity.andre_email.id,
  ]
}

# Assignment scoping OIDC clients strictly to homelab-admins
resource "vault_identity_oidc_assignment" "homelab_admins" {
  name      = "homelab-admins"
  group_ids = [vault_identity_group.homelab_admins.id]
}

# OIDC Scopes
resource "vault_identity_oidc_scope" "email" {
  name        = "email"
  description = "User email address"
  template    = <<-EOT
    {
      "email": {{identity.entity.metadata.email}},
      "email_verified": true
    }
  EOT
}

resource "vault_identity_oidc_scope" "profile" {
  name        = "profile"
  description = "User profile information"
  template    = <<-EOT
    {
      "name": {{identity.entity.metadata.name}},
      "preferred_username": {{identity.entity.name}}
    }
  EOT
}

resource "vault_identity_oidc_scope" "groups" {
  name        = "groups"
  description = "Vault identity group memberships"
  template    = <<-EOT
    {
      "groups": {{identity.entity.groups.names}}
    }
  EOT
}

# OIDC Client: Proxmox VE (Item 5)
resource "vault_identity_oidc_client" "proxmox" {
  name = "proxmox"
  key  = vault_identity_oidc_key.homelab.name
  redirect_uris = [
    "https://proxmox.local.andrecfaria.com",
    "https://proxmox.local.andrecfaria.com:8006",
    "https://proxmox-1.local.andrecfaria.com:8006",
    "https://proxmox-2.local.andrecfaria.com:8006",
  ]
  assignments      = [vault_identity_oidc_assignment.homelab_admins.name]
  id_token_ttl     = 3600
  access_token_ttl = 3600
}

# OIDC Client: Pulse (Item 6)
resource "vault_identity_oidc_client" "pulse" {
  name = "pulse"
  key  = vault_identity_oidc_key.homelab.name
  redirect_uris = [
    "https://pulse.local.andrecfaria.com/api/oidc/callback",
  ]
  assignments      = [vault_identity_oidc_assignment.homelab_admins.name]
  id_token_ttl     = 3600
  access_token_ttl = 3600
}

# Vault OIDC Provider endpoint:
# https://vault.local.andrecfaria.com/v1/identity/oidc/provider/homelab
resource "vault_identity_oidc_provider" "homelab" {
  name          = "homelab"
  https_enabled = true
  issuer_host   = replace(var.vault_address, "https://", "")
  allowed_client_ids = [
    vault_identity_oidc_client.proxmox.client_id,
    vault_identity_oidc_client.pulse.client_id,
  ]
  scopes_supported = [
    vault_identity_oidc_scope.email.name,
    vault_identity_oidc_scope.profile.name,
    vault_identity_oidc_scope.groups.name,
  ]

  depends_on = [vault_identity_oidc.config]
}
