# 0010. Tailscale ownership across Terraform, Ansible and Argo CD

Status: accepted

Date: 2026-10-30

## Context

Node joins and Kubernetes ingress use separate OAuth clients with different scopes. Both clients already had credentials in Vault when the tailnet came under Terraform management.

## Decision

Terraform manages tailnet policy, settings, DNS and OAuth client definitions. Import the existing clients to preserve their credentials. Ansible configures the host clients and seeds the operator Secret. Argo CD deploys the operator, proxy resources and Ingresses.

## Consequences

A replacement OAuth client invalidates the credential used by its consumer. Review replacement actions before applying a plan. Follow the [Terraform adoption and state instructions](../../terraform/tailscale/README.md) when taking over an existing tailnet.

## Evidence

`5b7ce1a` and `e04263a`. [Operator deployment](../REFERENCE.md#exposing-uis-via-tailscale-operator).
