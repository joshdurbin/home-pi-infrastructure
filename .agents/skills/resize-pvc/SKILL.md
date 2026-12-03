---
name: resize-pvc
description: Grow a persistent volume in this cluster, using the owning operator or chart. Use when a volume is full or filling, a pod reports "no space left on device", or asked to change a PVC or disk size.
---

# Resize a volume

Volumes can grow, never shrink. Change the size in git; do not patch a PVC that an operator or Argo CD owns, except as
described for plain StatefulSets below.

## 1. Check

```bash
kubectl get pvc -A
kubectl -n <ns> exec <pod> -- df -h <mount>        # not every image has df
kubectl get storageclass                            # ALLOWVOLUMEEXPANSION must be true (local-path cannot grow)
kubectl -n longhorn get volumes.longhorn.io,nodes.longhorn.io
```
Longhorn keeps 2 replicas, so 1Gi more per volume costs 2Gi on the storage nodes. Size for at least 2x steady use.
Find out why it filled (growth, retention, a one-off) before choosing a size.

## 2. Change the size

| Volume owner | Where | What applies it | Confidence |
|---|---|---|---|
| VictoriaMetrics (`vmstorage`) | `apps/victoria-metrics/values.yaml`, `vmstorage.storage...requests.storage` | operator updates the StatefulSet and PVCs | done December 2026 (10Gi to 20Gi) |
| CloudNativePG | `spec.storage.size` in `apps/postgres/cluster/` | operator resizes PVCs | documented upstream, not tried here |
| OpenSearch | `diskSize` on the node pool, `apps/opensearch/manifests/cluster.yaml` | operator patches PVCs and recreates the StatefulSet, keeping pods | read in operator code, not tried here |
| Redis | volume size in `apps/redis/manifests/` | operator resizes PVCs; the StatefulSet template is immutable unless its recreate option is set | read in operator code, not tried here |
| Deployment with a chart PVC (Open WebUI, WhoDB) | the app's `values.yaml` | Argo CD patches the PVC | not tried here |
| StatefulSet from a plain chart (Zot, Trivy server) | the app's `values.yaml`, plus the steps below | by hand | Zot procedure from `docs/REFERENCE.md` |

Plain StatefulSet only: `volumeClaimTemplates` is immutable, so Argo CD's sync fails until you do this.
```bash
kubectl -n <ns> patch pvc <claim> -p '{"spec":{"resources":{"requests":{"storage":"<size>"}}}}'
kubectl -n <ns> delete statefulset <name> --cascade=orphan   # keeps pods and volumes; Argo CD recreates it
```

Commit to master, push, hard-refresh Argo CD.

## 3. Verify every layer

```bash
kubectl -n <ns> get pvc                 # new CAPACITY
kubectl -n <ns> get sts <name> -o jsonpath='{.spec.volumeClaimTemplates[0].spec.resources.requests.storage}'
kubectl -n <ns> exec <pod> -- df -h <mount>
kubectl -n longhorn get volumes.longhorn.io    # healthy
kubectl -n argocd get applications             # Synced, Healthy
```
Also check the pods are Ready, and update any doc or ADR that states the old size.

## Noticing it earlier

Rules such as `KubePersistentVolumeFillingUp` and `DiskRunsOutOfSpaceIn3Days` exist and fired in December 2026, but the
Alertmanager receivers in `apps/victoria-metrics/values.yaml` have no destination, so nobody is notified. Check
`https://alertmanager.<tailnet>.ts.net` by hand until one is configured.
