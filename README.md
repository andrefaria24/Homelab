# Homelab

Infrastructure-as-code for a Proxmox-based homelab running a Docker Swarm. Packer builds VM templates, Ansible prepares and joins the Docker hosts, Portainer deploys the application stacks from this repository, and Terraform manages Portainer and HashiCorp Vault configuration.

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
| `packer/proxmox/` | Ubuntu Server 24.04 and Windows Server 2022 templates |
| `ansible/` | Docker installation, Swarm formation, storage mounts, CA installation, Vault Agent certificates, SSH CA trust, and Linux updates |
| `.github/workflows/` | Lint and validation checks, Terraform plans, and gated Terraform applies |
| `_archive/` | Retired or superseded configurations; not part of the active deployment and excluded from Renovate updates |

## Docker Swarm stacks

Portainer itself is bootstrapped from `docker/portainer-stack.yml`. Terraform then manages the Portainer environment and the other Git-backed stacks. The status described under [Portainer deployment behavior](#portainer-deployment-behavior) is the desired `active` setting in Terraform, not a real-time health report.

Most application stacks have a health check for their primary service and use a dedicated attachable overlay network. The Cloudflare DDNS updater is an exception because its image exposes no local endpoint to probe, so verify it through the container logs. Portainer 2.45.6 is also verified through its published endpoint because its scratch-based server image does not provide a supported in-container health-check command. Most persistent application data is bind-mounted from host paths supplied through Portainer variables. The Portainer agent is deployed globally and does not have an explicit Compose health check.

Pulse is intentionally pinned to the Swarm node labeled `pulse=true` and stores `/data` on that node at `/var/lib/pulse/data`. Pulse uses SQLite in WAL mode, so its database must not be placed on the shared NFS filesystem. The Swarm Ansible playbook creates the local directory on the first manager and applies the placement label. Pulse also has a 1 GiB memory limit and a bounded restart policy so a monitoring failure cannot exhaust an entire 2 GiB Docker node. Before deploying Pulse, create the external Docker secrets `pulse_auth_user_v1` and `pulse_auth_pass_v1`.

Game Collection is similarly pinned to the node labeled `game_collection=true` because its SQLite database uses WAL mode. Its private database is stored at `/var/lib/game-collection/data/game-collection.db`, outside Git, and the app is published on Swarm port `3002`. It also joins `homelab-proxy`, where reverse proxies can reach it at `game-collection:3000`.

Before deploying Game Collection, create the external Docker secrets `game_collection_nextauth_secret_v1` and `game_collection_google_client_secret_v1`, and set `NEXTAUTH_URL`, `GOOGLE_CLIENT_ID`, and `INITIAL_ADMIN_EMAILS` in Portainer. To import its database, stop the service and transfer a consistent SQLite backup to the labeled node; do not copy a live database file or place the database on NFS.

LiteLLM is retired. Its stack and router configuration are stored in `_archive/docker/litellm-stack.yml` and `_archive/docker/litellm-config.yaml`; see [`_archive/docker/litellm-README.md`](_archive/docker/litellm-README.md) for the former deployment details.

Nginx Proxy Manager, Game Collection, Vault, and Uptime Kuma also join the external `homelab-proxy` overlay network. Proxy hosts should use the Swarm service names `game-collection:3000`, `vault:8200` (HTTPS), and `uptime-kuma:3001` as their upstreams instead of routing back through a node's published ports. The Swarm Ansible playbook creates this network before Portainer deploys the stacks.

Nginx Proxy Manager itself currently runs as a restart-managed container on the first manager rather than as a Swarm task. Docker Engine 29.7.2 can leave orphaned `DOCKER-INGRESS` DNAT rules that black-hole its published ports. Run `ansible-playbook nginx-reverse-proxy-standalone.yml` after the Swarm setup; the playbook creates NPM on the local bridge first and attaches `homelab-proxy` afterward. Its Portainer stack intentionally has zero replicas and no published ports to prevent a competing ingress service.

The Ansible storage playbook mounts the NFS export `nas.local.andrecfaria.com:/volume1/docker-swarm` at `/mnt/docker-swarm` on Docker hosts. Any bind-mounted path used by a movable Swarm service must exist consistently on every eligible node.

### Dynamic DNS for the public portal

`games.andrecfaria.com` is a CNAME to `andrecfaria.com`, whose `A` record points at the home WAN address, which can change. The `cloudflare-ddns` stack (`docker/cloudflare-ddns-stack.yml`) keeps the `andrecfaria.com` `A` record aligned with the current public IPv4 address. It checks at startup and then every hour (`UPDATE_CRON=0 */1 * * *`, UTC), manages only `andrecfaria.com`, and preserves the existing record's proxy status and TTL. Both public records are currently proxied through Cloudflare. IPv6 is disabled because the Swarm service does not use host networking, and `no-new-privileges` is intentionally omitted because that option has known failures under Proxmox/QEMU virtualization.

The Cloudflare API token is stored as the Portainer-managed Docker secret `cloudflare_api_token_v3`, which the stack references under the local name `cloudflare_api_token`. Terraform reads the token ephemerally from Vault at `kv/cloudflare/api-token` (field `api_token`) and passes it through a write-only argument, so the token is not persisted in Terraform state.

Run Terraform from `terraform/portainer`:

```bash
cd terraform/portainer
terraform plan
terraform apply
```

To override the Cloudflare token stored in Vault temporarily, set the ephemeral `cloudflare_api_token` variable, for example through `TF_VAR_cloudflare_api_token`.

The token needs **Zone → DNS → Edit** and **Zone → Zone → Read** for the `andrecfaria.com` zone. Docker secrets are immutable, so Terraform replaces the secret when `cloudflare_api_token_version` changes. The variable defaults to `3`, matching the current stack. For a rotation, increment the version and update the external secret name in `docker/cloudflare-ddns-stack.yml` to match.

If the `A` record has to be recreated, `PROXIED=false` creates a DNS-only record. Change it to `PROXIED=true` if the orange-cloud proxy should be the fallback instead. Existing records keep their current setting.

DDNS only updates DNS. The router must still forward the web ports to the Nginx Proxy Manager host. Confirm the WAN address is a real public address and not carrier-grade NAT (`100.64.0.0/10`); DDNS cannot make an inbound connection work behind CGNAT, in which case use a Cloudflare Tunnel.

### Recovery after a power outage

The current cluster uses three managers (`docker-1`, `docker-2`, and `docker-3`).
At least two must be online and able to communicate before Swarm can elect a
leader and schedule services. One manager returning alone cannot recover quorum
automatically. Do not automate `docker swarm init --force-new-cluster`: it is a
manual disaster-recovery action after verifying the other managers cannot return.

Apply the startup hardening to all Docker hosts after mounting shared storage:

```bash
cd ansible
ansible-playbook -i hosts docker-outage-recovery.yml
```

This playbook leaves running containers in place and installs:

- A Docker systemd dependency on `/mnt/docker-swarm`, with a check that it is an
  NFS mount rather than an empty directory on the local disk.
- A 30-second NFS mount-attempt timeout. The host can finish booting if the NAS is
  unavailable; Docker waits for its required storage.
- `docker-host-recovery.timer`, which retries failed Docker startup every 30
  seconds after the previous attempt completes. It also starts the existing
  standalone reverse proxy once Swarm quorum is available if its initial network
  attachment failed. It never changes cluster membership or recreates containers.

For intentional Docker or proxy maintenance, suspend recovery first with
`sudo systemctl stop docker-host-recovery.timer docker-host-recovery.service`.
Resume it with `sudo systemctl start docker-host-recovery.timer`. Alternatively,
create `/run/docker-host-recovery.disabled` to inhibit recovery until that file is
removed or the host reboots.

Check recovery with `systemctl status docker-host-recovery.timer`,
`journalctl -u docker-host-recovery.service`, and `docker node ls`.
The playbook does not unmount live storage or restart Docker to apply the boot
settings. A controlled reboot of one manager can verify them while the other two
maintain quorum.

Outside Docker, configure Proxmox to start all manager VMs after power returns,
bring up the NAS and network before the Docker hosts, and keep manager IP addresses
stable with DHCP reservations or static addressing. A UPS and orderly shutdown
reduce the risk of filesystem and application data corruption. Swarm cannot
power on a stopped VM or provide quorum with only one of three managers online.

### Portainer deployment behavior

The Terraform stack resources share these defaults:

- Docker Swarm deployment from the `master` branch of `repo_url`.
- Unauthenticated Git access with TLS verification enabled.
- A `24h` repository polling interval.
- Webhooks, forced updates, forced image pulls, relative paths, and pruning disabled.
- New stacks default to inactive.

Uptime Kuma, Pulse, Vault, Nginx Proxy Manager, Game Collection, and Cloudflare DDNS override the default status and are active.

Stack environment values are intentionally managed in Portainer rather than Terraform:

```hcl
lifecycle {
  ignore_changes = [env]
}
```

This prevents routine Terraform updates from removing Portainer-managed values such as `AWS_REGION` and `VAULT_AWSKMS_SEAL_KEY_ID`. Terraform state can still contain values returned by the Portainer API, so the state must be treated as sensitive.

Vault also expects the following external Docker secrets to exist before its stack is deployed:

- `vault_aws_access_key_id_v2`
- `vault_aws_secret_access_key_v2`

Terraform creates these versioned secrets from the least-privilege AWS credentials in Vault at `kv/vault/aws-kms`, using write-only arguments. The default `vault_aws_kms_key_version` is `2`. To rotate them, increment that version and update the corresponding secret names in `docker/vault-stack.yml`. Docker does not return secret payloads after creation. Preserve the Terraform state.

## Provisioning workflow

### 1. Build Proxmox templates

Packer definitions are provided for:

- Ubuntu Server 24.04, VM ID `8000`, using cloud-init and credentials read from Vault.
- Windows Server 2022, VM ID `9000`, using an unattended installation, WinRM, Windows Update, and Sysprep.

Create a private `packer/proxmox/vars.pkr.hcl` from the example, then initialize and build from the relevant template directory:

```bash
packer init .
packer validate -var-file=../vars.pkr.hcl .
packer build -var-file=../vars.pkr.hcl .
```

Both builds expect Vault connectivity and read the Proxmox API token from `kv/proxmox/terraform-api-token` (fields `username` and `credential`). They verify the Proxmox TLS certificate against the homelab root CA, which must be trusted by the workstation. The Windows build expects `proxmox_api_url` in addition to the values shown in the shared example, and also requires the ignored unattended template, VirtIO drivers, and guest-tools executable under `build_files/`.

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

`docker-setup.yml` installs Docker Engine on Ubuntu. The Swarm playbook initializes the first manager, joins remaining managers and workers, and keeps Docker's data root local at `/var/lib/docker`. The NFS playbook provides shared application storage under `/mnt/docker-swarm`.

The CA playbook fetches the root CA chain from Vault PKI at `https://vault.local.andrecfaria.com/v1/local-andrecfaria-com-root/ca_chain`. `configure-vault-agent-certs.yml` configures Vault Agent to renew 30-day server certificates using AppRole authentication. `configure-vault-ssh-ca.yml` configures Docker hosts to trust the Vault SSH CA, and `ansible/sign-ssh-cert.sh` requests a short-lived SSH certificate. `docker-swarm-share-mount.yml` uses `ansible.posix.mount`; install the `ansible.posix` collection if it is not already available in the Ansible environment.

### 3. Bootstrap Portainer

Run this once from a Swarm manager after creating the Portainer data and certificate directories:

```bash
export DOCKER_SWARM_STORAGE=/mnt/docker-swarm/app-data
# Set AGENT_SECRET to a long random value shared by Portainer and its agents.
docker stack deploy --compose-file docker/portainer-stack.yml portainer
```

Set `AGENT_SECRET` in the deployment environment before bootstrapping Portainer. Portainer and its agents share this secret to authenticate their connections. Portainer connects to the global agent service at `tasks.agent:9001`. Agent certificate verification is disabled in the current bootstrap stack and Terraform environment configuration because the agents generate ephemeral self-signed certificates. The UI is exposed over `9443`, with `9000` also published by the current stack definition.

### 4. Manage Portainer with Terraform

The Portainer configuration requires Terraform `>= 1.11.0`, provider `portainer/portainer` `1.34.3`, and provider `hashicorp/vault` `5.6.0`.

Create `terraform/portainer/terraform.auto.tfvars` from `terraform/portainer/terraform.auto.tfvars.example`:

```hcl
portainer_address = "https://portainer.example.internal:9443"
repo_url          = "https://github.com/example/homelab"
vault_address     = "https://vault.local.andrecfaria.com"
```

Then run:

```bash
cd terraform/portainer
terraform init
terraform plan
terraform apply
```

Local Terraform runs in `terraform/portainer`, `terraform/vault`, and `terraform/proxmox` authenticate to Vault interactively through Google OIDC using the `google-admin` role. The Terraform provider listens for the browser callback on local port `8250`, which must be available on the workstation. The Portainer provider reads its API key ephemerally from Vault at `kv/portainer/terraform-api-key` (field `api_key`). AWS credentials are also required for the encrypted S3 state backend.

The six Git-backed stacks are represented by one `for_each` resource. Shared defaults and the per-stack inventory are centralized in `variables.tf`.

Do not run `apply` against an existing Portainer installation with an empty state. Restore the secured Terraform state or import the existing environment and stacks first. Portainer stack import IDs use:

```text
<endpoint_id>-<stack_id>-<deployment_type>-<method>
```

For example, the Vault stack in the current environment uses `1-6-swarm-repository`.

### 5. Configure Vault with Terraform

The Vault configuration requires Terraform `>= 1.11.0` and provider `hashicorp/vault` `5.14.0`. It provides:

- Google OIDC authentication and a `google-admin` role.
- GitHub Actions JWT authentication at `jwt-github` for Terraform plans and applies.
- AppRole authentication for Vault Agent certificate renewal.
- An OIDC identity provider for single sign-on to Proxmox VE and Pulse.
- An `admin` policy loaded from `terraform/vault/policies/admin-policy.hcl`, plus module-specific and automation policies.
- A KV version 2 secrets engine mounted at `kv`.
- A PKI mount named from the configured root domain and a server-certificate role that issues 30-day certificates.
- An SSH client certificate authority mounted at `ssh-client-signer`.
- Audit logging to `/vault/logs/audit.log` and standard output.

Create `terraform/vault/terraform.auto.tfvars` from `terraform/vault/terraform.auto.tfvars.example`, then run the normal Terraform workflow from `terraform/vault`. Set `vault_address` to the HTTPS address without a port, `https://vault.local.andrecfaria.com`, because this value is also used to construct the OIDC provider issuer.

The Vault container uses AWS KMS auto-unseal and file-backed storage. Its configuration in `docker/config/vault-config.hcl` enables TLS on port `8200`, using `/certs/cert.pem` and `/certs/key.pem`. Clients use `https://vault.local.andrecfaria.com` through the reverse proxy and must trust the homelab root CA.

#### Sign in to Vault with Google

The `google-admin` role in `terraform/vault/auth-methods.tf` is the default OIDC role. Only email addresses listed in `vault_admin_emails` can sign in. The role uses the Google `email` claim as the user identity, requests the `openid`, `email`, and `profile` scopes, and grants the `admin` policy. Tokens last one hour and can be renewed for up to eight hours.

The Google OAuth client ID is read from `kv/google/oidc/vault-client-id` (field `client_id`), and the client secret is read ephemerally from `kv/google/oidc/vault` (field `client_secret`). Optional Terraform variables can override these values. After changing the client secret in Vault, increment `google_client_secret_version` so Terraform writes the new secret. Configure the Google OAuth client with the redirect URIs in `google_allowed_redirect_uris`:

- `https://vault.local.andrecfaria.com/ui/vault/auth/oidc/oidc/callback`
- `http://localhost:8250/oidc/callback`

#### Use Vault as an OIDC provider

`terraform/vault/oidc-provider.tf` configures the `homelab` OIDC provider. Applications use this issuer:

```text
https://vault.local.andrecfaria.com/v1/identity/oidc/provider/homelab
```

Its discovery document is available by appending `/.well-known/openid-configuration` to the issuer. The provider supports the `openid`, `email`, `profile`, and `groups` scopes and signs tokens with the `homelab` RS256 key.

| Client | Allowed redirect URIs |
| --- | --- |
| `proxmox` | `https://proxmox.local.andrecfaria.com`, `https://proxmox.local.andrecfaria.com:8006`, `https://proxmox-1.local.andrecfaria.com:8006`, `https://proxmox-2.local.andrecfaria.com:8006` |
| `pulse` | `https://pulse.local.andrecfaria.com/api/oidc/callback` |

Both clients restrict access to the `homelab-admins` assignment, which contains the `homelab-admins` Vault identity group. Signing in to Vault, including with the `admin` policy, does not by itself grant access to these applications. The group contains two entities for Andre:

- `entity_a974734a`, whose Google OIDC alias is the email address. This is the entity used by current Google sign-ins because `google-admin` sets `user_claim = "email"`.
- `andre-faria`, whose Google OIDC alias is the numeric Google subject identifier.

Both entities are imported into Terraform and have `email` and `name` metadata. The `email` and `profile` scopes read those entity metadata fields, so every entity added to the group needs both values. Adding a user to `homelab-admins` grants access to both Proxmox and Pulse SSO. If the Google role's `user_claim` changes, Vault may use a different identity entity; update the group membership and metadata to match the entity that actually signs in.

Proxmox uses the OpenID Connect realm named `Vault`, with the issuer above, scopes `openid email profile`, userinfo queries enabled, and `email` as the username claim. Automatic user creation is disabled. The corresponding Proxmox user, `andre.faria.24@gmail.com@Vault`, belongs to the Proxmox `Administrators` group. To sign in, select the **Vault OIDC SSO** realm on the Proxmox login page and complete the Google sign-in through Vault.

Read the client ID and client secret for an application from Vault without committing them:

```bash
vault read identity/oidc/client/proxmox
vault read identity/oidc/client/pulse
```

#### Terraform automation

`.github/workflows/terraform.yml` runs Terraform plans for pull requests and supports manually dispatched plans and applies on the self-hosted homelab runner. GitHub Actions authenticates to Vault through `jwt-github` and to the AWS S3 backend through GitHub OIDC. Plans use the `terraform-plan` role; applies use a separate role for each module and the `homelab-production` environment. Automatic applies on pushes to `master` also require the repository variable `ENABLE_GATED_CD=true`. Fork pull requests are skipped.

## Proxmox Terraform status

`terraform/proxmox` configures the Proxmox and Vault providers and defines common VM settings. Proxmox API credentials are read ephemerally from Vault so they are not persisted in Terraform state. No Proxmox VM resources are currently declared, so this directory does not create infrastructure yet.

The Proxmox API token is read from `kv/proxmox/terraform-api-token`, which both Packer templates also use. Set `proxmox_node` and `vault_address` in `terraform/proxmox/terraform.auto.tfvars`; `proxmox_api_url` defaults to `https://proxmox-1.local.andrecfaria.com:8006/api2/json`.

## Secrets and local files

The repository intentionally ignores:

- Terraform state, `.terraform/`, and `*.auto.tfvars`.
- Ansible inventory and configuration.
- Packer variable files, caches, unattended templates, drivers, and executables.
- Docker `.env` files.
- Certificates.

Never commit API keys, Vault tokens, passwords, Docker secret contents, certificates, or Terraform state. Terraform reads application and infrastructure credentials from Vault, and several application stacks receive their credentials through external Docker secrets. All three Terraform modules use encrypted S3 backends in `us-east-2` with S3 lockfile locking. Restrict access to these backends and treat any local state backups as sensitive.
