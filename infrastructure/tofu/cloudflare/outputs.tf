output "tunnel_id" {
  description = "Tunnel id; goes into cluster-settings CLOUDFLARE_TUNNEL_ID."
  value       = cloudflare_zero_trust_tunnel_cloudflared.homelab.id
}

output "tunnel_token" {
  description = "cloudflared run token; written to kubernetes/apps/network/cloudflared/app/secret.sops.yaml by task cloudflare:tunnel-secret."
  value       = data.cloudflare_zero_trust_tunnel_cloudflared_token.homelab.token
  sensitive   = true
}

output "zone_ids" {
  description = "Zone ids resolved by name."
  value       = local.zone_ids
}
