# 0004. Postgres via CloudNativePG with PgBouncer poolers

Status: accepted

Date: 2026-10-11

## Context

Applications need a stable, pooled Postgres endpoint that keeps working through a primary failover.

## Decision

Route application traffic through the CloudNativePG-managed PgBouncer read-write and read-only poolers.

## Consequences

Applications keep stable endpoints through primary failover.

## Evidence

[Database configuration and failover](../REFERENCE.md#postgres-cloudnativepg).
