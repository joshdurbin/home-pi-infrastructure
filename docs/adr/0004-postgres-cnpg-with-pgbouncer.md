# 0004. Postgres via CloudNativePG with PgBouncer poolers; ProxySQL rolled back

Status: accepted

Date: 2026-10-11

## Context

ProxySQL 3.0.11 rejected the mixed per-column result formats used by Postgres clients (`per-column result formats are not supported`, SQLSTATE 0A000), which crashed Bifrost, Temporal and Grafana on start. The fix (sysown/proxysql#6206) was unreleased when this was written. Its jemalloc build also failed on Pi 5 page sizes.

## Decision

Route application traffic through the CloudNativePG-managed PgBouncer read-write and read-only poolers. Retain the ProxySQL configuration scaled to zero.

## Consequences

Applications keep stable endpoints through primary failover. Any future ProxySQL trial needs to test the affected clients on compatible hardware.

## Evidence

`302936e` and `e1d1a99`. [Database configuration and failover](../REFERENCE.md#postgres-cloudnativepg).
