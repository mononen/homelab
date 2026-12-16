resource "talos_image_factory_schematic" "base" {
  schematic = yamlencode({
    customization = {
      systemExtensions = {
        officialExtensions = ["siderolabs/qemu-guest-agent"]
      }
    }
  })
}

resource "talos_image_factory_schematic" "gpu" {
  schematic = yamlencode({
    customization = {
      systemExtensions = {
        officialExtensions = [
          "siderolabs/qemu-guest-agent",
          "siderolabs/nonfree-kmod-nvidia-production",
          "siderolabs/nvidia-container-toolkit-production",
        ]
      }
    }
  })
}

data "talos_image_factory_urls" "base" {
  talos_version = local.talos_version
  schematic_id  = talos_image_factory_schematic.base.id
  platform      = "nocloud"
  architecture  = "amd64"
}

data "talos_image_factory_urls" "gpu" {
  talos_version = local.talos_version
  schematic_id  = talos_image_factory_schematic.gpu.id
  platform      = "nocloud"
  architecture  = "amd64"
}

# Uncompressed qcow2: bpg forbids import_from on files downloaded with decompression_algorithm.
# Used only at VM creation; vms.tf ignores later changes of import_from.
resource "proxmox_download_file" "talos" {
  for_each = local.image_downloads

  content_type = "import"
  datastore_id = "local"
  node_name    = each.value.node
  url          = "https://factory.talos.dev/image/${local.schematic_ids[each.value.schematic]}/${local.talos_version}/nocloud-amd64.qcow2"
  file_name    = "talos-${local.talos_version}-${substr(local.schematic_ids[each.value.schematic], 0, 8)}-nocloud-amd64.qcow2"
  overwrite    = false
}
