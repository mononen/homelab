terraform {
  required_version = ">= 1.13"

  required_providers {
    proxmox = {
      source  = "bpg/proxmox"
      version = "~> 0.119"
    }
    talos = {
      source  = "siderolabs/talos"
      version = "~> 0.12"
    }
  }

  # Ceph RGW (S3) on the Ceph VLAN. Credentials: AWS_ACCESS_KEY_ID / AWS_SECRET_ACCESS_KEY
  # of the RGW `opentofu` user, loaded from secrets.sops.env via `sops exec-env`.
  backend "s3" {
    bucket = "opentofu-state"
    key    = "proxmox/terraform.tfstate"
    region = "us-east-1"
    endpoints = {
      s3 = "http://10.10.32.1:7480"
    }
    use_path_style              = true
    use_lockfile                = true
    skip_credentials_validation = true
    skip_region_validation      = true
    skip_requesting_account_id  = true
    skip_metadata_api_check     = true
  }

  encryption {
    key_provider "pbkdf2" "state" {
      passphrase = var.state_passphrase
    }
    method "aes_gcm" "state" {
      keys = key_provider.pbkdf2.state
    }
    state {
      method   = method.aes_gcm.state
      enforced = true
    }
    plan {
      method   = method.aes_gcm.state
      enforced = true
    }
  }
}

# Endpoint, API token and TLS mode come from PROXMOX_VE_ENDPOINT, PROXMOX_VE_API_TOKEN,
# PROXMOX_VE_INSECURE (secrets.sops.env). No ssh block: every resource uses the API only.
provider "proxmox" {}

provider "talos" {}
