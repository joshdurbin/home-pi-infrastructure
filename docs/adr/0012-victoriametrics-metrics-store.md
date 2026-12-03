# 0012. VictoriaMetrics stores metrics: 7 days, two copies on separate nodes

Status: accepted

Date: 2026-10-05

## Context

Metrics must stay queryable and keep ingesting while one node is out ([ADR 0007](0007-one-node-at-a-time-availability-model.md)). This record covers metrics; logs are in [ADR 0009](0009-opensearch-shared-log-and-search-store.md).

## Decision

VictoriaMetrics is the metrics store, run in cluster mode by its operator, with 7 days of retention.

- Two `vmstorage` pods with `replicationFactor: 2`, so each holds a full copy. Required anti-affinity puts them on different nodes.
- Two each of `vmagent`, `vminsert` and `vmselect`. Both agents scrape every target; `dedup.minScrapeInterval: 30s` collapses the duplicates.
- Each `vmstorage` has its own 20Gi Longhorn volume (10Gi filled up in December 2026) with two Longhorn replicas. With one, draining the node holding it would be blocked by the last-replica drain policy.
- `vmstorage` prefers Pi 5 nodes but is not pinned to them.

## Consequences

Each sample is stored four times (two VictoriaMetrics copies, each on two Longhorn replicas), all on the two storage nodes and written over the network ([ADR 0003](0003-longhorn-storage-on-two-pi5-nodes.md)). The two copies protect against losing a `vmstorage` pod or its node; they are not a backup.

Memory is the main cost: `vmstorage` has been OOMKilled while catching up after outages and now requests 3Gi per pod.

## Evidence

`0e0f70b` (retention raised from 48h to 7d), `47fc6b9` (cluster mode), `69a4c8d` (scaled to one pod), `20867f5` (back to two), `b8b996a` (3Gi). [Values](../../apps/victoria-metrics/values.yaml), [operation](../REFERENCE.md#monitoring-victoriametrics-grafana).
