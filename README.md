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

Vault supplies secrets and PKI services to the environment.
Nginx Proxy Manager provides HTTP/HTTPS ingress for internal applications.
```

The example Ansible inventory models one Swarm manager and three workers. Actual hostnames and topology are supplied through the ignored `ansible/hosts` file.

## Repository layout

| Path | Purpose |
| --- | --- |
| `docker/` | Docker Swarm stack files and the Vault server configuration |
| `terraform/portainer/` | Portainer environment and Git-backed stack resources |
| `terraform/vault/` | Vault auth methods, policies, KV v2, and PKI configuration |
| `terraform/proxmox/` | Proxmox provider configuration and VM defaults |
| `packer/proxmox/` | Ubuntu Server 24.04 and Windows Server 2022 templates |
| `ansible/` | Docker installation, Swarm formation, storage mounts, CA installation, and Linux updates |
| `_archive/` | Retired or superseded configurations; not part of the active deployment |

## Docker Swarm stacks

Portainer itself is bootstrapped from `docker/portainer-stack.yml`. Terraform then manages the Portainer environment and the other Git-backed stacks. The status below is the desired `active` setting in Terraform, not a real-time health report.

Each application stack has a health check for its primary service and uses a dedicated attachable overlay network. The Cloudflare DDNS updater is the exception: its image exposes no local endpoint to probe, so verify it through the container logs. Most persistent application data is bind-mounted from host paths supplied through Portainer variables. The Portainer agent is deployed globally and does not have an explicit Compose health check.

Pulse is intentionally pinned to the Swarm node labeled `pulse=true` and stores `/data` on that node at `/var/lib/pulse/data`. Pulse uses SQLite in WAL mode, so its database must not be placed on the shared NFS filesystem. The Swarm Ansible playbook creates the local directory on the first manager and applies the placement label. Pulse also has a 768 MiB memory limit and a bounded restart policy so a monitoring failure cannot exhaust an entire 2 GiB Docker node.

Game Collection is similarly pinned to the node labeled `game_collection=true` because its SQLite database uses WAL mode. Its private database is stored at `/var/lib/game-collection/data/game-collection.db`, outside Git, and the app is published on Swarm port `3002`. It also joins `homelab-proxy`, where reverse proxies can reach it at `game-collection:3000`.

Import its database from a Windows workstation before enabling the stack:

```powershell
.\scripts\Import-GameCollectionDatabase.ps1
```

The script takes a consistent SQLite backup, transfers it through Portainer to the labeled node, and removes its temporary Swarm service and config afterward. Override `-SourceDatabase` or `-TargetNode` when the defaults do not match the current environment.

LiteLLM runs with PostgreSQL for persistent Admin UI, virtual-key, model, and spend data, plus Redis for shared rate limits, budgets, router state, and cache invalidation. All three services are pinned to the node labeled `litellm=true`; PostgreSQL and Redis data are stored locally at `/var/lib/litellm/postgres` and `/var/lib/litellm/redis`. The gateway is published on Swarm port `4000` and reverse proxies on `homelab-proxy` can reach it at `litellm:4000`.

Before enabling LiteLLM, configure `LITELLM_MASTER_KEY`, `LITELLM_SALT_KEY`, `POSTGRES_PASSWORD`, `DATABASE_URL`, and `REDIS_PASSWORD` in Portainer. Generate long random values and prefix the two LiteLLM keys with `sk-`. Set `DATABASE_URL` to `postgresql://litellm:<URL-encoded POSTGRES_PASSWORD>@db:5432/litellm`; URL encoding is required when the password contains reserved characters. Preserve `LITELLM_SALT_KEY`: changing it makes provider credentials already stored in the database unreadable. The stack is inactive by default; run `ansible-playbook docker-swarm-setup.yml` first to create the local data directories and placement label.

LiteLLM is started with `LITELLM_ENABLE_MCP_STDIO=true`, allowing MCP definitions stored through the Admin UI to launch subprocesses inside the LiteLLM container. Treat stdio MCP definitions as executable code: use pinned packages, restrict who can administer MCP servers, and give each server narrowly scoped credentials. Before registering a server, verify that its configured command exists in the pinned LiteLLM image.

