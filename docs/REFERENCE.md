# Reference

Day-to-day procedures are in the [operations guide](OPERATIONS.md). Use the [setup guide](../README.md#setup-one-time) for a first deployment and the [ADR index](adr/README.md) for the decisions behind this configuration.

**Table of Contents:**
- [Hardware Setup](#hardware-setup)
- [Makefile Commands](#makefile-commands)
- [Host Configuration](#host-configuration)
- [K3S Verification](#k3s-verification)
- [Node Maintenance](#node-maintenance)
- [Telemetry and phone-home](#telemetry-and-phone-home)
- [kubectl Access From Your Machine](#kubectl-access-from-your-machine)
- [GitOps (Argo CD)](#gitops-argo-cd)
- [Storage (Longhorn)](#storage-longhorn)
- [Monitoring (VictoriaMetrics, Grafana)](#monitoring-victoriametrics-grafana)
- [UniFi telemetry (UnPoller)](#unifi-telemetry-unpoller)
- [Logging (OpenSearch; VictoriaLogs scaled to zero)](#logging-opensearch)
- [DNS (Blocky)](#dns-blocky)
- [Search (SearXNG)](#search-searxng)
- [Redis Clusters (Blocky + SearXNG Caching)](#redis-clusters-blocky--searxng-caching)
- [Postgres (CloudNativePG)](#postgres-cloudnativepg)
- [Local registry (Zot)](#local-registry-zot)
- [Temporal](#temporal)
- [Home Dashboard (Homepage)](#home-dashboard-homepage)
- [Node Rebalancing (descheduler)](#node-rebalancing-descheduler)
- [Vulnerability Scanning (Trivy Operator)](#vulnerability-scanning-trivy-operator)
- [Open WebUI](#open-webui)
- [WhoDB](#whodb)
- [Bifrost](#bifrost)
- [MCP gateway (agent access)](#mcp-gateway-agent-access)
- [Flagsmith](#flagsmith)
- [Ladder](#ladder)
- [Snowflake (Tor)](#snowflake-tor)
- [Audio node and shairport-sync](#audio-node-and-shairport-sync)
- [Availability and node maintenance](#availability-and-node-maintenance)
- [Exposing UIs via Tailscale Operator](#exposing-uis-via-tailscale-operator)
- [Cluster Configuration](#cluster-configuration)
- [Troubleshooting](#troubleshooting)
- [References](#references)

## Hardware Setup

| Node | IP | Board | Role | Labels / notes |
|---|---|---|---|---|
| `rpi-5-1` | 192.168.1.30 | Pi 5 (8GB) | control plane | `pi5=true`, `storage=true` (256GiB for Longhorn) |
| `rpi-5-2` | 192.168.1.41 | Pi 5 (8GB) | control plane | `pi5=true` |
| `rpi-5-3` | 192.168.1.28 | Pi 5 (8GB) | control plane | `pi5=true` |
| `rpi-5-4` | 192.168.1.83 | Pi 5 (8GB) | worker | `pi5=true` |
| `rpi-5-5` | 192.168.1.95 | Pi 5 | worker | `pi5=true`, `storage=true` (256GiB for Longhorn) |
| `rpi-4b-1` | 192.168.1.13 | Pi 4B (4GB, 128GB USB 3 SATA SSD) | worker | |
| `rpi-4b-2` | 192.168.1.14 | Pi 4B (4GB, 128GB USB 3 SATA SSD) | worker | |
| `rpi-4b-3` | 192.168.1.18 | Pi 4B (4GB, 128GB USB 3 SATA SSD) | worker | |
| `rpi-3bplus-1` | 192.168.1.15 | Pi 3B+ (1GB, SD card) | audio node | `audio_output=true`, taint `dedicated=audio:NoSchedule` |

- **Control plane** (`[server]`): `rpi-5-1`, `rpi-5-2` and `rpi-5-3`, the etcd members. etcd is sensitive to disk fsync
  latency and the Pi 4B disks are too slow for it. Three is deliberate: a fourth member would tolerate no more failures.
- **Inventory** ([inventory.dist](../inventory.dist)) records decisions only: `[server]`, `[agent]` (all workers,
  including the audio node), `[audio]` and `[k3s_cluster]`. Board groups (`pi5` / `pi4` / `pi3`) and the `pi5=true`
  label come from each node's device tree at the start of a run (`roles/board_facts`), so `hosts: pi4` works in a play
  but `--limit pi4` does not.
- **Placement**: storage in [ADR 0003](adr/0003-longhorn-storage-on-two-pi5-nodes.md); the audio node in
  [Audio node and shairport-sync](#audio-node-and-shairport-sync). Size memory limits for the smallest node that can run
  the pod (the Pi 4Bs report ~3.9GiB).

## Project Structure

```
home-pi-infrastructure/
├── site.yml                      # PRIMARY: Unified infrastructure configuration
├── Makefile                      # Convenient commands (make deploy, make verify, etc.)
├── inventory.dist                # Ansible inventory: nodes, IPs and groups
├── requirements.yaml             # Ansible collections
├── ansible.cfg                   # Ansible configuration
├── apps/                         # Argo CD's half of this repo - see GitOps (Argo CD) below.
│   │                              # Ansible never reads this directory; Argo CD never reads
│   │                              # anything outside it. Same repo, two independent consumers.
│   │                              # One directory per app: application.yaml, values.yaml, and
│   │                              # (where needed) manifests/.
│   ├── longhorn, victoria-metrics, victoria-logs (scaled to zero), opensearch, argocd-metrics
│   ├── cloudnative-pg, proxysql-operator (ProxySQL, scaled to zero), zot, postgres, temporal
│   ├── redis-operator, redis-operator-metrics, redis
│   ├── blocky, searxng, homepage, whodb
│   ├── bifrost, open-webui, flagsmith
│   ├── shairport-sync, snowflake
│   ├── descheduler, trivy-operator
│   ├── gateway-api, agentgateway, toolhive, mcp (the MCP gateway, see MCP gateway below)
│   └── tailscale-operator
├── group_vars/                   # Group-based variables
│   ├── all/                      # All hosts (Vault secrets, cluster_secrets.yaml)
│   ├── k3s_cluster/              # Shared server+agent config (k3s version, cluster API facts)
│   └── pi3/ pi4/ pi5/            # board_model per hardware class
├── host_vars/                    # Per-node k8s_labels (and the audio node's taint)
├── roles/                        # Custom Ansible roles
│   ├── setup/                    # System optimization, packages, unattended-upgrades
│   ├── user_management/          # User & SSH key management
│   ├── helm/                     # Helm binary install (apt + official GPG key)
│   ├── k8s_labels/               # Applies node labels declared in host_vars (k8s_labels var)
│   ├── argocd/                   # Bootstraps Argo CD + the root Application (see GitOps section)
│   ├── k8s_secrets/              # Seeds every Secret/ConfigMap apps/ can't (see GitOps section)
│   ├── helm_drift_check/         # Post-install verification that Helm's manifest matches live state
│   ├── grafana_dashboards/       # Imports community Grafana dashboards
│   ├── longhorn_prereqs/         # Host prereqs (open-iscsi/nfs-common); skipped on the audio node
│   └── tailscale/                # Tailscale VPN client on each node
└── k3s-ansible/                  # k3s-ansible submodule
```


## Makefile Commands

Run `make help` for available targets or consult the [Makefile](../Makefile).

### Running Specific Components

Use tags to run just certain parts:

```bash
# Only system setup
ansible-playbook site.yml -i inventory.dist --ask-vault-pass --tags setup

# Only k3s
ansible-playbook site.yml -i inventory.dist --ask-vault-pass --tags k3s

# Only user management
ansible-playbook site.yml -i inventory.dist --ask-vault-pass --tags user_management
```

## Host Configuration

- Hardware and service trimming, overclocking, automatic package updates and boot settings:
  [setup role](../roles/setup/README.md).
- Users and SSH keys: [user_management role](../roles/user_management/README.md).

## K3S Verification

### Check Cluster Status

```bash
make verify
```

Or manually:

```bash
ssh ansible@rpi-5-1

# View all nodes
sudo kubectl get nodes

# View system pods
sudo kubectl get pods --all-namespaces

# Check cluster info
sudo kubectl cluster-info

# View node resource usage
sudo kubectl top nodes
```

### Quick Health Check

```bash
ssh ansible@rpi-5-1 "sudo kubectl get nodes && echo '---' && sudo kubectl get pods -A | grep -E 'coredns|metrics-server|local-path'"
```

All nodes should show `STATUS: Ready` and system pods should be `Running`.

### Test Workload Deployment

```bash
ssh ansible@rpi-5-1

# Deploy test pod
sudo kubectl run test-pod --image=nginx:latest --restart=Never

# View logs
sudo kubectl logs test-pod

# Clean up
sudo kubectl delete pod test-pod
```

## Node Maintenance

How to take a node out for patching or a reboot. There's no tooling for it: you do it by hand, **one node at a
time** (the cluster doesn't have the capacity for two out at once), from a **control-plane node**.

**Where to run `kubectl`**: SSH to a control-plane node - `rpi-5-1`, `rpi-5-2` or `rpi-5-3` - and use
`sudo kubectl`. Agent nodes (`rpi-4b-*`, `rpi-5-4`, `rpi-3bplus-1`) run no API server and have no kubeconfig, so `kubectl` there
fails with `connection refused` on `localhost:8080`. If you are maintaining a control-plane node, run the
commands from a *different* control-plane node.

**1. Check the cluster is healthy first** (from a control-plane node):
```bash
sudo kubectl get nodes                                # all Ready, none SchedulingDisabled
sudo kubectl -n longhorn get volumes.longhorn.io      # attached volumes: ROBUSTNESS healthy
sudo kubectl -n postgres get cluster postgres         # "Cluster in healthy state", 2 instances
sudo kubectl get pods -A | grep -v -E 'Running|Completed'   # nothing unexpected
```
Don't start if another node is already cordoned or a Longhorn volume is rebuilding (see step 5).

**2. Cordon, then drain the node**:
```bash
sudo kubectl cordon <node>          # no new pods land on it
sudo kubectl drain <node> --ignore-daemonsets --delete-emptydir-data
```
(`drain` cordons too, so the first line is optional - it just holds the node out of rotation before you start.)
What to expect: its pods are evicted and rescheduled elsewhere. The Postgres primary (if it's on this node)
fails over to the replica, and the old primary is recreated on another node. Single-replica apps are down while
they reschedule - see [Availability and node maintenance](#availability-and-node-maintenance) for the gaps.
The drain returns when the node is empty of everything except DaemonSet pods.

**3. Patch / reboot the node yourself**, e.g. `ssh ansible@<node> sudo reboot`. Packages are already updated
automatically (`unattended-upgrades`, one node at a time overnight, never rebooting), so a reboot is mostly
about picking up a new kernel: check `ls /var/run/reboot-required` on the node. While it's drained, also apply
the packages the automatic updates deliberately hold back (Longhorn's host dependencies):
`sudo apt install --only-upgrade open-iscsi nfs-common`.

**4. Bring it back**:
```bash
sudo kubectl get node <node>          # wait until Ready
sudo kubectl uncordon <node>
```

**5. Wait before doing the next node.** Longhorn rebuilds the replicas that were on a node while it was out, and
until that finishes a volume has a single healthy copy:
```bash
sudo kubectl -n longhorn get volumes.longhorn.io      # wait for every attached volume to be healthy again
sudo kubectl -n postgres get cluster postgres         # 2 instances, healthy
```

**Notes**
- **Control-plane nodes** (`rpi-5-1/2/3`) are the three etcd members. Never have two out at once or etcd loses
  quorum and the API goes away.
- **Storage nodes** (`rpi-5-1`, `rpi-5-5`) hold the Longhorn replica data. While one is out, every volume runs
  on a single replica; Longhorn itself refuses to drain a node that holds the *last* healthy copy of a volume.
- OpenSearch must run on a Pi 5 (`pi5=true`); with five Pi 5s there is always somewhere for it to go.
- **The audio node** (`rpi-3bplus-1`) is the only place shairport-sync can run, so draining it stops AirPlay until it
  is uncordoned. Nothing else is affected.

**If the drain hangs**
- It is almost always Longhorn or a PodDisruptionBudget. Look at what's still there:
  `sudo kubectl get pods -A -o wide --field-selector spec.nodeName=<node>`.
- Longhorn blocks (via its `instance-manager` PodDisruptionBudget) when the node holds a volume's last healthy
  replica. Wait for the volumes to be healthy (step 5) and the drain proceeds.
- A pod with no controller would need `--force` (none exist today).
- To abort: Ctrl-C, then `sudo kubectl uncordon <node>`.

**After the node is back, if something is off**
- **Temporal**: if `temporal-history` crash-loops with `failed to start ringpop`, restart all four services
  together: `sudo kubectl -n temporal rollout restart deploy/temporal-frontend deploy/temporal-matching
  deploy/temporal-worker deploy/temporal-history`.
- **OpenSearch** ([ADR 0009](adr/0009-opensearch-shared-log-and-search-store.md)): check `_cluster/health` is green
  between nodes.

## Telemetry and phone-home

Policy: [ADR 0006](adr/0006-telemetry-opt-out-and-egress-policies.md). Check every new service against this table.

| Service | What it sends by default | Opt-out (where it lives) |
|---|---|---|
| Tailscale: node `tailscaled`, operator, ingress proxies | client logs to Tailscale's log service; network flow logs ride the same pipeline if the tailnet has them on | `TS_NO_LOGS_NO_SUPPORT=true` in `/etc/default/tailscaled` (`roles/tailscale`), `operatorConfig.extraEnv` (`apps/tailscale-operator/values.yaml`), ProxyClass `tailscaleContainer.env` (`manifests/proxyclass.yaml`) |
| Grafana | usage statistics (stats.grafana.org), update checks, plugin update checks, news feed | `analytics.reporting_enabled`, `check_for_updates`, `check_for_plugin_updates`, `feedback_links_enabled`, `news.news_feed_enabled` all `false` (`apps/victoria-metrics/values.yaml`) |
| Traefik (k3s) | update check to update.traefik.io (anonymous usage is opt-in, off) | removed: `disable: [traefik]` in `group_vars/server/main.yaml` (it was unused) |
| Longhorn | upgrade checker to Longhorn's upgrade-responder (usage metrics only if enabled, they are not) | `defaultSettings.upgradeChecker: false` and `allowCollectingLonghornUsageMetrics: false` (`apps/longhorn/values.yaml`) |
| Trivy | after every run the client calls check.trivy.dev, sending a machine identifier (hash of hostname + MAC), the command and its flags; skipped only if both `SKIP_VERSION_CHECK` and `DISABLE_TELEMETRY` are set | server: `TRIVY_SKIP_VERSION_CHECK`, `TRIVY_DISABLE_TELEMETRY` via `trivy.valuesFromConfigMap` (`apps/trivy-operator/manifests/trivy-env-configmap.yaml`); scan Jobs (the operator cannot pass them env): `check.trivy.dev` is NXDOMAIN in CoreDNS (`apps/k3s-addons/manifests/coredns-telemetry-sinkhole.yaml`) |
| Temporal server | version service gets product, version, CPU arch, OS, DB type, cluster ID and connected SDKs | `TEMPORAL_VERSION_CHECK_DISABLED=true` (`apps/temporal/values.yaml`, `server.additionalEnv`) |
| WhoDB | update check; daily anonymous install heartbeat to PostHog (other analytics are consent-gated in the UI) | `WHODB_DISABLE_UPDATE_CHECK`, `WHODB_HEARTBEAT_DISABLED` (`apps/whodb/values.yaml`) |
| Open WebUI | update check (default on); telemetry/analytics libraries default off in the image | `ENABLE_VERSION_UPDATE_CHECK=false`, plus `ANONYMIZED_TELEMETRY`, `SCARF_NO_ANALYTICS`, `DO_NOT_TRACK` stated explicitly (`apps/open-webui/values.yaml`) |
| Homepage | update check (GitHub releases API) | `hideVersion` and `disableUpdateCheck: true` (`apps/homepage/values.yaml`) |
| ToolHive operator and the proxies it creates | update check and anonymous usage metrics | `TOOLHIVE_SKIP_UPDATE_CHECK=true`, `TOOLHIVE_USAGE_METRICS_ENABLED=false` (`apps/toolhive/values.yaml`, `operator.env`; passed on to every `MCPServer`) |

Checked and found to have nothing to opt out of: agentgateway and the MCP servers in `apps/mcp` (VictoriaMetrics, OpenSearch, Kubernetes, Temporal), Argo CD (Google Analytics is off unless a tracking ID is set; none is), Headlamp,
Bifrost (its "telemetry" plugin is the local Prometheus endpoint), Zot, CloudNativePG and PgBouncer, the Redis operator and caches,
the descheduler, Vector, VictoriaMetrics/VictoriaLogs/vlagent/vmalert, kube-state-metrics and node-exporter, Blocky and SearXNG
(which only make the requests they exist for), shairport-sync, and k3s's CoreDNS, metrics-server and local-path provisioner.
The disabled ProxySQL config has not been audited; check it before bringing it back. OpenSearch Dashboards 3.8 has no
telemetry or newsfeed settings at all (it rejects `telemetry.*` / `newsfeed.*` as unknown keys), so there is nothing to opt out of.

**DNS backstop.** `apps/k3s-addons/manifests/coredns-telemetry-sinkhole.yaml` makes four names that exist only for telemetry or update
checks answer NXDOMAIN to every pod: `check.trivy.dev`, `update.traefik.io`, `stats.grafana.org` and
`longhorn-upgrade-responder.rancher.io`. It is the only control for Trivy's scan Jobs (the operator cannot set their environment) and
a second line for the others. It does not cover the node's own DNS (nodes do not use CoreDNS) or a program that hardcodes its resolver.
If a new entry does not take effect, `kubectl -n kube-system rollout restart deploy/coredns` (one replica: a few seconds of DNS blip).

**Tailnet-level settings this repo cannot change.** Network flow logs (Premium/Enterprise plans) and other logging are switched on or
off in the Tailscale admin console, not by any device. A device that opts out of client logging stops uploading its logs; whether that
also removes it from flow logs is not documented clearly, so if flow logging is on, turn it off in the admin console (Logs).

**Applying changes to a running cluster.** Most of the above is picked up when Argo CD syncs. Two things are not:
```bash
# Longhorn only applies defaultSettings on first install; patch the live setting
kubectl -n longhorn patch settings.longhorn.io upgrade-checker --type merge -p '{"value":"false"}'
# tailscaled on each node: run the Ansible role, one node at a time, against the LAN addresses
# (restarting tailscaled drops the tailnet connection, which would cut a tailnet-addressed SSH session)
make deploy-tailscale   # one node at a time; --limit <node> via: ansible-playbook site.yml -i inventory.dist --ask-vault-pass --tags tailscale --limit <node>
```

**Verifying.** Grafana's effective settings: `kubectl -n monitoring exec <grafana-pod> -c grafana -- cat /etc/grafana/grafana.ini | grep -E 'reporting_enabled|check_for|news_feed'`
(`/api/admin/settings` does not work here: anonymous access is an org Admin, not a Grafana server admin, so it returns 403). A pod's environment: `kubectl -n <ns> exec <pod> -- env | grep -iE 'telemetry|update|no_logs'`. Tailscale:
`systemctl show tailscaled -p Environment` on a node, and `kubectl -n tailscale get deploy operator -o yaml | grep -A1 NO_LOGS`.
Egress that actually leaves a namespace can be confirmed from the Pi side with `ss -tnp` / the router's connection log.

## kubectl Access From Your Machine

The cluster's kubeconfig lives on the server nodes at `/etc/rancher/k3s/k3s.yaml`, owned by root, with the
API server address defaulted to `127.0.0.1`. To use `kubectl` (and `helm`) from your own machine:

```bash
# 1. Install kubectl (macOS)
brew install kubectl

# 2. Pull the kubeconfig off a server node (root-owned, so read it over SSH rather than scp)
ssh jdurbin@192.168.1.30 sudo cat /etc/rancher/k3s/k3s.yaml > ~/.kube/config_rpi

# 3. Point the server address at the real IP instead of 127.0.0.1
sed -i '' 's/127.0.0.1/192.168.1.30/' ~/.kube/config_rpi

# 4. Use it
export KUBECONFIG=~/.kube/config_rpi
kubectl get nodes
```

Add the `export KUBECONFIG=...` line to your `~/.zshrc` to make it permanent. This kubeconfig has full
cluster-admin access — fine for a single-user homelab, but keep it as private as any other admin credential.

**Optional client tools** (no in-cluster deployment needed, they just use the kubeconfig above):
- [k9s](https://k9scli.io/) — terminal UI: `brew install k9s`, then run `k9s`
- [Lens](https://k8slens.dev/) or [Headlamp](https://headlamp.dev/) — desktop GUI apps: `brew install --cask lens`

## GitOps (Argo CD)

What Ansible and Argo CD each own: [ADR 0001](adr/0001-ansible-bootstraps-argocd-owns-apps.md). Application ordering:
[ADR 0008](adr/0008-sync-waves-and-split-applications.md).

Argo CD's root Application watches `apps/*/application.yaml` in
`https://github.com/joshdurbin/home-pi-infrastructure.git` (public, so no credential). If the repo becomes private, add a
repository Secret in `argocd` labelled `argocd.argoproj.io/secret-type: repository`.

**Bootstrap Argo CD:**
```bash
ansible-playbook site.yml -i inventory.dist -t helm,argocd --ask-vault-pass
```
Then check in:
```bash
kubectl -n argocd get pods
kubectl -n argocd get applications
```
Every child Application (plus `root`) should show `Synced`/`Healthy` (see the GitOps section above for
why this repo stopped quoting an exact count here). Access the UI at
`https://argocd.<tailnet>.ts.net` once the Tailscale Operator Application has synced (see below), or via
`kubectl -n argocd port-forward svc/argocd-server 8080:443` in the meantime — it runs with
`server.insecure: true` (TLS is terminated by Tailscale, same as every other UI in this cluster), and
`dex`/`notifications` are disabled (no SSO, unused in a single-user homelab).

**Argo CD's own metrics**: `controller.metrics.enabled`/`server.metrics.enabled`/
`repoServer.metrics.enabled`/`applicationSet.metrics.enabled` (`roles/argocd/templates/values.j2` - Argo
CD's own install is Ansible-driven, not GitOps, so its chart values live here rather than in `apps/`)
each create a dedicated metrics Service, all four sharing the label `app.kubernetes.io/part-of: argocd`
and a port named `http-metrics` - confirmed via a real `helm template` render, not assumed. Scraped by
`apps/argocd-metrics/` (its own tiny Application, not another Ansible-templated resource) - it needs
victoria-metrics' `VMServiceScrape` CRD (wave 1), which doesn't exist yet at the point Ansible bootstraps
Argo CD on a fresh install, so it has to be GitOps-managed (Argo CD's own retry/backoff handles that race
gracefully; a one-shot Ansible task wouldn't). Dashboards: grafana.com IDs 19993 and 19974 (the maintained
"ArgoCD / Operational" and "/ Application" overviews).

**Secrets bridge**. Add namespace, object and key mappings to the [seed list](../group_vars/all/cluster_secrets.yaml). Run `make deploy-secrets` before the consuming Application's first sync. See the [Vault ownership decision](adr/0002-secrets-bridge-vault-to-cluster.md) and [commands for reading a Secret](../README.md#get-secrets-out-of-the-cluster).

## Storage (Longhorn)

Replica placement, redundancy and the network limit on PVC performance: [ADR 0003](adr/0003-longhorn-storage-on-two-pi5-nodes.md).

Backs every PVC that requests the `longhorn` StorageClass. Namespace: `longhorn`. Settings are in
`apps/longhorn/values.yaml`; Ansible only installs the host packages. Each storage node offers 256GiB; with 2 replicas,
plan on about half of the total requested size. There are no automatic backups or snapshots.

**Deploy/update the host prerequisites only** (for the actual chart config, edit
`apps/longhorn/values.yaml` and commit — Argo CD picks it up on its own):
```bash
ansible-playbook site.yml -i inventory.dist -t storage,longhorn --ask-vault-pass
```

**Access the Longhorn UI:**
```bash
export KUBECONFIG=~/.kube/config_rpi
kubectl -n longhorn port-forward svc/longhorn-frontend 8080:80
```
Then visit `http://localhost:8080`.

**Check volume/node health:**
```bash
kubectl -n longhorn get volumes
kubectl -n longhorn get nodes.longhorn.io
kubectl -n longhorn get pods
```

## Monitoring (VictoriaMetrics, Grafana)

Retention and topology: [ADR 0012](adr/0012-victoriametrics-metrics-store.md). Dashboards: [ADR 0014](adr/0014-grafana-metrics-dashboards.md).

Namespace: `monitoring`. The `victoria-metrics-k8s-stack` chart (`apps/victoria-metrics/`) bundles the operator,
the `VMCluster`, `vmagent`, `vmalert`, Alertmanager, kube-state-metrics, node-exporter and Grafana.

Grafana has anonymous Admin access (`disable_login_form: true`). The admin Secret still exists if you re-enable the
login form.

**Seed/update the Grafana admin credentials Secret** (for the actual chart config, edit
`apps/victoria-metrics/values.yaml` and commit):
```bash
ansible-playbook site.yml -i inventory.dist -t secrets --ask-vault-pass
```

### Accessing Grafana

```bash
export KUBECONFIG=~/.kube/config_rpi
kubectl -n monitoring port-forward svc/vmks-grafana 3000:80
```
Visit `http://localhost:3000` — no login required.

Provisioned datasources: **VictoriaMetrics** (Prometheus-compatible and native) and **Alertmanager**.

To import community dashboards: `make deploy-dashboards` ([role README](../roles/grafana_dashboards/README.md)).

### Accessing Metrics Directly (optional)

```bash
kubectl -n monitoring port-forward svc/vmselect-vmks-victoria-metrics-k8s-stack 8481:8481
```
VictoriaMetrics' own UI is at `http://localhost:8481/select/0/vmui/`; the raw PromQL-compatible API is at
`/select/0/prometheus/api/v1/query`. (Over Tailscale: `https://victoriametrics.<tailnet>.ts.net/select/0/vmui/`.)

## UniFi telemetry (UnPoller)

UniFi metrics from the UDM into VictoriaMetrics: see the [UnPoller README](../apps/unpoller/README.md).

## Logging (OpenSearch)

Store, shipper, topology and retention: [ADR 0009](adr/0009-opensearch-shared-log-and-search-store.md). Setup, users,
scaling, metrics and removal: [OpenSearch README](../apps/opensearch/README.md).

### Accessing OpenSearch Dashboards

Via Tailscale (see [Access URLs](#access-urls)):
`https://opensearch.<tailnet>.ts.net`. Or port-forward:
```bash
kubectl -n opensearch port-forward svc/opensearch-dashboards 5601:5601
```
Visit `http://localhost:5601` - unlike Grafana, this does need a login: the `opensearch_admin_password`
you set in Vault, username `admin`. Create an index pattern (`logs-*`) on first visit to start browsing.

### Querying OpenSearch directly (optional)

```bash
kubectl -n opensearch port-forward svc/opensearch 9200:9200
```
```bash
curl -k -u admin:<opensearch_admin_password> "https://localhost:9200/logs-*/_search?q=error"
```

## DNS (Blocky)

A single [Blocky](https://0xerr0r.github.io/blocky/) instance resolves DNS for the LAN, blocks ads and trackers, and
forwards upstream over DNS-over-TLS to Cloudflare. Namespace: `blocky`, in `apps/blocky/`. It needs nothing from
Ansible. DHCP is out of scope: point clients at it by hand or in the router.

- **Chart**: `bjw-s-labs/app-template` (the same generic "common" chart used for every non-vendor-chart app
  here) running the `ghcr.io/0xerr0r/blocky` image directly — one container, no sidecar.
- **Config**: `apps/blocky/manifests/configmap.yaml` (upstreams, OISD small blocklist), mounted read-only. Edit and
  commit to change it.
- **Cache backend**: Blocky's native `redis:` config (in `configmap.yaml`) points at `blocky-cache`'s
  Sentinel cluster for master discovery — see [Redis Clusters](#redis-clusters-blocky--searxng-caching)
  below. `required: false`, so a cache outage degrades to in-memory-only caching rather than blocking DNS
  resolution.
- **Metrics**: `/metrics` on port 4000, scraped by `manifests/vmservicescrape.yaml`.
- **Services**: `LoadBalancer` `blocky-dns` (53) and `blocky-http` (4000, metrics and DNS-over-HTTPS). Exposure:
  [ADR 0011](adr/0011-cluster-internal-by-default-tailnet-for-access.md).
- **Egress NetworkPolicy**: DNS-over-TLS to the Cloudflare IPs only, port 53 to CoreDNS, 443 open for blocklist CDNs.

**Point a client at it**: use any node IP on port 53.

## Search (SearXNG)

A [SearXNG](https://docs.searxng.org/) metasearch instance, namespace `searxng`, in `apps/searxng/`.

- **Chart**: `bjw-s-labs/app-template`, running the official `docker.io/searxng/searxng` image directly —
  one container, no sidecar.
- **Engines**: ships with SearXNG's own defaults (`use_default_settings: true`) rather than a curated list
  — broad coverage, maintained upstream. Trim or add engines later by editing
  `roles/k8s_secrets/templates/searxng-config.yaml.j2`.
- **Config**: deliberately minimal, matching the vendor's own template settings.yml almost exactly —
  verified directly against `docker.io/searxng/searxng:2026.9.25-12f8b6515` (`docker run`, real startup
  logs, a real `200` from the homepage), not assumed from docs. `server.base_url` is left unset — this
  cluster's tailnet hostname isn't known to Ansible, and SearXNG auto-detects it from request headers
  instead, which is fine here.
- **Secret**: `server.secret_key` has no environment-variable equivalent — confirmed by reading the image's
  actual entrypoint script — so it has to live inside the seeded settings.yml, which is why (unlike Blocky)
  this one *does* need an entry in `group_vars/all/cluster_secrets.yaml` and a vault-encrypted
  `searxng_secret_key`.
- **Storage**: none for SearXNG itself — it stores no user data or query history server-side by design
  (that's the whole point of it), and its on-disk cache is fine to lose on restart. Its own redis/valkey
  cache does have storage, see [Redis Clusters](#redis-clusters-blocky--searxng-caching) below.
- **Rate-limiting / bot-protection**: `valkey.url` in the seeded settings points at `searxng-cache`
  ([Redis](#redis-clusters-blocky--searxng-caching)).
- **Metrics**: `general.enable_metrics`/`general.open_metrics` (set via the same seeded `settings.yml`,
  `searxng_metrics_password`) expose `/metrics`, guarded by HTTP Basic Auth where **only the password is
  ever checked** - the username is never validated, so the `searxng-metrics-basic-auth` Secret's
  username is a fixed placeholder, not a real credential. No community Grafana dashboard exists for this
  (checked) - the metrics are scraped and queryable, just not pre-visualized. Its redis cache's own
  metrics *are* scraped too, and do have a dashboard — see below.
- **Egress NetworkPolicy** (`apps/searxng/manifests/networkpolicy.yaml`): port 443 stays broad by
  necessity — search engines have far too many arbitrary/rotating IPs to allowlist, unlike Blocky's
  fixed Cloudflare DoT IPs. Port 53 to CoreDNS resolves each engine's hostname.

**Vault**: `searxng_secret_key` and `searxng_metrics_password` ([setup](../README.md#setup-one-time)). After a change,
run `make deploy-secrets`.

## Redis Clusters (Blocky + SearXNG Caching)

Two master+replica caches, `blocky-cache` and `searxng-cache`, with Sentinel failover. Manifests: `apps/redis/`
(operator in `apps/redis-operator/`).

- **Operator**: [OT-Container-Kit redis-operator](https://github.com/OT-CONTAINER-KIT/redis-operator)
  (`apps/redis-operator/`), namespace `redis-operator`, watches every namespace for its `RedisReplication`
  and `RedisSentinel` CRDs. Chosen over a Bitnami-style Helm chart specifically to avoid depending on
  Bitnami's chart/image catalog, which has been moving free rolling updates behind a paid tier. Its own
  controller metrics (distinct from the redis_exporter sidecars below, which scrape the Redis clusters
  it manages, not the operator itself) are scraped via `apps/redis-operator-metrics/` - split into its
  own Application (same `VMServiceScrape`-needs-victoria-metrics'-CRD race Blocky's own sync-wave comment
  describes) rather than folded into `apps/redis-operator/` itself, since that app has to stay at wave 1
  for Blocky's/SearXNG's own redis clusters below to depend on. No dedicated Grafana dashboard exists for
  the controller's own metrics (checked) - the "Redis (Kubernetes mode)" dashboard below covers the
  managed clusters, not this.
- **Topology**: everything lives in ONE namespace, `redis` (`apps/redis/`, its own Argo CD app),
  deliberately **not** the consuming apps' namespaces, so their egress-only `NetworkPolicy`
  (`podSelector: {}` — every pod in the namespace) doesn't clamp down the redis/sentinel pods' own traffic.
  It holds one `RedisReplication` per cache — `blocky-cache` and `searxng-cache` (each
  `clusterSize: 2`: one master, one replica, own 512Mi Longhorn PVC) — and ONE shared `RedisSentinel`
  (`redis-sentinels`, `clusterSize: 3`, quorum 2-of-3) monitoring both, one master group per cache,
  named after it. The operator wires only one `RedisReplication` per Sentinel and only from the Sentinel's own
  namespace (`blocky-cache`, via `redisReplicationName`); the other two groups are `sentinel monitor` lines in a
  ConfigMap (`redis-sentinels-config`, key `redis-sentinel-additional.conf`) that `additionalSentinelConfig`
  *names* (it is a ConfigMap name, not inline config), by each cache's `-master` Service hostname
  (`resolveHostnames: "yes"`). If the sentinel StatefulSet's pod-0 is stuck on an old revision, delete that pod.
  **Unverified live when written** - check `sentinel masters` (below) shows all three groups.
- **Known operator quirk**: if a sentinel *container* restarts in place, the image appends its
  `sentinel monitor` line to the persisted config again and crashes with `Duplicate master name`. Delete that
  pod (`kubectl -n redis delete pod redis-sentinels-sentinel-<n>`) to get a fresh volume.
- **Sizing**: `maxmemory 128mb` / `allkeys-lru` (set via `redisConfig.dynamicConfig` on the
  `RedisReplication`) — these are small caches, not a source of truth. Each redis container gets a 192Mi
  memory limit — `maxmemory` plus headroom for redis's own process overhead, client buffers and
  replication backlog, not `maxmemory` itself. Sized for the smaller of this cluster's two node classes
  (the Pi 4B nodes are 4GB boards, not 8GB — see [Hardware Setup](#hardware-setup)).
- **Metrics**: a `redis_exporter` sidecar on every replication pod (port 9121), scraped by a `VMPodScrape`
  (not a `VMServiceScrape` like Blocky's own — the operator doesn't document a stable Service port *name*
  for the exporter, only the container port number) in each cache namespace.
- **How Blocky connects**: natively Sentinel-aware — its `redis.sentinelAddresses` (in
  `apps/blocky/manifests/configmap.yaml`) points at the round-robin `redis-sentinels-sentinel`
  Service (the shared Sentinel), and `redis.address: blocky-cache` is the Sentinel master group name
  (`redisSentinelConfig.masterGroupName`). Always finds the current master, even after a failover.
- **How SearXNG connects**: its `valkey.url` only takes a single connection string, with no
  Sentinel-discovery support at the protocol level — but rather than pointing at a specific pod, it points
  at `searxng-cache`'s own operator-maintained **`searxng-cache-master`** Service
  (`searxng-cache-master.redis.svc.cluster.local`), confirmed live to be exactly what the
  `RedisReplication` CR itself recommends:
  `kubectl -n redis get redisreplication searxng-cache -o jsonpath='{.status.connectionInfo}'`. The
  redis-operator keeps this Service's endpoint pointed at whichever pod is actually master, so this *is*
  failover-aware despite the plain-URL limitation — SearXNG follows a failover automatically, same as
  Blocky, just via a different (non-Sentinel) mechanism.

**A real gotcha, confirmed live, worth remembering**: the operator appends its own `-sentinel` suffix to
whatever name a `RedisSentinel` CR is given — so the CR named `redis-sentinels` actually produces a
StatefulSet/Service named `redis-sentinels-sentinel` (`kubectl -n redis get svc` to check),
**not** `redis-sentinels`. This bit the very first deploy of this feature — Blocky logged
`sentinel: ... no such host` and silently ran with no cache until the address was corrected.

**Operations and troubleshooting**: [operations guide](OPERATIONS.md#redis).


Browse both caches in [WhoDB](#whodb) (pre-connected to each cluster's `-master` Service).

## Postgres (CloudNativePG)

Why CloudNativePG and PgBouncer: [ADR 0004](adr/0004-postgres-cnpg-with-pgbouncer.md). Applications connect only through
the poolers; there is no external exposure.

- **Operator**: `apps/cloudnative-pg/`, namespace `cnpg-system`, official `cnpg/cloudnative-pg` chart.
  Installs the `Cluster`/`Pooler`/etc. CRDs `apps/postgres/` depends on. Exports its own controller metrics
  (port 8080) via a hand-written `VMPodScrape` - same reasoning throughout this section as
  [Redis Clusters](#redis-clusters-blocky--searxng-caching)'s own VM*Scrapes: CNPG's native `PodMonitor`
  toggle depends on the VM operator's unverified ServiceMonitor/PodMonitor converter, so this repo's proven
  hand-written mechanism is used instead. Also ships CloudNativePG's own official Grafana dashboard, wired
  straight into the existing Grafana sidecar (`grafana_dashboard: "1"` label) with no extra plumbing.
- **The `Cluster`** (`apps/postgres/cluster/`, a Kustomize dir), namespace `postgres`: `instances: 2`.
  `affinity.podAntiAffinityType: required` (topologyKey `kubernetes.io/hostname`) keeps each instance on a
  *different* node in either storage mode, satisfying "one Postgres instance per node" by construction. Where
  they run and what they store on is the one-line **storage mode** switch described next. CNPG elects one instance primary and streams WAL to the other as a replica, and
  automatically promotes the replica on primary failure - the operator's own job, nothing hand-rolled for
  it. Image: `ghcr.io/cloudnative-pg/postgresql:18.7-standard-trixie@sha256:642f8994...` (pinned by digest because CNPG re-pushes tags and the Zot cache never rechecks a cached tag).
- **Storage mode** (`apps/postgres/cluster/kustomization.yaml`): pick exactly one component, one line:
  - `components/longhorn` (default) - volumes use a dedicated `longhorn-postgres` StorageClass (2 Longhorn
    replicas on `rpi-5-1`/`rpi-5-5`, `best-effort` data locality). The instances can run on **any** node and
    reschedule freely (still one per node). Costs: network-attached I/O instead of local disk, and 4 copies
    of the data on disk (2 Postgres instances x 2 Longhorn replicas) plus the replication traffic that
    implies. The StorageClass's `numberOfReplicas: "1"` halves that, but then both instances' volumes could
    land on the same storage node (Longhorn doesn't see CNPG's anti-affinity), so one storage-node loss could
    take the database - `"2"` is the safe default. StorageClass parameters are immutable; change one by
    creating a new class and migrating onto it.
  - `components/local` - volumes on k3s `local-path` (`WaitForFirstConsumer` bakes the node into each PV), and
    the instances pinned by hostname to `rpi-5-1` and `rpi-5-4`. Fastest, no Longhorn
    dependency, redundancy from Postgres replication alone - but the instances cannot move.
  - **Flipping the line does not move a running cluster.** CNPG never migrates an existing PVC to another
    StorageClass; the switch only decides how *new* instances are provisioned. See **Switching Postgres
    storage mode** below.
- **Switching storage mode**: [operations guide](OPERATIONS.md#switch-storage-mode).
- **The two Poolers** (`apps/postgres/manifests/pooler-{rw,ro}.yaml`): PgBouncer, fully managed by
  CloudNativePG's own `Pooler` CRD - config, auth (a dedicated `cnpg_pooler_pgbouncer` role + lookup
  function the operator creates itself), and TLS are all operator-managed, confirmed directly against
  CloudNativePG's docs, not hand-rolled. `postgres-pooler-rw` always routes to the current primary via
  CNPG's own `postgres-rw` Service; `postgres-pooler-ro` routes to replicas via `postgres-ro` - both
  Services are kept correct by the operator across a failover, so nothing in this repo tracks "which pod is
  primary" itself. `instances: 2` on each pooler, on different nodes with a PDB (PgBouncer holds no data of
  its own, so it can run anywhere). Native Prometheus metrics on port 9127 per pod, no separate
  exporter needed (unlike ProxySQL, which was considered and dropped - see below).
- **Enforcing "apps talk to the pool, never the databases directly"**: at the network layer, not just
  convention. Two separate NetworkPolicies (`apps/postgres/manifests/networkpolicy.yaml`) - one locks the
  actual Postgres pods down to ingress only from the two poolers, the `cnpg-system` operator, and
  `monitoring`'s vmagent; the other is egress-only on the poolers themselves (same shape as every other
  app's NetworkPolicy in this repo), leaving their own ingress open since their whole purpose is being
  reachable from wherever a future application ends up living.
- **Users/permissions**: CloudNativePG's declarative `DatabaseRole` and `Database` CRDs (not the older,
  inline `Cluster.spec.managed.roles` form) create and own individual roles and databases from git, each
  reconciled independently of the `Cluster` object itself. First real user: Temporal's own `temporal` role
  and its two databases - see [Temporal](#temporal) below,
  `apps/postgres/manifests/temporal-database.yaml`. These CRDs cover role *attributes* (login, password via
  a Secret reference) and database ownership declaratively. They do **not** cover GRANT-level permissions on
  specific schemas/tables beyond ownership - that stays each application's own concern (init SQL,
  migrations), same as most Postgres operators.
- **ProxySQL (scaled to zero)**: why it was rolled back is in [ADR 0004](adr/0004-postgres-cnpg-with-pgbouncer.md). Its
  configuration is in `apps/postgres/manifests/proxysql*.yaml` and `apps/proxysql-operator/`, switched off by a
  `directory.exclude` in `apps/postgres/application.yaml`.
  - **To bring it back**: set `image.tag` in `apps/postgres/manifests/proxysql.yaml` to the fixed release; delete the
    `directory` block from `apps/postgres/application.yaml`; point the apps' hosts at `postgres-proxy` (the
    `postgres-pooler-rw`/`-ro` references in `apps/*/values.yaml`, `group_vars/all/cluster_secrets.yaml` and
    `apps/flagsmith/`); remove `pooler-*.yaml` once it is verified; `make deploy-secrets`.
  - **Design, as built**: one `ProxySQLCluster` `postgres-proxy` (2 pods, no PVC) on port 5432 behind one Service;
    read/write split per *user* (hostgroup 0 = `postgres-rw`, 1 = `postgres-ro`; only `whodb` defaults to 1; no query
    rules); user passwords read from the existing `*-db-credentials` Secrets; backend TLS to CNPG's CA
    (`useSSL` + `tls.backend.caSecretName: postgres-ca`); `pgsql-multiplexing: "false"` to match the old session mode.
  - **Runs on the Pi 4Bs only**: the ProxySQL image aborts on the Pi 5 nodes with `jemalloc: Unsupported system page size`
    (16K-page kernel, allocator built for 4K), hence the `pi5` DoesNotExist node affinity in `proxysql.yaml`.
  - **Where the pieces are**: the operator (`apps/proxysql-operator/`) is scaled to zero too (`replicaCount: 0`; it only
    has to run to clear the `ProxySQLConfig` finalizer when that config is pruned - set it back to 1 first if one
    exists). Its image is built into Zot ([Local registry](#local-registry-zot)) because
    upstream's is private (ProxySQL/proxysql-on-k8s#83). The `proxysql-auth` / `proxysql-monitor-credentials` Secrets
    stay in `cluster_secrets.yaml`.
  - **Measured cost, for reference**: PgBouncer is ~180Mi / ~50m across its four pods (31-53Mi each, idle); ProxySQL was
    expected to be roughly 2-3x that in memory.
- **No backups configured**: deliberate, for now. Durability comes only from Postgres streaming replication
  across the two instances - no point-in-time recovery, and losing both at once loses everything. Revisit with CloudNativePG's Barman Cloud plugin (`cnpg/plugin-barman-cloud`) if/when
  object storage exists in this cluster.

**Operations and troubleshooting**: [operations guide](OPERATIONS.md#postgres-cloudnativepg).


## Local registry (Zot)

Why a pull-through cache with upstream fallback: [ADR 0005](adr/0005-zot-pull-through-cache.md).

[Zot](https://zotregistry.dev) (`apps/zot/`, namespace `zot`, sync-wave 0) caches Docker Hub, `ghcr.io`, `quay.io`,
`registry.k8s.io`, `mirror.gcr.io` and `ecr-public.aws.com`, and holds self-built images (the ProxySQL operator,
`localhost:30500/proxysql-operator`).

**How a pull works.** k3s on each node tries Zot first. On a miss Zot answers `404` at once, the node pulls from the real
registry, and Zot fetches the image in the background so the next pull is a hit. If Zot is down, nodes pull upstream.

**What is cached, and what is not.** Image pulls made by containerd on the nodes. Not cached: pulls Trivy makes itself when it
scans an image, and anything referenced as `localhost:30500/...` (the self-built images - those have no upstream to fall back to). Pin versions ([ADR 0005](adr/0005-zot-pull-through-cache.md)).

**Storage.** A 40Gi Longhorn volume (80Gi raw with Longhorn's two replicas), with dedupe and 6-hourly garbage collection.
- *Sizing*: the 62 images running when this was set up are ~4.9GiB on disk (arm64), ~2.2GiB compressed. Zot's on-demand sync
  copies the **whole multi-arch index** of every image it caches (its `platforms` filter only applies to periodic sync, not on-demand),
  so roughly 3x that: ~7GiB for today's set, ~15GiB after a few generations of upgrades. 40Gi leaves ~2.5x headroom.
- *Retention*: cached tags that have been neither pulled nor synced for 30 days are removed, only under the mirror prefixes
  (`docker-hub/`, `ghcr/`, `quay/`, `k8s/`, `mirror-gcr/`, `ecr-public/`) - the self-built `proxysql-operator` is never touched. Watch the
  size with `zot_repo_storage_bytes` (metrics are scraped; see `apps/zot/manifests/vmpodscrape.yaml`).

**Upstream rate limits.** Docker Hub counts manifest requests, and syncing a whole multi-arch index fetches one manifest per
platform (plus attestation manifests), so Zot's population can use *more* of the anonymous quota than the cluster's own pulls would.
Two mitigations are built in: Docker Hub content is fetched from `mirror.gcr.io` (Google's Docker Hub cache, no pull limit)
first and `registry-1.docker.io` second, and sync retries (`maxRetries: 3`, `retryDelay: 5m`) when it is rate limited. If it still
runs into 429s, give Zot Docker Hub credentials (a `credentialsFile` in the sync config, from a Secret) - not wired up.

**Node configuration** (`roles/k3s_registries`, `make deploy-registries`). Writes `/etc/rancher/k3s/registries.yaml` - one mirror per
registry, endpoint `http://localhost:30500`, with a `rewrite` that maps the image name under that registry's prefix in Zot
(`docker.io/library/redis` becomes `docker-hub/library/redis`). k3s only reads the file at startup, so a change restarts k3s on each node
(the pods keep running; the container shims survive), **one node at a time**, waiting for it to be Ready before the next. It is a
no-op once the file is in place. On a bootstrap the file is written *before* k3s is installed (the "Seed the registry mirror config"
play), so the first start already has it and nothing restarts; afterwards a parallel read-only check finds the nodes whose file would
change, and only those are restarted one at a time. Not done through the k3s-ansible `registries_config_yaml` variable because that role never restarts k3s.

**Rollout order** (a node only starts using Zot once it has the file, so do these in order):
1. Push; Argo syncs Zot (wave 0). If the volume is still the old 30Gi one, resize it first (below).
2. Wait for `zot-0` Ready: `kubectl -n zot get pod zot-0`.
3. `make deploy-registries`.
4. Check it is working: `kubectl -n monitoring` / VictoriaMetrics `zot_http_requests_total` by status code, and
   `kubectl -n zot exec zot-0 -- ls /var/lib/registry` shows the mirror prefixes appearing as images are pulled.

**Resizing the volume.** A StatefulSet's `volumeClaimTemplate` is immutable, so changing `pvc.storage` in `apps/zot/values.yaml` alone makes
Argo's sync fail on an existing install. Expand the live claim, then let Argo recreate the StatefulSet around it:
```bash
kubectl -n zot patch pvc zot-pvc-zot-0 -p '{"spec":{"resources":{"requests":{"storage":"40Gi"}}}}'   # Longhorn expands it
kubectl -n zot delete statefulset zot --cascade=orphan       # keeps the pod and the volume; Argo recreates the StatefulSet
```
(While it only holds the self-built operator image you can instead delete the claim and re-run `make build-proxysql-operator`.)

**Pushing a self-built image**: `make build-proxysql-operator` (`scripts/build-proxysql-operator.sh`). It clones the operator's release
tag, cross-compiles the manager for linux/arm64, appends it as one layer onto upstream's distroless base with the same `/manager`
entrypoint and nonroot user, and pushes through `kubectl port-forward svc/zot`. No Docker daemon; needs `git`, `go`, `kubectl` and
`crane` (`brew install crane`). Re-run it when the operator chart's `targetRevision` moves.

**No auth**: any pod can push to or pull from Zot. Fine for a homelab cache and self-built images; add Zot's htpasswd auth and an
imagePullSecret before storing anything sensitive. Its NetworkPolicy allows DNS and HTTPS to the internet (outside the cluster's
private ranges) - the sync needs it.

**Back out**: delete the `k3s_registries` play from `site.yml`, remove `/etc/rancher/k3s/registries.yaml` from the nodes and restart k3s
on each (or leave Zot as is - without the file nothing uses it). To drop only the ProxySQL operator's image, remove the `image:` block from
`apps/proxysql-operator/values.yaml` once upstream publishes a public one.

## Temporal

[Temporal](https://temporal.io/) workflow orchestration, deployed via the official `temporal/temporal` Helm
chart (`apps/temporal/`, chart repo `https://go.temporal.io/helm-charts`) with its bundled datastore subcharts
disabled. It uses the shared [Postgres](#postgres-cloudnativepg) and [OpenSearch](#logging-opensearch) clusters.

- **Database/role**: `apps/postgres/manifests/temporal-database.yaml` creates the `temporal` role (Secret
  `temporal-db-credentials`) and the `temporal` and `temporal_visibility` databases.
- **Persistence**: workflow history and state are in Postgres through `postgres-pooler-rw` (`postgres12_pgx`).
- **Visibility** (list and search workflows): the shared OpenSearch cluster, index `temporal_visibility_v1`, user
  `temporal`, TLS without host verification (self-signed). The `temporal_visibility` database is no longer read, and
  visibility records from before the move were not copied. List and search calls depend on OpenSearch being up.
- **`numHistoryShards: 4`**: a one-way door - this value is baked into the schema on first deploy and cannot
  be changed later without standing up a new cluster. Set low deliberately for a homelab's workflow volume;
  revisit only via a rebuild if that ever changes.
- **Web UI**: `web.enabled: true`, exposed via the Tailscale Operator like every other UI in this repo - see
  [Exposing UIs via Tailscale Operator](#exposing-uis-via-tailscale-operator) . The frontend gRPC API itself (`temporal-frontend:7233`) is left reachable
  cluster-internally with no additional restriction, the same way the Postgres poolers are, since it's meant
  to be a general access point for future application workloads.
- **Metrics**: all four server components (frontend/history/matching/worker) export native Prometheus
  metrics on port 9090 - scraped via a hand-written `VMPodScrape`
  (`apps/temporal/manifests/vmpodscrape.yaml`), same reasoning as [Postgres](#postgres-cloudnativepg) and
  [Redis Clusters](#redis-clusters-blocky--searxng-caching): the native chart toggle depends on the VM
  operator's unverified ServiceMonitor/PodMonitor converter. The Web UI component exposes no metrics port
  and isn't scraped.
- **Sync-wave**: `argocd.argoproj.io/sync-wave: "3"` - strictly after `cloudnative-pg` (wave 1) and
  `postgres` (wave 2), so the operator and the `temporal` role/databases exist before Temporal's Helm-hook
  schema-setup Job tries to run against them. Like the original Postgres init, a first-attempt failure here
  (databases not fully reconciled yet) self-heals via Argo CD's automated retry, not a wait-for step in this
  repo.

**Prerequisite**: `temporal_db_password` must be set in Vault (`ansible-vault encrypt_string --stdin-name <name>`)
before this deploys successfully - see [Secrets & Variables](#secrets--variables).

**Troubleshooting:**
```bash
# Server + web pods
kubectl -n temporal get pods

# Schema-setup Job logs (first deploy only)
kubectl -n temporal logs job/temporal-schema-setup

# Confirm the role/databases actually reconciled
kubectl -n postgres get databaserole,database
```

## Home Dashboard (Homepage)

[Homepage](https://gethomepage.dev/) (`gethomepage/homepage`), a landing page linking out to every other UI in
this repo, deployed via the same `bjw-s-labs/app-template` chart as Blocky/SearXNG/WhoDB - Homepage
ships no official Helm chart of its own, only Docker instructions.

- **Config**: `configMaps.config` in `apps/homepage/values.yaml` - `settings.yaml`, `bookmarks.yaml`, `widgets.yaml`
  (unused, empty), and `services.yaml` (one entry per `Ingress` in
  `apps/tailscale-operator/manifests/ingresses.yaml`, grouped by what the service does). Entirely
  git-managed and portable, like Blocky's config - no credentials, and the one per-cluster value it needs
  (this tailnet's hostname) is a runtime placeholder, not baked in at commit time - see below.
- **Tailnet hostname**: `services.yaml`'s links use `{{HOMEPAGE_VAR_TAILNET_DOMAIN}}`, Homepage's own
  runtime env-var substitution syntax (any `HOMEPAGE_VAR_*` env var is replaced by literal string match
  across every config file before it's parsed as YAML). The actual value, plus the separate
  `HOMEPAGE_ALLOWED_HOSTS` env var Homepage requires for any non-`localhost` access (both derived from
  `tailnet_domain`), come from the `homepage-env` ConfigMap - one more entry in the generic `k8s_secrets`
  bridge (`group_vars/all/cluster_secrets.yaml`), wired in via `apps/homepage/values.yaml`'s `envFrom`. Not
  a credential like this bridge's other entries, but still kept out of `apps/` for the same reason
  `tailnet_domain` is kept out of it everywhere else in this repo.
- **Icons**: all `mdi-` (Material Design Icons bundled in the Homepage image itself), not the slug-based
  icons Homepage can otherwise fetch from an external CDN - keeps `apps/homepage/manifests/networkpolicy.yaml`
  from needing broad egress just to draw them. That NetworkPolicy does still allow broad `443/tcp` for one
  other reason: Homepage's own built-in update-check API route
  (`https://api.github.com/repos/gethomepage/homepage/releases`), hit server-side on every page load.
- **Access**: `https://home.<tailnet>.ts.net` - see [Exposing UIs via Tailscale
  Operator](#exposing-uis-via-tailscale-operator) below. To add a newly-exposed service to the dashboard,
  add an entry to `services.yaml` in `apps/homepage/values.yaml` and commit - no Ansible run needed, same
  as adding the `Ingress` itself. Homepage restarts itself on any change here: the chart hashes the
  ConfigMap into a pod annotation (Homepage's config is `subPath`-mounted, which Kubernetes never refreshes
  in a running pod). In `services.yaml`, write the tailnet hostname as `{{ $d }}` (defined at the top of that
  file) - the chart's own templating would choke on the literal `{{HOMEPAGE_VAR_TAILNET_DOMAIN}}`.

## Node Rebalancing (descheduler)

The kube-scheduler only ever places a pod once, at creation - it never moves a running pod to rebalance
load across nodes. Confirmed live the gap this left: right after `rpi-5-4` joined, it sat at 19%
memory/12 pods while `rpi-5-2` was at 69% memory/22 pods, with no mechanism to ever reconsider that.
[kubernetes-sigs/descheduler](https://github.com/kubernetes-sigs/descheduler) (`apps/descheduler/`,
SIG Scheduling's own project, no vendor chart) is what actually moves already-running pods.

- **Mode**: `kind: CronJob`, every 30 minutes - runs, evicts whatever the policy below flags, then exits.
  Picked over the chart's `Deployment` mode (a long-lived pod doing the same thing via its own internal
  `--descheduling-interval`) for no benefit on a 7-node homelab.
- **Policy** (`apps/descheduler/values.yaml`'s `deschedulerPolicy`): `LowNodeUtilization` - a node under
  30% cpu/memory/pods is a valid eviction target, a node over 60% on any of those is a source to evict
  from. Thresholds picked against this cluster's own real numbers (the 69%/19% split above).
- **Safety**: `DefaultEvictor`'s `nodeFit: true` simulates whether an evicted pod could actually be
  rescheduled (nodeSelector, taints, resource requests) before evicting it - protects e.g. Longhorn's
  `storage=true` pin or OpenSearch's `pi5=true` one. The `postgres` namespace is excluded outright via
  `evictableNamespaces` regardless of storage mode: in `local` mode an evicted instance could only restart on
  the same node (PV node affinity + the hostname pin), and in `longhorn` mode evicting a
  primary/replica for rebalancing is still a needless disruption to a stateful pair. `kube-system` is excluded too - standard "don't let a descheduler touch core cluster
  services" default.

**Troubleshooting:**
```bash
# Did the last run evict anything
kubectl -n descheduler get jobs
kubectl -n descheduler logs job/<latest-job-name>

# Current pod distribution per node
kubectl get pods -A -o custom-columns='NODE:.spec.nodeName' --no-headers | sort | uniq -c | sort -rn
```

## Vulnerability Scanning (Trivy Operator)

Continuous vulnerability/misconfiguration scanning for every workload already running in the cluster
([aquasecurity/trivy-operator](https://github.com/aquasecurity/trivy-operator), `apps/trivy-operator/`,
namespace `trivy-system`). Watches Pods cluster-wide and runs a Trivy scan Job against each distinct
image, publishing results as CRDs rather than needing a UI of its own.

- **What it scans**: vulnerabilities (`VulnerabilityReport`), misconfigurations (`ConfigAuditReport`) and
  exposed secrets (`ExposedSecretReport`). SBOM generation and the RBAC, infra and cluster-compliance scanners
  are off (2026-12-13) to shrink the k3s API server's object cache on `rpi-5-1`. Turning a scanner off does not
  delete reports it already made; one-off clean-up after the change has synced (the operator no longer
  recreates them; already run on 2026-12-13). Delete one kind at a time and check `kubectl get --raw /readyz`
  between them: a single multi-kind delete during a busy sync coincided with a control-plane outage:
  ```bash
  kubectl delete sbomreports.aquasecurity.github.io,rbacassessmentreports.aquasecurity.github.io,infraassessmentreports.aquasecurity.github.io -A --all
  kubectl delete clusterrbacassessmentreports.aquasecurity.github.io,clusterinfraassessmentreports.aquasecurity.github.io,clustercompliancereports.aquasecurity.github.io --all
  ```
  The Headlamp Trivy plugin's compliance view will be empty.
- **Trivy server (ClientServer mode)**: `operator.builtInTrivyServer: true` runs the chart's built-in `trivy-server`
  StatefulSet (5Gi Longhorn volume, 200m/512Mi requests, 1Gi limit) behind `trivy-service:4954`, and the scan Jobs
  query it instead of each downloading the vulnerability database. The default Standalone mode did the latter on
  every Job, and Jobs for multi-container pods (Grafana has four) fought over one database lock ("cache may be in use
  by another process: timeout"), failed, and were retried every 30s - re-downloading each time. That saturated a Pi
  4B's disk (~100% busy, 6-13 MB/s of writes, 33-62% iowait on `rpi-4b-3`). The server has no web UI of its own (it is
  an API: health, version, metrics); findings are viewed in Grafana (the Trivy dashboard the `grafana_dashboards`
  role imports) or with `kubectl get vulnerabilityreports`. If the server is down, scan Jobs fail and retry; nothing
  else in the cluster depends on it.
- **Concurrency**: `scanJobsConcurrentLimit: 2`, down from the chart's default of 10 - each concurrent
  scan Job gets its own CPU/memory footprint, and 10 at once on a mix of 4GB/8GB Pi boards would compete
  hard with every other workload here. Costs a slower first full pass across every image already running.
- **No NetworkPolicy**: same reasoning as `cnpg-system`/`redis-operator`, the two other pure-operator
  namespaces in this repo - scan Jobs pull each image's own registry plus the vulnerability DB from
  `mirror.gcr.io`, not a fixed IP set worth allowlisting.
- **CRDs**: bundled in the chart (same large-annotation issue as Longhorn's/CNPG's own), hence
  `ServerSideApply=true` on the Application.
- **Sync-wave 2, not 1**: `apps/trivy-operator/manifests/vmservicescrape.yaml` needs victoria-metrics'
  own CRD (wave 1) to exist first - same race class Blocky's own sync-wave comment describes; nothing
  else depends on trivy-operator's own CRDs at any particular wave, so bumping this app's wave (unlike
  redis-operator's, see [Redis Clusters](#redis-clusters-blocky--searxng-caching) above) was the simpler
  fix, no split-app needed.
- **Prometheus metrics**: `metricsFindingsEnabled` (chart default `true`) plus `metricsVulnIdEnabled`/
  `metricsExposedSecretInfo`/`metricsConfigAuditInfo`/`metricsRbacAssessmentInfo` (chart default `false`,
  turned on here - each adds real cardinality per upstream's own warning, revisit if VictoriaMetrics memory
  gets tight). Dashboard: grafana.com ID 22010, which explicitly requires
  `metricsVulnIdEnabled: true` - confirmed this cluster's config satisfies that.
- **Resources**: the controller's own `resources.limits.memory` is `512Mi`, not the original `256Mi` -
  confirmed live, OOMKilled (`exitCode: 137`) repeatedly on first deploy. Reconciling against every pod
  already running in this ~150-pod cluster on first start is a bigger initial spike than steady-state.

**Operations and troubleshooting**: [operations guide](OPERATIONS.md#trivy-operator).


## Open WebUI

**Scaled to zero** (`replicaCount: 0`, Ingress and Homepage entry commented out); data and database kept. The rest of
this section describes it when running.

A self-hosted chat UI for LLMs ([open-webui/open-webui](https://github.com/open-webui/open-webui),
`apps/open-webui/`, namespace `open-webui`). Its only LLM backend is the in-cluster
[Bifrost](#bifrost) gateway (`http://bifrost.bifrost.svc.cluster.local:8080/v1`), with no inference auth. Provider
keys live in Bifrost. The URL in `apps/open-webui/values.yaml` only seeds the first start; later changes are made in
Admin Settings -> Connections.

- **Chart**: the official `open-webui/open-webui` chart (`helm.openwebui.com`), with `image.tag` pinned in
  `values.yaml`.
- **Bundled subcharts off**: `ollama.enabled`/`pipelines.enabled` both default `true` in this chart (they
  auto-install a local Ollama and a plugin middleware) - turned off here because Bifrost is the backend. `websocket.manager` left as the in-memory default (`redis.enabled: false`) - only needed for
  multi-replica websocket fan-out, and this is a single replica.
- **Database**: `DATABASE_URL` points at the cluster's existing CloudNativePG Postgres, through
  `postgres-pooler-rw` - same "apps talk to the pool, never the database directly" pattern as Temporal
  (`apps/postgres/manifests/open-webui-database.yaml`, a `DatabaseRole`/`Database` pair). Moves
  chats/users/settings off local SQLite onto the HA, replicated cluster. Does **not** remove the need for
  the PVC below - file uploads (`STORAGE_PROVIDER`) and RAG vector embeddings (`VECTOR_DB`) are separate
  env vars, both still local/default, confirmed against Open WebUI's own docs. Switching didn't migrate
  whatever was already in the old `webui.db` - deliberate, given how little was in it at the time.
- **Persistence**: a 2Gi Longhorn PVC - file uploads and RAG vector embeddings now (chats/users/settings
  moved to Postgres, above) - unlike Homepage (stateless) or SearXNG (deliberately no PVC), this app
  still genuinely has state to keep across restarts.
- **`WEBUI_SECRET_KEY`**: signs session cookies - not an LLM-backend credential, same category as
  Homepage's own `HOMEPAGE_ALLOWED_HOSTS` was (required for the app to run at all, not a provider API
  key). Wired via `extraEnvVars` + a pre-created Secret, seeded by the `k8s_secrets` bridge with a new
  `openwebui_secret_key` Vault variable - see [Secrets & Variables](#secrets--variables).
- **Egress NetworkPolicy**: DNS, Postgres (5432) and Bifrost (8080).

**Vault**: `openwebui_secret_key` and `openwebui_db_password` ([setup](../README.md#setup-one-time)).

**Access it**: `https://chat.<tailnet>.ts.net` once the Tailscale Operator step below has synced.

## WhoDB

A single web UI (`apps/whodb/`, namespace `whodb`) for the cluster's Postgres, OpenSearch and Redis -
replaces the former pgAdmin and RedisInsight apps. Runs the official `clidey/whodb` image via the
`bjw-s-labs/app-template` chart (no Helm chart worth depending on).

- **Pre-registered connections**: WhoDB login profiles, set via `WHODB_<TYPE>` env vars (JSON arrays; format
  confirmed against `core/src/envconfig` in clidey/whodb).
  - **Postgres** (`WHODB_POSTGRES`): one profile per database (`postgres`, `grafana`, `open_webui`,
    `temporal`, `temporal_visibility`) via `postgres-pooler-ro`, as the read-only `whodb` role
    (`apps/postgres/manifests/whodb-role.yaml`, member of `pg_read_all_data`). For writes use
    `kubectl -n postgres exec -it postgres-1 -c postgres -- psql -U postgres`.
  - **OpenSearch** (`WHODB_OPENSEARCH`): `opensearch.opensearch:9200` as `admin` (the cluster requires TLS +
    auth), `SSL Mode: insecure` since the operator's cert is self-signed. This is the admin login, so
    WhoDB can write to OpenSearch.
  - **Redis** (`WHODB_REDIS`, plain env in `values.yaml` - no auth): `blocky-cache` and `searxng-cache` (namespace `redis`), via
    each cluster's operator-maintained `-master` Service (failover-aware).
  - Postgres and OpenSearch profiles carry passwords, so they're in the `whodb-env` Secret, built from
    `whodb_postgres_profiles` / `whodb_opensearch_profiles` in `group_vars/all/cluster_secrets.yaml` and
    seeded by `k8s_secrets`. The Postgres password is the existing Vault variable `pgadmin_db_password`
    (name kept from the pgAdmin days).
- **WhoDB's own login**: none beyond picking a profile - the tailnet is the access control.
- **Redis caching**: WhoDB does not use Redis itself. Its only state is an encrypted session store
  (`/data`, 256Mi Longhorn PVC); there is no cache-backend setting.
- **Egress NetworkPolicy**: DNS, 5432 to `postgres`, 9200 to `opensearch`, 6379 to `redis`.

**Access it**: `https://whodb.<tailnet>.ts.net`.

**Migration note**: the old `pgadmin` DatabaseRole is replaced by `whodb`; the stale `pgadmin` Postgres role
may linger - drop it with `DROP ROLE pgadmin;` as `postgres`. The old `pgadmin-db-credentials` Secret in the
`postgres` namespace can be deleted too.

## Bifrost

An OpenAI-compatible gateway in front of LLM providers (`apps/bifrost/`, namespace `bifrost`): one endpoint
(`/v1`), a web UI for providers, keys, request logs and spend. Replaced LiteLLM. Deployed from Bifrost's official
Helm chart (`https://maximhq.github.io/bifrost/helm-charts`, allowed in the AppProject). The chart needs an explicit
`image.tag`, pinned in `values.yaml`. On a bump, validate the generated `config.json` against
`https://www.getbifrost.ai/schema`.

- **Database**: the cluster's CloudNativePG Postgres through `postgres-pooler-rw`, database/role `bifrost`
  (`apps/postgres/manifests/bifrost-database.yaml`), for both the config store and the request-log store.
- **Providers and keys**: added in the UI (stored encrypted in Postgres), not in git. Models are addressed as
  `<provider>/<model>`, e.g. `anthropic/claude-sonnet-5-5`.
- **Auth**: none in-app (`enforceAuthOnInference: false`), like the other UIs here - the Service is only
  reachable in-cluster or over Tailscale.
- **Metrics**: `/metrics` on the `http` port (8080), scraped by `apps/bifrost/manifests/vmservicescrape.yaml`.
- **Secrets** (seeded by `k8s_secrets` -> `make deploy-secrets`): `bifrost_db_password` and
  `bifrost_encryption_key`. Both are currently aliases in `group_vars/all/main.yaml` of the old vaulted
  `litellm_db_password` / `litellm_salt_key` (the encryption key is a 32-hex-char SHA-256 derivation); replace
  them with dedicated vault values if you like. **Never change the encryption key once providers are stored.**
- **Egress NetworkPolicy**: DNS, 5432 to `postgres`, and 443 to anywhere outside the private ranges (provider
  APIs, pricing sync).
- **Cache**: none. Bifrost's semantic cache needs a vector store with RediSearch, which the cluster's Redis does not have, so
  there is no response cache.

**Use it**: open the UI, add a provider (e.g. Anthropic) with its API key, then point clients at
`http://bifrost.bifrost.svc.cluster.local:8080/v1` or `https://bifrost.<tailnet>.ts.net/v1`.

**Access it**: `https://bifrost.<tailnet>.ts.net`.

## Flagsmith

**Scaled to zero**: `replicacount: 0` for the API, frontend and task processor, with the Ingress and Homepage entry
commented out. The Argo CD app, database and Secrets are kept. To bring it back, set the three counts to 1 and restore
the Ingress and Homepage entry. The rest of this section describes it when running.

[Flagsmith](https://github.com/Flagsmith/flagsmith) (`apps/flagsmith/`, namespace `flagsmith`): feature flags and remote
config with a web UI, an admin API and an SDK API, so other services ask it instead of embedding flag logic. It replaced GO
Feature Flag. Deployed from the project's own Helm chart (`flagsmith/flagsmith` 0.85.0, app 2.286.0), which already wires
the pieces below.

- **Pieces**: `flagsmith-api` (Django; a `migrate-db` init container runs migrations on every start), `flagsmith`
  (the frontend, which proxies `/api/*` to the API), and `flagsmith-task-processor` (async work such as webhooks). One
  replica each - flip `replicacount` in `values.yaml` if SDK traffic must survive a drain.
- **Storage**: Postgres. Database `flagsmith`, role `flagsmith` (`apps/postgres/manifests/flagsmith-database.yaml`), reached
  through `postgres-pooler-rw`. No Redis and no InfluxDB. The chart's bundled dev Postgres is off.
- **Logs**: JSON to stdout (`api.logging.format: json`); Vector ships it to OpenSearch like everything else.
- **Metrics**: Prometheus on port 9100 of the API and task processor, scraped by `manifests/vmservicescrape.yaml`.
- **Egress NetworkPolicy**: DNS, the namespace itself, and Postgres (5432) only.

**Secrets** (Vault variables in `group_vars/all/main.yaml`, seeded by `k8s_secrets` via `make deploy-secrets`):
| Variable | Used for |
|---|---|
| `flagsmith_db_password` | the `flagsmith` Postgres role (also embedded in the app's `DATABASE_URL` Secret) |
| `flagsmith_django_secret_key` | Django's `SECRET_KEY`; rotating it signs everyone out |

Generate each with `openssl rand -hex 32`.

**Using it from another service**. In-cluster, no hostname or TLS needed:
`http://flagsmith-api.flagsmith.svc.cluster.local:8000/api/v1/`. Ingress to the namespace is open (the cluster's
NetworkPolicies are egress-only); the per-environment SDK key (`X-Environment-Key`) is the gate, and the consuming
namespace's own egress policy has to allow port 8000 to `flagsmith`.
```bash
curl -s http://flagsmith-api.flagsmith.svc.cluster.local:8000/api/v1/flags/ -H "X-Environment-Key: <environment key>"
```

**Authoring flags**: in the UI. The first visitor to `/signup` creates the initial organisation and admin, so do that
straight after the first deploy. Create a project, then an environment; its client-side/server-side keys are under
Settings -> Keys. Django admin is at `/admin/` (password login is enabled).

**Access**: `https://flags.<tailnet>.ts.net` (also on Homepage). One Tailscale Ingress on the frontend Service covers the UI and
the proxied API; `FLAGSMITH_API_URL` in `values.yaml` is the URL the browser uses and must match that hostname.

**First-time order**: add the two Vault variables -> `make deploy-secrets` -> `make deploy-argocd` (allows the new
namespace in the Argo CD project) -> push. The Argo CD app then runs the migrations and starts the API.

**Leftovers from GO Feature Flag**: removing its app does not drop its data. The `go_feature_flag` database and `goff` role
stay in Postgres (the `Database` CR's reclaim policy is retain), as do the old `goff-*` Secrets. Clean up with
`kubectl exec -n postgres postgres-1 -- psql -c 'DROP DATABASE go_feature_flag; DROP ROLE goff;'` (on the primary) and
`kubectl delete secret -n postgres goff-db-credentials` once nothing needs the old flags.

## Ladder

[Ladder](https://github.com/everywall/ladder) (`apps/ladder/`, namespace `ladder`): a proxy that fetches an article the way a
search-engine crawler would (Googlebot user agent and forwarded-for address) and applies per-site rewrite rules, so soft
paywalls load. Image `ghcr.io/everywall/ladder:v0.0.23` pinned by digest (arm64), run through the generic
`bjw-s-labs/app-template` chart. Stateless: no database, PVC or Secrets.

- **Use it**: open `https://ladder.<tailnet>.ts.net` and paste the article URL, or put the URL after the host:
  `https://ladder.<tailnet>.ts.net/https://example.com/article`. It only helps with paywalls that serve full text to
  crawlers; hard paywalls (content never sent) still won't load.
- **Access**: tailnet-only, no login of its own (anyone on the tailnet can use it, like every UI here).
- **Rules**: `RULESET` points at `everywall/ladder-rules` **pinned to a commit**, not `main`: some rules inject JavaScript
  into the pages Ladder serves, so the rules shouldn't change underneath you. Bump the SHA in `values.yaml` to update.
- **Privacy**: `LOG_URLS=false` (what you read isn't logged) and `EXPOSE_RULESET=false`.
- **Egress NetworkPolicy**: DNS and ports 80/443 to the internet only, with private ranges excluded (cluster, LAN, tailnet,
  link-local). Ladder fetches whatever URL it is given, so this stops it being aimed at an internal service.

## Snowflake (Tor)

A [Tor Snowflake](https://snowflake.torproject.org) proxy (`apps/snowflake/`, namespace `snowflake`) that lends a little
bandwidth to censored Tor users. Image `thetorproject/snowflake-proxy:v2.14.1` (ARM64) via `app-template`.

- **Not a relay or exit node.** It only forwards a user's WebRTC connection to the Tor project's own Snowflake bridge; no
  user traffic exits from here and it never appears in the relay consensus.
- **No inbound ports.** WebRTC NAT traversal is outbound-only, so nothing is forwarded on the router. (A classic obfs4
  bridge was rejected for exactly that reason - it needs an open port.)
- **Bandwidth is a soft bound**: the proxy has no rate flag, only `-capacity` (4 concurrent clients per pod, 2 pods).
  Flannel doesn't honour `kubernetes.io/*-bandwidth` annotations, so there is no hard 5 Mb/s shaper; watch the metrics
  and lower `-capacity` in `apps/snowflake/values.yaml` if it uses more than you want.
- **Egress-only NetworkPolicy**: DNS + the public internet, with RFC1918, CGNAT/Tailscale and link-local ranges excluded
  so it can't be used to reach the LAN, cluster or tailnet.
- **Metrics**: `/internal/metrics` on port 9999, scraped by a `VMServiceScrape` (connections, bytes in/out, by country).
- 2 replicas (soft anti-affinity) + PDB; no state, no secrets, no Vault vars.

## Audio node and shairport-sync

`rpi-3bplus-1` (192.168.1.15) is a Pi 3B+ with 1GB RAM and an SD card - much slower and smaller than every other node - so it
is dedicated to one job: an AirPlay receiver playing to a USB audio device (`apps/shairport-sync/`, namespace
`shairport-sync`, `mikebrady/shairport-sync` classic/AirPlay 1).

How it is kept to that job:
- **Label** `audio_output=true` (`host_vars/rpi-3bplus-1.yaml`, applied by the `k8s_labels` role) says what the node is for;
  shairport-sync selects on it.
- **Taint** `dedicated=audio:NoSchedule` is what keeps everything else off. It is set with `--node-taint` when the k3s
  agent first registers, so there is no window for other pods to land first. It also blocks DaemonSets, so Longhorn
  and servicelb never run there. The only things that tolerate it are node-exporter
  (`apps/victoria-metrics/values.yaml`), Vector (`apps/opensearch/values-vector.yaml`) and shairport-sync.
- k3s's own pieces (kubelet, containerd, kube-proxy, Flannel) are part of the agent process, not pods, so the base set is
  agent + node-exporter + Vector + shairport-sync. No Longhorn host packages (`site.yml` skips `[audio]`).
- To change the taint on an already-joined node, use `kubectl taint`; `--node-taint` only applies at registration.

shairport-sync runs `hostNetwork` (mDNS discovery and the stream come straight from the sender), `Recreate` strategy
(one USB device, one owner), privileged for `/dev/snd`. It outputs to ALSA `hw:CARD=AUDIO` (the USB DAC, by name, since its card number changes once the onboard audio is
disabled). Vector tolerates the taint, so logs ship to OpenSearch like everywhere else; its 256Mi
request is the heaviest item on the 1GB node besides the k3s agent. Tailscale is installed on the host (the `pi3` board
group is in that play).

## MCP gateway (agent access)

Read-only access to cluster data for AI agents, over MCP, through one tailnet endpoint. Decision and alternatives:
[ADR 0016](adr/0016-mcp-gateway-for-read-only-agent-access.md).

| Piece | Where | Sync-wave |
|---|---|---|
| Gateway API CRDs (v1.7.0, vendored `standard-install.yaml`) | `apps/gateway-api/` | 0 |
| agentgateway CRDs + controller (OCI chart `cr.agentgateway.dev/charts`) | `apps/agentgateway/`, namespace `agentgateway-system` | 1 |
| ToolHive operator + CRDs (OCI chart `ghcr.io/stacklok/toolhive`) | `apps/toolhive/`, namespace `toolhive-system` | 1 |
| Gateway, route, backend, API-key policy, the MCP servers, NetworkPolicies | `apps/mcp/`, namespace `mcp` | 2 |
| Tailnet Ingress `mcp` | `apps/tailscale-operator/manifests/ingresses.yaml` | 4 |

**Tools (prefixed by server):** `victoriametrics_*` (instant and range queries, metrics, labels, alerts, rules, cardinality),
`opensearch_*` (search, aggregations, mappings, cluster health over `logs-*`), `kubernetes_*` (resources, pod logs, events,
node and pod usage, Argo CD Applications), `temporal_*` (namespaces, workflows, history).

**How it stays read-only:** at the source. OpenSearch: user `mcp` with role `mcp-reader` (read and monitor on `logs-*` only,
`apps/opensearch/manifests/users.yaml`). Kubernetes: ServiceAccount `kubernetes-mcp` bound to `view` plus `kubernetes-mcp-read`
(no Secrets, no exec). VictoriaMetrics: egress only to vmselect. Temporal: the server is read-only unless `allow_writes` is
set, which it is not. Each server's own read-only setting is only a second line.

**Credentials (Ansible-seeded, no new Vault entries):** `mcp-gateway-api-keys` (key `agent`) and `opensearch-mcp-credentials` are
derived from `temporal_db_password` in `group_vars/all/cluster_secrets.yaml`, so `make deploy-secrets` must run before the first sync.
Fetch the agent's key: `kubectl -n mcp get secret mcp-gateway-api-keys -o jsonpath='{.data.agent}' | base64 -d`. Add a client by
adding a line under that Secret's `stringData` (one key per client revokes independently).

**Using it** (Claude Code; other clients take the same URL and header):
```bash
claude mcp add --transport http cluster https://mcp.<tailnet>.ts.net/mcp \
  --header "Authorization: Bearer $(kubectl -n mcp get secret mcp-gateway-api-keys -o jsonpath='{.data.agent}' | base64 -d)"
```

**Tailnet access:** the Ingress is reachable by any tailnet device the policy lets reach the `tag:k8s` ingress proxies. To limit it
to specific devices, add a grant in the live tailnet policy (this repo's `terraform/tailscale/policy.hujson` is only a starter until
`make tf-export-policy` has been run): source your agent device or a tag such as `tag:agent`, destination the `mcp` service.

**Applying the change (first deploy), in order:** (1) `make deploy-argocd` (the AppProject gains the two OCI chart sources and three
namespaces), (2) `make deploy-secrets`, (3) push and hard-refresh Argo CD. Memory is tight on the Pi 5 storage nodes; the
operators and servers add roughly 800 MiB of memory requests in total (controller x2, operator, gateway x2, and a proxy plus a server per
MCP server, the OpenSearch one the largest).

**Verified on first deploy (2026-12-13):** all four servers answer through the gateway (48 tools); no key is a 401; the Ingress
backend Service is `mcp` port 8080 and the gateway pods carry the `gateway-name=mcp` label the NetworkPolicy selects; the `mcp`
OpenSearch user can read `logs-*` and cluster health and gets 403 on other indices, the security API and index create/delete;
Secrets are refused by the Kubernetes server. ToolHive creates a proxy Deployment (`<name>`, container `toolhive`) and a server
StatefulSet (`<name>-0`, container `mcp`) per server; only `toolhive-name=<name>` is on both, so select on that.

**Known gaps:**
- The OpenSearch server has no published image. It runs the pinned `uv` image and installs `opensearch-mcp-server-py` from PyPI at
  start (needs egress `mcp-opensearch-pypi`, about 30 seconds). TODO: build an image and serve it through Zot.
- Temporal's only namespace today is `temporal-system`; the `home` target names `default`, which does not exist yet, so
  `temporal_check_connection` reports the namespace as not found. TODO: point it at the first application namespace.
- The VictoriaMetrics server builds a documentation index in memory at start (it was OOMKilled at 128Mi; limit is now 384Mi).
- Gateway and ToolHive proxy pod metrics are not scraped yet (only the agentgateway controller is).
- Argo CD's own MCP server was not added: the Kubernetes server reads `Application` resources instead.

**Troubleshooting:**
```bash
kubectl -n mcp get gateway,httproute,agentgatewaybackend,agentgatewaypolicy,mcpserver
kubectl -n mcp get pods -l app.kubernetes.io/instance=<server>     # proxy (container toolhive) and server (container mcp)
kubectl -n mcp logs <pod> -c mcp                                   # the MCP server itself
kubectl -n agentgateway-system logs deploy/agentgateway            # controller: why a Gateway is not Programmed
```
A 401 from the gateway is the API key; a 503 on one server's tools only is that server (the backend fails open, so the others keep working).

## Availability and node maintenance

The model and the rules for new workloads: [ADR 0007](adr/0007-one-node-at-a-time-availability-model.md). Procedure:
[Node Maintenance](#node-maintenance).

**What happens when one node is drained** (config in parentheses):
| Component | Behaviour |
|---|---|
| Postgres primary | Evicted (no PDB: `enablePDB: false`); CNPG promotes the replica and re-creates the old primary on another node. `smartShutdownTimeout: 10` so the primary shuts down fast and the failover isn't delayed by the 180s default |
| Postgres replica | Evicted and rescheduled elsewhere (required anti-affinity keeps it off the primary's node); its Longhorn volume follows |
| CNPG operator | 2 replicas, leader-elected - the standby can promote even if the active one was on the drained node |
| PgBouncer poolers (rw, ro) | 2 each on different nodes + PDB |
| Longhorn | `nodeDrainPolicy: block-if-contains-last-replica`: a node can be drained while every volume has a second healthy replica; Longhorn refuses a second concurrent node. CSI controllers run 2 replicas |
| Blocky (LAN DNS) | 1 replica: a drain reschedules it, ~10-30s gap in which LAN DNS is down (accepted; flip to 2 replicas with anti-affinity + a PDB to remove it). Updates start the new pod first (`RollingUpdate`, surge 1) and it is readiness-gated |
| VictoriaMetrics | Ingestion and queries continue with either node out ([ADR 0012](adr/0012-victoriametrics-metrics-store.md)) |
| Tailscale ingress proxies | 2, required anti-affinity + PDB |
| Redis caches (2 clusters) | master/replica and the 3 sentinels each on different nodes, PDB `maxUnavailable: 1` (keeps sentinel quorum) |
| shairport-sync (audio node) | 1 replica, only schedulable on `rpi-3bplus-1`; a drain of that node stops AirPlay until it returns |
| Bifrost, Homepage | 1 replica each (stateless - state is in Postgres/Redis); a drain reschedules them, gaps of roughly 1-2 min, 30-90s and 10-30s (Pi start-up, plus an image pull on a node that hasn't run them) |

**Accepted blips** (single replica by design; recover when the pod reschedules, typically under a minute or two):
Blocky, Bifrost and Homepage, Open WebUI and WhoDB (RWO volume), SearXNG, Temporal (all services), Argo CD, and the other
operators. None are on a path that other workloads need to keep running.

**Known gaps** (not yet addressed):
- **CoreDNS** is a single replica managed by k3s - draining its node blips cluster-internal DNS. Scaling it with
  `kubectl scale` works but k3s can reset it on an upgrade; the durable fixes are disabling the k3s addon and
  running your own, or an Ansible step that re-asserts the replica count.
- **API endpoint**: agents, the Ansible-installed agent kubeconfig, and your laptop's kubeconfig point at the first
  server (`rpi-5-1`). While it is down, `kubectl` from those places fails - run it from another control-plane node.
  A stable endpoint (kube-vip / a DNS name over all three servers) would fix this.
- **LAN DNS clients** should be given at least two node IPs: Blocky is reachable on every node IP, and a rebooting
  node's IP stops answering.
- **Not yet verified on the live cluster**: the real write-outage time when the primary's node is drained. Test:
  run a write loop through `postgres-pooler-rw`, drain the primary's node, and measure the gap.

## Exposing UIs via Tailscale Operator

What is exposed, and the exceptions: [ADR 0011](adr/0011-cluster-internal-by-default-tailnet-for-access.md).
The operator, ProxyGroup and Ingresses are in `apps/tailscale-operator/`; Ansible only seeds the OAuth Secret.

This is the in-cluster operator; the Tailscale client on each node is covered in the [tailscale role](../roles/tailscale/README.md).

### One-time tailnet setup (do this before deploying)

Follow the [Terraform guide](../terraform/tailscale/README.md) and seed the operator credentials during [setup](../README.md#setup-one-time). The policy must auto-approve services advertised by `tag:k8s`. Without approval the operator can register a service whose hostname never resolves.

### Deploying

Seed the OAuth Secret (the only Ansible-driven step left — Argo CD handles the actual operator install and
Ingresses once it's bootstrapped, see [GitOps (Argo CD)](#gitops-argo-cd)):
```bash
ansible-playbook site.yml -i inventory.dist -t secrets --ask-vault-pass
```

### Access URLs

Replace `<tailnet>` with your tailnet's `.ts.net` domain — find it via the admin console's DNS tab, or
just run `tailscale status` on any device already in the tailnet (it's the suffix on every device's
hostname shown there):

| Service | URL |
|---|---|
| Homepage (links to everything below) | `https://home.<tailnet>.ts.net` |
| Grafana | `https://grafana.<tailnet>.ts.net` |
| Alertmanager | `https://alertmanager.<tailnet>.ts.net` |
| VictoriaMetrics | `https://victoriametrics.<tailnet>.ts.net/select/0/vmui/` |
| VictoriaLogs | scaled to zero (Ingress disabled) |
| Zot (image registry) | `https://zot.<tailnet>.ts.net` |
| OpenSearch Dashboards | `https://opensearch.<tailnet>.ts.net` |
| Longhorn | `https://longhorn.<tailnet>.ts.net` |
| Blocky (`/metrics`) | `https://blocky.<tailnet>.ts.net` |
| SearXNG | `https://search.<tailnet>.ts.net` |
| Temporal Web UI | `https://temporal.<tailnet>.ts.net` |
| Argo CD | `https://argocd.<tailnet>.ts.net` |
| Open WebUI | scaled to zero (Ingress disabled) |
| WhoDB | `https://whodb.<tailnet>.ts.net` |
| Bifrost | `https://bifrost.<tailnet>.ts.net` |
| Flagsmith | scaled to zero (Ingress disabled) |
| Ladder (paywall-bypass proxy) | `https://ladder.<tailnet>.ts.net` |
| MCP gateway (agents; API key required) | `https://mcp.<tailnet>.ts.net/mcp` |

Confirmed working from a phone with the Tailscale app active. If you test from a **Mac terminal or
Safari** and it doesn't resolve, see the Troubleshooting note below before assuming the deployment is
broken — there's a known, unrelated local-resolver quirk that can affect just that one machine.

### Configuration

- **Application**: `apps/tailscale-operator/` — `values.yaml` (chart values, oauth
  deliberately left unset) and `manifests/` (the `ProxyGroup` plus one `Ingress` per exposed UI, sharing
  a single ProxyGroup, `ingress-proxies`, 2 replicas for HA, instead of one proxy pod per service).
- **Secret**: the `operator-oauth` Secret the chart expects to find pre-created is one entry in the
  generic `k8s_secrets` role's list (`group_vars/all/cluster_secrets.yaml`) — see
  [Secrets bridge](#gitops-argo-cd).
- To add another service later, add an `Ingress` to `apps/tailscale-operator/manifests/ingresses.yaml`
  and commit — no Ansible run needed, Argo CD picks it up on its own.
- **Proxy connectivity metrics**: `manifests/proxyclass.yaml` (a `ProxyClass` with `spec.metrics.enable:
  true`, referenced by `manifests/proxygroup.yaml`'s `spec.proxyClass`) makes the `ingress-proxies` pods
  serve Tailscale connectivity metrics (bytes in/out, peer status - the `tailscaled` daemon's own stats,
  **not** operator-reconciliation metrics - this chart has no toggle for the latter at all, confirmed via
  `helm template`) at a `ingress-proxies-metrics` Service, scraped by `manifests/vmservicescrape.yaml`. No
  compatible Grafana dashboard exists - the one candidate found (24177) polls the Tailscale *admin API*,
  a different data source entirely, and would just show empty panels.

### Troubleshooting

```bash
kubectl -n tailscale get pods
kubectl -n tailscale logs deployment/operator
kubectl -n tailscale get proxygroup ingress-proxies -o yaml   # check status.conditions
kubectl -n monitoring get ingress grafana -o yaml             # check .metadata.annotations, .status
```
(`tailscale.com/proxy-group` is set as an **annotation**, not a label — `kubectl ... -l` won't match it.)

**Service registers but never becomes reachable** — `tailscale service list` (run from any tailnet
device, or `kubectl -n tailscale exec ingress-proxies-0 -c tailscale -- tailscale service list`) shows
the hostname with a real IP, but the hostname never resolves and the proxy's own
`tailscale cert <hostname>` fails with `invalid domain "...": must be one of [...]`. This means the
`autoApprovers.services` block (`terraform/tailscale/policy.hujson`) is missing or wasn't saved before the Ingress was created.
Add it, then restart the proxy pods to force them to pick up the new authorization immediately rather
than wait for their own poll cycle:
```bash
kubectl -n tailscale rollout restart statefulset ingress-proxies
```

**Works on phone, not from a Mac terminal/Safari** — a known, per-machine macOS quirk, not a deployment
problem. Confirm the deployment is actually fine first: `tailscale service list` shows the service, and
connecting by the Service's virtual IP directly (bypassing DNS) succeeds —
`curl -k --resolve <hostname>:443:<service-ip> https://<hostname>/`. If that works but the plain hostname
doesn't, it's an isolated DNS-resolution issue on that one Mac (a flaky `mDNSResponder` state, not a
scutil/config problem — `scutil --dns` will show the split-DNS entry as present and "Reachable" even
while it's broken). Try `sudo dscacheutil -flushcache && sudo killall -HUP mDNSResponder` and retest
after a few minutes; if it's still broken, it doesn't indicate anything wrong with the actual
deployment — test from any other device on the tailnet instead.

If an Ingress never gets a tailnet hostname at all (not even a pending Service registration), check the
operator's logs for OAuth/ACL errors first — the most common cause is the `tag:k8s-operator`/`tag:k8s`
`tagOwners` entries not being present yet.

## Cluster Configuration

### K3S Version

`k3s_version` and `k3s_release_channel` are in `group_vars/k3s_cluster/k3s.yaml`. Releases:
https://github.com/k3s-io/k3s/releases

### K3S server memory

The three servers (`rpi-5-1/2/3`) each run the API server, etcd, scheduler, controller manager and kubelet in one `k3s-server`
process: 2.4-3.5 GiB of the node's 8 GiB (mostly the API server's cache of every object; the Trivy report kinds and the CRD count
were the biggest contributors). Two settings in `group_vars/server/main.yaml` limit what it costs the workloads:

- `kubelet-arg`: `kube-reserved` (1Gi, 250m CPU), `system-reserved` (512Mi) and `eviction-hard` (`memory.available<300Mi`). Subtracted
  from the node's allocatable memory, so the scheduler stops counting the control plane's memory as free. Not a cgroup limit:
  nothing running is killed by it. It was sized to fit what was already requested on the servers; raise `kube-reserved` toward 2Gi once
  the heavy pods (`vmstorage`, OpenSearch) have moved to `rpi-5-4`/`rpi-5-5`.
- `k3s_server_service_envs` (`GOMEMLIMIT=2400MiB`): Go's soft memory target for the k3s process, written to
  `/etc/systemd/system/k3s.service.env` by `roles/k3s_rolling_upgrade/tasks/node.yml`. It is a GC target, not a cap; if k3s CPU rises
  noticeably, raise it.

Both are applied by `make reconfigure-k3s` (rolling, one server at a time; `kubectl` from the laptop fails while `rpi-5-1`, the pinned
API endpoint, restarts). Check afterwards: `ps -C k3s-server -o rss=` on each server, `kubectl describe node <n> | grep -A8 Allocated`, and
that pods stay scheduled.

### K3S Join Token

The cluster uses a pre-shared token in `group_vars/all/main.yaml` (encrypted with Ansible Vault):

```yaml
k3s_join_token: !vault |
  $ANSIBLE_VAULT;1.1;AES256
  ...
```

To update:

```bash
ansible-vault encrypt_string --stdin-name <name>
```

### Network Ports

- **API Server Port**: 6443
- **Kubelet Port**: 10250
- **Service NodePort Range**: 30000-32767

Update `inventory.dist` if your network differs.

### Secrets & Variables

See the [setup guide](../README.md#setup-one-time) for inline Vault encryption and the [cluster mappings](../group_vars/all/cluster_secrets.yaml) for consumers. To update a seeded value, replace its encrypted block and run `make deploy-secrets`. Host-only values take effect through their consuming role.

To change the vault PASSWORD itself, decrypt every value with the old one and re-encrypt it with the new one (each is its own block).

## Troubleshooting

### Node Fails to Join Cluster

```bash
ssh ansible@rpi-5-1
sudo journalctl -u k3s-agent -f
```

Common issues:
- **Token mismatch**: Verify `k3s_join_token` in `group_vars/all/main.yaml`
- **Server unreachable**: Check server IP in `group_vars/k3s_cluster/k3s.yaml`
- **Port blocked**: Ensure port 6443 is open between nodes

### System Pods Not Running

```bash
ssh ansible@rpi-5-1
sudo kubectl describe pod <pod-name> -n kube-system
sudo kubectl logs <pod-name> -n kube-system
```

### K3S Service Won't Start

Reset k3s on the problematic node:

```bash
ssh ansible@<node>
sudo systemctl stop k3s k3s-agent 2>/dev/null
sudo /usr/local/bin/k3s-uninstall.sh 2>/dev/null
sudo rm -rf /etc/rancher/k3s /var/lib/rancher/k3s
```

Then re-run: `make deploy` or `make deploy-k3s`

### Can't SSH as User

```bash
# Check if user exists
ssh ansible@rpi-4b-1
id jdurbin

# Check SSH key is installed
cat /home/jdurbin/.ssh/authorized_keys

# Check file permissions
ls -la /home/jdurbin/.ssh/
```

### Sudo Asks for Password

```bash
# Check user is in adm group
id jdurbin

# Check sudoers file
sudo cat /etc/sudoers.d/adm-passwordless
```

### Helm Reports "Upgrade Complete" But a Resource Is Missing/Stuck

This is a known Helm limitation (not specific to this repo or to Ansible) — see
[helm/helm#30819](https://github.com/helm/helm/issues/30819) and
[helm/helm#12021](https://github.com/helm/helm/issues/12021). Helm's three-way merge patch can, in some
cases, report a successful upgrade while silently failing to reconcile a resource back into the cluster —
most commonly after that resource was deleted or modified out-of-band (e.g. `kubectl delete daemonset ...`).

The `helm_drift_check` role now only runs after Argo CD's own chart install (the one Helm release Ansible
still manages directly) and checks whether every resource in its current manifest actually exists live.
For every other chart (Longhorn, VictoriaMetrics, OpenSearch, Blocky, SearXNG, redis-operator,
WhoDB, CloudNativePG, Tailscale Operator), this
class of drift can't happen anymore in practice — Argo CD's continuous reconciliation would just re-apply
the missing resource on its next sync — but for the Argo CD install itself, if it detects drift, the
playbook **fails with the exact recovery command to run** (a `helm upgrade` invoked directly rather than
through Ansible, which resolves it):

```bash
export KUBECONFIG=~/.kube/config_rpi
helm get values <release> -n <namespace> -o yaml > /tmp/<release>-values.yaml
helm upgrade <release> <chart-ref> -n <namespace> -f /tmp/<release>-values.yaml
```

### Ansible Vault Password Errors

```bash
ansible localhost -e @group_vars/all/main.yaml --ask-vault-pass -m debug -a var=<name>
```

## Advanced Commands

### Target Specific Groups

```bash
# Only run on k3s servers
ansible-playbook site.yml -i inventory.dist --ask-vault-pass --limit server

# Only run on k3s agents
ansible-playbook site.yml -i inventory.dist --ask-vault-pass --limit agent

# Only run on the Pi 4B nodes (limit by name: the pi4 group only exists once the run has started)
ansible-playbook site.yml -i inventory.dist --ask-vault-pass --limit 'rpi-4b-*'
```

### K3S Management Playbooks

```bash
# Upgrade k3s: bump k3s_version in group_vars/k3s_cluster/k3s.yaml, then
# `make deploy` / `make deploy-k3s` leave a node alone when its k3s is already the target version and running
# (the vendored k3s-ansible roles reinstall and restart on every run, all servers at once); add `-e k3s_force=true`
# to the ansible-playbook call to run them on every node anyway.
make upgrade-k3s    # = ansible-playbook upgrade-k3s.yml -i inventory.dist --ask-vault-pass (roles/k3s_rolling_upgrade)
# Server settings (group_vars/server/main.yaml: disable traefik, secrets encryption, control-plane
# metrics): after changing them, `make reconfigure-k3s` restarts the servers one at a time and, with
# secrets-encryption newly turned on, re-encrypts the Secrets already stored in etcd.
# Checks the cluster is healthy, takes an etcd snapshot, then upgrades the servers and the
# agents ONE node at a time, waiting for each to be Ready on the new version and for Longhorn
# to be healthy again; stops if a node doesn't come back; skips nodes already on the target
# (safe to re-run). Don't use k3s-ansible/playbooks/upgrade.yml directly: it restarts every
# agent at once with no health checks.

# Reset k3s cluster (removes all k3s installations)
ansible-playbook k3s-ansible/playbooks/reset.yml -i inventory.dist --ask-vault-pass

# Reboot all cluster nodes
ansible-playbook k3s-ansible/playbooks/reboot.yml -i inventory.dist --ask-vault-pass
```

### Gather Node Facts

```bash
# Get facts from specific node
ansible rpi-4b-1 -m setup -i inventory.dist

# Get facts from all servers
ansible server -m setup -i inventory.dist
```

## References

- [k3s Documentation](https://docs.k3s.io/)
- [k3s-ansible GitHub](https://github.com/k3s-io/k3s-ansible)
- [Ansible Documentation](https://docs.ansible.com/)
- [Raspberry Pi Documentation](https://www.raspberrypi.org/documentation/)
- [Tailscale Documentation](https://tailscale.com/kb/)
- [Tailscale Admin Panel](https://login.tailscale.com/admin)

## Contributing

This is a personal infrastructure project. Feel free to adapt for your own use.
