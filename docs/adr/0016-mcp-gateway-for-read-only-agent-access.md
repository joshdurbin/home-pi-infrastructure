# 0016. A read-only MCP gateway gives agents access to cluster data

Status: accepted

Date: 2026-12-13

## Context

An AI agent should be able to read what the cluster knows about itself (metrics, logs, Kubernetes state, Temporal workflows) without being handed credentials that can change anything, and without being given the admin logins of the systems that hold that data. The MCP (Model Context Protocol) servers that exist for these systems are separate projects with different transports, flags and trust models.

## Decision

Run MCP servers in the `mcp` namespace, behind one gateway, reachable only over the tailnet. In line with [ADR 0015](0015-production-like-practice-is-the-point.md) and [ADR 0013](0013-prefer-operators.md), both layers are operator-managed:

- **agentgateway**, in its Kubernetes-controller mode (Gateway API), is the single entry point: one `Gateway`, one `HTTPRoute`, one `AgentgatewayBackend` that federates the servers behind `/mcp` with tool names prefixed by server. It requires an API key (`AgentgatewayPolicy`) on top of the tailnet. The Service is ClusterIP and the only exposure is the `mcp` tailnet Ingress ([ADR 0011](0011-cluster-internal-by-default-tailnet-for-access.md)).
- **ToolHive** (Stacklok) runs the servers: each is an `MCPServer` resource, and the operator creates the proxy and server Deployments.
- Gateway API CRDs (vendored, v1.7.0), the agentgateway controller and the ToolHive operator are separate Applications at waves 0 and 1; the Gateway and servers are one Application at wave 2 ([ADR 0008](0008-sync-waves-and-split-applications.md)).

Servers: VictoriaMetrics (metrics), OpenSearch (logs), Kubernetes (including Argo CD Applications), Temporal.

**Read-only is enforced at the data source, not in the MCP server.** The OpenSearch server logs in as a user whose role can only read and monitor `logs-*`; the Kubernetes server's ServiceAccount is bound to `view` plus a small read-only ClusterRole (no Secrets, no exec); the VictoriaMetrics server can reach only vmselect (NetworkPolicy); Temporal's server is read-only by default. Each server's own read-only switch is a second line. Egress NetworkPolicies limit each server to its one target ([ADR 0006](0006-telemetry-opt-out-and-egress-policies.md)).

## Alternatives not taken

- **VictoriaLogs MCP**: VictoriaLogs is scaled to zero ([ADR 0009](0009-opensearch-shared-log-and-search-store.md)); logs are in OpenSearch.
- **A separate Argo CD MCP server**: it needs an Argo CD account token created by hand and stored in the Vault. The Kubernetes server reads `Application` resources instead, which covers sync and health state.
- **Grafana MCP**: Grafana runs with anonymous Admin access, so read-only could only be enforced by a tool allowlist, and the data it would add is already reachable through the VictoriaMetrics server.
- **agentgateway in standalone mode** (static config, no controller): lighter, but not the operator-managed form the previous two ADRs prefer.

## Consequences

Four more Applications' worth of components (CRDs, two operators, the gateway) on Pis that run close to their memory limits; the MCP servers add a proxy and a server pod each. MCP servers are single replicas: they are not on a path that serves other workloads, and the gateway (two replicas, anti-affinity, PDB) is what clients see. The OpenSearch server has no published container image, so it installs its pinned package from PyPI at pod start and has an egress rule for it (see the file for the TODO to replace it). The Temporal server is pre-release (0.0.x) and runs over stdio, serving one client at a time. API keys and the OpenSearch password are derived from an existing Vault secret ([ADR 0002](0002-secrets-bridge-vault-to-cluster.md)), so rotating that secret rotates them.

## Evidence

[`apps/mcp/`](../../apps/mcp/), [`apps/agentgateway/`](../../apps/agentgateway/), [`apps/toolhive/`](../../apps/toolhive/), [`apps/gateway-api/`](../../apps/gateway-api/); [reference](../REFERENCE.md#mcp-gateway-agent-access).
