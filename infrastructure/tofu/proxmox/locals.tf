locals {
  controlplane_nodes = { for k, n in var.nodes : k => n if n.role == "controlplane" }

  # Image Factory schematic per node: "gpu" for passthrough nodes, otherwise "base".
  node_schematic = { for k, n in var.nodes : k => (n.gpu ? "gpu" : "base") }

  schematic_ids = {
    base = talos_image_factory_schematic.base.id
    gpu  = talos_image_factory_schematic.gpu.id
  }

  installer_urls = {
    base = data.talos_image_factory_urls.base.urls.installer
    gpu  = data.talos_image_factory_urls.gpu.urls.installer
  }

  # One disk image per (schematic, PVE node) actually in use. The key carries the Talos version so a
  # version bump adds new files instead of replacing the ones existing VMs were created from.
  image_downloads = {
    for pair in distinct([for k, n in var.nodes : { schematic = local.node_schematic[k], node = n.node }]) :
    "${local.talos_version}-${pair.schematic}-${pair.node}" => pair
  }
}