The router settings in `docker/litellm-config.yaml` are tuned for mixed-provider fallback chains. `drop_params` and `modify_params` let LiteLLM strip unsupported request parameters or adjust provider-incompatible reasoning parameters instead of failing the whole request. The router retries ordinary failures twice; rate-limit errors (including quota 429s) are not retried, and one rate-limit failure cools the deployment down for 60 seconds so the configured fallback chain can proceed. These settings cannot restore a provider quota; the router can only skip that deployment after it fails. Router and model settings saved through the Admin UI or API are persisted in PostgreSQL and override matching YAML values; inspect `/router/settings` and its `source` fields when live behavior differs from this file. DeepSeek thinking mode requires clients to replay `reasoning_content` across tool-enabled turns, which VS Code Chat does not reliably do, so a DeepSeek deployment used by `smart-router` must have thinking disabled or be excluded from those routes. Because Docker Swarm configs are immutable, changing the file also requires bumping the config name in `docker/litellm-stack.yml` and its `source`, currently `litellm_config_v3`.


Nginx Proxy Manager, LiteLLM, Vault, and Uptime Kuma also join the external `homelab-proxy` overlay network. Proxy hosts should use the Swarm service names `litellm:4000`, `vault:8200`, and `uptime-kuma:3001` as their upstreams instead of routing back through a node's published ports. The Swarm Ansible playbook creates this network before Portainer deploys the stacks.

Nginx Proxy Manager itself currently runs as a restart-managed container on the first manager rather than as a Swarm task. Docker Engine 29.7.2 can leave orphaned `DOCKER-INGRESS` DNAT rules that black-hole its published ports. Run `ansible-playbook nginx-reverse-proxy-standalone.yml` after the Swarm setup; the playbook creates NPM on the local bridge first and attaches `homelab-proxy` afterward. Its Portainer stack intentionally has zero replicas and no published ports to prevent a competing ingress service.

The Ansible storage playbook mounts the NFS export `nas.local.andrecfaria.com:/volume1/docker-swarm` at `/mnt/docker-swarm` on Docker hosts. Any bind-mounted path used by a movable Swarm service must exist consistently on every eligible node.

### Dynamic DNS for the public portal

`games.andrecfaria.com` points at the home WAN address, which can change. The `cloudflare-ddns` stack (`docker/cloudflare-ddns-stack.yml`) keeps the Cloudflare `A` record aligned with the current public IPv4 address. It checks every five minutes, manages only `games.andrecfaria.com`, and preserves the existing record's proxy status and TTL. IPv6 is disabled because the Swarm service does not use host networking, and `no-new-privileges` is intentionally omitted because that option has known failures under Proxmox/QEMU virtualization.

The Cloudflare API token is stored as the Portainer-managed Docker secret `cloudflare_api_token_v3`. Terraform creates the secret through Portainer and the stack references it as an external secret. The token is read from 1Password at apply time and passed through a write-only argument, so it is not persisted in Terraform state.

Create `terraform/portainer/.env` with a 1Password reference instead of the token. The file is ignored by Git:

```text
TF_VAR_cloudflare_api_token=op://Cloudflare/<item>/<field>
```

Then run Terraform through the 1Password CLI so the reference is resolved in memory:

```bash
cd terraform/portainer
op run --env-file=.env -- terraform plan
op run --env-file=.env -- terraform apply
```

The token needs **Zone → DNS → Edit** and **Zone → Zone → Read** for the `andrecfaria.com` zone. Docker secrets are immutable, so Terraform replaces the secret when `cloudflare_api_token_version` changes; increment that value in `terraform.auto.tfvars` or with `-var` to rotate the token.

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

`hello-world` overrides the polling interval to `72h`. Uptime Kuma, Pulse, Vault, Nginx Proxy Manager, Game Collection, and Cloudflare DDNS override the default status and are active.

Stack environment values are intentionally managed in Portainer rather than Terraform:

```hcl
lifecycle {
  ignore_changes = [env]
}
```

This prevents routine Terraform updates from removing Portainer-managed values such as `AWS_REGION` and `VAULT_AWSKMS_SEAL_KEY_ID`. Terraform state can still contain values returned by the Portainer API, so the state must be treated as sensitive.

Vault also expects the following external Docker secrets to exist before its stack is deployed:

- `vault_aws_access_key_id`
- `vault_aws_secret_access_key`

