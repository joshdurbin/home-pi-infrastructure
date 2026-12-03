# Working in this repository

Home k3s cluster on Raspberry Pis (9 nodes: 5x Pi 5, 3x Pi 4B, 1x Pi 3B+ audio node).
Ansible bootstraps the cluster and seeds Secrets. Argo CD reconciles workload Applications. Terraform manages the tailnet.
Start with [README.md](README.md) (setup, make targets); deep per-app detail is in
[docs/REFERENCE.md](docs/REFERENCE.md); operator and day-to-day
procedures are in [docs/OPERATIONS.md](docs/OPERATIONS.md). Decisions and their reasons: [docs/adr/](docs/adr/README.md).

## Layout

- `apps/<name>/application.yaml` - an Argo CD `Application` (multi-source: upstream chart + `values.yaml` from this
  repo + optional `manifests/` for NetworkPolicies, scrapes, Ingresses). Only `apps/` is read by Argo CD.
- `roles/`, `group_vars/`, `host_vars/`, `*.yml` playbooks, `inventory.dist` - Ansible. Ansible never reads `apps/`.
- `group_vars/all/main.yaml` - Vault-encrypted values (inline `!vault` per value). `group_vars/all/cluster_secrets.yaml`
  - the list of Secrets/ConfigMaps seeded into the cluster.
- `terraform/tailscale` - tailnet policy and OAuth clients. `scripts/` - helper scripts.

## Rules

- For reviews and plans, report findings. For local edits, validate the changed files. Push or run deployment commands when deployment is in scope.
- Commit straight to `master`; do not branch unless asked.
- After every push, hard-refresh Argo CD (`kubectl -n argocd annotate applications --all argocd.argoproj.io/refresh=hard --overwrite`).
- Argo CD has `selfHeal` and `prune` on: do not fix things with `kubectl apply/edit`; change git. `kubectl` is for reads
  and for the few documented one-offs (see REFERENCE.md).
- Never put credentials in `apps/`. Add the value to the Vault, add an entry to `cluster_secrets.yaml`, reference the
  Secret by name, run `make deploy-secrets` ([ADR 0002](docs/adr/0002-secrets-bridge-vault-to-cluster.md)).
  Trim vaulted values: a trailing newline has broken logins twice.
- Pin image tags (no `:latest`; the Zot cache never rechecks a cached tag). Pin by digest where upstream re-pushes tags
  ([ADR 0005](docs/adr/0005-zot-pull-through-cache.md)).
- Every new service: opt out of telemetry/update checks in git and add an egress NetworkPolicy
  ([ADR 0006](docs/adr/0006-telemetry-opt-out-and-egress-policies.md)).
- Design for losing exactly one node ([ADR 0007](docs/adr/0007-one-node-at-a-time-availability-model.md)): stateless request-path
  services get 2 replicas, required hostname anti-affinity, a PDB and a readiness probe.
- Expose UIs and external APIs only through tailnet Ingresses ([ADR 0011](docs/adr/0011-cluster-internal-by-default-tailnet-for-access.md)).
- Metrics go to VictoriaMetrics and its dashboards to Grafana; logs go to OpenSearch
  ([ADR 0009](docs/adr/0009-opensearch-shared-log-and-search-store.md), [0012](docs/adr/0012-victoriametrics-metrics-store.md),
  [0014](docs/adr/0014-grafana-metrics-dashboards.md)).
- Prefer an operator where a suitable one exists ([ADR 0013](docs/adr/0013-prefer-operators.md)).
- Respect `sync-wave` ordering; CRD providers and consumers go in separate Applications
  ([ADR 0008](docs/adr/0008-sync-waves-and-split-applications.md)).
- Hardware facts that bite: ProxySQL (jemalloc) aborts on Pi 5 16K pages; Pi 4B/3B+ disks are too slow for etcd/storage.
- Output style: short replies; label WARNING and TODO on their own lines.

## Common commands

`make status` / `make verify` (cluster + Argo health), `make deploy-secrets`, `make deploy-argocd`,
`make deploy-registries`, `make upgrade-k3s`, `make deploy-dashboards`. Use `make syntax-check` for playbook syntax and `make help` for all targets.
Vault commands use `ansible-vault encrypt_string`, not `edit`/`view`.

## Change workflows

[bump-versions](.agents/skills/bump-versions/SKILL.md) (dependency/image updates + Trivy), [add-app](.agents/skills/add-app/SKILL.md) (new Argo CD app), [upgrade-k3s](.agents/skills/upgrade-k3s/SKILL.md) (rolling k3s upgrade),
[postgres-database](.agents/skills/postgres-database/SKILL.md) (new database/role on the shared cluster),
[resize-pvc](.agents/skills/resize-pvc/SKILL.md) (grow a volume),
[patch-nodes](.agents/skills/patch-nodes/SKILL.md) (OS updates and reboots), [remove-app](.agents/skills/remove-app/SKILL.md),
[restore-etcd](.agents/skills/restore-etcd/SKILL.md) (untested disaster recovery).

## Gotchas learned the hard way

- Longhorn data replicas live only on `storage=true` nodes (`rpi-5-1`, `rpi-5-5`); verify with `kubectl get nodes -L storage`. PVCs are
  network-bound ([ADR 0003](docs/adr/0003-longhorn-storage-on-two-pi5-nodes.md)).
- Argo CD excludes Endpoints; use `VMStaticScrape` for control-plane metrics.
- OOMKilled on Pi workloads is common after outages (vminsert, vmstorage, Trivy, Flagsmith task processor): raise memory first.
- Longhorn `defaultSettings` apply only on first install; patch live settings for existing clusters.
