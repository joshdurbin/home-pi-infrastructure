# 0003. Longhorn replicas only on two Pi 5 storage nodes

Status: accepted

Date: 2026-10-13

## Context

Pods need access to persistent volumes from worker nodes with different disk performance. The two storage nodes, `rpi-5-1` and `rpi-5-5`, are on different gigabit switches.

## Decision

Place two Longhorn data replicas on separate Pi 5 nodes labelled `storage=true`. Other eligible nodes can attach a volume over the network.

## Consequences

PVC performance is limited by the network. Longhorn writes synchronously to both replicas, so every write crosses gigabit Ethernet, including the link between the two switches; a pod on a non-storage node sends each write over its own link twice. At most about 110-120 MB/s is available on a 1 Gb/s link, shared by all volumes and other traffic (a theoretical figure, not a measurement of this cluster). Replica rebuilds use the same path. Applications that also replicate their own data ([metrics](0012-victoriametrics-metrics-store.md), [logs](0009-opensearch-shared-log-and-search-store.md)) multiply this traffic.

Each volume consumes capacity on both storage nodes. Losing one leaves a single copy during recovery. There is no automatic backup. The per-node allocation is set in the host vars for [rpi-5-1](../../host_vars/rpi-5-1.yaml) and [rpi-5-5](../../host_vars/rpi-5-5.yaml).

## Evidence

`3d2d512` (storage moved to `rpi-5-1` and `rpi-5-5`). The switch placement is not recorded in the code or history. [Longhorn sizing and operation](../REFERENCE.md#storage-longhorn).
