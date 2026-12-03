# 0011. Cluster-internal by default; APIs and UIs are exposed on the tailnet

Status: accepted

Date: 2026-09-25 (reconstructed)

## Context

Applications need to reach each other. People and external clients need to reach UIs and APIs, preferably without port forwarding, public exposure or per-app certificates.

## Decision

Applications resolve and route to each other inside the cluster, using Service DNS names, within what NetworkPolicies allow.

Any interface meant for a person or an external API client is published to the tailnet through an Ingress of class `tailscale` (HTTPS, shared `ingress-proxies` ProxyGroup, two replicas). Nothing uses Funnel, so nothing is published to the public internet this way. Adding a Funnel annotation needs its own decision.

## Exceptions

These listen outside the tailnet:

| Interface | How | Reason |
|---|---|---|
| Blocky DNS, port 53 | `LoadBalancer` | LAN clients use it for DNS |
| Blocky HTTP, port 4000 | `LoadBalancer` | No recorded reason; it also has a tailnet Ingress |
| Zot, port 30500 | `NodePort` | containerd on each node pulls from `localhost:30500`; the port is also reachable from the LAN |
| shairport-sync | `hostNetwork` | AirPlay clients are on the LAN |
| k3s API (6443) and SSH on the nodes | Host listeners | Cluster and host administration |

## Consequences

Reaching a UI needs a tailnet device. The tailnet is the access boundary for UIs that have no login of their own, such as Grafana. A new LAN or public listener must be added to the table above.

## Evidence

`4ac7bef` (Tailscale operator), `9700271` (Zot NodePort), `25b1bb0` (Blocky). [Ingress list](../../apps/tailscale-operator/manifests/ingresses.yaml), [access URLs and troubleshooting](../REFERENCE.md#exposing-uis-via-tailscale-operator), [ownership](0010-tailscale-ownership.md).
