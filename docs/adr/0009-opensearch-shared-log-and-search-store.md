# 0009. OpenSearch indexes and searches logs, shipped by Vector, with two data nodes

Status: accepted

Date: 2026-10-13

## Context

The log store changed several times: OpenSearch replaced VictoriaLogs on September 28, both ran together from September 30, VictoriaLogs was removed on October 5, replaced OpenSearch on October 11, and OpenSearch returned on October 13. The reason for the last change is not recorded.

## Decision

OpenSearch is the log indexing and search system, shared with other search consumers. A Vector DaemonSet ships container and host (journald) logs to it. OpenSearch Dashboards is the log UI. Keep the VictoriaLogs and vlagent configurations scaled to zero.

- The OpenSearch operator manages the cluster ([ADR 0013](0013-prefer-operators.md)).
- Two data pods on different hosts (required anti-affinity), with one replica of every `logs-*` index, so each has a full copy.
- Two client pods (ingest and cluster manager) and two Dashboards pods, also spread. The four manager-eligible pods keep quorum through the loss of one.
- Logs are deleted after 7 days (daily indices, so up to about 8 days).
- All pods run on Pi 5s: the image does not run on the Pi 4B CPU.
- TLS and authentication stay on because the operator requires them. Each consumer has its own user and role.

## Consequences

Log ingestion shares cluster resources with search clients: Temporal visibility depends on its uptime. The collision tracker was also a consumer from October 20 (`03455fe`) until it was removed in December 2026. Both data volumes are Longhorn volumes, so indexing is bound by the storage network ([ADR 0003](0003-longhorn-storage-on-two-pi5-nodes.md)).

## Evidence

`c191f79`, `0e0f70b`, `3de68fd` (two data pods), `20867f5`, `4fdb844`, `e2e5180`. [Cluster definition](../../apps/opensearch/manifests/cluster.yaml), [operation](../../apps/opensearch/README.md).
