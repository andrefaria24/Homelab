# Homelab

Infrastructure-as-code for a Proxmox-based homelab running a Docker Swarm. Packer builds VM templates, Ansible prepares and joins the Docker hosts, Portainer deploys the application stacks from this repository, and Terraform manages Portainer and HashiCorp Vault configuration.

The documentation and example files use generic descriptions and placeholder values. Keep credentials, OAuth client IDs, redirect URIs, identity details, domains, and other environment-specific values out of public documentation and supply them through private configuration or a secret store.

## Architecture

```text
Proxmox
  └─ Ubuntu VMs built from Packer templates
       └─ Docker Swarm configured by Ansible
            ├─ Portainer and Portainer Agent
            ├─ Git-backed application stacks
            └─ Persistent bind mounts on the shared NFS path

Vault supplies secrets, PKI and SSH certificates, and OIDC single sign-on to the environment.
Nginx Proxy Manager provides HTTP/HTTPS ingress for internal applications.
```

The example Ansible inventory models one Swarm manager and three workers. Actual hostnames and topology are supplied through the ignored `ansible/hosts` file.

## Repository layout

| Path | Purpose |
| --- | --- |
| `docker/` | Docker Swarm stack files and the Vault server configuration |
| `terraform/portainer/` | Portainer environment and Git-backed stack resources |
| `terraform/vault/` | Vault auth methods, identity, OIDC provider, policies, KV v2, PKI, SSH CA, and audit configuration |
| `terraform/proxmox/` | Proxmox provider configuration and VM defaults |
| `packer/proxmox/` | Ubuntu Server and Windows Server templates |
| `ansible/` | Docker installation, Swarm formation, storage mounts, CA installation, Vault Agent certificates, SSH CA trust, and Linux updates |
| `.github/workflows/` | Lint and validation checks, Terraform plans, and gated Terraform applies |
| `_archive/` | Retired or superseded configurations; not part of the active deployment and excluded from Renovate updates |

## Docker Swarm stacks

