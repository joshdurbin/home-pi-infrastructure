# 0008. Sync waves and splitting Applications around CRDs

Status: accepted

Date: 2026-09-28

## Context

OpenSearch cluster resources need APIs that the operator installs. A consumer can fail discovery or sync if its prerequisites are missing.

## Decision

Split the provider and consumer into separate Applications and assign the provider an earlier sync wave. Waves within one Application are not enough: Argo CD's discovery check runs on the whole Application before wave ordering starts. Use the same ordering for resources whose target namespace is created by another Application.

## Consequences

A provider that fails to become healthy delays its dependants. Check the wave annotations when introducing a dependency.

## Evidence

`83f7cf6` and `401eea5`. [GitOps and sync ordering](../REFERENCE.md#gitops-argo-cd).
