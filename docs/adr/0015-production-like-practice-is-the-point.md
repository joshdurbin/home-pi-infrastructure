# 0015. The cluster exists to practise production-like operation

Status: accepted

Date: 2026-12-13

## Context

This is a home cluster on Raspberry Pis. Running it as a pile of hand-tuned containers would be cheaper and simpler. That is not the reason it exists. It is a place to run services the way a production platform would, on small hardware, and to learn from what that costs.

The purpose was never written down, so choices that look like needless complexity (operators, NetworkPolicies, PodDisruptionBudgets, GitOps for everything) had no stated justification.

## Decision

Prefer the production-grade approach over the convenient one, even when the convenient one would work at this scale. In practice:

- Declarative, reconciled state: git is the source of truth and Argo CD enforces it ([ADR 0001](0001-ansible-bootstraps-argocd-owns-apps.md)).
- Operators and custom resources for stateful services ([ADR 0013](0013-prefer-operators.md)).
- Designed-for failure: lose one node and keep serving ([ADR 0007](0007-one-node-at-a-time-availability-model.md)).
- Least privilege and least egress: dedicated credentials, NetworkPolicies, no telemetry ([ADR 0002](0002-secrets-bridge-vault-to-cluster.md), [0006](0006-telemetry-opt-out-and-egress-policies.md)).
- Observability and access control as standard parts of every service ([ADR 0011](0011-cluster-internal-by-default-tailnet-for-access.md), [0012](0012-victoriametrics-metrics-store.md)).

Hardware limits are a constraint to design around, not a reason to drop the practice. Where the hardware forces a compromise, record it as an ADR (for example [0003](0003-longhorn-storage-on-two-pi5-nodes.md)).

## Consequences

More components, CRDs and upgrades to maintain than a minimal setup needs. A simpler option is not rejected for being simpler alone; it needs a stated reason, such as hardware limits or no suitable production-grade option. When two options both work, pick the one closer to what a production platform would run.

## Evidence

Stated by the owner on 2026-12-13; it describes the pattern behind ADRs 0001, 0002, 0006, 0007, 0011 and 0013.
