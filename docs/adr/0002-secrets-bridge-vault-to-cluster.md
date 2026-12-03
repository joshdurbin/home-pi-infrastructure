# 0002. Secrets: Ansible Vault seeded into the cluster

Status: accepted

Date: 2026-09-26

## Context

Workloads in the public GitOps repository need credentials. Per-app Ansible roles duplicated Secret provisioning.

## Decision

Store each sensitive input as an inline Vault value. The generic k8s_secrets role seeds named resources from a shared list. Applications reference the resulting Secrets.

## Consequences

A new credential requires a Vault entry, a mapping and a consumer. Seeding again overwrites live edits. Trim pasted tokens and URL components where trailing newlines invalidate credentials.

## Evidence

`6079595`, `f88e085` and `d2ccae2`. [Secrets and variables](../REFERENCE.md#secrets--variables).
