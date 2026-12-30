# homelab

Talos Linux Kubernetes cluster on Proxmox VE (apollo, ares) + Ceph, managed with OpenTofu and Flux.

- 6 Talos VMs: `k8s-cp-0..2` (10.33.0.110–112, VMs 110–112) and `k8s-wk-0..2` (10.33.0.113–115, VMs 113–115).
  API VIP `https://10.33.0.11:6443`. NIC eth0 = VLAN 33 (default route, API VIP, LB IPs), eth1 = k8s fabric
  10.15.33.110–115/24 (kubelet node IPs, Ceph, RGW VIP `10.10.32.3:7480`; see Network). `k8s-wk-2` carries the
  Quadro RTX 4000 (`nvidia.com/gpu=RTX4000`, time-sliced).
- Pod CIDR 10.44.0.0/16, service CIDR 10.45.0.0/16. Cilium (kube-proxy replacement, L2 LB pool 10.33.0.200–220).
- Fixed LB IPs: k8s-gateway `.200` (LAN DNS for `adoah.dev`), traefik-internal `.201`, valheim `.204`,
  buildkitd `.205`, ATM10 Minecraft `.207`. Public apps go through the Cloudflare tunnel (ingress class `external`); there are no WAN
  port forwards for 80/443.

## Network

| Network                                | Where                                                                                       | Use                                                                                           |
| -------------------------------------- | ------------------------------------------------------------------------------------------- | --------------------------------------------------------------------------------------------- |
| VLAN 20 `10.16.0.0/16`, `10.17.0.0/16` | host `management` (OVS `vmbr0`)                                                             | PVE API/SSH, host default route via the UniFi gateway                                         |
| VLAN 33 `10.33.0.0/16`                 | VM net0/eth0 (OVS `vmbr0`)                                                                  | node default route `10.33.0.1`, API VIP `10.33.0.11`, Cilium L2 LB IPs, etcd                  |
| VLAN 10 `10.10.0.0/16`                 | host `ceph` (OVS `vmbr0`, `10.10.32.1` ares, `10.10.32.2` apollo, `/16`)                    | Ceph public network (mons, OSDs, RGW) for the LAN                                             |
| `10.15.0.0/24`                         | host `bond0` = 40G link `enp132s0`, MTU 9000                                                | Ceph cluster network; host↔host Ceph public traffic (`10.10.32.x/32 via 10.15.0.x dev bond0`) |
| k8s fabric `10.15.33.0/24`             | host `vmbr1` (Linux bridge on `bond0.1533`, MTU 9000; ares `.1`, apollo `.2`), VM net1/eth1 | kubelet node IPs (Cilium native pod routes), Ceph and RGW for the cluster                     |

- The fabric has no switch and no router: same-host traffic stays in `vmbr1`, cross-host traffic uses the 40G
  link. Nodes route `10.10.32.1/32 via 10.15.33.1`, `10.10.32.2/32 via 10.15.33.2` and
  `10.10.32.3/32 via 10.15.33.3` (`infrastructure/talos/patches/common.yaml.tftpl`), so every Ceph mon/OSD/RGW connection goes to the
  host that owns the address.
- RGW runs on both hosts (`radosgw.ares`, `radosgw.apollo`). keepalived (`/etc/keepalived/keepalived.conf`,
  VRID 132, unicast on `ceph`, ares preferred) moves the VIPs `10.10.32.3/16` (dev `ceph`) and `10.15.33.3/24`
  (dev `vmbr1`) to a host whose radosgw answers. Both radosgw bind their own address and `10.10.32.3:7480`
  (`ip_nonlocal_bind`, `/etc/sysctl.d/90-k8s-fabric.conf`). Use `http://10.10.32.3:7480` for every S3 client.
- The 40G link is a single point of failure for the Ceph cluster network and the fabric. With the link down,
  `ignore_routes_with_linkdown` drops the host↔host `/32` routes and host Ceph public traffic falls back to VLAN 10.
- Host config is not in this repository: `/etc/network/interfaces`, `/etc/pve/ceph.conf`, `/etc/pve/firewall/cluster.fw`
  (fabric source `10.15.33.0/24` for Ceph/RGW ports and the PVE API on 8006, VRRP between `10.10.32.1`/`.2`) and
  keepalived on both hosts. Exception: the host Alloy config (`infrastructure/hosts/alloy`, `task hosts:alloy`).

## Layout

