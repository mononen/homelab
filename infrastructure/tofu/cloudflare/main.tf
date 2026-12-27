data "cloudflare_zone" "this" {
  for_each = var.zone_names

  filter = {
    name = each.key
    account = {
      id = var.account_id
    }
  }
}

locals {
  zone_ids     = { for name, z in data.cloudflare_zone.this : name => z.zone_id }
  tunnel_cname = "${cloudflare_zero_trust_tunnel_cloudflared.homelab.id}.cfargotunnel.com"
  zone_settings = {
    ssl              = "strict"
    min_tls_version  = "1.2"
    always_use_https = "on"
    # Rocket Loader rewrites <script> tags and drops CSP nonces: Pocket ID (SvelteKit) renders blank.
    rocket_loader = "off"
  }
  zone_setting_pairs = {
    for pair in setproduct(var.zone_names, keys(local.zone_settings)) :
    "${pair[0]}/${pair[1]}" => { zone = pair[0], setting = pair[1], value = local.zone_settings[pair[1]] }
    if !contains(var.unmanaged_zone_settings, "${pair[0]}/${pair[1]}")
  }
}

resource "random_bytes" "tunnel_secret" {
  length = 32
}

resource "cloudflare_zero_trust_tunnel_cloudflared" "homelab" {
  account_id    = var.account_id
  name          = "homelab"
  config_src    = "cloudflare"
  tunnel_secret = random_bytes.tunnel_secret.base64
}

resource "cloudflare_zero_trust_tunnel_cloudflared_config" "homelab" {
  account_id = var.account_id
  tunnel_id  = cloudflare_zero_trust_tunnel_cloudflared.homelab.id

  config = {
    ingress = concat(
      [for name in sort(tolist(var.zone_names)) : {
        hostname = "*.${name}"
        service  = var.tunnel_origin
        origin_request = {
          no_tls_verify = true
        }
      }],
      [{ service = "http_status:404" }],
    )
  }
}

# updates.omniview.dev runs through its own tunnel (cloudflared: omniviewdev/update-service chart), so that desktop
# updates and the other homelab traffic do not share connectors.
resource "random_bytes" "omniview_updates_tunnel_secret" {
  length = 32
}

resource "cloudflare_zero_trust_tunnel_cloudflared" "omniview_updates" {
  account_id    = var.account_id
  name          = "omniview-updates"
  config_src    = "cloudflare"
  tunnel_secret = random_bytes.omniview_updates_tunnel_secret.base64
}

resource "cloudflare_zero_trust_tunnel_cloudflared_config" "omniview_updates" {
  account_id = var.account_id
  tunnel_id  = cloudflare_zero_trust_tunnel_cloudflared.omniview_updates.id

  config = {
    ingress = [
      {
        hostname = "updates.omniview.dev"
        service  = var.tunnel_origin
        origin_request = {
          no_tls_verify = true
        }
      },
      { service = "http_status:404" },
    ]
  }
}

# ingest.omniview.dev (desktop telemetry) also has its own tunnel (cloudflared: omniviewdev/telemetry-ingest-transport-service chart). It goes
# straight to the gateway Service: the gateway's NetworkPolicy admits only this tunnel's connectors, not Traefik.
resource "random_bytes" "omniview_ingest_tunnel_secret" {
  length = 32
}

resource "cloudflare_zero_trust_tunnel_cloudflared" "omniview_ingest" {
  account_id    = var.account_id
  name          = "omniview-ingest"
  config_src    = "cloudflare"
  tunnel_secret = random_bytes.omniview_ingest_tunnel_secret.base64
}

resource "cloudflare_zero_trust_tunnel_cloudflared_config" "omniview_ingest" {
  account_id = var.account_id
  tunnel_id  = cloudflare_zero_trust_tunnel_cloudflared.omniview_ingest.id

  config = {
    ingress = [
      {
        hostname = "ingest.omniview.dev"
        service  = "http://omniview-telemetry-ingest-transport-service-gateway.omniview.svc.cluster.local:8080"
      },
      { service = "http_status:404" },
    ]
  }
}

resource "cloudflare_dns_record" "apex" {
  zone_id = local.zone_ids[var.apex_zone]
  name    = var.apex_zone
  type    = "CNAME"
  content = local.tunnel_cname
  proxied = true
  ttl     = 1
  comment = "Managed by OpenTofu (infrastructure/tofu/cloudflare)"
}

resource "cloudflare_dns_record" "www" {
  zone_id = local.zone_ids[var.apex_zone]
  name    = "www.${var.apex_zone}"
  type    = "CNAME"
  content = var.apex_zone
  proxied = true
  ttl     = 1
  comment = "Managed by OpenTofu (infrastructure/tofu/cloudflare)"
}

# LAN internal ingress (traefik-internal LB IP), unproxied: Tailscale clients resolve through public
# DNS and reach 10.33.0.0/16 via the Home-UDM subnet router (phase-6 §14, .plans/lan-public-names.txt).
resource "cloudflare_dns_record" "internal" {
  zone_id = local.zone_ids[var.apex_zone]
  name    = "internal.${var.apex_zone}"
  type    = "A"
  content = "10.33.0.201"
  proxied = false
  ttl     = 1
  comment = "Managed by OpenTofu (infrastructure/tofu/cloudflare)"
}

