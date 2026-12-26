# Packer Template to create an Ubuntu Server (Noble 24.04.x) on Proxmox

packer {
  required_plugins {
    proxmox = {
      version = "~> 1.2.3"
      source  = "github.com/hashicorp/proxmox"
    }
  }
}

# Variable Definitions
variable "proxmox_node" {
  type = string
}

variable "proxmox_url" {
  type    = string
  default = "https://proxmox-1.local.andrecfaria.com:8006/api2/json"
}

variable "ubuntu_iso_file" {
  type = string
}

variable "packer_http_bind_address" {
  type = string
}

variable "ssh_username" {
  type = string
}

variable "ssh_password" {
  type      = string
  sensitive = true
}

# VM Template Resource Definiation
source "proxmox-iso" "ubuntu-server-template" {

  # Proxmox Connection Settings
  proxmox_url              = var.proxmox_url
  username                 = vault("/kv/data/proxmox/terraform-api-token", "username")
  token                    = vault("/kv/data/proxmox/terraform-api-token", "credential")
  insecure_skip_tls_verify = false

  # VM General Settings
  node                 = "${var.proxmox_node}"
  vm_id                = "8000"
  vm_name              = "ubuntu-server-template"
  template_description = "Ubuntu Server 24.04 Image"
  qemu_agent           = true
  cores                = "2"
  memory               = "2048"
  scsi_controller      = "virtio-scsi-pci"

  boot_iso {
    type     = "scsi"
    iso_file = "${var.ubuntu_iso_file}"
    unmount  = true
  }

  disks {
    disk_size    = "20G"
    format       = "raw"
    storage_pool = "local-lvm"
    type         = "virtio"
  }

  network_adapters {
    model    = "virtio"
    bridge   = "vmbr0"
    firewall = "false"
  }

  # Cloud-Init Settings
  cloud_init              = true
  cloud_init_storage_pool = "local-lvm"

  # Packer Boot Commands
  boot_command = [
    "<esc><wait>",
    "e<wait>",
    "<down><down><down><end>",
    "<bs><bs><bs><bs><wait>",
    " autoinstall ip=dhcp ds=nocloud-net\\;s=http://{{ .HTTPIP }}:{{ .HTTPPort }}/ ---<wait>",
    "<f10><wait>"
  ]

  boot              = "c"
  boot_wait         = "10s"
  boot_key_interval = "150ms"
  communicator      = "ssh"

  # Packer Autoinstall Settings
  http_directory    = "./http"
  http_bind_address = "${var.packer_http_bind_address}"
  http_port_min     = 8802
  http_port_max     = 8802

  ssh_username = "${var.ssh_username}"

  # (Option 1) User Password
  # ssh_password        = "${var.ssh_password}"
  # (Option 2) Private SSH Key file
  ssh_private_key_file = "~/.ssh/id_rsa"

  # Timeout Settings
  ssh_timeout = "15m"
  ssh_pty     = false
}

# VM Template Build Definition
build {

  name    = "ubuntu-server-template"
  sources = ["source.proxmox-iso.ubuntu-server-template"]

  # Provisioning the VM Template for Cloud-Init Integration in Proxmox
  provisioner "shell" {
    inline = [
      "while [ ! -f /var/lib/cloud/instance/boot-finished ]; do echo 'Waiting for cloud-init...'; sleep 1; done",
      "sudo rm /etc/ssh/ssh_host_*",
      "sudo truncate -s 0 /etc/machine-id",
      "sudo apt -y autoremove --purge",
      "sudo apt -y clean",
      "sudo apt -y autoclean",
      "sudo cloud-init clean",
      "sudo rm -f /etc/cloud/cloud.cfg.d/subiquity-disable-cloudinit-networking.cfg",
      "sudo rm -f /etc/netplan/00-installer-config.yaml",
      "sudo sync"
    ]
  }

  provisioner "file" {
    source      = "./files/99-pve.cfg"
    destination = "/tmp/99-pve.cfg"
  }

  provisioner "shell" {
    inline = ["sudo cp /tmp/99-pve.cfg /etc/cloud/cloud.cfg.d/99-pve.cfg"]
  }
}
