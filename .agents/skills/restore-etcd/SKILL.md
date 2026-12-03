---
name: restore-etcd
description: Restore the k3s control plane from an etcd snapshot. Use for lost etcd quorum, a corrupted cluster state, or rolling back a failed k3s upgrade.
---

# Restore etcd from a snapshot

WARNING: **untested on this cluster.** Written from the k3s documented procedure. Read
https://docs.k3s.io/datastore/backup-restore for the running version before acting, and get explicit approval: it
rewinds all cluster state to the snapshot.

## What a snapshot does and does not cover

- Covers Kubernetes objects. It does **not** cover volume contents (Postgres, metrics, logs).
- Snapshots are local files on each server, `/var/lib/rancher/k3s/server/db/snapshots/`, taken every 12 hours; the
  upgrade playbook adds a `pre-<version>` one on the first server. None is copied off the cluster.
- Secrets encryption is on (`group_vars/server/main.yaml`). Restore needs the same server token (Vault
  `k3s_join_token`).
- The Secret key was rotated on 2026-12-02 22:21 PST. Snapshots from before and after use different keys, and the key
  `k3s_secrets_seed` writes on a rebuild is the old one.

```bash
sudo k3s etcd-snapshot ls        # on each server
```
Copy the chosen snapshot somewhere off the node first.

## Restore

Servers: `rpi-5-1`, `rpi-5-2`, `rpi-5-3`. `S1` is the server holding the snapshot.

1. If rolling back an upgrade, first put the previous k3s version's binary back on the servers.
2. On every server: `sudo systemctl stop k3s`.
3. On `S1`:
   `sudo k3s server --cluster-reset --cluster-reset-restore-path=/var/lib/rancher/k3s/server/db/snapshots/<name>`
   It exits when done.
4. On `S1`: `sudo systemctl start k3s`; wait for `sudo k3s kubectl get nodes`.
5. On each other server: `sudo mv /var/lib/rancher/k3s/server/db /var/lib/rancher/k3s/server/db.old`, then
   `sudo systemctl start k3s`. They rejoin one at a time; wait for each.
6. Restart agents if they do not return: `sudo systemctl restart k3s-agent`.

A server rejoins through the address in its config; if `S1` is not the usual first server, check that before step 5.

## Verify

Nodes Ready, Argo CD applications Synced and Healthy, Longhorn volumes healthy, Postgres 2/2, secrets readable.
Objects created after the snapshot are gone; volumes created after it may be left orphaned in Longhorn.
