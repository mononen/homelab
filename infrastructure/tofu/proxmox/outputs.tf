output "talosconfig" {
  description = "talosctl client config (endpoints = control-plane IPs)."
  value       = data.talos_client_configuration.this.talos_config
  sensitive   = true
}

output "kubeconfig" {
  description = "Admin kubeconfig for the cluster (server = VIP endpoint)."
  value       = talos_cluster_kubeconfig.this.kubeconfig_raw
  sensitive   = true
}

output "schematic_ids" {
  value = local.schematic_ids
}

output "installer_urls" {
  description = "Installer image per schematic (use with `task talos:upgrade IMAGE=`)."
  value       = local.installer_urls
}

output "node_installer" {
  description = "Installer image per node."
  value       = { for k, s in local.node_schematic : k => local.installer_urls[s] }
}

output "node_ips" {
  value = { for k, n in var.nodes : k => { ip = n.ip, storage_ip = n.storage_ip, role = n.role } }
}

output "vip" {
  value = var.vip
}

output "talos_version" {
  value = local.talos_version
}

output "kubernetes_version" {
  value = local.kubernetes_version
}
