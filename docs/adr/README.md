# Architecture Decision Records

Short records of decisions whose reasons are not obvious from the code. Reconstructed from commit history and
`docs/REFERENCE.md`; each record cites the commits that establish it. Superseded ADRs stay, with their status changed.

Template:

```
# NNNN. Title
Status: accepted | superseded by NNNN | deprecated
Date: YYYY-MM-DD (approximate when reconstructed)
## Context
## Decision
## Consequences
## Evidence (decision commit and implementation or runbook link)
```

| # | Decision | Status |
|---|---|---|
| [0001](0001-ansible-bootstraps-argocd-owns-apps.md) | Ansible for machines, Argo CD (app-of-apps, one repo) for workloads | accepted |
| [0002](0002-secrets-bridge-vault-to-cluster.md) | Secrets: Ansible Vault seeded into the cluster, never in `apps/` | accepted |
| [0003](0003-longhorn-storage-on-two-pi5-nodes.md) | Longhorn replicas only on two Pi 5 storage nodes; PVCs are network-bound | accepted |
| [0004](0004-postgres-cnpg-with-pgbouncer.md) | Postgres via CloudNativePG with PgBouncer poolers; ProxySQL rolled back | accepted |
| [0005](0005-zot-pull-through-cache.md) | In-cluster Zot pull-through cache with fallback to upstream | accepted |
| [0006](0006-telemetry-opt-out-and-egress-policies.md) | No telemetry; opt-outs in git plus egress NetworkPolicies | accepted |
| [0007](0007-one-node-at-a-time-availability-model.md) | Availability model: survive exactly one node out | accepted |
| [0008](0008-sync-waves-and-split-applications.md) | Sync waves and splitting Applications around CRDs | accepted |
| [0009](0009-opensearch-shared-log-and-search-store.md) | OpenSearch for log indexing and search, two data nodes (VictoriaLogs scaled to zero) | accepted |
| [0010](0010-tailscale-ownership.md) | Tailscale ownership across Terraform, Ansible and Argo CD | accepted |
| [0011](0011-cluster-internal-by-default-tailnet-for-access.md) | Cluster-internal by default; APIs and UIs exposed on the tailnet | accepted |
| [0012](0012-victoriametrics-metrics-store.md) | VictoriaMetrics for metrics: 7 days, two copies on separate nodes | accepted |
| [0013](0013-prefer-operators.md) | Prefer operators for managing cluster resources | accepted |
| [0014](0014-grafana-metrics-dashboards.md) | Grafana for metrics dashboards, not logs | accepted |
| [0015](0015-production-like-practice-is-the-point.md) | The cluster exists to practise production-like operation | accepted |
| [0016](0016-mcp-gateway-for-read-only-agent-access.md) | A read-only MCP gateway (agentgateway + ToolHive) gives agents access to cluster data | accepted |
