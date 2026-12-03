# 0007. Availability model: survive exactly one node out

Status: accepted

Date: 2026-10-02

## Context

The cluster has limited spare capacity during node maintenance.

## Decision

Plan for one unavailable node. Any one node can be drained with a plain `kubectl drain` without a user-visible outage on request paths.

- Stateless request-path services (including those whose state is in Postgres or Redis) run two replicas with required hostname anti-affinity, a PodDisruptionBudget (`maxUnavailable: 1`) and a readiness probe.
- Single-instance workloads accept a gap while they reschedule.
- No `nodeSelector` unless the workload cannot run elsewhere.
- No special cases in maintenance tooling: each resource's own budget decides whether a drain is safe.

## Consequences

Check health between drains. Service-specific exceptions and expected interruptions are recorded in the availability table.

## Evidence

`fab6e9a`. [Availability by workload](../REFERENCE.md#availability-and-node-maintenance).
