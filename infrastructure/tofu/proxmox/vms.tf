# Talos VMs. Day-2 rules (plan 5a):
# - prevent_destroy: any plan that replaces/deletes a VM errors out. Removing a node = drain, `talosctl reset
#   --graceful`, set prevent_destroy = false in a dedicated commit, remove the key, apply.
# - migrate = true: changing var.nodes[*].node live-migrates instead of destroy+create. Place VMs via var.nodes,
#   not the PVE UI (UI moves show as drift and are migrated back).
# - reboot_after_update = false: tofu never reboots a node; changes needing a power cycle fail until the operator
#   shuts the node down with talosctl and re-applies.
# - ignore_changes on import_from/file_format/efi_disk/cloud-init datastore: talos_version bumps never touch a VM.
resource "proxmox_virtual_environment_vm" "talos" {
  for_each = var.nodes

  vm_id     = each.value.vmid
  name      = each.key
  node_name = each.value.node
  tags      = sort(["talos", each.value.role])

  machine       = "q35"
  bios          = "ovmf"
  scsi_hardware = "virtio-scsi-pci" # NOT virtio-scsi-single: Talos bootstrap hangs (talos#11173)
  boot_order    = ["scsi0"]

  on_boot             = true
  started             = true
  migrate             = true
  reboot_after_update = false
  stop_on_destroy     = false

  efi_disk {
    datastore_id      = each.value.datastore
    file_format       = "raw"
    type              = "4m"
    pre_enrolled_keys = false
  }

  cpu {
    cores   = each.value.cores
    sockets = 1
    type    = each.value.cpu_type
  }

  memory {
    dedicated = each.value.memory
    floating  = 0
  }

  disk {
    interface    = "scsi0"
    datastore_id = each.value.datastore
    size         = each.value.disk_size
    import_from  = proxmox_download_file.talos["${local.talos_version}-${local.node_schematic[each.key]}-${each.value.node}"].id
    file_format  = "raw"
    iothread     = true
    discard      = "on"
    ssd          = true
    cache        = "none"
  }

  # net0: VLAN 33 (node network, default route)
  network_device {
    bridge      = "vmbr0"
    vlan_id     = 33
    mac_address = each.value.mac_net0
  }

  # net1: k8s fabric (vmbr1 = untagged Linux bridge on bond0.1533, the 40G apollo<->ares link; no switch,
  # no router). Ceph mon/OSD/RGW addresses are routed through the host that owns them (common.yaml.tftpl).
  network_device {
    bridge      = "vmbr1"
    mac_address = each.value.mac_net1
  }

  agent {
    enabled = true
    timeout = "5m"
  }

  serial_device {}

  operating_system {
    type = "l26"
  }

  # Static addresses for the maintenance-mode boot; the machine config repeats them.
  initialization {
    datastore_id = each.value.datastore
    interface    = "ide2"

    ip_config {
      ipv4 {
        address = "${each.value.ip}/16"
        gateway = var.gateway
      }
    }

    ip_config {
      ipv4 {
        address = "${each.value.storage_ip}/24"
      }
    }

    dns {
      servers = var.nameservers
    }
  }

  dynamic "hostpci" {
    for_each = each.value.gpu_attached ? [1] : []
    content {
      device  = "hostpci0"
      mapping = proxmox_hardware_mapping_pci.rtx4000.name
      pcie    = true
      rombar  = true
    }
  }

  lifecycle {
    prevent_destroy = true
    ignore_changes = [
      disk[0].import_from,
      disk[0].file_format,
      efi_disk,
      initialization[0].datastore_id,
    ]
  }
}
