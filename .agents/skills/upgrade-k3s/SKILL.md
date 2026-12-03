---
name: upgrade-k3s
description: Plan and run a rolling k3s version upgrade or server reconfiguration for this cluster. Use when asked to upgrade Kubernetes/k3s or change group_vars/server settings.
---

# Upgrade k3s

Playbook: `upgrade-k3s.yml` (role `roles/k3s_rolling_upgrade`), via `make upgrade-k3s`. Servers first then agents, one node at a time,
with a pre-upgrade etcd snapshot; it waits for Ready on the new version and for Longhorn to be healthy (`any_errors_fatal`). Re-runnable: current nodes are skipped.

1. Pick the target. `k3s_version` is in `group_vars/k3s_cluster/k3s.yaml` (channel `stable`). Prefer the newest patch of the current minor
   unless the user wants a minor jump; read k3s release notes (bundled CoreDNS, metrics-server, etc.) and check Longhorn's supported Kubernetes range.
2. Pre-flight (cluster must be healthy before starting):
   `kubectl get nodes`, `kubectl -n longhorn get volumes.longhorn.io`, `kubectl -n postgres get cluster postgres`, Argo apps Synced/Healthy.
For a plan or review, report the target, compatibility and preflight findings, then stop.

3. Edit `k3s_version`, commit and push to master, then run `make upgrade-k3s` (asks for the Vault password and a confirmation).
4. Server setting changes (`group_vars/server/main.yaml`) use `make reconfigure-k3s` instead: rolling server restart. Secrets are re-encrypted (new key) only if that run turns encryption on; a version upgrade never rotates. If such a run aborts before rotating, re-run with `-e k3s_rotate_secrets=true`.
5. Post-checks: all nodes `Ready` on the new version, Longhorn volumes healthy, Argo CD apps healthy, CoreDNS sinkhole still active
   (k3s may reset CoreDNS config or replicas on upgrade; see `apps/k3s-addons`), then hard-refresh Argo CD.

## "no matching key was found for the provided AES transformer"

The servers hold different Secret keys: one rotated and the others have not restarted. Check `sudo k3s secrets-encrypt status`
on each. Take a snapshot (`sudo k3s etcd-snapshot save`), then `sudo systemctl restart k3s` on each server that did **not**
rotate, one at a time, until `kubectl --server=https://<ip>:6443 get secrets -A -o name` works and the hashes match.

WARNING: never upgrade two nodes at once; the cluster only tolerates one node out (ADR 0007). The API endpoint is pinned to `rpi-5-1`: expect kubectl from the laptop to fail while it is down.

The tainted Pi 3B+ runs node-exporter, Vector and shairport-sync. Audio stops during its upgrade.
