variable "state_passphrase" {
  description = "OpenTofu state encryption passphrase (TF_VAR_state_passphrase from secrets.sops.env)."
  type        = string
  sensitive   = true
}

variable "account_id" {
  description = "Cloudflare account id (TF_VAR_account_id from secrets.sops.env)."
  type        = string
}

variable "zone_names" {
  description = "Zones served through the homelab tunnel."
  type        = set(string)
  default     = ["adoah.dev", "mononen.dev", "monomotion.org"]
}

variable "apex_zone" {
  description = "Zone whose apex and www point at the tunnel."
  type        = string
  default     = "adoah.dev"
}

variable "tunnel_origin" {
  description = "In-cluster origin for every tunnel hostname."
  type        = string
  default     = "https://traefik-external.network.svc.cluster.local:443"
}

variable "unmanaged_zone_settings" {
  description = "zone/setting pairs left unmanaged. monomotion.org/ssl stays flexible: its external origin (74.208.175.219) has no valid certificate, strict would return 526."
  type        = set(string)
  default     = ["monomotion.org/ssl"]
}
