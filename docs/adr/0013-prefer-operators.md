# 0013. Prefer operators for managing cluster resources

Status: accepted

Date: 2026-09-28 (reconstructed)

## Context

Stateful and multi-part services need ongoing work such as failover, rolling restarts and user or index management. Plain charts leave that to hand-written jobs and manual steps.

## Decision

Where a suitable operator exists, use it and declare the service's resources as custom resources in `apps/`. A plain chart or manifest is used where there is no suitable operator.

In use: VictoriaMetrics, OpenSearch, CloudNativePG (Postgres and PgBouncer), OT-Container-Kit Redis, Tailscale, Trivy and ProxySQL (scaled to zero). Longhorn manages its volumes through its own controllers and CRDs.

Other services, including Grafana, Vector, Temporal, Blocky and Zot, run from charts or manifests. No evaluation of operators for them is recorded.

## Consequences

Operators and their CRDs must be installed before the resources that use them ([ADR 0008](0008-sync-waves-and-split-applications.md)). Behaviour depends on the operator: for example, OpenSearch data-node draining is off because it cannot complete with two data nodes. Each operator is one more component to upgrade.

## Evidence

`302936e` (CloudNativePG chosen over a hand-assembled Patroni setup), `e205cc0` (Redis operator), `c191f79` (OpenSearch operator replaces the plain chart and a curl Job).