| Path                                     | Content                                                                                                                                                                            |
| ---------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `infrastructure/tofu/proxmox`            | Talos VMs (`vms.tf`), Image Factory schematics/images, Talos machine config + bootstrap (`talos.tf`), node map `var.nodes` (`variables.tf`). State in RGW bucket `opentofu-state`. |
| `infrastructure/tofu/cloudflare`         | Zones' static records, Cloudflare tunnel + its ingress, Access.                                                                                                                    |
| `infrastructure/talos/patches`           | Talos config patches: `common.yaml.tftpl` (addressing by MAC, VIP, both NICs), `controlplane.yaml`, `firewall.yaml`, `gpu.yaml`.                                                   |
| `infrastructure/rgw`                     | RGW user keys (`<user>.sops.env`: volsync, opentofu, stackgres-backups, talos-backup, harbor).                                                                                     |
| `infrastructure/hosts/alloy`             | Grafana Alloy config for both Proxmox hosts (node metrics to Mimir); `task hosts:alloy` pushes it.                                                                                 |
| `kubernetes/bootstrap/helmfile.yaml`     | Day-0 install of Cilium + flux-operator + FluxInstance.                                                                                                                            |
| `kubernetes/flux/cluster`                | Root Flux Kustomization `cluster-apps` → `kubernetes/apps`.                                                                                                                        |
| `kubernetes/apps/<namespace>/<app>`      | One app = `ks.yaml` (Flux Kustomization) + `app/` (HelmRelease, values, `*.sops.yaml`, VolSync). Listed in `kubernetes/apps/<namespace>/kustomization.yaml`.                       |
| `kubernetes/components/cluster-settings` | Non-secret (`cluster-settings.yaml`) and secret (`cluster-secrets.sops.yaml`) substitution variables.                                                                              |
| `scripts/pg-rotate-password.sh`          | New random password for a StackGres role, written straight into a sops Secret (never printed).                                                                                     |
| `.taskfiles/`                            | `task` targets: `tofu:*`, `talos:*`, `flux:*`, `cloudflare:*`, `hosts:*`.                                                                                                          |

Tool versions are pinned in `.tool-versions` (`asdf install`). `.envrc` exports `KUBECONFIG`
(`~/.kube/homelab-talos`), `TALOSCONFIG` (`~/.talos/config`) and `SOPS_AGE_KEY_FILE`
(`~/.config/sops/age/keys.txt`).

## Secrets

All secrets are sops/age encrypted (`.sops.yaml`): `*.sops.yaml` under `kubernetes/` (only `data`/`stringData`
encrypted) and `*.sops.env` under `infrastructure/` (whole file). Flux decrypts with the `sops-age` Secret.
Never commit a plaintext credential: `pre-commit run --all-files` runs `forbid-secrets` and `gitleaks`
(install the hook with `pre-commit install`). Read tofu credentials with
`sops exec-env infrastructure/tofu/<root>/secrets.sops.env '<cmd>'` (the `task tofu:*` targets do this).

## Bootstrap order (empty hosts → running cluster)

1. `task tofu:init ROOT=proxmox` and `task tofu:apply ROOT=proxmox` — downloads the Talos images, creates the
   VMs, applies the machine config, bootstraps etcd. `task talos:config` writes `~/.talos/config`; the
   kubeconfig is the `kubeconfig` output (`task tofu:output ROOT=proxmox -- -raw kubeconfig > ~/.kube/homelab-talos`).
   The apply task aborts if the plan deletes/replaces a VM or Talos resource (`ALLOW_DESTRUCTIVE=1` to bypass).
2. `task tofu:apply ROOT=cloudflare` — DNS records + tunnel; then `task cloudflare:tunnel-secret` if the tunnel
   was re-created.
3. `task flux:bootstrap` — `sops-age` + `flux-system` (deploy key `~/.ssh/homelab-flux-deploy`) Secrets, then
   `helmfile sync` of Cilium, flux-operator and the FluxInstance. Flux then reconciles `kubernetes/apps`.
4. Data: PVCs come back from VolSync (below); StackGres clusters restore from their RGW backups
   (bucket `stackgres-backups`).

`task flux:reconcile` forces a Git pull + reconcile of `cluster-apps`.

## Day-2

### Host and node metrics