# Telemetry and Grafana resolve publicly to the Tailscale ingress proxy.
resource "cloudflare_dns_record" "telemetry" {
  zone_id = local.zone_ids[var.apex_zone]
  name    = "telemetry.${var.apex_zone}"
  type    = "A"
  content = "100.104.39.50"
  proxied = false
  ttl     = 1
  comment = "Managed by OpenTofu (infrastructure/tofu/cloudflare)"
}

resource "cloudflare_dns_record" "profiles_telemetry" {
  zone_id = local.zone_ids[var.apex_zone]
  name    = "profiles.telemetry.${var.apex_zone}"
  type    = "A"
  content = "100.104.39.50"
  proxied = false
  ttl     = 1
  comment = "Managed by OpenTofu (infrastructure/tofu/cloudflare)"
}

resource "cloudflare_dns_record" "grafana" {
  zone_id = local.zone_ids[var.apex_zone]
  name    = "grafana.${var.apex_zone}"
  type    = "A"
  content = "100.104.39.50"
  proxied = false
  ttl     = 1
  comment = "Managed by OpenTofu (infrastructure/tofu/cloudflare)"
}

resource "cloudflare_dns_record" "omniview_updates_origin" {
  zone_id = local.zone_ids["mononen.dev"]
  name    = "omniview-updates-origin.mononen.dev"
  type    = "CNAME"
  content = "${cloudflare_zero_trust_tunnel_cloudflared.omniview_updates.id}.cfargotunnel.com"
  proxied = true
  ttl     = 1
  comment = "Managed by OpenTofu (infrastructure/tofu/cloudflare)"
}

resource "cloudflare_dns_record" "omniview_ingest_origin" {
  zone_id = local.zone_ids["mononen.dev"]
  name    = "omniview-ingest-origin.mononen.dev"
  type    = "CNAME"
  content = "${cloudflare_zero_trust_tunnel_cloudflared.omniview_ingest.id}.cfargotunnel.com"
  proxied = true
  ttl     = 1
  comment = "Managed by OpenTofu (infrastructure/tofu/cloudflare)"
}

resource "cloudflare_dns_record" "update_portal" {
  zone_id = local.zone_ids[var.apex_zone]
  name    = "update-portal.${var.apex_zone}"
  type    = "A"
  content = "100.104.39.50"
  proxied = false
  ttl     = 1
  comment = "Managed by OpenTofu (infrastructure/tofu/cloudflare)"
}

# Cloudflare caches by file extension and .json is not on its list, so every desktop update check reached the homelab.
# The origin sends max-age=60. The channel index stays uncached: CI reads it right after a channel is created or a
# release is activated. A request with a query string also goes to the origin.
# The API token needs Zone > Cache Rules > Edit for mononen.dev.
resource "cloudflare_ruleset" "mononen_dev_cache" {
  zone_id = local.zone_ids["mononen.dev"]
  name    = "Cache settings"
  kind    = "zone"
  phase   = "http_request_cache_settings"

  rules = [{
    ref         = "omniview_update_feeds"
    description = "Cache the Omniview desktop update feeds"
    expression  = "(http.host eq \"updates.omniview.dev\" and starts_with(http.request.uri.path, \"/channels/\") and http.request.uri.path ne \"/channels/index.json\" and http.request.uri.query eq \"\")"
    action      = "set_cache_settings"
    action_parameters = {
      cache = true
      # The zone's Browser Cache TTL is 4 hours. Send the origin's max-age to clients.
      browser_ttl = { mode = "respect_origin" }
      edge_ttl = {
        mode = "bypass_by_default"
        # Do not keep errors: a first release must show at once, and the origin marks its 5xx answers cacheable too.
        status_code_ttl = [{
          status_code_range = { from = 400 }
          value             = -1
        }]
      }
    }
  }]
}

resource "cloudflare_zone_setting" "this" {
  for_each = local.zone_setting_pairs

  zone_id    = local.zone_ids[each.value.zone]
  setting_id = each.value.setting
  value      = each.value.value
}

data "cloudflare_zero_trust_tunnel_cloudflared_token" "homelab" {
  account_id = var.account_id
  tunnel_id  = cloudflare_zero_trust_tunnel_cloudflared.homelab.id
}

data "cloudflare_zero_trust_tunnel_cloudflared_token" "omniview_updates" {
  account_id = var.account_id
  tunnel_id  = cloudflare_zero_trust_tunnel_cloudflared.omniview_updates.id
}

data "cloudflare_zero_trust_tunnel_cloudflared_token" "omniview_ingest" {
  account_id = var.account_id
  tunnel_id  = cloudflare_zero_trust_tunnel_cloudflared.omniview_ingest.id
}

# apex and www already existed (CNAME -> ipv4.adoah.dev); adopt them instead of creating.
import {
  to = cloudflare_dns_record.apex
  id = "dae00e937a27942bd570b1f1982774fd/2a01a8941e014c179d1f90a57431a50b"
}

import {
  to = cloudflare_dns_record.www
  id = "dae00e937a27942bd570b1f1982774fd/3646ab7789e2c323d51f30c089eeb31b"
}
