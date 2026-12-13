# 0013. Prefer operators for managing cluster resources

Status: accepted

Date: 2026-09-28 (reconstructed); amended 2026-12-13

## Context

Stateful and multi-part services need ongoing work such as failover, rolling restarts and user or index management. Plain charts leave that to hand-written jobs and manual steps. This cluster exists to practise production-like operation ([ADR 0015](0015-production-like-practice-is-the-point.md)), and operators are how production Kubernetes platforms run stateful services.

## Decision

Operators are the default and are preferred wherever one is available. Where a suitable operator exists, use it and declare the service's resources as custom resources in `apps/`, even if a plain chart would be simpler to run. A plain chart or manifest is used only where there is no suitable operator, or where the operator cannot run on this hardware. Record that reason in the app's `application.yaml` or an ADR.

This applies to new services and to reviews of existing ones: an app on a plain chart with an available operator is a candidate to migrate.

In use: VictoriaMetrics, OpenSearch, CloudNativePG (Postgres and PgBouncer), OT-Container-Kit Redis, Tailscale, Trivy and ProxySQL (scaled to zero). Longhorn manages its volumes through its own controllers and CRDs.

Other services, including Grafana, Vector, Temporal, Blocky and Zot, run from charts or manifests. No evaluation of operators for them is recorded.

TODO: evaluate operators for these (Grafana, Vector, Temporal, Zot) and record each result.

## Consequences

Operators and their CRDs must be installed before the resources that use them ([ADR 0008](0008-sync-waves-and-split-applications.md)). Behaviour depends on the operator: for example, OpenSearch data-node draining is off because it cannot complete with two data nodes. Each operator is one more component to upgrade.

## Evidence

`302936e` (CloudNativePG chosen over a hand-assembled Patroni setup), `e205cc0` (Redis operator), `c191f79` (OpenSearch operator replaces the plain chart and a curl Job).
