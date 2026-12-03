# 0006. No telemetry; opt-outs in git plus egress NetworkPolicies

Status: accepted

Date: 2026-10-11

## Context

Several workloads send analytics, update checks or client logs by default.

## Decision

Nothing sends usage data, analytics, crash reports, update checks or client logs off the network unless it needs to in order to function. Downloads a service needs (images, vulnerability and blocklist databases, plugins, pricing lists, search queries, git) are not telemetry.

Disable these features in the versioned configuration, never only in a UI. Use namespace egress policies and a CoreDNS sinkhole for known telemetry hosts.

## Consequences

The switches are the primary control. Egress policies that block the internet contain a missed switch; namespaces without one (`monitoring`, `kube-system`, `trivy-system`, `tailscale` and others) rely on the switches alone.

Each upgrade can introduce new destinations or change an opt-out. The reference tracks the switches, allowed traffic and exceptions.

## Evidence

`4cd0d4b` and `ef274ad`. [Telemetry settings by workload](../REFERENCE.md#telemetry-and-phone-home).
