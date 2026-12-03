# 0001. Ansible for machines, Argo CD for workloads (one repo)

Status: accepted

Date: 2026-09-26

## Context

Ansible installed workload charts during provisioning. Changes made between runs could drift.

## Decision

Ansible provisions hosts, k3s, cluster Secrets and Argo CD. The Argo CD root Application discovers child Applications under `apps/` in this repository.

Ansible never reads `apps/`, and Argo CD reads nothing outside it.

## Consequences

Argo CD reconciles Git changes with pruning and self-healing. Changes to Argo CD itself go through the Ansible role.

## Evidence

`ed39c11` and `40f792f`. [GitOps configuration](../REFERENCE.md#gitops-argo-cd).
