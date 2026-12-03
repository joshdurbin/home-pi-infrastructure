---
name: patch-nodes
description: Apply OS package updates to the cluster nodes and reboot them one at a time. Use when asked to apt upgrade, patch or reboot the nodes, or when nodes report reboot-required.
---

# Patch and reboot nodes

Needs SSH to every node with passwordless sudo, and `kubectl`. One node at a time (ADR 0007). Rebooting is disruptive:
do it only when asked. The manual procedure is `docs/REFERENCE.md#node-maintenance`.

## 1. Check

```bash
for h in <nodes>; do ssh $h 'apt-get -s dist-upgrade | grep -E "^(Inst|Remv)"; apt-mark showhold; ls /var/run/reboot-required'; done
```
- Read removals before continuing. `open-iscsi` and `nfs-common` (Longhorn) are upgraded only on a drained node.
- Unattended upgrades skip third-party repositories (Tailscale, Helm); this run includes them.
- The SSH agent must stay unlocked. A lock timeout of a few minutes stopped two runs; lengthen it first.
- The cluster must be healthy: nodes Ready and uncordoned, volumes healthy, Postgres 2/2, OpenSearch green,
  `vmstorage` volumes with free space (`resize-pvc` skill).

## 2. Upgrade packages

```bash
scripts/nodes-apt-upgrade.sh              # or name the nodes to resume
```
It runs apt detached on each node, because upgrading `tailscale` can drop a tailnet SSH session.

## 3. Reboot

```bash
scripts/nodes-rolling-reboot.sh           # or name the remaining nodes
```
For each node: health check, drain, reboot, wait for a new boot ID and Ready, uncordon, health check.

- Takes about 3 minutes per node, plus recovery. After storage or OpenSearch data nodes, Longhorn rebuilds and
  OpenSearch re-replicates; this has taken 15 minutes.
- `rpi-5-1` goes last: it is the API endpoint, so `kubectl` fails while it is down.
- Draining `rpi-3bplus-1` stops AirPlay.

## If it stops

- **Before a node**: nothing was drained. Fix the reported problem, then rerun with the remaining nodes.
- **Drain failed or node did not return**: the node stays cordoned. Investigate, then `kubectl uncordon <node>`.
- **Pod crash-looping**: read its logs. `no space left on device`: `resize-pvc` skill. Temporal `ringpop` and Redis
  `Duplicate master name`: `docs/OPERATIONS.md`.

## 4. Verify

`kubectl get nodes -o wide` (kernel), then volumes, Postgres, OpenSearch health and Argo CD applications.
