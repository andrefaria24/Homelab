variable "proxmox_node" {
  description = "Proxmox Node Name"
  type        = string
}

variable "vault_address" {
  description = "Vault address"
  type        = string
}

variable "proxmox_api_url" {
  description = "Proxmox VE API URL (not stored in Vault)"
  type        = string
  default     = "https://proxmox-1.local.andrecfaria.com:8006/api2/json"
}
# CI verification: LAN runner plan check (no-op comment).
