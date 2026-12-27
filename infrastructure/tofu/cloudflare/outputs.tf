output "tunnel_id" {
  description = "Tunnel id; goes into cluster-settings CLOUDFLARE_TUNNEL_ID."
  value       = cloudflare_zero_trust_tunnel_cloudflared.homelab.id
}

output "tunnel_token" {
  description = "cloudflared run token; written to kubernetes/apps/network/cloudflared/app/secret.sops.yaml by task cloudflare:tunnel-secret."
  value       = data.cloudflare_zero_trust_tunnel_cloudflared_token.homelab.token
  sensitive   = true
}

output "omniview_updates_tunnel_token" {
  description = "cloudflared run token; written to kubernetes/apps/omniview/omniview-update-service/app/secret-tunnel.sops.yaml by task cloudflare:omniview-updates-tunnel-secret."
  value       = data.cloudflare_zero_trust_tunnel_cloudflared_token.omniview_updates.token
  sensitive   = true
}

output "omniview_ingest_tunnel_token" {
  description = "cloudflared run token; written to kubernetes/apps/omniview/omniview-telemetry-ingest-transport-service/app/secret-tunnel.sops.yaml by task cloudflare:omniview-ingest-tunnel-secret."
  value       = data.cloudflare_zero_trust_tunnel_cloudflared_token.omniview_ingest.token
  sensitive   = true
}

output "zone_ids" {
  description = "Zone ids resolved by name."
  value       = local.zone_ids
}
