resource "portainer_environment" "docker" {
  name                = "docker"
  environment_address = "tcp://tasks.agent:9001"
  public_ip           = "tcp://tasks.agent:9001"
  type                = 2
  group_id            = 1
  tls_enabled         = true
  # portainer/agent (non-Edge Swarm mode) generates an ephemeral self-signed TLS
  # certificate with an empty subject/issuer and has no flag for a custom server
  # cert/CA (--mtlscert/--mtlscacert apply only to Edge Agents). Transport stays
  # encrypted over the private Swarm overlay network, and AGENT_SECRET enforces
  # cryptographic HMAC request authentication between Portainer CE and all agents.
  tls_skip_client_verify = true
  tls_skip_verify        = true
}

locals {
  portainer_stacks = {
    for stack_key, stack in var.stack_configuration.stacks :
    stack_key => merge(
      var.stack_configuration.defaults,
      { for attribute, value in stack : attribute => value if value != null }
    )
  }
}

resource "portainer_stack" "stacks" {
  for_each = local.portainer_stacks

  endpoint_id     = portainer_environment.docker.id
  name            = each.value.name
  deployment_type = each.value.deployment_type
  method          = each.value.method

  repository_url            = var.repo_url
  repository_reference_name = each.value.repository_reference_name
  file_path_in_repository   = each.value.file_path_in_repository

  git_repository_authentication = each.value.git_repository_authentication
  repository_git_credential_id  = each.value.repository_git_credential_id
  tlsskip_verify                = each.value.tlsskip_verify
  support_relative_path         = each.value.support_relative_path

  update_interval = each.value.update_interval
  stack_webhook   = each.value.stack_webhook
  pull_image      = each.value.pull_image
  force_update    = each.value.force_update
  prune           = each.value.prune
  active          = each.value.active

  # The Git-backed stacks reference their Docker secrets at deploy time, so the
  # secret must exist before Portainer starts the services. During rotation,
  # create the new versioned secret before updating the stack to reference it.
  depends_on = [
    portainer_docker_secret.cloudflare_ddns,
    portainer_docker_secret.vault_aws_access_key_id,
    portainer_docker_secret.vault_aws_secret_access_key,
  ]

  lifecycle {
    ignore_changes = [env]
  }
}

resource "portainer_docker_secret" "cloudflare_ddns" {
  endpoint_id = portainer_environment.docker.id

  # Docker secrets are immutable and cannot be deleted while a Swarm service
  # still references them, so rotation creates a new versioned secret and the
  # stack is repointed at it. The previous secret stays in place until it is
  # confirmed detached.
  name = "cloudflare_api_token_v${var.cloudflare_api_token_version}"

  # The write-only argument keeps the token out of Terraform state. The token is
  # read ephemerally from Vault (kv/cloudflare/api-token); an optional
  # var.cloudflare_api_token override can still be injected by 1Password via
  # `op run --env-file=.env`.
  data_wo         = base64encode(local.cloudflare_api_token)
  data_wo_version = var.cloudflare_api_token_version

  labels = {
    managed-by = "terraform"
  }

  lifecycle {
    create_before_destroy = true
  }
}

resource "portainer_docker_secret" "vault_aws_access_key_id" {
  endpoint_id = portainer_environment.docker.id
  name        = "vault_aws_access_key_id_v${var.vault_aws_kms_key_version}"

  data_wo         = base64encode(ephemeral.vault_kv_secret_v2.vault_aws_kms.data["access_key_id"])
  data_wo_version = var.vault_aws_kms_key_version

  labels = {
    managed-by = "terraform"
  }

  lifecycle {
    create_before_destroy = true
  }
}

resource "portainer_docker_secret" "vault_aws_secret_access_key" {
  endpoint_id = portainer_environment.docker.id
  name        = "vault_aws_secret_access_key_v${var.vault_aws_kms_key_version}"

  data_wo         = base64encode(ephemeral.vault_kv_secret_v2.vault_aws_kms.data["secret_access_key"])
  data_wo_version = var.vault_aws_kms_key_version

  labels = {
    managed-by = "terraform"
  }

  lifecycle {
    create_before_destroy = true
  }
}

moved {
  from = portainer_stack.hello_world
  to   = portainer_stack.stacks["hello_world"]
}

moved {
  from = portainer_stack.uptime_kuma
  to   = portainer_stack.stacks["uptime_kuma"]
}

moved {
  from = portainer_stack.convertx
  to   = portainer_stack.stacks["convertx"]
}

moved {
  from = portainer_stack.pulse
  to   = portainer_stack.stacks["pulse"]
}

moved {
  from = portainer_stack.vault
  to   = portainer_stack.stacks["vault"]
}

moved {
  from = portainer_stack.nginx_reverse_proxy
  to   = portainer_stack.stacks["nginx_reverse_proxy"]
}