Both existing secrets are imported as `portainer_docker_secret` resources and protected with `prevent_destroy`. Docker does not return secret payloads after creation, so Terraform manages their names and metadata but does not contain the existing AWS credential values. Preserve the Terraform state; recreating or rotating either secret requires supplying a new value deliberately.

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

The Ubuntu build expects Vault connectivity for its Proxmox API credentials. The Windows build expects the Proxmox API variables in addition to the values shown in the shared example, and also requires the ignored unattended template, VirtIO drivers, and guest-tools executable under `build_files/`.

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
```

`docker-setup.yml` installs Docker Engine on Ubuntu. The Swarm playbook initializes the first manager, joins remaining managers and workers, and keeps Docker's data root local at `/var/lib/docker`. The NFS playbook provides shared application storage under `/mnt/docker-swarm`.

The CA playbook requires `ansible/files/local.andrecfaria.com-ca-chain.pem`, which is intentionally not committed. `docker-swarm-share-mount.yml` uses `ansible.posix.mount`; install the `ansible.posix` collection if it is not already available in the Ansible environment.

### 3. Bootstrap Portainer

Run this once from a Swarm manager after creating the Portainer data and certificate directories:

```bash
export DOCKER_SWARM_STORAGE=/mnt/docker-swarm/volumes
docker stack deploy --compose-file docker/portainer-stack.yml portainer
```

Portainer connects to the global agent service at `tasks.agent:9001`. Agent certificate verification is disabled in the current bootstrap stack and Terraform environment configuration. The UI is exposed over `9443`, with `9000` also published by the current stack definition.

### 4. Manage Portainer with Terraform

The Portainer configuration requires Terraform `>= 1.11.0` and provider `portainer/portainer` `1.34.3`.

Create `terraform/portainer/terraform.auto.tfvars` locally:

```hcl
portainer_address = "https://portainer.example.internal:9443"
portainer_api_key = "ptr_..."
repo_url          = "https://github.com/example/homelab"
```

Then run:

```bash
cd terraform/portainer
terraform init
terraform plan
terraform apply
```

The twelve Git-backed stacks are represented by one `for_each` resource. Shared defaults and the per-stack inventory are centralized in `variables.tf`.

Do not run `apply` against an existing Portainer installation with an empty state. Restore the secured Terraform state or import the existing environment and stacks first. Portainer stack import IDs use:

```text
<endpoint_id>-<stack_id>-<deployment_type>-<method>
```

For example, the Vault stack in the current environment uses `1-6-swarm-repository`.

### 5. Configure Vault with Terraform

The Vault configuration provides:

- Google OIDC authentication and a `google-admin` role.
- An `admin` policy loaded from `terraform/vault/policies/admin-policy.hcl`.
- A KV version 2 secrets engine mounted at `kv`.
- A PKI mount named from the configured root domain and a server-certificate role.

Create `terraform/vault/terraform.auto.tfvars` from its example, then run the normal Terraform workflow from `terraform/vault`.

The Vault container uses AWS KMS auto-unseal and file-backed storage. Its current listener is plain HTTP on port `8200` because `tls_disable = "true"`; HTTPS is expected to be terminated by the reverse proxy.

## Proxmox Terraform status

`terraform/proxmox` configures the Proxmox and Vault providers and defines common VM settings. Proxmox API credentials are read ephemerally from Vault so they are not persisted in Terraform state. No Proxmox VM resources are currently declared, so this directory does not create infrastructure yet.

There is a current mount-name mismatch to resolve before using this configuration: the Vault Terraform module creates KV v2 at `kv`, while the Proxmox Terraform and Ubuntu Packer definitions read Proxmox credentials from `kvv2`.

## Secrets and local files

The repository intentionally ignores:

- Terraform state, `.terraform/`, and `*.auto.tfvars`.
- Ansible inventory and configuration.
- Packer variable files, caches, unattended templates, drivers, and executables.
- Docker `.env` files.
- Certificates.

Never commit API keys, Vault tokens, passwords, Docker secret contents, certificates, or Terraform state. The Cloudflare DDNS token stays in 1Password and is referenced from the ignored `terraform/portainer/.env`; Terraform receives it as an ephemeral value and does not store it in state. For shared use, store Terraform state in an encrypted remote backend with locking and tightly controlled access.
