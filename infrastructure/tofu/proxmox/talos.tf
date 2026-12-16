resource "talos_machine_secrets" "this" {
  talos_version = local.talos_version

  lifecycle {
    prevent_destroy = true
  }
}

data "talos_machine_configuration" "this" {
  for_each = toset(["controlplane", "worker"])

  cluster_name       = var.cluster_name
  cluster_endpoint   = var.cluster_endpoint
  machine_type       = each.key
  machine_secrets    = talos_machine_secrets.this.machine_secrets
  talos_version      = local.talos_version
  kubernetes_version = local.kubernetes_version
  docs               = false
  examples           = false
}

data "talos_client_configuration" "this" {
  cluster_name         = var.cluster_name
  client_configuration = talos_machine_secrets.this.client_configuration
  endpoints            = [for n in values(local.controlplane_nodes) : n.ip]
  nodes                = [for n in values(var.nodes) : n.ip]
}

locals {
  patches_dir = "${path.module}/../../talos/patches"
  # Order matters: controlplane.yaml first (it deletes the generated KubeNodeConfig, which common re-creates).
  node_patches = {
    for k, n in var.nodes : k => concat(
      n.role == "controlplane" ? [file("${local.patches_dir}/controlplane.yaml")] : [],
      [
        templatefile("${local.patches_dir}/common.yaml.tftpl", {
          installer    = local.installer_urls[local.node_schematic[k]]
          hostname     = k
          nameservers  = var.nameservers
          ip           = n.ip
          storage_ip   = n.storage_ip
          gateway      = var.gateway
          mac_net0     = n.mac_net0
          mac_net1     = n.mac_net1
          controlplane = n.role == "controlplane"
          vip          = var.vip
          pod_cidr     = var.pod_cidr
          service_cidr = var.service_cidr
        }),
        file("${local.patches_dir}/firewall.yaml"),
      ],
      n.gpu_attached ? [file("${local.patches_dir}/gpu.yaml")] : [],
    )
  }
}

# Never reboots: Talos 1.14 removed reboot detection, so the provider resolves 'staged_if_needing_reboot' to 'auto'
# (which may reboot). 'no_reboot' applies live; a change Talos cannot apply live fails the apply, and the operator
# re-applies it staged (`talosctl apply-config --mode staged`) before a planned reboot.
# No on_destroy block: destroying this resource never resets a node.
resource "talos_machine_configuration_apply" "this" {
  for_each = var.nodes

  client_configuration        = talos_machine_secrets.this.client_configuration
  machine_configuration_input = data.talos_machine_configuration.this[each.value.role].machine_configuration
  node                        = each.value.ip
  endpoint                    = each.value.ip
  config_patches              = local.node_patches[each.key]
  apply_mode                  = "no_reboot"

  depends_on = [proxmox_virtual_environment_vm.talos]
}

resource "talos_machine_bootstrap" "this" {
  client_configuration = talos_machine_secrets.this.client_configuration
  node                 = var.nodes["k8s-cp-0"].ip
  endpoint             = var.nodes["k8s-cp-0"].ip

  depends_on = [talos_machine_configuration_apply.this]

  lifecycle {
    prevent_destroy = true
  }
}

resource "talos_cluster_kubeconfig" "this" {
  client_configuration = talos_machine_secrets.this.client_configuration
  node                 = var.nodes["k8s-cp-0"].ip
  endpoint             = var.nodes["k8s-cp-0"].ip

  depends_on = [talos_machine_bootstrap.this]
}