All eight machines report node metrics as `job="node-exporter"`, `instance=<name>`: the Talos VMs through
kube-prometheus-stack, ares and apollo through Alloy on the host (`task hosts:alloy` after a config change).
`pve-exporter` (monitoring) reads the PVE API through the fabric VIP `10.15.33.3:8006` with the read-only
token `pve-exporter@pve!exporter` (role `PVEAuditor`) and feeds the "Proxmox via Prometheus" dashboard.

### Traces

Alloy accepts OTLP traces from the LAN at `https://traces.${SECRET_DOMAIN}/v1/traces` (OTLP/HTTP).
This endpoint has no authentication. In-cluster endpoints are `alloy.monitoring.svc.cluster.local:4317`
(gRPC) and `http://alloy.monitoring.svc.cluster.local:4318` (HTTP).

Loki accepts logs at `https://loki.${SECRET_DOMAIN}/loki/api/v1/push` and OTLP/HTTP logs at
`https://loki.${SECRET_DOMAIN}/otlp/v1/logs`. Both require the `X-Scope-OrgID: cluster` header.
These endpoints have no authentication. Mimir accepts Prometheus remote writes at
`https://metrics.${SECRET_DOMAIN}/api/v1/push` with HTTP basic authentication. Its credentials are in
the `monitoring/mimir-auth` Secret.

Tailscale clients can use `https://telemetry.${SECRET_DOMAIN}` for these ingestion paths and traces.
For a shared OTLP/HTTP endpoint, use `https://telemetry.${SECRET_DOMAIN}` as the base URL.
It routes `/v1/traces` to Alloy and `/v1/logs` to Loki. Traefik sets the Loki tenant header.
The `/otlp/v1/logs` path also routes to Loki for exporters configured with an `/otlp` base URL.
Public DNS resolves this hostname and `grafana.${SECRET_DOMAIN}` to the Tailscale bastion at
`100.104.39.50`. Grafana keeps its existing URL and OAuth callback.
Google OAuth does not synchronize Grafana roles. Administrators assign roles in Grafana.

