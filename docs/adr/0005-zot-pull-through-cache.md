# 0005. In-cluster Zot pull-through cache

Status: accepted

Date: 2026-10-11

## Context

Moving pods between nodes caused repeated image downloads and exposed nodes to Docker Hub pull limits.

## Decision

Configure containerd to try the in-cluster Zot pull-through cache first and retain upstream registry fallback.

## Consequences

Nodes can bootstrap and recover during cache outages: nothing needs Zot in order to start. Do not start k3s with `--disable-default-registry-endpoint`, which removes the fallback. Cached mutable tags can serve stale images, so workloads need versioned tags or digests. Locally built images need their own recovery path.

## Evidence

`2d8405b` and `413a0aa`. [Registry operations](../REFERENCE.md#local-registry-zot).