Portainer itself is bootstrapped from `docker/portainer-stack.yml`. Terraform then manages the Portainer environment and the other Git-backed stacks. The status described under [Portainer deployment behavior](#portainer-deployment-behavior) is the desired `active` setting in Terraform, not a real-time health report.

Most application stacks have a health check for their primary service and use a dedicated attachable overlay network. Services whose images do not support an in-container health check are verified through their logs or published endpoints. Most persistent application data is bind-mounted from host paths supplied through Portainer variables. The Portainer agent is deployed globally and does not have an explicit Compose health check.

SQLite databases using WAL mode are stored on node-local persistent storage. Services that use them are pinned to the corresponding node with a Swarm placement constraint. The Swarm Ansible playbook creates the required local directories and applies the placement labels. Set memory limits and restart policies to keep a failing service from exhausting a Docker node.

Before deploying a stack, create the external Docker secrets and set the Portainer environment variables referenced by its stack file. To import a SQLite database, stop the service and transfer a consistent SQLite backup to the designated node; do not copy a live database file or place the database on NFS.

Reverse proxies can reach selected applications over a shared external overlay network by using Swarm service names as upstreams, instead of routing back through a node's published ports. The Swarm Ansible playbook creates this network before Portainer deploys the stacks.

Nginx Proxy Manager can run as a restart-managed container on a manager rather than as a Swarm task. Some Docker Engine versions can leave orphaned DNAT rules that prevent access to its published ports. In that setup, run `ansible-playbook nginx-reverse-proxy-standalone.yml` after the Swarm setup. The playbook creates the proxy on the local bridge and then attaches it to the shared overlay network. The corresponding Portainer stack has zero replicas and no published ports to prevent a competing proxy from running.

The Ansible storage playbook mounts a shared NFS export on Docker hosts. Any bind-mounted path used by a movable Swarm service must exist consistently on every eligible node.

Retired stacks are kept in `_archive/`; see [`_archive/docker/litellm-README.md`](_archive/docker/litellm-README.md) for an example.

### Dynamic DNS for the public portal

The `cloudflare-ddns` stack (`docker/cloudflare-ddns-stack.yml`) keeps the DNS records for the configured domain aligned with the current public IPv4 address. It checks at startup and then on a schedule, preserving each existing record's proxy status and TTL. IPv6 is disabled because the Swarm service does not use host networking.

The Cloudflare API token is stored as a Portainer-managed Docker secret. Terraform reads the token ephemerally from Vault and passes it through a write-only argument, so the token is not persisted in Terraform state.

Run Terraform from `terraform/portainer`:

```bash
cd terraform/portainer
terraform plan
terraform apply
```

To override the Cloudflare token stored in Vault temporarily, set the ephemeral `cloudflare_api_token` variable, for example through `TF_VAR_cloudflare_api_token`.

The token needs **Zone → DNS → Edit** and **Zone → Zone → Read** permissions for the managed DNS zone. Docker secrets are immutable, so Terraform replaces the secret when `cloudflare_api_token_version` changes. For a rotation, increment the version, update the external secret name in `docker/cloudflare-ddns-stack.yml` to match, create the new secret, and redeploy the stack before removing the old secret.

`PROXIED` controls the proxy status of newly created DNS records. Existing records keep their current setting.

DDNS only updates DNS. The router must still forward the web ports to the Nginx Proxy Manager host. Confirm the WAN address is a real public address and not carrier-grade NAT (`100.64.0.0/10`); DDNS cannot make an inbound connection work behind CGNAT, in which case use a Cloudflare Tunnel.

### Recovery after a power outage

The cluster uses three managers. At least two must be online and able to communicate before Swarm can elect a leader and schedule services. One manager returning alone cannot recover quorum automatically. Do not automate `docker swarm init --force-new-cluster`: it is a manual disaster-recovery action after verifying the other managers cannot return.

Apply the startup hardening to all Docker hosts after mounting shared storage:

```bash
cd ansible
ansible-playbook -i hosts docker-outage-recovery.yml
```

This playbook leaves running containers in place and installs:

- A Docker systemd dependency on the shared storage mount, with a check that it is an NFS mount rather than an empty directory on the local disk.
- An NFS mount-attempt timeout. The host can finish booting if the NAS is unavailable; Docker waits for its required storage.
- A timer that retries failed Docker startup and starts the standalone reverse proxy once Swarm quorum is available if its initial network attachment failed. It never changes cluster membership or recreates containers.

Before intentional Docker or proxy maintenance, suspend the recovery service and timer defined in `ansible/files/`. Resume them after maintenance. Check recovery with `systemctl`, `journalctl`, and `docker node ls`.

The playbook does not unmount live storage or restart Docker to apply the boot settings. A controlled reboot of one manager can verify them while the other two maintain quorum.

Outside Docker, configure Proxmox to start all manager VMs after power returns, bring up the NAS and network before the Docker hosts, and keep manager IP addresses stable with DHCP reservations or static addressing. A UPS and orderly shutdown reduce the risk of filesystem and application data corruption. Swarm cannot power on a stopped VM or provide quorum with only one of three managers online.

### Portainer deployment behavior

The Terraform stack resources share these defaults:

- Docker Swarm deployment from the configured branch of `repo_url`.
- Git access with TLS verification enabled.
- Periodic repository polling.
- Webhooks, forced updates, forced image pulls, relative paths, and pruning disabled.
- New stacks default to inactive.

Activate individual stacks in the stack inventory in `terraform/portainer/variables.tf`.

Stack environment values are intentionally managed in Portainer rather than Terraform:

```hcl
lifecycle {
  ignore_changes = [env]
}
```

This prevents routine Terraform updates from removing Portainer-managed values. Terraform state can still contain values returned by the Portainer API, so the state must be treated as sensitive.

Terraform creates the versioned Docker secrets that Vault needs for AWS KMS auto-unseal from least-privilege AWS credentials stored in Vault, using write-only arguments. To rotate them, increment `vault_aws_kms_key_version` and update the corresponding secret names in `docker/vault-stack.yml`. Docker does not return secret payloads after creation. Preserve the Terraform state.

## Provisioning workflow

### 1. Build Proxmox templates

Packer definitions are provided for:

- Ubuntu Server, using cloud-init and credentials read from Vault.
- Windows Server, using an unattended installation, WinRM, Windows Update, and Sysprep.

Create a private `packer/proxmox/vars.pkr.hcl` from the example, then initialize and build from the relevant template directory:

```bash
packer init .
packer validate -var-file=../vars.pkr.hcl .
packer build -var-file=../vars.pkr.hcl .
```

Both builds expect Vault connectivity and read the Proxmox API token from Vault. They verify the Proxmox TLS certificate against the homelab root CA, which must be trusted by the workstation. The Windows build expects `proxmox_api_url` in addition to the values shown in the shared example, and also requires the ignored unattended template, VirtIO drivers, and guest-tools executable under `build_files/`.

### 2. Configure Docker hosts

Create local Ansible configuration from the examples:

```bash
cd ansible
cp ansible.cfg.example ansible.cfg
cp hosts.example hosts
ansible-galaxy collection install -r requirements.yml
```

The main playbooks are:

```bash
ansible-playbook docker-setup.yml
ansible-playbook docker-swarm-share-mount.yml
ansible-playbook docker-swarm-setup.yml
ansible-playbook nginx-reverse-proxy-standalone.yml
ansible-playbook install-local-ca.yml
ansible-playbook configure-vault-agent-certs.yml
ansible-playbook configure-vault-ssh-ca.yml
```

`docker-setup.yml` installs Docker Engine on Ubuntu. The Swarm playbook initializes the first manager, joins remaining managers and workers, and keeps Docker's data root on local storage. The NFS playbook provides shared application storage.

The CA playbook fetches the root CA chain from Vault PKI. `configure-vault-agent-certs.yml` configures Vault Agent to renew server certificates using AppRole authentication. `configure-vault-ssh-ca.yml` configures Docker hosts to trust the Vault SSH CA, and `ansible/sign-ssh-cert.sh` requests a short-lived SSH certificate. `docker-swarm-share-mount.yml` uses `ansible.posix.mount`; install the `ansible.posix` collection if it is not already available in the Ansible environment.

### 3. Bootstrap Portainer

Run this once from a Swarm manager after creating the Portainer data and certificate directories:

```bash
export DOCKER_SWARM_STORAGE="<shared-storage-path>"
# Set AGENT_SECRET to a long random value shared by Portainer and its agents.
docker stack deploy --compose-file docker/portainer-stack.yml portainer
```

Set `AGENT_SECRET` in the deployment environment before bootstrapping Portainer. Portainer and its agents share this secret to authenticate their connections. Agent certificate verification is disabled in the bootstrap stack and Terraform environment configuration because the agents generate ephemeral self-signed certificates.

### 4. Manage Portainer with Terraform

The required Terraform and provider versions are declared in each module's `terraform.tf` file.

Create `terraform/portainer/terraform.auto.tfvars` from `terraform/portainer/terraform.auto.tfvars.example`:

```hcl
portainer_address = "https://portainer.example.com"
repo_url          = "https://github.com/example/homelab"
vault_address     = "https://vault.example.com"
```

Then run:

```bash
cd terraform/portainer
terraform init
terraform plan
terraform apply
```

Local Terraform runs in `terraform/portainer`, `terraform/vault`, and `terraform/proxmox` authenticate to Vault interactively through Google OIDC. Ensure the local callback port configured for the Terraform provider is available on the workstation. The Portainer provider reads its API key ephemerally from Vault. AWS credentials are also required for the encrypted S3 state backend.

The Git-backed stacks are represented by one `for_each` resource. Shared defaults and the per-stack inventory are centralized in `variables.tf`.

Do not run `apply` against an existing Portainer installation with an empty state. Restore the secured Terraform state or import the existing environment and stacks first. Portainer stack import IDs use:

```text
<endpoint_id>-<stack_id>-<deployment_type>-<method>
```

### 5. Configure Vault with Terraform

The Vault configuration in `terraform/vault/` provides:

- Google OIDC authentication.
- GitHub Actions JWT authentication for Terraform plans and applies.
- AppRole authentication for Vault Agent certificate renewal.
- An OIDC identity provider for single sign-on to Proxmox VE and Pulse.
- Administrative, module-specific, and automation policies.
- A KV version 2 secrets engine.
- A PKI certificate authority and a server-certificate role.
- An SSH client certificate authority.
- Audit logging.

Create `terraform/vault/terraform.auto.tfvars` from `terraform/vault/terraform.auto.tfvars.example`, then run the normal Terraform workflow from `terraform/vault`. Set `vault_address` to the HTTPS address used by clients, because this value is also used to construct the OIDC provider issuer.

The Vault container uses AWS KMS auto-unseal and file-based persistent storage, with TLS enabled. Clients connect through the reverse proxy and must trust the homelab root CA.

#### Sign in to Vault with Google

Google OIDC is configured in `terraform/vault/auth-methods.tf`. Only email addresses listed in `vault_admin_emails` can sign in. The role maps identity claims to Vault metadata and issues time-limited, renewable tokens.

Store the Google OAuth client ID and client secret in Vault. Terraform reads the client secret ephemerally. Optional Terraform variables can override these values. After changing the client secret in Vault, increment `google_client_secret_version` so Terraform writes the new secret. Configure the Google OAuth client with the same redirect URIs supplied through `google_allowed_redirect_uris`.

#### Use Vault as an OIDC provider

`terraform/vault/oidc-provider.tf` configures Vault as an OIDC provider for single sign-on to Proxmox VE and Pulse. Applications discover the provider through its OpenID Connect discovery document.

Configure each application's callback URLs to match the redirect URIs registered for its Vault client. Store application client IDs and client secrets in Vault or another private secret store.

Access is restricted to an authorized Vault identity group. Signing in to Vault does not by itself grant access to these applications. Each authorized entity needs the metadata required by the requested scopes. If the Google role's `user_claim` changes, Vault may use a different identity entity; update the group membership and metadata to match the entity that actually signs in.

Configure Proxmox with an OpenID Connect realm that trusts the Vault issuer. Create authorized users in Proxmox beforehand if automatic user creation is disabled, and assign only the permissions they need.

#### Terraform automation

`.github/workflows/terraform.yml` runs Terraform plans for pull requests and supports manually dispatched plans and applies on a self-hosted runner. GitHub Actions authenticates to Vault through JWT authentication and to the AWS S3 backend through GitHub OIDC. Plans and applies use separate roles, and applies use a protected GitHub environment. Automatic applies on pushes require the repository variable `ENABLE_GATED_CD=true`. Fork pull requests are skipped.

## Proxmox Terraform status

`terraform/proxmox` configures the Proxmox and Vault providers and defines common VM settings. Proxmox API credentials are read ephemerally from Vault so they are not persisted in Terraform state. No Proxmox VM resources are currently declared, so this directory does not create infrastructure yet.

Packer templates read the same Proxmox API credentials from Vault. Set `proxmox_node`, `proxmox_api_url`, and `vault_address` in `terraform/proxmox/terraform.auto.tfvars`.

## Secrets and local files

The repository intentionally ignores:

- Terraform state, `.terraform/`, and `*.auto.tfvars`.
- Ansible inventory and configuration.
- Packer variable files, caches, unattended templates, drivers, and executables.
- Docker `.env` files.
- Certificates.
- Local editor and agent files.

Never commit API keys, OAuth client IDs, Vault tokens, passwords, Docker secret contents, certificates, Terraform state, or personal information. Terraform reads application and infrastructure credentials from Vault, and several application stacks receive their credentials through external Docker secrets. All three Terraform modules use encrypted S3 backends with S3 lockfile locking. Restrict access to these backends and treat any local state backups as sensitive.
