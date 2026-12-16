---
name: add-app
description: Add a new application to the cluster through Argo CD (Application, values, NetworkPolicy, scrape, ingress, secrets). Use when asked to deploy a new service.
---

# Add an app

Copy the closest existing app (`apps/blocky` for a bjw-s `app-template` service, `apps/bifrost` for a chart with Postgres).

For a design or review, report the required files and prerequisites and stop there. For deployment, check the chart and Git source URLs against `sourceRepos` and the namespace against `destinations` in `roles/argocd/templates/appproject.yaml.j2`. If either list changes, apply it with `make deploy-argocd` before the first sync.

1. `apps/<name>/application.yaml`: multi-source (chart; `ref: values` source of this repo; `path: apps/<name>/manifests`), `project: home-pi`,
   `CreateNamespace=true`, `automated: {selfHeal, prune}`, retry block. Set the `sync-wave` (ADR 0008): 2 normally; later if it needs another
   namespace or CRD from a wave-2/3 app. A CR and its CRD must be in different Applications.
2. `values.yaml`: pinned image tag (no `latest`), resource requests/limits sized for a Pi, readiness probe, no credentials inline.
3. Availability (ADR 0007): if on a request path and stateless, 2 replicas + required hostname anti-affinity + PDB (`maxUnavailable: 1`).
   No `nodeSelector` unless needed (`pi5=true` for heavy things; keep jemalloc builds made for 4K pages off Pi 5).
4. Telemetry (ADR 0006): find and disable update checks/analytics in values; add to the table in `docs/REFERENCE.md#telemetry-and-phone-home`.
5. `manifests/networkpolicy.yaml`: egress-only, allow DNS to kube-dns, only the namespaces/ports it needs (e.g. `postgres` pooler on 5432),
   no broad internet unless required. Add ingress allowances for Tailscale proxies if exposed.
6. Metrics: `manifests/vmservicescrape.yaml` or `vmpodscrape.yaml` (needs victoria-metrics CRDs, so wave >= 2).
7. Secrets: add Vault values, an entry in `group_vars/all/cluster_secrets.yaml`, reference by name; `make deploy-secrets` before the first sync (ADR 0002).
8. Database: use skill `postgres-database`.
9. UI exposure: add an `Ingress` (`ingressClassName: tailscale`, annotation `tailscale.com/proxy-group: ingress-proxies`) to `apps/tailscale-operator/manifests/ingresses.yaml`
   (wave 4, after the namespace exists; headless Services need a ClusterIP Service in front), and a link in `apps/homepage/values.yaml`.
10. Docs: add a section to `docs/REFERENCE.md`, any exposed URL to its Access URLs table, and an ADR if a non-obvious decision was made.
11. Commit to master, push, hard-refresh Argo CD, confirm `Synced/Healthy` and check logs for denied egress.