These two names are on the bastion only (see [Access tiers](#access-tiers)): a client without Tailscale cannot use
them, also not on the LAN. LAN clients use the `traces`, `loki` and `metrics` hosts above. Trace and Loki ingestion
have no application authentication, so people the bastion is shared with can write to them.

Tempo retains traces for seven days in the `tempo` RGW bucket. A 20 GiB Ceph RBD volume holds the local
write-ahead log. The single Tempo instance is not highly available. RGW replication is not a backup.
Grafana has a Tempo data source for trace queries.

Pyroscope accepts profiles at `https://profiles.telemetry.${SECRET_DOMAIN}` without authentication.
Only profile ingestion paths are exposed, on the Tailscale bastion only. Grafana queries Pyroscope through its internal service.
Profiles use the `pyroscope` RGW bucket and a 20 GiB Ceph RBD volume. The single instance is not highly
available. RGW replication is not a backup.

### Talos upgrade (`talos:upgrade`)

1. Bump `talos_version` in `infrastructure/tofu/proxmox/variables.tf`; `task tofu:apply ROOT=proxmox` (adds the
   new images and updates the machine configs; no VM changes, no reboots).
2. Installer URL per node: `task tofu:output ROOT=proxmox` → `installer_urls` / `node_installer`
   (`base` vs. `gpu` schematic; `k8s-wk-2` needs the `gpu` one).
3. One node at a time, control planes first, waiting for etcd 3/3 and the node `Ready` in between:
   `task talos:upgrade NODE=10.33.0.110 IMAGE=factory.talos.dev/nocloud-installer/<schematic>:<version>`.

### Kubernetes upgrade (`talos:upgrade-k8s`)

Bump `kubernetes_version` in `infrastructure/tofu/proxmox/variables.tf`, then
`task talos:upgrade-k8s VERSION=1.37.x` (rolls all nodes), then `task tofu:plan ROOT=proxmox` → `No changes`.

### Restore a PVC from VolSync

Every RBD PVC that holds data has a `ReplicationSource` in its app dir (`app/replicationsource.yaml`, restic
repository `s3:http://10.10.32.3:7480/volsync/<ns>/<pvc>`, Secret `<pvc>-volsync-restic` in
`app/volsync-secret.sops.yaml`, every 6 h, 7 dailies). To restore:

1. `flux suspend hr <app> -n <ns>` and scale the app to 0.
2. Delete the PVC (or pick a new name) and apply a `ReplicationDestination` that writes into a fresh PVC:

   ```yaml
   apiVersion: volsync.backube/v1alpha1
   kind: ReplicationDestination
   metadata:
     name: <pvc>-restore
     namespace: <ns>
   spec:
     trigger:
       manual: restore-once
     restic:
       repository: <pvc>-volsync-restic
       destinationPVC: <pvc> # pre-created, ceph-rbd, same size
       copyMethod: Direct
       storageClassName: ceph-rbd
       cacheStorageClassName: ceph-rbd-volsync
       accessModes: ["ReadWriteOnce"]
       # restoreAsOf: "2026-10-30T20:00:00Z"
   ```

3. Wait for `.status.lastManualSync == restore-once`, delete the ReplicationDestination, `flux resume hr`.

Restic directly: `sops exec-env infrastructure/rgw/volsync.sops.env 'restic -r s3:http://10.10.32.3:7480/volsync/<ns>/<pvc> snapshots'`
(`RESTIC_PASSWORD` is in the same file). New PVCs: copy an existing `replicationsource.yaml` +
`volsync-secret.sops.yaml` pair and change the PVC name / repository path. CephFS volumes are not backed up
by VolSync.

etcd snapshots: CronJob `kube-system/talos-backup` (daily 02:00) uploads age-encrypted snapshots to bucket
`talos-etcd`.

### Add or remove a node

Nodes are keys of `var.nodes` in `infrastructure/tofu/proxmox/variables.tf`; adding/removing a key never
re-plans another VM.

- Add: new key with unique `vmid`, `ip` (10.33.0.x), `storage_ip` (10.15.33.x), `mac_net0`/`mac_net1`
  (`BC:24:11:00:01:xx` / `BC:24:11:00:02:xx`), `node` (apollo/ares), `datastore`, `role`;
  `task tofu:apply ROOT=proxmox`. Check the host's free RAM first (ares is the tight one).
- Move to the other host: change `node` → live migration (`migrate = true`). Place VMs only via `var.nodes`;
  moves in the PVE UI show as drift and get migrated back.
- Remove: `kubectl drain`, `talosctl -n <ip> reset --graceful`, then in a dedicated commit set
  `prevent_destroy = false` in `vms.tf`/`talos.tf` (it is not per key) and remove the key, apply with
  `ALLOW_DESTRUCTIVE=1`, restore `prevent_destroy = true`. Control planes: keep 3 etcd members.
- `reboot_after_update = false`: changes that need a power cycle (e.g. GPU passthrough `gpu_attached`) need
  `talosctl -n <ip> shutdown` first, then `task tofu:apply ROOT=proxmox`.

### Database passwords

`scripts/pg-rotate-password.sh <sgcluster> <role> kubernetes/apps/<ns>/<app>/app/secret-db.sops.yaml <secret> <key>`
(SGClusters: `storage/ops`, `production/prd-db-cluster`, `media/media-db-cluster`, `omniview-db/omniview-db`). Apps read the password
from Secret `<app>-db`, key `password`; reloader restarts them. Exception: reloader does not restart the
Omniview APIs. After a rotation, reconcile the Secret and restart them by hand.

## Apps and DNS

- Ingress controller: Traefik (chart 42.x, `kubernetes/apps/network/traefik-{internal,external,bastion}`; ingress-nginx
  was retired upstream and replaced 2026-10-31). Each class is one access tier, see
  [Access tiers](#access-tiers). Class `internal` (traefik-internal, LB 10.33.0.201, HTTP→HTTPS
  redirect) for LAN/tailnet apps, `external` (traefik-external, ClusterIP, tunnel origin
  `https://traefik-external.network.svc.cluster.local:443`) for apps published through the Cloudflare tunnel
  (external-dns owner `homelab-talos`, TXT prefix `k8s.`), `bastion` (traefik-bastion, ClusterIP behind the Tailscale
  device `bastion`) for apps shared with friends (external-dns owner `homelab-talos-bastion`, TXT prefix
  `k8s-bastion.`). Per-ingress behaviour comes from Traefik Middlewares
  via `traefik.ingress.kubernetes.io/router.middlewares: <ns>-<name>@kubernetescrd` (no `nginx.ingress.*`
  annotations): forward-auth `security-oauth2-proxy@kubernetescrd` (oauth2-proxy/Pocket ID, `.adoah.dev` hosts),
  basic auth `monitoring-mimir-basic-auth@kubernetescrd`. No body-size limit and no read timeout on the
  entrypoints; backends on a port named `https`/443 are proxied over TLS without verification.
- `updates.omniview.dev` is a Cloudflare for SaaS hostname with custom origin `omniview-updates-origin.mononen.dev`,
  routed by its own `omniview-updates` tunnel (connectors: update-service chart, token:
  `task cloudflare:omniview-updates-tunnel-secret`) to an `external` ingress. The tunnel sends the whole host, and the
  chart's ingresses divide it: 11 exact paths go to the API for MCP clients (`/mcp`, `/.well-known/oauth-*`, `/llms.txt`,
  `/docs/mcp/tools`, `/skills/omniview-updates/SKILL.md`, `/v1/mcp/oauth/*`), and everything else goes to the CDN. The
  portal API and the approvals stay internal.
- `ingest.omniview.dev` (desktop telemetry, anonymous senders) has custom origin `omniview-ingest-origin.mononen.dev` and
  its own `omniview-ingest` tunnel (connectors: telemetry-ingest-transport-service chart, token:
  `task cloudflare:omniview-ingest-tunnel-secret`) straight to the Service `omniview-telemetry-ingest-transport-service-gateway`. Its metrics and
  logs go to the tenant `omniview` in Mimir and Loki, which has its own limits. Its reports go to the RGW bucket
  `omniview-ingest-reports` (owner user `omniview-reports`, keys: `infrastructure/rgw/omniview-reports.sops.env`).
- LAN DNS: Pi-hole (10.10.16.1) forwards `adoah.dev` to k8s-gateway 10.33.0.200, which answers every
  `internal` ingress host and forwards everything else to 1.1.1.1/1.0.0.1. Never point k8s-gateway at
  Pi-hole (loop).
- New app: `kubernetes/apps/<ns>/<app>/{ks.yaml,app/}`, same shape as `kubernetes/apps/security/pocket-id`;
  non-upstream charts use app-template (`oci://ghcr.io/bjw-s-labs/helm/app-template`); secrets only in
  `*.sops.yaml`; add `./<app>/ks.yaml` to the namespace `kustomization.yaml`. LB IPs via
  `lbipam.cilium.io/ips`. Charts that delete PVCs on uninstall/scale-down must have that turned off.
- ATM10: connect to `atm10.adoah.dev:25565` on the LAN with All the Mods 10 version 8.5. The server uses
  the 8.5 server pack, a fresh world on `games/atm10-claim`, and the standard six-hour VolSync backup schedule.
  LAN DNS resolves the LoadBalancer service; no public DNS record or WAN port forward is configured.
- Commit exact paths, `git pull --rebase origin main`, push, `task flux:reconcile`.

### Apps deployed by CI

GitHub Actions on the runner scale sets in `development` (`kubernetes/apps/development/github-runners`) build
with the shared buildkitd (mTLS client cert), push to `registry.adoah.dev` as `robot$ci` (Secret `harbor-ci`,
mounted as the runner's Docker config; no GitHub secrets needed) and deploy their own chart (`.ci/chart`) with
`helm upgrade --install` — the runner pods' ServiceAccount is the cluster credential.

Harbor stores image blobs in RGW bucket `harbor` (user `harbor`, key prefix `docker/registry/v2/`), not on a PVC,
so there is no VolSync backup of the images. RGW replication is not a backup. A weekly Harbor GC (Sunday 03:00 UTC,
untagged artifacts included) frees deleted layers. Tag retention on project `projects` (daily 02:00 UTC) keeps, per
repository: the newest `{master,main,ref-main,automix}-*` artifact, the newest artifact not tagged `buildcache`, every
`buildcache`, and anything pushed or pulled in the last 14 days; it deletes the rest. Both are set in the Harbor UI,
not in this repository. Deploy from a stream outside that pattern only if it is also the newest push.

| Org (runs-on)            | ServiceAccount                | Rights                                                                                       | Releases                                                                                                                                |
| ------------------------ | ----------------------------- | -------------------------------------------------------------------------------------------- | --------------------------------------------------------------------------------------------------------------------------------------- |
| mononendev (`homelab`)   | `development/github-runner`   | ClusterRole `github-runner-helm-deploy`, cluster-wide                                        | `production/photosort`, `media/aurral` (workflow `homelab.yml`)                                                                         |
| omniviewdev (`omniview`) | `development/omniview-runner` | Role `omniview-runner-deploy` in `omniview` (`kubernetes/apps/omniview/ci-deploy-rbac.yaml`) | `omniview/omniview-marketplace` (repository `omniviewdev/marketplace`, workflow `homelab.yml`)                                          |
| omniviewdev (`omniview`) | `development/omniview-runner` | Role `omniview-runner-deploy` in `omniview` (`kubernetes/apps/omniview/ci-deploy-rbac.yaml`) | `omniview/omniview-update-service` (repository `omniviewdev/update-service`, workflow `homelab.yml`)                                    |
| omniviewdev (`omniview`) | `development/omniview-runner` | Role `omniview-runner-deploy` in `omniview` (`kubernetes/apps/omniview/ci-deploy-rbac.yaml`) | `omniview/omniview-telemetry-ingest-transport-service` (repository `omniviewdev/telemetry-ingest-transport-service`, workflow `ci.yml`) |

Flux does not manage these releases; this repository keeps the Ingress `media/aurral-bastion` and what the CI
charts read: pull secret `harbor-pull` (`robot$k8s-pull`), app secrets (`<app>-db` etc.), static PV/PVC
(`media/aurral-config`) and VolSync (`production/photosort-data-claim`, `media/aurral-config`), under `kubernetes/apps/<ns>/<app>/app`. Never add a HelmRelease with the
same name: Flux and CI would overwrite each other. photo-gallery and monomotion-placeholder (user repos, were
Jenkins-deployed; Jenkins is gone) stay Flux-managed with pinned images.

### Access tiers

Each hostname belongs to one ingress class. An app that needs two tiers has one name in each.

| Tier    | Ingress class | Path                                                 | Names                                                                                                                                       |
| ------- | ------------- | ---------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------- |
| Public  | `external`    | Cloudflare tunnel                                    | `chat`, `speed`, `id`, `auth`, `gallery.monomotion.org`, `speed.mononen.dev`                                                                |
| Friends | `bastion`     | Tailscale device `bastion` (100.104.39.50)           | `stream` (Jellyfin), `requests` (Seerr), `photos` (Immich), `music` (Aurral), `grafana`, `telemetry`, `profiles.telemetry`, `update-portal` |
| Me only | `internal`    | LAN, or Tailscale through the Home-UDM subnet router | Everything else, for example `jellyfin`, `seerr`, `immich`                                                                                  |

- The device `bastion` is shared with people outside the tailnet. They reach only class `bastion`, because Tailscale
  does not pass subnet routes to them. Never point the Service `network/bastion` at `traefik-internal`, and do not
  recreate it: a new device gets a new IP and loses its shares.
- Every name of class `bastion` has a public A record to 100.104.39.50. A device without Tailscale cannot open these
  names, also not on the LAN. `external-dns-bastion` creates the records, except `grafana`, `telemetry`,
  `profiles.telemetry` and `update-portal`: OpenTofu owns those, and external-dns does not change records it does not own.
- `update-portal` is the exception to the one-class rule: the omniviewdev/update-service chart also puts it on
  `internal`.
- Omniview's own tunnels are outside these tiers.

### Public LAN records (`lan-public`)

Tailnet clients (UDM subnet router, routes 10.10/16 + 10.33/16) resolve through public DNS. Only the names
below may have a public, UNPROXIED Cloudflare record that points at a LAN IP (owner decisions 2026-10-31 and 2026-12-26);
other internal names (metrics, prometheus, loki, traces) get no public record and resolve on the
LAN only via k8s-gateway. Names of class `bastion` publicly resolve to the Tailscale bastion instead.

To publish one of these names, put it on an `internal` ingress (Traefik internal, status 10.33.0.201) with the
annotation `external-dns.home.arpa/lan-public: "true"`; `external-dns-internal` (owner
`homelab-talos-internal`, TXT prefix `k8s-int.`) creates an A record from the ingress status → 10.33.0.201.
LoadBalancer Services with the annotation publish their
LB IP (buildkit).

Allowed names (all `.adoah.dev`): `aurral`, `buildkit`, `copyparty`, `db`, `gallery`, `homebox`, `immich`,
`inventree`, `jellyfin`, `jenkins`, `librespeed`, `llm`, `nzb`, `nzbget`, `ombi`, `omniview-marketplace`,
`photosort`, `placeholder`, `prowlarr`, `qb`, `radarr`, `registry`, `seafile`, `seerr`, `sftp`, `slskd`, `sonarr`,
`studio.evently`, `tdarr`, `vw`. Adding a name to this list is an owner decision.
