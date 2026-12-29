variable "state_passphrase" {
  description = "Passphrase for OpenTofu state/plan encryption (TF_VAR_state_passphrase from secrets.sops.env)."
  type        = string
  sensitive   = true
}

# Pinned versions (Renovate customManagers match `talos_version = "v…"` / `kubernetes_version = "…"` in this file).
# Bumping them never touches a VM: see the day-2 notes in vms.tf / talos.tf.
locals {
  talos_version      = "v1.14.5"
  kubernetes_version = "1.37.2"
}

variable "cluster_name" {
  type    = string
  default = "homelab"
}

variable "cluster_endpoint" {
  type    = string
  default = "https://10.33.0.11:6443"
}

variable "vip" {
  description = "Talos layer-2 VIP shared by the control-plane nodes."
  type        = string
  default     = "10.33.0.11"
}

variable "pod_cidr" {
  type    = string
  default = "10.44.0.0/16"
}

variable "service_cidr" {
  type    = string
  default = "10.45.0.0/16"
}

variable "gateway" {
  type    = string
  default = "10.33.0.1"
}

variable "nameservers" {
  type    = list(string)
  default = ["10.10.16.1", "1.1.1.1"]
}

variable "nodes" {
  description = "Talos VMs keyed by hostname. Adding/removing a key never re-plans another VM."
  type = map(object({
    vmid       = number
    node       = string
    role       = string
    cores      = number
    memory     = number
    datastore  = string
    disk_size  = number
    ip         = string
    storage_ip = string # k8s fabric 10.15.33.0/24 (net1, vmbr1)
    mac_net0   = string
    mac_net1   = string
    gpu        = bool
    # gpu = image/schematic with NVIDIA extensions; gpu_attached = hostpci passthrough + gpu.yaml patch.
    # k8s-wk-2: attached 2026-10-31 (hom-sst0). Changing it needs `talosctl -n 10.33.0.115 shutdown` first, then
    # `task tofu:apply ROOT=proxmox` (VM starts again via started = true; gpu.yaml applies live, modules load).
    gpu_attached = optional(bool, false)
    # The x86-64-v* types hide pclmulqdq, which makes AES-GCM (TLS) slow. Haswell-noTSX has it.
    # Do not use "host": ares has newer microcode flags than apollo, so a VM could not live-migrate to apollo.
    # Changing it needs `talosctl -n <ip> shutdown` first, then `task tofu:apply ROOT=proxmox`.
    cpu_type = optional(string, "x86-64-v3")
  }))

  default = {
    "k8s-cp-0" = {
      vmid      = 110, node = "apollo", role = "controlplane", cores = 8, memory = 24576
      datastore = "ssd-rbd", disk_size = 64, ip = "10.33.0.110", storage_ip = "10.15.33.110"
      mac_net0  = "BC:24:11:00:01:10", mac_net1 = "BC:24:11:00:02:10", gpu = false
    }
    "k8s-cp-1" = {
      vmid      = 111, node = "ares", role = "controlplane", cores = 8, memory = 24576
      datastore = "ssd-rbd", disk_size = 64, ip = "10.33.0.111", storage_ip = "10.15.33.111"
      mac_net0  = "BC:24:11:00:01:11", mac_net1 = "BC:24:11:00:02:11", gpu = false
    }
    "k8s-cp-2" = {
      vmid      = 112, node = "apollo", role = "controlplane", cores = 8, memory = 24576
      datastore = "ssd-rbd", disk_size = 64, ip = "10.33.0.112", storage_ip = "10.15.33.112"
      mac_net0  = "BC:24:11:00:01:12", mac_net1 = "BC:24:11:00:02:12", gpu = false
    }
    "k8s-wk-0" = {
      vmid      = 113, node = "ares", role = "worker", cores = 16, memory = 49152
      datastore = "local-btrfs", disk_size = 64, ip = "10.33.0.113", storage_ip = "10.15.33.113"
      mac_net0  = "BC:24:11:00:01:13", mac_net1 = "BC:24:11:00:02:13", gpu = false, cpu_type = "Haswell-noTSX"
    }
    "k8s-wk-1" = {
      vmid      = 114, node = "ares", role = "worker", cores = 16, memory = 49152
      datastore = "local-btrfs", disk_size = 64, ip = "10.33.0.114", storage_ip = "10.15.33.114"
      mac_net0  = "BC:24:11:00:01:14", mac_net1 = "BC:24:11:00:02:14", gpu = false, cpu_type = "Haswell-noTSX"
    }
    "k8s-wk-2" = {
      vmid      = 115, node = "apollo", role = "worker", cores = 16, memory = 49152
      datastore = "local-btrfs-apollo", disk_size = 64, ip = "10.33.0.115", storage_ip = "10.15.33.115"
      mac_net0  = "BC:24:11:00:01:15", mac_net1 = "BC:24:11:00:02:15", gpu = true, gpu_attached = true
      cpu_type  = "Haswell-noTSX"
    }
    "k8s-wk-3" = {
      vmid      = 116, node = "apollo", role = "worker", cores = 16, memory = 49152
      datastore = "local-btrfs-apollo", disk_size = 64, ip = "10.33.0.116", storage_ip = "10.15.33.116"
      mac_net0  = "BC:24:11:00:01:16", mac_net1 = "BC:24:11:00:02:16", gpu = false, cpu_type = "Haswell-noTSX"
    }
  }

  validation {
    condition     = alltrue([for n in values(var.nodes) : contains(["controlplane", "worker"], n.role)])
    error_message = "role must be controlplane or worker."
  }

  validation {
    condition     = alltrue([for n in values(var.nodes) : n.gpu || !n.gpu_attached])
    error_message = "gpu_attached requires gpu = true (the node must boot the gpu schematic)."
  }
}
